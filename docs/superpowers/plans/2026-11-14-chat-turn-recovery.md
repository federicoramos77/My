# Durable Chat Turns & Delivery Recovery Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Chat turns survive backgrounding/kill/relaunch, are generated at most once, and every failure shows readable copy with a working Retry; the app sends 60 turns of history.

**Architecture:** Pending state lives on `ChatMessage.status` (+ a new `failure`), not a separate turn model; the turn is "all `queued` user messages" and its ID is the last one's ID. A new app-lifetime `ChatTurnCoordinator` owns moderation, debounce, submission, stream consumption, retries and reconcile (moved out of `ChatViewModel`). The backend claims `chatResponses/{turnId}` in a transaction so a duplicate kickoff attaches instead of regenerating.

**Tech Stack:** Swift 6 / SwiftUI / SwiftData / Swift Testing (iOS 26.2), Firebase via `PersonalFirebase`; TypeScript Cloud Functions v2 with `node:test`.

**Spec:** `docs/superpowers/specs/2026-11-14-chat-turn-recovery-design.md` — read it before any task.

## Global Constraints

- iOS work on branch `feat/chat-turn-recovery` in `/Users/federico/Projects/SwiftProjects/My`. Backend work on branch `feat/chat-turn-recovery` in `/Users/federico/Projects/Firebase/cloud-functions-my` (symlinked as `cloud-functions-my/`; it is a separate git repo — commit there with `git -C`).
- **Backend deploys before any app build that contains Tasks 5–10 ships.** Deploying is outward-facing: ask Federico before running `npm run deploy`.
- Per-task gate: build (`mcp__xcode__BuildProject`) + only the tests the task names (`mcp__xcode__RunSomeTests`, identifiers `MyTests/<Suite>/<test>`; if rejected, fall back to `xcodebuild … test -only-testing:MyTests/<Suite>` or to build-only). Backend gate: `npm run lint && npm test` in `cloud-functions-my/functions`. Full iOS suite runs **once**, in Task 13.
- Simulator only (`platform=iOS Simulator,name=iPhone 17 Pro`). Never a physical device.
- Message content never goes to Firestore beyond the transient `chat` request. Logs carry error codes and turn IDs, never message text.
- `@Observable` + `@MainActor` for view models/repositories/coordinator; no Combine; `Codable` payloads `Sendable`; no `GeometryReader`; comment only non-obvious *why*.
- Debounce constants unchanged: pre-reply 3.5–5.0 s, composer poll 0.4 s, quiet 2.5 s, max composer wait 30 s (no cap while the camera is open).
- Retry bounds: moderation 2 retries (~1 s, ~3 s); kickoff 2 retries (~2 s, ~6 s) on transient codes; listener reattach 3 tries; handoff grace ~10 s; stall/claim-stale 11 min (660 s).
- Response doc TTL: 7 days.
- All user-facing copy via `String(localized:)`; raw server `errorMessage` is never shown.
- Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **Killed mid-photo, relaunched:** bubbles were saved live, the photo lands later via recovery → photo appears once, bubbles not duplicated, no "Try again" row. Test added to Task 10.
2. **Delete data / replace persona while a turn debounces or streams:** nothing is kicked off and no bubble lands after the wipe. Test added to Task 9.
3. **Photo + text burst:** the photo (no moderation) is `queued` while the text is still `checking` → the turn waits for the text and ships both, photo bytes included. Test added to Task 7.
4. **Offline at relaunch with a queued turn:** the existence check/kickoff fails → `failed(handoff:offline)`, caption "Not delivered: you're offline", no endless typing indicator. Test added to Task 9.
5. **Retry tapped while another turn is streaming:** the retried bubble waits and forms the *next* turn after the active one settles; never two concurrent streams. Test added to Task 9.

---

## Backend (cloud-functions-my)

### Task 1: Transactional claim, 7-day TTL, kickoff activity stamp

**Files:**
- Create: `functions/src/chat/claimResponse.ts`, `functions/src/chat/claimResponse.test.ts`
- Modify: `functions/src/chat/chat.ts` (kickoff `.set()` at ~L284-300, `RESPONSE_DOC_TTL_MS` L56, error writes), `functions/src/chat/types.ts` (`ChatResponse`)

**Interfaces:**
- Produces:
  - `export const CLAIM_STALE_MS = 11 * 60 * 1000;`
  - `export interface ExistingResponse { status: string; claimedAtMs?: number; attempt?: number }`
  - `export type ClaimDecision = {kind: "create"} | {kind: "reclaim"; attempt: number} | {kind: "alreadyClaimed"};`
  - `export function decideClaim(existing: ExistingResponse | undefined, nowMs: number): ClaimDecision`
  - `export async function claimResponseDoc(ref: DocumentReference, userMessageId: string, nowMs: number, ttlMs: number): Promise<ClaimDecision>` — runs `decideClaim` inside `runTransaction`; on create/reclaim writes `{responseId, userMessageId, status: "generating", attempt, claimedAt: Timestamp.fromMillis(nowMs), updatedAt: serverTimestamp(), bubbles: [], userFactCandidates: [], selfFactCandidates: [], createdAt: serverTimestamp(), expiresAt}` with `tx.set` (full overwrite on reclaim). `claimedAtMs` is read from `claimedAt ?? createdAt` (legacy docs).
  - Every later write to the response doc in `chat.ts` (bubble appends, status changes, `markResponseError`) adds `updatedAt: FieldValue.serverTimestamp()`.
  - `ChatResponse` gains `alreadyClaimed?: boolean`.

- [ ] **Step 1: Branch the backend repo**

Run: `git -C "/Users/federico/Projects/Firebase/cloud-functions-my" switch -c feat/chat-turn-recovery`

- [ ] **Step 2: Write the failing tests** (`claimResponse.test.ts`)

```ts
const now = Date.parse("2026-11-14T12:00:00Z");
const min = 60_000;
test("missing doc is created", () => assert.deepEqual(decideClaim(undefined, now), {kind: "create"}));
for (const status of ["generating", "delivering"]) {
  test(`fresh ${status} is already claimed`, () =>
    assert.deepEqual(decideClaim({status, claimedAtMs: now - 2 * min, attempt: 1}, now), {kind: "alreadyClaimed"}));
  test(`stale ${status} is reclaimed`, () =>
    assert.deepEqual(decideClaim({status, claimedAtMs: now - 12 * min, attempt: 1}, now), {kind: "reclaim", attempt: 2}));
}
test("done is never reclaimed, however old", () =>
  assert.deepEqual(decideClaim({status: "done", claimedAtMs: now - 2 * 24 * 60 * min}, now), {kind: "alreadyClaimed"}));
test("error is reclaimed with attempt + 1", () =>
  assert.deepEqual(decideClaim({status: "error", claimedAtMs: now - min, attempt: 2}, now), {kind: "reclaim", attempt: 3}));
test("legacy doc without attempt reclaims as attempt 2", () =>
  assert.deepEqual(decideClaim({status: "error"}, now), {kind: "reclaim", attempt: 2}));
test("generating without a timestamp is treated as stale", () =>
  assert.deepEqual(decideClaim({status: "generating"}, now), {kind: "reclaim", attempt: 2}));
```

