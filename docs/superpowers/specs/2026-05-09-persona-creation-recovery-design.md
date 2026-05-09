# Persona creation recovery + regenerate cap — design

**Date:** 2026-05-09
**Status:** Approved (brainstorming) — pending implementation plan
**Owner:** dev@ai3xapp.com

## Problem

`onboardCreatePersona` and `regeneratePersonaImages` are HTTPS callables that take 1–3 minutes (Replicate image generation). The iOS app currently awaits the callable directly. When the user backgrounds the app, iOS suspends the underlying URLSession, the await throws a network error, and `OnboardingViewModel.generate` flips to `.failed` — even though the cloud function actually completes successfully and writes the persona doc + image assets server-side, and even though the `personaReady` push notification fires and pulls the user back. Tapping "Try again" on the failure UI then runs the whole pipeline again, wiping the just-created assets and burning paid Replicate credits a second time.

Separately, there is no cap on regenerates today, leaving room for runaway cost.

## Goals

1. Survive app backgrounding and outright kills during persona generation. The user can leave the app for any length of time, return when the push notification fires, and end up on `DoneView` with the persona ready — never on a false "network error" screen.
2. Apply the same robustness to `regeneratePersonaImages` so the user can also leave the app while images are regenerating.
3. Cap regenerates at 3 per persona. Warn the user before consuming the last one.
4. Preserve the project rule that SwiftData is the single source of truth for what the app shows. Firestore reads remain a transient signaling channel during in-flight jobs only.

## Non-goals

- Recovering an in-flight job across uninstall/reinstall. Anonymous Auth gives a fresh UID on reinstall, orphaning any in-flight server-side work; we accept that orphan.
- Making the callables idempotent or resumable from a checkpoint. A failed run still wipes prior assets and starts from scratch on retry.
- Generic background URLSession infrastructure. Firestore listeners reattach on resume; that solves our case without rewriting transport.
- Progress reporting (e.g., "generating reference… generating headshot…"). Status is a tri-state — `running`, `ready`, `failed`.

## Architecture

The fix demotes the callable's return value from "the result" to "an early-error signal". `users/{uid}/persona/main` carries an explicit `job` sub-object that tells the client whether work is in flight, succeeded, or failed. The iOS client opens a Firestore listener on that doc when a job starts and treats the listener's emissions as authoritative. The Firestore SDK's listener machinery reattaches across app suspension in a way that direct callable URLSession calls do not.

A small local SwiftData entity, `PendingPersonaJobEntity`, records "we started a job" so a cold relaunch knows to re-attach the listener instead of routing the user to onboarding from scratch. It holds the input snapshot (for first-time creation), the job kind, and a `startedAt` timestamp. It is evicted on success or terminal failure.

`PersonaEntity` (SwiftData) is created or updated only when the listener observes a `ready` outcome.

## Firestore document shape

```ts
// users/{uid}/persona/main
{
  // Persona descriptor — present after first successful create, persisted across regenerates.
  displayName: string,
  relationship: string,
  age: number,
  gender: string,
  personalityTraits: string[],
  interests: string[],
  textingStyle: string,
  textingFrequency: string,
  appearancePrompt: string,
  backstory: { /* unchanged */ },
  referenceStoragePath: string,
  referenceURL: string,
  headshotStoragePath: string,
  headshotURL: string,
  fullBodyStoragePath: string,
  fullBodyURL: string,
  createdAt: Timestamp,
  updatedAt: Timestamp,

  // Cap: number of completed regenerates (0..3). Server-enforced. New field.
  regenerateCount: number,

  // Transient job state — present only while a job is running or after a terminal failure.
  // Removed on successful completion.
  job?: {
    kind: "create" | "regenerateImages",
    status: "running" | "failed",
    startedAt: Timestamp,
    error?: string,           // present iff status == "failed"
  }
}
```

### Doc lifecycle

