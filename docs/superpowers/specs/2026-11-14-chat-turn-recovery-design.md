# Durable chat turns, delivery recovery, and 60-turn history — design

**Date:** 2026-11-14
**Status:** Draft — pending approval
**Issues:** #8, #11, #12 (#7 closed, fixed by `cloud-functions-my@77f48a1`)

## Why

Users hit dead ends in chat: bubbles stuck on "Not delivered", a raw `UNAVAILABLE` line under the conversation, and no way to recover except sending another "Hi". Separately, a turn that is still inside the pre-reply pause lives only in an in-memory `Task`; if iOS suspends or kills the app before kickoff, the user's messages sit in SwiftData looking sent and never get a reply. The persona should behave like a person who always eventually answers, never silently drops a message, and never answers the same thing twice.

## What the code does today (verified)

- `ChatViewModel.dispatch` appends the bubble, cancels the previous task, then in one task: moderates → marks `.sent` → sleeps 3.5–5 s → waits for composer quiet (2.5 s, 30 s cap, no cap with camera open) → `consumeAssistantStream`.
- **Only the outer `catch` in `dispatch` marks a bubble `.failed`.** Moderation's inner `catch` handles only `.flagged`, so `ModerationError.network` (and a cancellation of an in-flight moderation call when a second bubble is sent) falls through and marks the bubble "Not delivered". The `chat` callable's errors are caught inside `consumeAssistantStream`, which shows the raw error line but leaves bubbles `.sent`. The screenshot in #12 is therefore moderation failures plus one chat-call failure.
- `.sent` is written before any network call; it means "saved locally".
- `FirebaseChatStreamer` treats the `chat` callable as authoritative: the callable only returns after all pacing and photo work (up to minutes), so a backgrounded app's suspended URLSession throws and the turn shows an error even when the server finishes fine. Its listener-error path deletes the response doc.
- `chat.ts` `.set()`s `chatResponses/{userMessageId}` unconditionally at kickoff — a second kickoff for the same turn overwrites an in-progress or finished response and generates twice.
- `ChatResponseRecoveryRepository` (on launch, after `chat.bootstrap`) only delivers *complete* docs; it does not touch user-message state, and nothing resumes turns that never reached the server.
- The `chat` callable has no server-side moderation; the `moderate` callable is the only gate.
- Proactive cron learns about chat activity only when `chat` finishes (`lifeClock.lastUserActivityAt`), so it can fire mid-generation.
- History caps: `FirebaseChatStreamer.maxHistory = 40`, `ProactiveContextBundler.maxHistory = 40`; backend `MAX_HISTORY = 60`.

## Goals