- [ ] **Step 3: Run to verify they fail** — `npm test` → FAIL (module not found).
- [ ] **Step 4: Implement `decideClaim` and `claimResponseDoc`** in `claimResponse.ts`.
- [ ] **Step 5: Wire into `chat.ts`**
  - Replace the unconditional `responseRef.set(...)` with `claimResponseDoc(responseRef, input.userMessageId, Date.now(), RESPONSE_DOC_TTL_MS)`. On `alreadyClaimed` → `logger.info("chat: already claimed", {uid, responseId})` and `return {ok: true, responseId, alreadyClaimed: true}` before any OpenAI call or usage write.
  - The daily-cap fast path stays before the claim.
  - `RESPONSE_DOC_TTL_MS = 7 * 24 * 60 * 60 * 1000` (update its comment: client deletes on collection; TTL covers late opens).
  - Right after a create/reclaim, fire-and-forget (with `.catch` warn, like the end-of-turn writes) `lifeClock/main.set({lastUserActivityAt: serverTimestamp(), unansweredFiresInRow: 0}, {merge: true})`. Keep the existing end-of-turn writes.
- [ ] **Step 6: Run** `npm run lint && npm test` → PASS.
- [ ] **Step 7: Commit** (backend repo)

```bash
git -C "/Users/federico/Projects/Firebase/cloud-functions-my" add functions/src/chat
git -C "/Users/federico/Projects/Firebase/cloud-functions-my" commit -m "Claim chat responses once per turn and keep reply docs 7 days

Refs federicoramos77/My#11, federicoramos77/My#12

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

### Task 2: Per-message timestamps in the prompt

**Files:**
- Create: `functions/src/chat/historyTiming.ts`, `functions/src/chat/historyTiming.test.ts`, `functions/src/chat/validateChatRequest.test.ts`
- Modify: `functions/src/chat/types.ts` (`ChatHistoryItem`), `functions/src/chat/chat.ts` (`validate` → exported `validateChatRequest`; message assembly ~L328-346; `contextBlock` ~L248-263), `functions/src/chat/buildSystemPrompt.ts` (`PersonaContextBlock`, `buildContextBlock` L84-138), `functions/src/chat/buildSystemPrompt.test.ts`

**Interfaces:**
- Consumes: `describeGap` from `contextFormat.ts` (unchanged).
- Produces:
  - `ChatHistoryItem.sentAtISO?: string`.
  - `export function validateChatRequest(raw: unknown): ChatRequest` (moved/renamed from `validate`; invalid `sentAtISO` is dropped, never rejected; same ISO regex as `userNowISO`).
  - `export function gapMarker(earlierISO: string, laterISO: string, userTz: string): string | null`
  - `export function tailTimingLine(history: ChatHistoryItem[], nowISO: string, userTz: string): string | null`
  - `PersonaContextBlock.turnStartISO?: string` and `PersonaContextBlock.tailTimingLine?: string`.
  - `recordChatExchange` is unchanged: `historyAfterChatReply` already rebuilds `{role, text}` and drops `sentAtISO` (verified).

- [ ] **Step 1: Write the failing tests**

`historyTiming.test.ts` (tz `Europe/Madrid`):

```ts
test("under an hour → no marker", () =>
  assert.equal(gapMarker("2026-11-14T10:00:00Z", "2026-11-14T10:30:00Z", tz), null));
test("same day, 3h → about 3 hours later", () =>
  assert.equal(gapMarker("2026-11-14T09:00:00Z", "2026-11-14T12:10:00Z", tz), "[about 3 hours later]"));
test("overnight → the next day", () =>
  assert.equal(gapMarker("2026-11-13T21:00:00Z", "2026-11-14T07:00:00Z", tz), "[the next day]"));
test("3 calendar days → 3 days later", () =>
  assert.equal(gapMarker("2026-11-11T10:00:00Z", "2026-11-14T10:00:00Z", tz), "[3 days later]"));

const tail = (iso: string[]): ChatHistoryItem[] => [
  {role: "assistant", text: "night!", sentAtISO: "2026-11-13T21:00:00Z"},
  ...iso.map((s) => ({role: "user" as const, text: "hey", sentAtISO: s})),
];
test("fresh rapid tail → no line", () =>
  assert.equal(tailTimingLine(tail(["2026-11-14T10:00:00Z", "2026-11-14T10:00:20Z"]), "2026-11-14T10:00:30Z", tz), null));
test("stranded overnight tail → line says when they wrote and how long ago", () => {
  const line = tailTimingLine(tail(["2026-11-13T21:40:00Z", "2026-11-13T21:43:00Z"]), "2026-11-14T07:43:00Z", tz)!;
  assert.match(line, /2 unanswered messages/);
  assert.match(line, /22:40/);
  assert.match(line, /10 hours ago/);
  assert.match(line, /40 minutes after your last reply/);
});
test("no timestamps (old client) → no line", () =>
  assert.equal(tailTimingLine([{role: "user", text: "hi"}], "2026-11-14T10:00:00Z", tz), null));