- **Create start:** function writes a fresh doc `{ ...input, regenerateCount: 0, job: { kind: "create", status: "running", startedAt } }` immediately after validation succeeds.
- **Create success:** function `update`s with all final fields (URLs, backstory, timestamps) and `FieldValue.delete()` on `job`.
- **Create failure:** function updates `job` to `{ kind: "create", status: "failed", error, startedAt }`. Persona descriptor fields remain absent.
- **Regenerate start:** function `update`s `job` to `{ kind: "regenerateImages", status: "running", startedAt }`. Image URLs untouched.
- **Regenerate success:** function `update`s new image URLs, `regenerateCount: FieldValue.increment(1)`, `job: FieldValue.delete()`.
- **Regenerate failure:** function updates `job` to `{ kind: "regenerateImages", status: "failed", error }`. Image URLs untouched.

## Cloud function changes

### `onboardCreatePersona` (`cloud-functions-my/functions/src/persona/onboardCreatePersona.ts`)

1. Validation (`validate(request.data)`) runs first, unchanged. Validation throws `HttpsError("invalid-argument", …)` *before* any Firestore write so bad input never persists.
2. **New:** immediately after validation succeeds, write the persona doc with `{ ...input, regenerateCount: 0, job: { kind: "create", status: "running", startedAt: serverTimestamp() } }`. Use `set()` (overwrites any prior orphaned state on this UID).
3. Existing reference + backstory + portrait pipeline runs unchanged.
4. **Modified final write:** replace the single `set()` at the end with an `update()` that adds all generated fields *and* `job: FieldValue.delete()` in one atomic write. Keep the parallel `mirrorToLifeClock` call.
5. **New error path:** wrap the existing `runOnboard` body in try/catch. On any throw, `update()` the doc to `{ job: { kind: "create", status: "failed", error: <message>, startedAt: <preserved> } }`, then re-throw the original `HttpsError` so the callable response still carries the error code/message.
6. `sendPersonaReadyPush` stays where it is, after the success update.

### `regeneratePersonaImages` (`cloud-functions-my/functions/src/persona/regeneratePersonaImages.ts`)

1. Auth + persona-exists checks unchanged.
2. **New cap check:** if `(persona.regenerateCount ?? 0) >= 3`, throw `HttpsError("failed-precondition", "You've reached the regenerate limit.")` *before* writing any job state.
3. **New:** `update()` the doc with `job: { kind: "regenerateImages", status: "running", startedAt: serverTimestamp() }`.
4. Existing image generation pipeline runs unchanged.
5. **Modified final write:** `update()` with new headshot/fullBody URLs and storage paths, `regenerateCount: FieldValue.increment(1)`, `updatedAt: serverTimestamp()`, and `job: FieldValue.delete()`.
6. **New error path:** on throw, `update()` the doc with `job: { kind: "regenerateImages", status: "failed", error }`. Image URLs left intact. Re-throw.

### Shared types (`functions/src/persona/types.ts`)

Add `regenerateCount: number` to `PersonaDoc`. Add a `PersonaJob` discriminated-union type and a `job` field. Update `OnboardCreatePersonaResponse` and `RegeneratePersonaImagesResponse` to also carry `regenerateCount` for clients that still want it from the callable response (the listener is canonical, but parity prevents drift).

## iOS changes

### New: `PendingPersonaJobEntity` (SwiftData, local-only)

```swift
@Model
final class PendingPersonaJobEntity {
    @Attribute(.unique) var id: String          // singleton: "main"
    var kindRaw: String                         // "create" | "regenerateImages"
    var inputSnapshotData: Data?                // JSON-encoded PersonaInput.Snapshot, only for "create"
    var startedAt: Date
}
```

Single-row store (`id == "main"`). Persisted in the existing `chatContainer`. Wrapped by `PendingPersonaJobStore` (sync API on the main actor, like `PersonaStore`).

### New: `PersonaJobObserver` service

Lives in `My/Services/`. `@Observable @MainActor`. Wraps a Firestore `addSnapshotListener` on `users/{uid}/persona/main`. Public surface:

```swift
enum PersonaJobOutcome {
    case running
    case readyAfterCreate(Persona)
    case readyAfterRegenerate(headshotURL: URL, headshotStoragePath: String,
                              fullBodyURL: URL, fullBodyStoragePath: String,
                              regenerateCount: Int)
    case failed(reason: String)
}

@Observable @MainActor
final class PersonaJobObserver {
    func observe(uid: String, expectedKind: PersonaJobKind) -> AsyncStream<PersonaJobOutcome>
    func detach()
}
```

