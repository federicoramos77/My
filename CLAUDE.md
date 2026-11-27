# My — project guide for Claude

"My" is a SwiftUI iOS 26.2 app where the user creates one AI persona (friend, partner, mentor) that texts them like a real person. The chat is the only primary view.

## Code navigation

When Ix is available and this checkout is indexed, use it first for code navigation.
Use `ix_context` to explore unfamiliar code, `ix_search` to find symbols, and
`ix_neighbors` or `ix_impact` to trace dependencies. Use the equivalent `ix`
CLI commands when only the CLI is available. Use `rg` for literal text and
as a fallback when Ix is unavailable or its results are stale or incomplete.

## Privacy posture (load-bearing)

**Privacy-first.** Almost nothing about the user lives on our servers.

| Data | Lives in | Notes |
|---|---|---|
| Chat messages (user + assistant) | SwiftData on-device | Persisted only on-device. Assistant reply bubbles also sit transiently in the turn's reply doc (next row) until collected — up to 7 days if never collected. |
| Generated chat-time images | SwiftData on-device (compressed, own model) | Never written to Storage. |
| Chat reply docs (`users/{uid}/chatResponses/{turnId}`) | Firestore, transient | The reply the `chat` callable writes for the app to collect. The app deletes each doc once collected; a doc left uncollected expires after 7 days (TTL). |
| Persona descriptor (name, traits, voiceId, etc.) | SwiftData **and** Firestore `users/{uid}/persona/main` | Firestore copy exists only because we need server-side control of derived assets like cloned voice IDs. |
| Persona reference image + portrait | Firebase Storage `personas/{uid}/…` | The single piece of generated content we keep server-side. Used as a blueprint when generating future persona images. |
| Persona memory (keyword-indexed) | SwiftData on-device | Design TBD — separate discussion. Will not leave the device in v1. |
| CloudKit sync | not yet | Deferred. The schema must be CloudKit-ready (no Firestore-specific types in the SwiftData model). |

The user authenticates with **Firebase Anonymous Auth**. Every server-side path is scoped under the UID (`personas/{uid}/…` in Storage, `users/{uid}/persona/main` in Firestore). When the user "deletes their data," the server tears down everything under that UID and the app wipes its SwiftData store.

## Architecture

```
iOS app (Swift)
├── SwiftData store          ← messages, cached images, memory keywords (primary)
├── Firestore listener       ← the persona doc at users/{uid}/persona/main + per-turn users/{uid}/chatResponses/{turnId}
├── Storage download         ← persona reference + portrait images
└── Functions callable       ← onboardCreatePersona, regeneratePersonaImages, chat, registerFcmToken, deleteUserData
```

The Swift app talks to Firebase only through:
- `AuthService` — anonymous sign-in.
- `PersonaRepository` — listens to `users/{uid}/persona/main`, mirrors changes into SwiftData.
- `FunctionsClient` — invokes the callables below.
- `StorageService` — fetches signed URLs for persona images.
- `FirebaseChatStreamer` — kicks off `chat`, listens to the turn's `users/{uid}/chatResponses/{turnId}` reply doc, and deletes it once the turn is delivered.

`ChatRepository` (`Repositories/ChatRepository.swift`, `@Observable @MainActor`) wraps a local `ChatStore` (SwiftData) and owns the `ChatStreamer` that reads the reply docs. Message persistence stays local-only.

`ChatTurnCoordinator` (`Repositories/ChatTurnCoordinator.swift`, app-lifetime `@Observable @MainActor`) owns the turn lifecycle: per-message moderation, the pre-reply debounce, kickoff with retries, reattach after listener errors, the stall guard, Retry/Try again, background flush, consent, and launch/foreground `reconcile()`. `ChatViewModel` keeps composer state and forwards to it. A turn is the run of `queued` user messages; its ID is the last message's ID (the `userMessageId` sent to `chat`). Delivery state lives on the messages (`ChatMessage.Status` + `ChatMessage.Failure`), so a relaunch can resume from SwiftData alone. `ChatResponseRecoveryRepository.recover(uid:)` delivers only response docs that a pending turn references.

## Persona generation flow

Two-stage, all server-side via a Replicate-backed cloud function.

1. **Reference sheet** (internal, never shown to the user): a single high-detail image with a body turnaround (front, 3/4, side, back, T-pose) plus an 8-expression grid. The prompt template is locked in — see `cloud-functions-my/functions/src/persona/referencePrompt.ts`. This image is the persona's visual blueprint.
2. **Portrait + full-body** (shown to the user): cropped/derived from the reference sheet, or generated as separate calls feeding the reference back as image input.