```

Rule for `tailTimingLine`: emit only when the newest tail message is ≥ 10 min old or the tail spans ≥ 10 min; otherwise `null`. Format: `- They sent you ${n} unanswered message(s) between ${HH:mm} and ${HH:mm} their time (${relative} ago, ${sinceReply} after your last reply). Reply knowing that time has passed.` (`relative`/`sinceReply`: "N minutes"/"N hours"/"N days", floor; `sinceReply` = first tail message minus the last assistant item's `sentAtISO`, and that clause is omitted when the assistant item has no timestamp). With one message: `- They sent you 1 unanswered message at ${HH:mm} their time (…)`.

`validateChatRequest.test.ts`: a valid request with `sentAtISO: "2026-11-14T10:00:00+01:00"` keeps it; `sentAtISO: "yesterday"` → item kept, `sentAtISO` undefined; request still validates.

`buildSystemPrompt.test.ts` additions:
- context with `lastMessageISO: "2026-11-13T21:00:00Z"`, `turnStartISO: "2026-11-13T21:40:00Z"`, `nowISO: "2026-11-14T07:43:00Z"` → `doesNotMatch(/Last time you texted/)` (gap measured to turn start = 40 min).
- session-boundary case (`lastMessageISO` two days before `turnStartISO`) → `match(/Last time you texted/)` and `doesNotMatch(/just sent/)`.
- `tailTimingLine: "- They sent you 2 unanswered messages…"` is rendered verbatim in the Right now block.

- [ ] **Step 2: Run** `npm test` → FAIL.
- [ ] **Step 3: Implement** `historyTiming.ts`; export `validateChatRequest` with `sentAtISO` handling; in `buildContextBlock` compute the gap from `lastMessageISO` to `turnStartISO ?? nowISO`, reword the boundary directive to "React to what they sent on its own terms…" (drop "just"), and append `tailTimingLine` when present.
- [ ] **Step 4: Wire into `chat.ts`:** `turnStartISO` = `sentAtISO` of the first user item after the last assistant item (if any); `tailTimingLine(input.history, input.userNowISO, input.userTimezone)`; when mapping history to OpenAI messages, insert `{role: "system", content: marker}` between consecutive items whose `gapMarker` is non-null. Never put timestamps inside message content.
- [ ] **Step 5: Run** `npm run lint && npm test` → PASS.
- [ ] **Step 6: Commit** (backend repo) — "Give the chat model per-message timing" + Refs My#11.

### Task 3: Proactive scheduler skips while a chat reply is in flight

**Files:**
- Create: `functions/src/proactive/activeChat.ts`, `functions/src/proactive/activeChat.test.ts`
- Modify: `functions/src/proactive/tickProactiveLifeClock.ts` (after the context/token reads, before `generateProactiveBubbles`, ~L188-210)

**Interfaces:**
- Consumes: `CLAIM_STALE_MS`, `ExistingResponse` (Task 1).
- Produces: `export function isActiveChatResponse(doc: ExistingResponse, nowMs: number): boolean` (true for `generating`/`delivering` with `claimedAtMs` < `CLAIM_STALE_MS` old) and `export async function hasActiveChatResponse(uid: string, nowMs: number): Promise<boolean>` (reads `users/{uid}/chatResponses` where `status in ["generating","delivering"]`).

- [ ] **Step 1: Failing tests:** fresh `generating` → true; fresh `delivering` → true; `done` → false; `error` → false; `generating` 12 min old → false.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.**
- [ ] **Step 4: Wire:** in the tick, if `await hasActiveChatResponse(uid, nowMs)` → `await slideForward(); return {outcome: "chatInFlight"}` (add `"chatInFlight"` to the `TickResult` outcome union).
- [ ] **Step 5: Run** `npm run lint && npm test` → PASS.
- [ ] **Step 6: Commit** (backend repo) — "Hold proactive pings while a chat reply is generating" + Refs My#11.

### Task 4: Push and deploy the backend

- [ ] **Step 1:** `npm run lint && npm test` → PASS.
- [ ] **Step 2:** Ask Federico for the go-ahead, then `git -C … push -u origin feat/chat-turn-recovery` and, once he approves deploying, `npm run deploy` from `cloud-functions-my/functions`. Expected: deploy succeeds; old app builds keep working (they never re-kick a turn).

---

## iOS (My)

### Task 5: Shared 60-turn history window (#8)

**Files:**
- Create: `My/Models/ChatHistoryWindow.swift`
- Modify: `My/Services/FirebaseChatStreamer.swift:44`, `My/Repositories/ProactiveContextBundler.swift:3-11`
- Test: `MyTests/FirebaseChatStreamerHistoryTests.swift`, `MyTests/ProactiveContextBundlerTests.swift`

**Interfaces:**
- Produces: `nonisolated enum ChatHistoryWindow { static let maxTurns = 60 }`. `FirebaseChatStreamer.maxHistory` and `ProactiveContextBundler.maxHistory` are deleted; both read `ChatHistoryWindow.maxTurns`.

- [ ] **Step 1: Failing tests**
  - `ProactiveContextBundlerTests.bundleKeepsLast60Messages`: 75 alternating messages `m0…m74` → `bundle.history.count == 60`, first text `"m15"`, last `"m74"`.
  - `FirebaseChatStreamerHistoryTests.historyWindowIs60`: `#expect(ChatHistoryWindow.maxTurns == 60)` and `FirebaseChatStreamer.trimmedHistory(seventyFive).count == 60` — add `static func trimmedHistory(_ history: [ChatMessage]) -> [ChatMessage]` (= `suffix(ChatHistoryWindow.maxTurns)`), used by `streamAssistantReply`.
- [ ] **Step 2: Run** those two tests → FAIL.
- [ ] **Step 3: Implement;** rewrite the bundler doc comment to "Same cap as the chat callable (`MAX_HISTORY = 60`)…".
- [ ] **Step 4: Build + run the two suites** → PASS.
- [ ] **Step 5: Commit** — "Send 60 turns of history to chat and proactive context" with `Closes #8`.

### Task 6: Message delivery state

**Files:**
- Modify: `My/Models/ChatMessage.swift`, `My/Persistence/ChatMessageEntity.swift`, `My/Persistence/ChatStore.swift`, `My/Repositories/ChatRepository.swift`, `My/Features/Chat/MessageBubbleView.swift:73` (`.sending` → `.checking`), `My/Utilities/PreviewSupport.swift` (`previewSendingFailedPair`)
- Test: Create `MyTests/ChatMessageDeliveryStateTests.swift`

**Interfaces:**
- Produces:
  - `ChatMessage.Status`: `case checking = "sending"`, `case queued`, `case submitted`, `case sent`, `case failed`. `userDraft`/`userPhotoDraft` start as `.checking`.
  - `struct ChatMessage.Failure: Hashable, Codable, Sendable { enum Category: String, Codable, Sendable { case moderationUnavailable, handoff, reply, flagged }; let category: Category; let code: String?; init(_ category: Category, code: String? = nil); init?(rawValue: String); var rawValue: String }` — `rawValue` is `"category"` or `"category:code"`.
  - `ChatMessage.failure: Failure?` (init parameter defaulted to `nil`, placed after `imageFraming`).
  - `ChatMessageEntity.failureRaw: String?` (optional → lightweight migration). `toMessage()`: `statusRaw == "failed"` with nil/unparseable `failureRaw` → `Failure(.moderationUnavailable)`.
  - `ChatStore.updateDelivery(ids: [String], status: ChatMessage.Status, failure: ChatMessage.Failure?, responseId: String?) throws` (nil `responseId` leaves `metaResponseId` untouched) and `ChatStore.updateCreatedAt(id: String, date: Date) throws`; `upsert` also writes `failureRaw`.
  - `ChatRepository.setDelivery(ids: [String], status: ChatMessage.Status, failure: ChatMessage.Failure? = nil, responseId: String? = nil)` (memory + store) and `ChatRepository.moveToBottom(id: String, now: Date = .init())` (sets `createdAt`/`clientCreatedAt`, re-sorts `messages`).