Internals:
- Owns one `ListenerRegistration`.
- Parses each snapshot. Resolution rules, evaluated in order on each snapshot:
  - If `job.status == "failed"` and `job.kind == expectedKind` → emit `.failed(job.error ?? "Generation failed.")` and detach.
  - If `job.status == "running"` and `job.kind == expectedKind` → emit `.running` and keep listening.
  - If `job` is absent:
    - For `expectedKind == .create`: if persona descriptor + image URLs are populated, emit `.readyAfterCreate(persona)` and detach. If they aren't (the listener attached to a stale, never-completed doc), keep waiting.
    - For `expectedKind == .regenerateImages`: emit `.readyAfterRegenerate(...)` with the doc's current URLs and `regenerateCount`, and detach. The downstream consumer compares those URLs to local SwiftData and re-hydrates only on diff.
  - Any snapshot whose `job.kind` doesn't match `expectedKind` (e.g., a stale `regenerateImages` failure observed during a fresh `create` listen) is ignored — the observer only resolves on the kind it was started for.
- Includes a wall-clock guard: if 660 seconds elapse without resolution (matches function `timeoutSeconds: 600` plus a 60s slack window), emit `.failed(reason: "Generation timed out.")` and detach.

### `OnboardingViewModel.generate` rewrite

```swift
func generate(uid: String) async {
    guard generationPhase != .complete else { return }
    generationPhase = .generating

    pendingJobStore.markPending(.create, input: input.snapshot)

    let observer = PersonaJobObserver()
    let stream = observer.observe(uid: uid, expectedKind: .create)

    let callableTask = Task<Void, Error> {
        _ = try await personaService.onboardCreatePersona(input.snapshot, uid: uid)
    }

    var resolved = false
    for await outcome in stream {
        switch outcome {
        case .running:
            continue
        case .readyAfterCreate(let persona):
            personaRepository.save(persona)
            await PersonaImageHydrator(repository: personaRepository).hydrate(persona: persona)
            pendingJobStore.clear()
            generatedPersona = persona
            generationPhase = .complete
            callableTask.cancel()
            resolved = true
            break
        case .failed(let reason):
            pendingJobStore.clear()
            generationPhase = .failed(reason)
            callableTask.cancel()
            resolved = true
            break
        case .readyAfterRegenerate:
            continue  // wrong kind for a create flow
        }
        if resolved { break }
    }

    // Stream ended without resolving (rare). If the callable threw a synchronous
    // error (validation, unauthenticated), surface that. Otherwise leave the
    // current phase alone — the cold-launch recovery path will pick it up.
    if !resolved, case .failure(let error) = await callableTask.result {
        pendingJobStore.clear()
        generationPhase = .failed(error.localizedDescription)
    }
}
```

Same shape for `regenerateImages`, with `expectedKind: .regenerateImages` and `.readyAfterRegenerate` updating only the headshot/fullBody fields plus `regenerateCount` on the existing persona.

### Cold-launch recovery

In `MyApp.body`'s `task(id: auth.currentUid)`, after `persona.bootstrap(uid:)` returns, check `pendingJobStore.current()`:

- **`.create` pending:** route the user into `OnboardingFlow` with `OnboardingViewModel` pre-seeded from the saved input snapshot, push `path` straight to `.generating`. The view's `.task` calls a new `vm.attachExistingJob(uid:)` (instead of `vm.generate(uid:)`), which opens the listener without re-invoking the callable. If the listener immediately fires `.readyAfterCreate`, the `onChange(.complete)` transition lands the user on `DoneView`.
- **`.regenerateImages` pending:** route to chat as normal (persona exists in SwiftData). Spin up a background `PersonaJobObserver` that, on `.readyAfterRegenerate`, swaps the URLs on the persona, runs `PersonaImageHydrator(force: true)` for the two affected kinds, and clears the pending entity. On `.failed`, log and clear the pending entity — no UI surface (the user is in chat, past `DoneView`; they'll see the up-to-date avatar regardless of whether regenerate succeeded).

### `Persona` and `PersonaEntity` schema additions

Add `var regenerateCount: Int` (default 0) to `Persona` and `PersonaEntity`. The repository persists it like any other field. Migration is automatic (SwiftData additive change with default).

### `DoneView` regenerate UX

Read `regenerateCount` from `personaRepository.persona`:

- **0 or 1:** button label "Don't love the photos? Regenerate" — current behavior.
- **2:** tapping the button presents a `.confirmationDialog` titled "This is your last regenerate" with body "After this, the photos are locked." Buttons: `[Continue] [Cancel]`. Continue runs `vm.regenerateImages(...)`.
- **3:** button replaced with a quiet caption "Regenerate limit reached." No tap target.

Server-side cap is the source of truth — if a stale local count somehow lets the user past 3, the function rejects and the listener emits `.failed("You've reached the regenerate limit.")`.

## Error handling matrix

| Scenario | Behavior |
|---|---|
| Validation error (callable throws `invalid-argument` before any doc write) | `callableTask` rejects, listener never fires, fallback path surfaces the error. `pendingJobStore` cleared. |
| User backgrounds during generation | URLSession suspends; cloud function continues; Firestore listener reattaches on resume; resolves to `.readyAfterCreate` or `.failed`. |
| App killed during generation | Cold-launch recovery detects `PendingPersonaJobEntity`, attaches listener, lands on `GeneratingView` (or directly `DoneView` if already done). |
| Cloud function crashes silently mid-run | Listener stays in `.running` indefinitely. Observer's 660s wall-clock guard fires `.failed("Generation timed out.")` and detaches. |
| Regenerate cap hit server-side | Cloud function throws `failed-precondition` immediately; client surfaces the message inline in `DoneView`. |
| Stale local `regenerateCount` after install/migration | Listener resolution writes the canonical count from the doc; SwiftData catches up on next regenerate cycle. |
| User uninstalls + reinstalls during generation | New UID. Old job orphaned server-side. Out of scope. |

## Testing

### Swift Testing (`MyTests/`)

- `PersonaJobObserverTests` — feed canned doc dictionaries through the parser, assert correct `PersonaJobOutcome` emission for each transition: `running`, `running → ready (create)`, `running → ready (regenerate, with new URLs)`, `running → failed`, `wrong-kind suppressed`, `timeout`.
- `OnboardingViewModelGenerateTests` — inject a fake `PersonaJobObserver` that emits a scripted `AsyncStream<PersonaJobOutcome>`. Cover: success, server failure, validation error from the callable, listener timeout, ready-after-create with images downloaded.
- `PendingPersonaJobStoreTests` — round-trip the input snapshot through SwiftData; verify single-row semantics.
- `RegenerateCapTests` (iOS-side UI logic) — verify `DoneView` button state transitions for counts 0/1/2/3 and that the confirmation dialog appears at count 2.

### Cloud function tests (`cloud-functions-my/functions/`)

A new emulator-backed integration test for the regenerate cap: write a doc with `regenerateCount: 3`, invoke the callable, assert it throws `failed-precondition` before any Replicate call. (We don't currently have function emulator tests in this repo; this is the seed.)

### Manual

Run on device:
1. Kick off onboarding. Lock the phone for 3 minutes. Return — verify `DoneView` shows the persona, no error UI, no duplicate Replicate burn.
2. Kick off onboarding. Force-quit the app from the switcher. Reopen — verify the app routes back to `GeneratingView`, listener resolves, `DoneView` appears.
3. From `DoneView`, regenerate twice. Verify count reaches 2; tap regenerate again — verify the confirmation dialog appears. Continue. Verify count reaches 3 and the button disappears.
4. From `DoneView` at count 3, simulate a stale local state by manually decrementing `regenerateCount` in SwiftData — verify the server still rejects and the failure UI surfaces.

## Out of scope (deferred)

- A separate "creation jobs" collection. The persona doc + `job` sub-object is sufficient.
- Resuming a partially-completed generation (e.g., reference saved, headshot failed). Retries always start from scratch.
- Progress reporting beyond `running`/`ready`/`failed`.
- A general `Functions.callable` background-aware transport. The pattern in this design is specific to long-running persona work.