All three (reference, portrait, full-body) live at `personas/{uid}/<filename>` in Storage. The persona doc in Firestore stores their download URLs.

For chat-time image messages (later), the persona generates a casual, in-context image using the reference sheet as the identity anchor. The output is downloaded to the device, persisted in SwiftData, and **not** uploaded back to Storage.

## Chat playback (bubble-paced, not token-streamed)

The `chat` callable returns the assistant reply as a sequence of **complete bubbles**; the client paces them locally with realistic delays. `Features/Chat/ChatReducer.swift` defines a single `.thinking` phase used both while waiting on the server and while pacing the next bubble — there is no token-level streaming UI. `ChatStreamingState.Phase` is `.idle`/`.thinking`/`.sendingPhoto` only; the old `.error` phase is gone. Failures are stored on the messages (`ChatMessage.Failure`) and shown as a "Not delivered[: reason] · Retry" caption under the bubble (moderation/handoff) or a `ReplyFailureRow` under the turn (reply), with copy localized client-side from the code — the server's `errorMessage` is never shown. Don't reintroduce per-token streaming without rethinking the reducer; the typing indicator and reveal timing depend on whole-bubble units.

## Cloud function contract (the iOS app depends on these names/shapes)

Exported from `cloud-functions-my/functions/src/index.ts`:

- `onboardCreatePersona(personaInput) -> { personaId: "main", referenceURL, headshotURL, fullBodyURL, … }` — also bumps `users/{uid}.personasCreated` (lifetime counter, preserved across data-delete).
- `regeneratePersonaImages() -> { personaId, headshotStoragePath, headshotURL, fullBodyStoragePath, fullBodyURL }` — re-derives portrait + full-body from the existing reference sheet.
- `chat({ userMessageId, … }) -> { ok, responseId, alreadyClaimed? }` — the reply is emitted as complete bubbles through `users/{uid}/chatResponses/{userMessageId}` (not token-streamed). The callable claims that doc in a transaction once per turn: a duplicate kickoff for a live claim (under 11 min old) or a finished doc returns `alreadyClaimed: true` without generating; an `error` doc or one stale past 11 min is re-claimed with `attempt + 1`. History items accept optional `sentAtISO` (invalid values are dropped). The proactive tick holds while a chat reply is generating.
- `registerFcmToken({ token }) -> { ok }` — pairs an APNs/FCM token with the UID for push.
- `deleteUserData() -> { ok: true }` — user-initiated wipe of every `users/{uid}` subcollection except `premium` and `fcmTokens` (persona, `chatResponses`, `lifeClock`, `proactivePings`, `usage`, …), plus the Storage tree at `personas/{uid}/`. Preserves the `users/{uid}` doc itself. Must be invoked **before** the iOS-side SwiftData wipe — without it, the next onboarding's persona-doc listener fires from the local Firestore cache with the previous persona's fields and surfaces the deleted persona as the "newly generated" one. The 30-day `pruneStaleUsers` cron remains as a backstop for users who uninstall without explicitly deleting.

Not yet implemented (referenced in older designs): `generatePersonaImage` (chat-time image). Add as a new callable when chat-time image messages land.

Replicate is invoked server-side; the iOS app never holds the Replicate or OpenAI key.

### Calling callables from Swift

Default to `PersonalFirebase.OpenAI<Response>` for callables. **Documented exception:** `Services/FirebasePersonaBackend.swift` bypasses `OpenAI<R>` and configures `Functions.httpsCallable` directly with a 600s timeout — gpt-image-2 reference-sheet generation exceeds the SDK's ~70s default and matches the function's server-side `timeoutSeconds: 600`. Don't "fix" this back to `OpenAI<R>` without raising the timeout there too.

## PersonalPackage — always check here first