- [ ] **Step 1: Failing tests** (`ChatMessageDeliveryStateTests`, in-memory container)
  - `failureRawValueRoundTrips`: `Failure(.handoff, code: "offline").rawValue == "handoff:offline"`; `Failure(rawValue: "reply")?.code == nil`; `Failure(rawValue: "bogus") == nil`.
  - `legacySendingDecodesAsChecking`: entity with `statusRaw "sending"` → `.checking`.
  - `legacyFailedWithoutReasonDecodesAsModerationUnavailable`.
  - `setDeliveryPersistsStatusFailureAndTurnId`: after `setDelivery(ids: ["a","b"], status: .failed, failure: Failure(.reply, code: "model_error"), responseId: "b")`, a fresh `ChatStore.loadAll()` returns both with that status/failure and `meta?.responseId == "b"`.
  - `moveToBottomReordersAfterNewerMessages`.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Build + run `ChatMessageDeliveryStateTests`** → PASS.
- [ ] **Step 5: Commit** — "Track chat delivery state on messages".

### Task 7: Turn composition (pure)

**Files:**
- Create: `My/Models/ChatTurn.swift`, `MyTests/ChatTurnTests.swift`
- Modify: `My/Repositories/ProactiveContextBundler.swift` (filter through `ChatTurn.settledHistory` before trimming), `MyTests/ProactiveContextBundlerTests.swift`

**Interfaces:**
- Consumes: Task 6 statuses, `ChatHistoryWindow.maxTurns`.
- Produces (`nonisolated struct ChatTurn: Equatable, Sendable { let id: String; let messageIds: [String] }`):
  - `static func pending(in messages: [ChatMessage]) -> ChatTurn?` — all `.queued` user messages by `createdAt`; `id` = last.
  - `static func history(for turn: ChatTurn, in messages: [ChatMessage]) -> [ChatMessage]` — assistant messages + `.sent`/`.submitted` user messages + the turn's messages, sorted by `createdAt`, cut after the turn's last message, then `suffix(ChatHistoryWindow.maxTurns)`.
  - `static func lastReplyISO(before turn: ChatTurn, in messages: [ChatMessage]) -> String?` — newest assistant `createdAt` earlier than the turn's first message (`.withInternetDateTime, .withFractionalSeconds`, UTC); replaces `ChatRepository.lastMessageISO(in:excludingId:)` (delete it; rewrite `ChatRepositoryContextTests` against this).
  - `static func settledHistory(_ messages: [ChatMessage]) -> [ChatMessage]` — assistant + `.sent`/`.submitted` user messages.
  - `static func revivable(in messages: [ChatMessage]) -> [ChatMessage]` — `.failed` user messages after the last assistant message, excluding `.flagged`.
  - `static func isInUnansweredTail(_ id: String, in messages: [ChatMessage]) -> Bool`.

- [ ] **Step 1: Failing tests** (`ChatTurnTests`)
  - `pendingGroupsAllQueuedMessages`: queued A, B → `id == B.id`, `messageIds == [A.id, B.id]`; no queued → `nil`.
  - `historyExcludesCheckingAndFailed`: checking C, failed F, queued Q → history has neither C nor F.
  - `historyEndsAtTurnEvenIfProactiveArrivedAfter`: queued Q, then assistant proactive P (later `createdAt`) → `history.last?.id == Q.id`, P absent.
  - `historyCappedAt60`.
  - `photoAndTextInSameTurnShipPhotoBytes` (Review Focus 3, pure half): queued photo + queued text → `FirebaseChatStreamer.buildHistoryEntries(history)` keeps `imageBase64` on the photo.
  - `lastReplyISOUsesAssistantBeforeTurnStart`: assistant at T0, queued A at T1, B at T2 → ISO of T0 (not T1).
  - `settledHistoryDropsPending`: queued/checking/failed absent.
  - `revivableOnlyAfterLastAssistant`: failed X, assistant, failed Y → `[Y]`.
  - Bundler: `bundleExcludesPendingAndFailedMessages`.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Build + run `ChatTurnTests`, `ProactiveContextBundlerTests`, `ChatRepositoryContextTests`** → PASS.
- [ ] **Step 5: Commit** — "Compose chat turns from message state".

### Task 8: Error classification, copy, and the streamer transport

**Files:**
- Create: `My/Services/ChatErrorClassifier.swift`, `My/Features/Chat/ChatFailureCopy.swift`, `My/Models/ReplyDocState.swift`, `MyTests/ChatErrorClassifierTests.swift`, `MyTests/ChatFailureCopyTests.swift`
- Modify: `My/Models/StreamEvent.swift`, `My/Repositories/ChatRepository.swift` (protocol + transport), `My/Services/FirebaseChatStreamer.swift`, `My/Services/MockChatBackend.swift`, `MyTests/ChatStreamerSelfFactWiringTests.swift`, `MyTests/FirebaseChatStreamerHistoryTests.swift`

**Interfaces:**
- Produces:
  - `StreamEvent.claimed` (first server snapshot of the response doc). `ChatReducer` ignores it.
  - `struct ChatHandoffError: Error { let underlying: Error }` — thrown by the streamer when the callable failed and no doc appeared within the grace.
  - `nonisolated static func authoritativeStream(doc: AsyncThrowingStream<StreamEvent, Error>, kickoff: @escaping @Sendable () async throws -> ChatKickoffDTO, handoffGrace: Duration) -> AsyncThrowingStream<StreamEvent, Error>` on `FirebaseChatStreamer` — the claim/callable race as a pure merge, so it is testable without Firebase. `streamAssistantReply` = `authoritativeStream(doc: observeResponseDoc(…), kickoff: { try await callChat(…) }, handoffGrace: .seconds(10))`.
  - `nonisolated enum ReplyDocState: Equatable, Sendable { case missing, live, done, reclaimable; init(data: [String: Any]?, now: Date) }` — `generating`/`delivering` with `claimedAt ?? createdAt` < 660 s old → `.live`, older or no timestamp → `.reclaimable`; `done` → `.done`; `error` → `.reclaimable`; nil → `.missing`.
  - `protocol ChatStreamer` keeps `streamAssistantReply(…)` unchanged and adds `func attachToReply(turnId: String) -> AsyncThrowingStream<StreamEvent, Error>`, `func replyState(turnId: String) async throws -> ReplyDocState`, `func deleteReply(turnId: String)`.
  - `ChatRepository` transport (replaces `streamAssistantReply(userMessageId:persona:)`): `func streamReply(for turn: ChatTurn, persona: Persona?) -> AsyncThrowingStream<StreamEvent, Error>` (history `ChatTurn.history`, `lastMessageISO` `ChatTurn.lastReplyISO`, memories + self-facts as today), `func attachReply(turnId: String)`, `func replyState(turnId: String) async throws -> ReplyDocState`, `func deleteReply(turnId: String)`.
  - `nonisolated enum ChatErrorClassifier { static func classify(_ error: Error) -> (code: String, isTransient: Bool) }` — unwraps `ChatHandoffError`; `URLError` `.notConnectedToInternet/.networkConnectionLost/.dataNotAllowed` → `("offline", true)`, other `URLError` → `("network", true)`; Functions/Firestore `NSError` code 14 → `("unavailable", true)`, 4 → `("timeout", true)`, 16 → `("unauthenticated", false)`; `AIConsentError` → `("consent", false)`; `ModerationError.network` → `("unavailable", true)`; else `("unknown", false)`.
  - `enum ChatFailureCopy { static func caption(for failure: ChatMessage.Failure, showsReason: Bool, personaName: String) -> String; static func replyRow(for failure: ChatMessage.Failure, personaName: String) -> String; static let retry: String; static let tryAgain: String }`.