1. Keep multi-bubble batching exactly as it feels today (same debounce constants and composer/camera holds): one reply per settled burst.
2. A turn survives backgrounding, suspension, force-quit, and relaunch at any point — before kickoff, during generation, after completion.
3. At most one generation per turn, end to end. No duplicate bubbles, no overwritten response docs.
4. Every failure has readable copy and a working recovery action; raw error codes only in logs.
5. The model sees per-message timing so it can tell a quick follow-up from a new session or a late reply.
6. App sends 60 turns of history to both `chat` and `setProactiveContext` from one constant (#8).

## Non-goals

- Server-side moderation in `chat` (decided: moderation stays client-only, option B).
- The "Responsive / Natural" reply-timing setting (#11 item 7).
- Token streaming, CloudKit, #9, #10.
- Recovering turns across uninstall/reinstall (new anonymous UID).

## Anti-goals (failure even if it "works")

- One AI reply per bubble, or a reply that cuts in while the user is still typing.
- Any message content written to Firestore beyond the transient `chat` request.
- A message that is unmoderated reaching the model.
- A turn that silently vanishes, or a typing indicator that spins forever.
- "Delivered"-style labels driven by a local save.

## Approaches considered

1. **Separate turn record** — new `ChatTurnEntity` (turnId, messageIds, state, attempts, lastErrorCode). Explicit and diagnosable, but a second state machine that must be kept in lockstep with message status on every transition.
2. **Status on the messages (chosen)** — no new model. The turn is the run of unanswered user messages; its ID is the last one's ID (what the server already keys on). Recovery = query message statuses. One source of truth, no new model, matches `buildHistoryEntries`' existing "unanswered tail" notion. Cost: per-message diagnostics only.
3. **Write turns to Firestore and let the server pick them up** — rejected: puts message content on the server, breaks the privacy posture.

Federico picked **2**.

## Design

### Message state (iOS)

`ChatMessage.Status` (stored as `statusRaw: String`, so new cases need no migration):

| Status | Raw | Meaning |
|---|---|---|
| `checking` | `"sending"` | Saved locally; moderation in flight (or interrupted). |
| `queued` | `"queued"` | Moderated; waiting for its turn to be submitted. |
| `submitted` | `"submitted"` | The server has claimed the turn (response doc observed). |
| `sent` | `"sent"` | Settled: the reply for its turn was delivered. All legacy rows and all assistant rows. |
| `failed` | `"failed"` | See `failure`. |

New optional column `ChatMessageEntity.failureRaw: String?` (lightweight migration) → `ChatMessage.Failure`, stored as `"<category>:<code>"` so the specific copy survives relaunch (e.g. `handoff:offline`, `reply:daily_message_limit`):

- `moderationUnavailable` — moderation call failed after automatic retries. Shows **"Not delivered · Retry"** under that bubble.
- `handoff` — the turn could not reach the server (kickoff failed before the doc appeared, after automatic retries), or consent was withdrawn while it was pending (code `consent`). Each bubble of the turn shows "Not delivered · Retry"; the last one's caption carries the reason ("Not delivered: you're offline · Retry").
- `reply` — the server claimed the turn but generation failed, stalled, or was rejected (daily cap), **and no assistant bubble was saved**. Bubbles show no "Not delivered"; one row under the turn's last bubble: **"<Name> couldn't reply · Try again"** (daily cap: "<Name> is taking a break. Try again tomorrow."). All copy is localized client-side from the code; server `errorMessage` text is never shown.

`metaResponseId` on a user message records the turn ID of its **latest kickoff attempt** (written before the callable is invoked, not on claim), so recovery can tell which doc answers which messages.

Legacy rows: existing `"sending"` rows decode as `checking`; existing `"failed"` rows with no `failureRaw` decode as `moderationUnavailable` (always re-moderate on retry — safe default).

### Turn lifecycle — `ChatTurnCoordinator`

The lifecycle moves out of `ChatViewModel` into a new app-lifetime `@Observable @MainActor ChatTurnCoordinator` (registered in `MyApp`, injected via environment) so it can reconcile at launch before `ChatView` exists and react to `scenePhase`. `ChatViewModel` keeps composer state and forwards to it; the coordinator reads composer activity (`lastComposerActivityAt`, draft present, camera open) through a small provider the view model registers.

1. **Send:** append the bubble as `checking`, start that bubble's **own** moderation task (never cancelled by later sends). Restart the turn debounce.
2. **Moderation (option B):** up to 2 automatic retries with backoff (~1 s, ~3 s) on `ModerationError.network`. Pass → `queued`. Flagged → existing alert/delete/restore-to-composer flow, unchanged. Still failing → `failed(moderationUnavailable)`. Photos skip moderation (as today) and go straight to `queued`.
3. **Debounce:** same constants and holds as today. The turn submits only when the debounce has settled **and** no tail message is still `checking`.
4. **Turn composition:** the turn = all user messages with status `queued` (failed messages only rejoin a turn by first going back to `queued`/`checking` via Retry or item 9). `checking`, `failed`, and unacknowledged moderation-flagged messages are excluded from the turn and from the history payload. Turn ID = the turn's last message's ID. History sent = all `sent`/`submitted` user messages, all assistant messages, and the turn's messages, ordered by `createdAt`, **ending at the turn's last message** (proactive bubbles that arrive mid-debounce are left out of this turn's history so the server's "must end with a user message" rule holds; they appear in later turns), then capped at the shared 60-turn window.
5. **Reusing messages that already carry a turn ID** (a `failed(handoff)` message being retried or revived, or a `queued` message on relaunch whose kickoff may have landed before a kill): before composing, read `chatResponses/{metaResponseId}` from the server. If it exists, mark those messages `submitted` and attach to it; any new messages wait and form the next turn once it settles. If it is missing, compose normally and overwrite `metaResponseId` with the new turn ID. The remaining race (an old request landing after that read) is closed by recovery only delivering referenced docs (see Background, foreground, relaunch).
6. **Submit:** write `metaResponseId = turnId` on the turn's messages, then `FirebaseChatStreamer` attaches the listener and calls `chat` with `userMessageId = turnId` (wire name unchanged). The **response doc is authoritative**: the first server snapshot (any status) marks the turn's messages `submitted`. Callable errors after the doc has appeared are logged and ignored. A callable error before the doc appears waits a short grace (~10 s) for the doc; if it never appears, auto-retry the kickoff with the **same** turnId up to 2 times (backoff ~2 s, ~6 s) for transient codes (`unavailable`, `deadlineExceeded`, URL network errors); then `failed(handoff)`. Non-transient codes fail immediately.
7. **Delivery:** bubbles are still saved one by one as they arrive (unchanged). **The turn's messages become `sent` as soon as its first assistant bubble is saved** — what the user saw is a reply, so a later failure never offers Try again or regenerates over a partial reply. Remaining bubbles that arrive later (reattach or launch recovery) upsert by canonical ID without duplicating. On `done` (and photo settled): persist facts, **then** delete the doc. (Invariant: a doc is only deleted after its turn is `sent`, so a settled turn can never be resubmitted.) On `status: "error"` with no bubble saved → `failed(reply)`.
8. **Listener errors:** never delete the doc. Re-attach with backoff (up to 3). If still failing: zero bubbles saved → `failed(reply)` (Try again re-attaches first); otherwise the turn stays `sent` and launch recovery picks up the rest.
9. **Stall guard:** if a `submitted` turn has no doc progress for 11 minutes (function `timeoutSeconds: 600` + margin): zero bubbles saved → `failed(reply)`; bubbles saved but photo pending → treat as `photoFailed`, turn stays `sent`. The server treats such a doc as re-claimable (below).
10. **New send while earlier bubbles are failed:** a new bubble pulls `failed(handoff|reply)` messages after the last assistant message back to `queued` (through rule 5) and re-runs moderation for `failed(moderationUnavailable)` ones there — sending another "Hi" now unsticks the conversation instead of stacking clutter.
11. **Consent:** while AI consent is not granted, the coordinator submits nothing and reconcile does not run. On withdrawal it cancels in-flight work and moves `checking`/`queued` messages to `failed(handoff:consent)`. Nothing written before a withdrawal sends by itself after consent is granted again; Retry goes through the existing consent request first. `AIConsentStore.requirePermission` errors inside moderation map to `handoff:consent`, not to moderation failure.

### Retry

- **"Not delivered · Retry"** (moderation/handoff): disabled while running. Moderation-unavailable re-moderates; handoff re-queues. The bubble keeps its text/photo/timestamp and row (updated in place, never re-appended). If assistant messages now exist *after* the failed bubble, Retry moves it to the bottom (`createdAt = now`) — the only position the persona can coherently reply to; inside the unanswered tail it stays in place.
- **"Try again"** (reply): re-attaches to the existing doc if it is still live; otherwise re-kicks the same turnId (server re-claims error/stale docs).
- Both available after relaunch (state is persisted). Rapid taps are coalesced.

### Error copy

Map at the coordinator boundary into localized strings (Localizable.xcstrings); keep codes in `Log.chat` with turnId, never message text:

Handoff reasons appear on the turn's last bubble caption; reply failures appear in the row under the turn:

- Offline (`URLError.notConnectedToInternet` etc.) → "Not delivered: you're offline · Retry"
- `unavailable` / `deadlineExceeded` / other network → "Not delivered: couldn't reach <Name> · Retry"
- `unauthenticated` → "Not delivered: couldn't sign you in · Retry"
- Consent withdrawn → "Not delivered: AI sharing is off · Retry"
- `daily_message_limit` → "<Name> is taking a break. Try again tomorrow." (client copy; the server's message is never shown)
- `model_error` / `empty_reply` / stall / lost → "<Name> couldn't reply · Try again"
- Moderation unavailable → bubble caption only ("Not delivered · Retry").

The ephemeral `ChatStreamingState.phase = .error(String)` row is replaced by the persisted reply-failure row; `ChatStreamingState` keeps `.idle/.thinking/.sendingPhoto`.

### Background, foreground, relaunch

- **Background (`scenePhase == .background`):** if a turn is debouncing, skip the remaining wait and submit now inside `UIApplication.beginBackgroundTask`; also finish in-flight moderation. End the background task when the doc is observed, on failure, or on expiration (best effort — nothing assumes it completes).
- **Recovery only delivers referenced docs.** A complete doc is delivered only if some user message's `metaResponseId` equals its turn ID (or, for docs written before this change, a user message with that ID and no `metaResponseId`); delivering marks those messages `sent`. Unreferenced docs (their messages were folded into a newer turn) are deleted without delivering, so the persona never answers the same messages twice.
- **Launch / foreground (`.active`) reconcile**, after `chat.bootstrap` and after recovery:
  - `checking` → re-run moderation.
  - `queued` → apply rule 5, then resume: run the normal debounce from now, then submit. Turns of any age are submitted; per-message timestamps let the persona acknowledge a late reply naturally.
  - `submitted` → re-attach to `chatResponses/{turnId}` without kicking off. Doc missing (already deleted or expired) with no reply delivered → `failed(reply)`.
  - `failed` → left for the user.
- **Proactive context upload** (`ProactiveContextBundler`) uses the same filter as chat history but **excludes the pending turn**: only `sent`/`submitted` user messages plus assistant messages. Unmoderated text never reaches the proactive model, and a ping can't answer messages the turn is about to answer.

### Backend (`cloud-functions-my`)

1. **Claim in a transaction** on `chatResponses/{turnId}` before any generation:
   - missing → create `{status: "generating", attempt: 1, claimedAt, updatedAt, expiresAt, …}` and proceed;
   - `generating`/`delivering`/`done` with `claimedAt` < 11 min old → return `{ok: true, responseId, alreadyClaimed: true}` without generating or writing;
   - `error`, or `generating`/`delivering` older than 11 min (dead instance) → overwrite with `attempt + 1` and proceed.
   Pure decision function + unit tests. Every subsequent write stamps `updatedAt`. Daily-cap fast path stays before the claim.
2. **Kickoff activity stamp:** on successful claim, set `lifeClock.lastUserActivityAt` (and reset `unansweredFiresInRow`) so the proactive cooldown covers generation time; the end-of-turn writes stay.
3. **Proactive skip:** past the probability gate, `tickProactiveLifeClock` skips (slides forward) if any `chatResponses` doc for the user is `generating`/`delivering` and fresh.
4. **Per-message timestamps:** history items accept optional `sentAtISO` (validated like `userNowISO`; invalid → dropped, not rejected). The prompt gets (a) gap markers inserted between history items when `describeGap` reports ≥ 60 min (e.g. a system line "— late last night → now —"), and (b) a short tail-timing line in the context block for the unanswered user messages (count, first/last local time, how long ago they were sent, minutes since the persona's last reply). No per-message timestamp prefixes in content (the model would echo them). The existing "last time you texted" block is redefined: `lastMessageISO` = the persona's last reply before the turn (the client changes what it sends), measured against the **turn's first message**, not now; its session-boundary wording drops "just sent" and defers to the tail-timing line, so a stranded overnight turn reads as "they wrote last night, you're replying now". Tests: rapid follow-up (no markers), new session after a night, late reply to a stranded turn.
5. `recordChatExchange` stores text only (drop `sentAtISO` when writing proactive context) — unchanged shape.
6. **Response doc TTL 1 h → 7 days** (`RESPONSE_DOC_TTL_MS`, matching `proactiveResponses`), decided by Federico. The client still deletes each doc as soon as it has collected it; the longer window only covers opens long after the push. Update the privacy table in `CLAUDE.md` to say chat reply docs can wait up to 7 days for collection.

### #8 — shared history window

One constant (e.g. `ChatHistoryWindow.maxTurns = 60`) read by `FirebaseChatStreamer` and `ProactiveContextBundler`; fix the bundler's doc comment; extend `FirebaseChatStreamerHistoryTests` and `ProactiveContextBundlerTests` to pin a 60-message tail for both.

### Deploy order

Backend first (claim, kickoff stamp, proactive skip, `sentAtISO` tolerance, 7-day TTL), then the app. An old app against the new backend is unaffected (it never re-kicks). A new app against the old backend would risk overwrites on retry — do not ship the app before the backend is live. #8 is safe in either order.

### Testing

Swift Testing with a mock `ChatStreamer`, mock moderation, and injectable sleep/clock in the coordinator (no real 3.5 s waits). Cover: 2–3 sequential bubbles → one turn; active composer draft; open camera (no cap); background mid-debounce → immediate submit; kill before kickoff (`queued` on relaunch → submitted once); kill after kickoff (`submitted` → reattach, no second kickoff); reconnect while generating; completion before relaunch (recovery marks `sent`, no resubmit); repeated reconcile is a no-op; moderation unavailable → retries → failed → Retry; moderation cancellation no longer fails the first bubble; `UNAVAILABLE` before doc → auto-retry → handoff failure → Retry; callable error after doc appears → ignored; listener error → no delete, reattach; stall → reply failure; rapid Retry taps; new send revives failed tail; retry-after-relaunch; history excludes failed/checking and ends at the turn's last message. Backend: node:test for claim decisions, timestamp validation/formatting, proactive skip.

Per-task gate: build + the directly affected tests only. Full suite once at the end. Simulator only.

## Left to the builder

- Exact type names, file split, and how the composer-activity provider is wired.
- Backoff jitter, exact grace/stall constants within the stated bounds.
- Visual styling of the Retry caption and reply-failure row (match existing `MessageBubbleView` caption and footnote styles); accessibility labels/actions for both.
- Whether `ChatResponseRecoveryRepository` is folded into the coordinator or kept and called from it, as long as the recovery-then-reconcile ordering holds.
- Commit granularity; #8 lands as its own first commit on `feat/chat-turn-recovery`, backend on a matching branch in `cloud-functions-my`.