The project depends on `PersonalPackage` (https://github.com/federicoramos77/PersonalPackage.git, v2.7.0). **Before adding any new SPM dependency or hand-rolling auth/networking/UI plumbing, check what's already in this package.** Linked products:

### `PersonalFirebase`
Re-exports `FirebaseAuth/Firestore/Functions/Storage/RemoteConfig/Messaging/Core` via `@_exported`, so `import PersonalFirebase` gives you the whole Firebase surface in one go.

- `AnonymousAuthManager` (`@Observable @MainActor`) — auto signs in anonymously on init, restores existing session, listens to `users/{uid}` for `AnonymousUserSettings { credits: Int }` and creates the doc with `credits: 1` if missing. Has `addCredits(_:)` and `consumeCredit()`. **Use this as the auth source.** The credits doc is a known side-effect; it's compatible with privacy-first because it stores only a counter, no user content.
- `OpenAI<Response>` (`@Observable @MainActor`) — generic Firebase callable wrapper with up-to-3 retries + exponential backoff. Auto-signs-in if no current user. Decodes `result.data` into the typed `Response`. **Use this for every callable invocation** instead of building a `FunctionsClient`.
- `useAppConfiguration()` view modifier — listens to `system/configuration` for `storeIsOpen` (kill-switch) and `versionBlackList` (force-update gate). Apply at app root.

### `PersonalNetworking`
- `NetworkImage(urlString:)` — Kingfisher-cached image view with placeholder. Use this for the persona portrait — replaces any custom `AsyncAvatarImage`.

### `PersonalPackage` (UI/utility kit)
Button styles (`PersonalCapsuleButtonStyle`, `PersonalPrimaryButtonStyle`, …), view modifiers (`Blinking`, `DraggableView`, `ObserveNetworkStatus`, `PinchToZoom`, `ScrollOnOverflow`, `ShowOnboarding`, `ShowSplashScreen`, `ShowWhatsNew`), `AlertManager`, `ImageCarousel`, `MoreAppsView`, `OnboardingView`, `WhatsNewView`, `RequestReview`, fonts (Anton, Inter, RobotoFlex), `CPImage`, StoreKit helpers. Reach for these before building equivalents.

### `PersonalCamera`
`CameraManager`, `CameraActor`, `ViewfinderView`. Available if we ever add camera input.

## Repo layout

```
/Users/federico/Projects/SwiftProjects/My/
├── My/                       Xcode project (Swift app)
├── My.xcodeproj
├── MyTests/                  Swift Testing
├── MyUITests/
├── GoogleService-Info.plist
└── cloud-functions-my/       symlink → /Users/federico/Projects/Firebase/cloud-functions-my
    └── functions/            TypeScript Cloud Functions, Firebase Emulator config
```

The `cloud-functions-my` directory is a symlink — full read/write access from this workspace.

## Local development

- Only the **Functions** emulator (port 5001) and the Emulator UI (port 4000) are configured in `cloud-functions-my/firebase.json`. Auth/Firestore/Storage are **not** emulated by default — those clients hit production unless you start the corresponding emulators manually (`firebase emulators:start --only auth,firestore,storage` from `cloud-functions-my/`).
- Swift app's `DebugFlags.useFirebaseEmulators` (default `true` in DEBUG) wires the SDK to `127.0.0.1` on the standard emulator ports — be aware the Auth/Firestore/Storage redirects will hang against an unemulated environment.
- A `MockChatBackend` and `MockPersonaBackend` are kept for offline UI iteration.
- Replicate calls are real even against the emulator — there's no Replicate emulator. The cloud function reads `REPLICATE_API_TOKEN` from Google Secret Manager via `defineSecret` (set with `firebase functions:secrets:set REPLICATE_API_TOKEN`). No `.env` files in this project.

## Build / test

iOS app:

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'generic/platform=iOS Simulator' build

xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

To run a single Swift Testing test, pass `-only-testing:MyTests/<SuiteName>/<testName>` to `xcodebuild test`.

Cloud functions (run from `cloud-functions-my/functions/`):

```bash
npm run lint     # eslint (also runs as predeploy)
npm run build    # tsc — required after edits before emulator/deploy picks them up
npm run serve    # build + start functions emulator on port 5001
npm run deploy   # firebase deploy --only functions
```

SourceKit's in-Xcode index frequently shows stale "Cannot find X in scope" errors after edits — `xcodebuild` is the source of truth.

## Conventions

- All view models are `@Observable` and `@MainActor`.
- All `Codable` payloads are `Sendable`.
- No Combine; async via `async/await` + `AsyncSequence`.
- Theme tokens are constants (`Theme.Ink.*`); user-selectable hue lives on the `Palette` `@Observable` injected via environment.
- Force `.preferredColorScheme(.dark)` app-wide. There is no light mode.
- Firestore writes from the client are forbidden except the persona doc and deleting the app's own `chatResponses` docs once collected (or errored, before a retry) (server-only writes everywhere else go through callables).