Exact English copy (keys go into `Localizable.xcstrings`):

| Case | Text |
|---|---|
| any delivery failure without reason / `moderationUnavailable` | `Not delivered` |
| `handoff:offline` (reason shown) | `Not delivered: you're offline` |
| `handoff:unauthenticated` | `Not delivered: couldn't sign you in` |
| `handoff:consent` | `Not delivered: AI sharing is off` |
| other `handoff:*` | `Not delivered: couldn't reach %@` |
| `reply:daily_message_limit` | `%@ is taking a break. Try again tomorrow.` |
| other `reply:*` | `%@ couldn't reply` |
| actions | `Retry`, `Try again` |

- [ ] **Step 1: Failing tests**
  - `ChatErrorClassifierTests`: one `@Test` per mapping row above, including `classify(ChatHandoffError(underlying: URLError(.notConnectedToInternet))) == ("offline", true)` and `NSError(domain: FunctionsErrorDomain, code: 14)` → `("unavailable", true)`.
  - `ChatFailureCopyTests`: each table row, e.g. `caption(for: Failure(.handoff, code: "unavailable"), showsReason: true, personaName: "Mira") == "Not delivered: couldn't reach Mira"`, `showsReason: false` → `"Not delivered"`.
  - `ReplyDocState`: `init(data: ["status": "generating", "claimedAt": Timestamp(date: now - 120)], now:) == .live`; 700 s old → `.reclaimable`; `"error"` → `.reclaimable`; `"done"` → `.done`; `nil` → `.missing`.
  - `FirebaseChatStreamerHistoryTests.entriesCarrySentAtISO`: every entry has `sentAtISO == ISO8601DateFormatter.chatRequestFormatter.string(from: createdAt)`.
  - `ChatKickoffRaceTests` (drive `doc` with an `AsyncThrowingStream.makeStream()` continuation, `handoffGrace: .milliseconds(100)`):
    - `callableErrorAfterClaimIsIgnored`: yield `.claimed`, kickoff throws `URLError(.timedOut)`, then yield `.bubble`, `.done` → collected events `[.claimed, .bubble, .done]`, no throw.
    - `callableErrorWithoutClaimThrowsHandoff`: kickoff throws `NSError(domain: FunctionsErrorDomain, code: 14)`, no doc events → stream throws `ChatHandoffError` within ~100 ms.
    - `claimInsideGraceRescuesTheTurn`: kickoff throws, `.claimed` yielded 50 ms later → no throw, events continue.
    - `okFalseYieldsReplyError`: kickoff returns `ok: false, errorCode: "daily_message_limit"` → `[.error(code: "daily_message_limit", message: _)]`, then finishes.
    - `alreadyClaimedKeepsObserving`: kickoff returns `ok: true, alreadyClaimed: true`; doc yields `.claimed`, `.done` → both delivered.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement classifier, copy, `ReplyDocState`, `StreamEvent.claimed`.**
- [ ] **Step 4: Rework `FirebaseChatStreamer`:**
  - history entries add `"sentAtISO"`.
  - `observeResponseDoc` yields `.claimed` once on the first server snapshot; **never deletes the doc** (remove all `deleteResponseDoc` calls; deletion is `deleteReply(turnId:)`, called by the coordinator).
  - Kickoff: if the callable throws after `.claimed` → log code and keep observing. If it throws before → wait up to `handoffGrace = 10` s for a claim; none → finish throwing `ChatHandoffError(underlying:)`. `alreadyClaimed: true` → keep observing. `ok: false` → yield `.error(code:message:)`, finish.
  - `attachToReply(turnId:)` = `observeResponseDoc` without kickoff. `replyState` = `getDocument(source: .server)` → `ReplyDocState(data:now:)`. `deleteReply` = fire-and-forget delete with a warning log.
  - `ChatKickoffDTO` gains `alreadyClaimed: Bool?`.
- [ ] **Step 5:** Implement the `ChatRepository` transport; update `MockChatStreamer` (`attachToReply` → finished empty stream, `replyState` → `.missing`, `deleteReply` no-op) and the private streamer in `ChatStreamerSelfFactWiringTests` (switch its calls to `streamReply(for:persona:)` with seeded queued messages).
- [ ] **Step 6: Build + run** `ChatErrorClassifierTests`, `ChatFailureCopyTests`, `ChatKickoffRaceTests`, `FirebaseChatStreamerHistoryTests`, `ChatStreamerSelfFactWiringTests` → PASS.
- [ ] **Step 7: Commit** — "Make the response doc authoritative and classify chat errors".

### Task 9: `ChatTurnCoordinator`

The largest task: one type, one test suite. If the file passes ~400 lines, split moderation into `ChatModerationRunner.swift` beside it.

**Files:**
- Create: `My/Repositories/ChatTurnCoordinator.swift`, `My/Repositories/ChatTurnTiming.swift`, `MyTests/ChatTurnCoordinatorTests.swift`, `MyTests/Support/ChatTurnHarness.swift`
- Modify: `My/Services/ModerationService.swift` (conform to `ModerationChecking`)

**Interfaces:**
- Consumes: Tasks 6–8.
- Produces:
  - `protocol ModerationChecking: AnyObject { @MainActor func check(_ text: String) async throws }` (`ModerationService` conforms).
  - `@MainActor protocol ComposerActivity: AnyObject { var lastComposerActivityAt: Date { get }; var hasPendingComposerDraft: Bool { get }; var isComposingPhoto: Bool { get } }`.
  - `struct ChatTurnTiming: Sendable { var preReplyDelay: ClosedRange<Double>; var composerPoll: Double; var composerQuietPeriod: Double; var maxComposerWait: Double; var moderationRetryDelays: [Double]; var kickoffRetryDelays: [Double]; var listenerRetryDelays: [Double]; var stallTimeout: Double; static let live; #if DEBUG static let immediate #endif }` — `live` = 3.5...5.0, 0.4, 2.5, 30, [1, 3], [2, 6], [1, 3, 9], 660; `immediate` = 0...0, 0.01, 0, 30, [0, 0], [0, 0], [0, 0, 0], 660. `ChatPlayback`'s debounce constants move here; its typing constants stay.
  - `@Observable @MainActor final class ChatTurnCoordinator`:
    - `init(chat: ChatRepository, persona: PersonaRepository, memories: MemoryRepository, personaSelfFacts: PersonaSelfFactRepository, moderation: ModerationChecking, timing: ChatTurnTiming = .live, isConsentGranted: @escaping @MainActor () -> Bool = { AIConsentStore.shared.isGranted })`
    - `private(set) var streamingState: ChatStreamingState`, `private(set) var lastTurnPills: TurnPills?`, DEBUG `lastTurnSelfFactPills`, `var moderationAlert: ModerationAlert?` (`TurnPills` and `ModerationAlert` move here from `ChatViewModel` unchanged), `weak var composer: ComposerActivity?`
    - `var replyFailure: (afterMessageId: String, failure: ChatMessage.Failure)?` (computed: newest `failed(reply)` turn → its last message).
    - `func send(_ draft: ChatMessage)`, `func retry(messageId: String)`, `func retryReply()`, `func acknowledgeModerationAlert() -> String?` (deletes the flagged message, returns its text), `func reconcile() async`, `func flushForBackground() async`, `func consentChanged(granted: Bool)`, `func cancelAll()`.

**Behavior** (spec "Turn lifecycle" rules 1–11 and "Retry"; this is the checklist):
- `send`: append `.checking` (photos → `.queued`), start that message's own moderation task (never cancelled by later sends), revive `ChatTurn.revivable` messages (failed handoff/reply → `.queued`; failed moderation → `.checking` + re-moderate), restart the debounce.
- Moderation: `ModerationError.network` retried per `moderationRetryDelays` → `.queued` or `failed(moderationUnavailable)`; `.flagged` → `failed(flagged)` + `moderationAlert`; `AIConsentError` → `failed(handoff:consent)`.
- Debounce: sleep `preReplyDelay`, then poll `composer` until idle (no draft and quiet ≥ `composerQuietPeriod`) or `maxComposerWait` reached while the camera is closed (no composer registered = idle), and until no `.checking` message remains. Never starts while a turn is active; when the active turn settles and a pending turn exists, the debounce restarts.
- Submit `ChatTurn.pending`: (rule 5) for each distinct prior `meta?.responseId` among its messages, `replyState` → `.live`/`.done`: mark those `.submitted`, attach, consume; others wait. `.missing`/`.reclaimable` → continue. If `replyState` throws → `failed(handoff:<code>)`. Then `setDelivery(…, responseId: turn.id)`, `streamingState = .thinking`, consume `streamReply`.
- Consume: `.claimed` → `.submitted`; first `.bubble`/`.photo` → `.sent`; bubble/photo/fact/pill handling exactly as today's `consumeAssistantStream`; `.done` → `deleteReply`, `streamingState = .init()`; `.error(code:)` before any bubble → `failed(reply:code)` + `deleteReply`; thrown error before claim → classify, retry the same turn ID per `kickoffRetryDelays` if transient, else/after → `failed(handoff:code)`; thrown error after claim → `attachReply` per `listenerRetryDelays`; exhausted → `failed(reply:"lost")` if no bubble, else stays `.sent`; no event for `stallTimeout` → same split with code `"stall"` (photo pending → treat as `.photoFailed`).
- `retry(messageId:)` is a no-op unless the message is `.failed`; if `!ChatTurn.isInUnansweredTail` → `moveToBottom` first; moderation/flag-free failures → `.checking`/`.queued`; restart the debounce. `retryReply()` sets the `replyFailure` turn's messages to `.queued` (keeps `responseId`) and restarts the debounce.
- `reconcile()`: no-op unless consent is granted, `chat.hasLoaded`, no active turn, not already reconciling (a concurrent call returns immediately). `.checking` → moderate; `.submitted` → `replyState`: `.live`/`.done` → attach, `.missing`/`.reclaimable` → `failed(reply:"lost")`; `.queued` → restart the debounce.
- `flushForBackground()`: await in-flight moderation, skip the debounce, submit, and return once the turn's messages are `.submitted`/`.sent`/`.failed`.
- `consentChanged(granted: false)`: `cancelAll()`, then `.checking`/`.queued` → `failed(handoff:consent)`. `true` → nothing.
- `cancelAll()`: cancel every task, `streamingState = .init()`.
- Logs: `Log.chat` with turn ID + code only.

**Harness (`MyTests/Support/ChatTurnHarness.swift`):**
- `final class TurnScriptStreamer: ChatStreamer, @unchecked Sendable` (state behind `Mutex`): `enum Script { case events([StreamEvent]); case eventsThenThrow([StreamEvent], any Error); case hang([StreamEvent]) }`; `var kickoffScripts: [Script]` and `var attachScripts: [Script]` (consumed in order, last repeats); `var states: [String: ReplyDocState]`; recorded `kickoffs: [(turnId: String, history: [ChatMessage], lastMessageISO: String?)]`, `attaches: [String]`, `deletes: [String]`.
- `final class StubModeration: ModerationChecking` — `var results: [Result<Void, any Error>]` (in order, last repeats), optional `delay`, `checkCount`.
- `final class StubComposer: ComposerActivity` — mutable properties, defaults idle (`lastComposerActivityAt = .distantPast`).
- `@MainActor func makeTurnHarness(timing: ChatTurnTiming = .immediate, seed: [ChatMessage] = [], consent: Bool = true) -> (coordinator, chat, streamer, moderation, composer)` wired to an in-memory container and a preview persona.
- `func eventually(timeout: Duration = .seconds(2), _ condition: @MainActor () -> Bool) async -> Bool` (polls every 10 ms).
- Script helpers: `.reply(["hey"])` = `.events([.claimed, .bubble(id: UUID().uuidString, text: "hey"), .done(responseId: "r")])`.

- [ ] **Step 1: Write the harness and the failing tests** (`ChatTurnCoordinatorTests`, `@MainActor`). Each states its assertions:
  - `burstOfTwoBubblesIsOneTurn`: send A, B → `eventually { streamer.kickoffs.count == 1 }`; `kickoffs[0].turnId == B.id`; history contains A and B; both end `.sent`.
  - `composerDraftHoldsTheTurn`: `composer.hasPendingComposerDraft = true` → after 0.3 s, `kickoffs.isEmpty`; clear the draft → one kickoff.
  - `openCameraIgnoresTheComposerCap`: `timing.maxComposerWait = 0.05`, `isComposingPhoto = true` → after 0.3 s none; close → one.
  - `photoWaitsForTextModerationInSameTurn` (Review Focus 3): photo then text with `moderation.delay = 0.2` → one kickoff whose history has both and the photo entry carries `imageBase64`.
  - `secondSendDoesNotFailFirstBubble`: `moderation.delay = 0.2`, send A then B immediately → A and B both `.sent`, neither failed.
  - `moderationOutageRetriesThenFails`: `results = [.failure(ModerationError.network)]` → `checkCount == 3`, status `.failed`, `failure == Failure(.moderationUnavailable)`, no kickoff.
  - `flaggedShowsAlertAndNeverSends`.
  - `transientKickoffRetriesSameTurnThenFailsHandoff`: `kickoffScripts = [.eventsThenThrow([], ChatHandoffError(underlying: NSError(domain: FunctionsErrorDomain, code: 14)))]` → 3 kickoffs, all the same `turnId`; final `failure == Failure(.handoff, code: "unavailable")`.
  - `listenerErrorAfterClaimReattaches`: kickoff `.eventsThenThrow([.claimed], URLError(.networkConnectionLost))`, attach `.reply(["hi"])` → 1 kickoff, 1 attach, `.sent`, `deletes == [turnId]`.
  - `stallWithoutBubblesFailsReply`: `timing.stallTimeout = 0.1`, kickoff `.hang([.claimed])` → `Failure(.reply, code: "stall")`; `replyFailure?.afterMessageId == turnId`.
  - `partialReplyThenFailureStaysSent`: kickoff `.eventsThenThrow([.claimed, .bubble(id: "b1", text: "a")], URLError(.networkConnectionLost))`, attach `.eventsThenThrow([], URLError(.networkConnectionLost))` → user message `.sent`, `replyFailure == nil`, kickoffs 1.
  - `dailyCapIsAReplyFailure`: kickoff `.events([.error(code: "daily_message_limit", message: "x")])` → `Failure(.reply, code: "daily_message_limit")`.
  - `rapidRetryTapsKickOffOnce`: seed failed(handoff) A; `retry(A)` ×3 → 1 kickoff.
  - `newSendRevivesFailedTail`: seed failed(handoff) A; send B → kickoff `turnId == B.id` with A and B in history.
  - `retryMovesOldFailureBelowNewerReplies`: seed failed A, then assistant R → after `retry(A)`, A's `createdAt` > R's.
  - `retryAfterRelaunchWorks`: seed failed(reply) A into a new harness → `retryReply()` → 1 kickoff with `turnId == A.id`.
  - `reconcileSubmitsQueuedTurnOnce`: seed queued A → `async let` two `reconcile()` calls, then a third → 1 kickoff.
  - `queuedTurnWithLiveReplyAttachesInsteadOfKickingOff`: seed queued A with `meta.responseId = "X"`, `states["X"] = .live`, attach `.reply(["hi"])` → 0 kickoffs, `attaches == ["X"]`.
  - `queuedTurnWithErroredReplyKicksOffAgain`: same with `states["X"] = .reclaimable` → 1 kickoff.
  - `submittedTurnReattaches`: seed submitted A (`responseId` A), `states[A] = .live` → attach, no kickoff.
  - `submittedTurnWithMissingDocFailsReply`: `states` empty → `Failure(.reply, code: "lost")`.
  - `offlineAtRelaunchFailsHandoffNotForever` (Review Focus 4): seed queued A with prior `responseId`; `replyState` throws `URLError(.notConnectedToInternet)` → `Failure(.handoff, code: "offline")`, `streamingState.phase == .idle`.
  - `retryDuringActiveTurnFormsNextTurn` (Review Focus 5): kickoff 1 `.hang([.claimed])`, seed failed C; `retry(C)` while hanging → still 1 kickoff; release the hang (script the next as `.reply`) → second kickoff with `turnId == C.id`.
  - `flushForBackgroundSubmitsImmediately`: `timing.preReplyDelay = 100...100`; send A; `await flushForBackground()` → 1 kickoff.
  - `consentWithdrawalFailsPendingAndNothingAutoSends`: send A; `consentChanged(granted: false)` → `Failure(.handoff, code: "consent")`; `consentChanged(granted: true)` + `reconcile()` → 0 kickoffs.
  - `cancelAllAfterWipeSendsNothing` (Review Focus 2): send A, `chat.deleteAllLocalMessages()`, `cancelAll()` → after 0.3 s, 0 kickoffs and `chat.messages.isEmpty`; with a hanging turn, no bubble is appended after `cancelAll()`.
- [ ] **Step 2: Run `ChatTurnCoordinatorTests`** → FAIL (type missing).
- [ ] **Step 3: Implement** `ChatTurnTiming`, `ModerationChecking`, `ComposerActivity`, `ChatTurnCoordinator`.
- [ ] **Step 4: Build + run `ChatTurnCoordinatorTests`** → PASS. Rerun 3× to check for flakes; fix any timing dependence (never widen `eventually` timeouts past 2 s to paper over it).
- [ ] **Step 5: Commit** — "Add ChatTurnCoordinator for durable, retryable chat turns".

### Task 10: Recovery delivers only referenced docs

**Files:**
- Modify: `My/Repositories/ChatResponseRecoveryRepository.swift`, `My/Repositories/ChatRepository.swift` (`receiveChatRecovery` also marks the turn `.sent`)
- Test: Create `MyTests/ChatResponseRecoveryReferenceTests.swift`; extend `MyTests/ChatBubbleIdDedupTests.swift`

**Interfaces:**
- Produces:
  - `nonisolated static func isReferenced(responseId: String, in messages: [ChatMessage]) -> Bool` — true if a user message has `meta?.responseId == responseId`, or (legacy) `id == responseId` with `meta?.responseId == nil`.
  - `func recover(uid: String) async` replaces `attach(uid:)`/`detach()` (one awaited pass; `MyApp` awaits it before `reconcile()`). Referenced + complete → `deliver(_:responseId:)`, then delete. Unreferenced (complete or not) → delete without delivering, logging `responseId` only. Referenced but incomplete → left for reconcile.
  - `func deliver(_ parsed: ParsedResponse, responseId: String)` — `receiveChatRecovery(…)` then `chat.setDelivery(ids: <referencing user ids>, status: .sent)`. Internal so tests can drive it without Firestore.

- [ ] **Step 1: Failing tests**
  - `recoveredTurnIsNotResubmitted`: harness seeded with submitted A (`responseId` A); `recovery.deliver(parsed(bubbles: ["hi"]), responseId: A.id)` → A `.sent`; then `await coordinator.reconcile()` → `streamer.kickoffs.isEmpty`, `streamer.attaches.isEmpty`.
  - `referencedByTurnId`, `referencedByLegacyMessageId`, `unreferencedWhenFolded` (message's `responseId` was overwritten to a newer turn).
  - `ChatBubbleIdDedupTests.recoveryAfterLivePartialAddsPhotoOnce` (Review Focus 1): live-persist bubble `b1` (user message `.sent`, `responseId` "r"), then `receiveChatRecovery(responseId: "r", bubbles: [b1], image: photo, imageIntentId: "i1", …)` → one `b1` row, one photo row, user message still `.sent`, coordinator `replyFailure == nil`.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Build + run both suites** → PASS.
- [ ] **Step 5: Commit** — "Only recover chat replies that still answer a pending turn".

### Task 11: App wiring and a thin `ChatViewModel`

**Files:**
- Modify: `My/App/MyApp.swift`, `My/App/RootHost.swift:40-47`, `My/Features/Chat/ChatViewModel.swift`, `My/Features/Chat/ChatView.swift` (init, consent `onChange` L126-128, `prepareForPersonaReplacement`, `streamingCell` L312-330, preview L540-556), `My/Features/Chat/ChatReducer.swift`, `My/Features/Settings/DeleteDataView.swift:109`, `My/AppStorePreviews/iPhone/ChatView+AppStore.swift`, `My/Repositories/ChatRepository.swift` (delete `sendUserMessage`), `MyTests/ChatViewModelQuotaTests.swift`, `MyTests/MyTests.swift`

**Interfaces:**
- Consumes: `ChatTurnCoordinator` (Task 9), `ChatResponseRecoveryRepository.recover(uid:)` (Task 10).
- Produces:
  - `ChatViewModel.init(chat: ChatRepository, persona: PersonaRepository, auth: AuthService, turns: ChatTurnCoordinator, quotaLedger: ChatQuotaLedger? = nil)`. `ChatViewModel: ComposerActivity` and sets `turns.composer = self` in `init`. `streamingState`, `lastTurnPills`, DEBUG `lastTurnSelfFactPills`, and `moderationAlert` (get/set) forward to `turns`. `send()`/`sendPhoto` keep their consent, `isStreamInFlight` and uid guards, build the draft and call `turns.send`. `acknowledgeModerationAlert()` merges the returned text into the composer exactly as today. `dispatch`, `consumeAssistantStream`, `cancelStream`, and `cancelForConsentWithdrawal` are deleted. DEBUG `setForPreview(streamingPhase:)` forwards to a DEBUG setter on the coordinator.
  - `ChatStreamingState.Phase` loses `.error`; `ChatReducer` maps `.error` events to `.idle`; update the reducer test in `MyTests.swift`.
  - `ChatViewModel.deliveryCaption(for message: ChatMessage) -> String?` — `nil` unless the message is a `.failed` user message whose category is not `.reply`/`.flagged`. `showsReason` is true only for the newest `failed(handoff)` user message. Text from `ChatFailureCopy`; `personaName` = `persona.persona?.displayName ?? ""`.
  - `ChatViewModel.replyFailureRow: (afterMessageId: String, text: String)?` from `turns.replyFailure`.
  - `ChatViewModel.retry(messageId:)` and `ChatViewModel.retryReply()` forward to the coordinator.
- `MyApp`: build `ChatTurnCoordinator(chat:persona:memories:personaSelfFacts:moderation:)` in `init` as `@State`, `.environment(chatTurns)`. In the uid task: after the bootstraps, `await chatRecovery.recover(uid: uid)` then `await chatTurns.reconcile()` (replacing `chatRecovery.attach`). `.active` → `Task { await chatTurns.reconcile() }`. `.background` → `let id = UIApplication.shared.beginBackgroundTask(withName: "chat.turn.flush") { … end }`, then `Task { await chatTurns.flushForBackground(); end(id) }` (guard against double `end`). `.onChange(of: AIConsentStore.shared.isGranted) { chatTurns.consentChanged(granted: $1) }` replaces ChatView's withdrawal hook.
- Every `chat.deleteAllLocalMessages()` call site (`ChatView.prepareForPersonaReplacement`, `DeleteDataView`) also calls `turns.cancelAll()` (read from the environment).

- [ ] **Step 1: Failing tests**
  - `ChatViewModelQuotaTests`: update the harness to the new init (build a coordinator with `StubModeration`).
  - `ChatViewModelCaptionTests` (new file): two failed(handoff:offline) user messages → older caption `"Not delivered"`, newer `"Not delivered: you're offline"`; a failed(reply) message → `deliveryCaption == nil` and `replyFailureRow?.text == "Mira couldn't reply"`; `.queued` → `nil`.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement the wiring.**
- [ ] **Step 4: Build; run `ChatViewModelQuotaTests`, `ChatViewModelCaptionTests`, `MyTests`** → PASS. `RenderPreview` the ChatView previews to confirm they still render.
- [ ] **Step 5: Commit** — "Route chat sends through ChatTurnCoordinator".

### Task 12: Retry UI

**Files:**
- Modify: `My/Features/Chat/MessageBubbleView.swift` (caption L19-24, accessibility L45-52, previews), `My/Features/Chat/ChatView.swift` (`messageRow` L251-280: pass caption + retry; render the reply-failure row after `replyFailureRow.afterMessageId`), `My/Utilities/PreviewSupport.swift` (seed failure variants)

**Interfaces:**
- Consumes: `deliveryCaption(for:)`, `replyFailureRow`, `retry(messageId:)`, `retryReply()`, `ChatFailureCopy.retry/.tryAgain` (Task 11/8).
- Produces: `MessageBubbleView(message:isLastInRun:deliveryCaption: String? = nil, onRetry: (() -> Void)? = nil)` and `struct ReplyFailureRow: View { let text: String; let onTryAgain: () -> Void }` (in `Features/Chat/ReplyFailureRow.swift`).

Caption: `"<caption> · Retry"` as one tappable `Button` (`.caption2`, red caption text, accent "Retry"), trailing-aligned under outgoing bubbles. The accessibility label for the bubble keeps ", not delivered"; add `.accessibilityAction(named: "Retry")`. The reply row matches the old error row's footnote styling with a "Try again" button; its accessibility label is the full sentence. `HapticFeedback.tap()` on tap. Both actions go through the existing consent prompt, like Send: `consentRequest.perform { vm.retry(messageId:) }` / `consentRequest.perform { vm.retryReply() }`. Bubbles in `.checking` keep the 0.85 opacity.

- [ ] **Step 1:** Add `#Preview("Delivery failures")` with offline handoff, moderation-unavailable, and a reply failure row; seed via `PreviewSupport`.
- [ ] **Step 2: Implement.**
- [ ] **Step 3: Build; `RenderPreview` "Delivery failures" and "Sending & failed"** → both render as described (screenshot check).
- [ ] **Step 4: Commit** — "Add Retry for undelivered messages and failed replies".

### Task 13: Docs, strings, final verification

**Files:**
- Modify: `CLAUDE.md` (privacy table row for chat reply docs: up to 7 days pending collection; cloud function contract: `chat` returns `alreadyClaimed` and claims per turn; `ChatTurnCoordinator` owns the turn lifecycle; "Chat playback" note that `.error` phase is gone), `My/Resources/Localizable.xcstrings` (via build extraction)

- [ ] **Step 1:** Update `CLAUDE.md` as listed.
- [ ] **Step 2:** Run the `translate-strings` skill for the new copy; confirm no untranslated keys remain.
- [ ] **Step 3: Full iOS suite, once:** `mcp__xcode__RunAllTests` (simulator). Expected: all pass. Report any failure with output.
- [ ] **Step 4:** Backend `npm run lint && npm test` → PASS.
- [ ] **Step 5: Commit** — "Document durable chat turns" with `Closes #11` and `Closes #12`.
