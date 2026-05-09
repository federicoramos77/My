# Persona creation recovery + regenerate cap — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make persona creation and regenerate survive app suspension/kill, and cap regenerates at 3 with a last-attempt confirmation.

**Architecture:** The cloud function writes a `job` sub-object on `users/{uid}/persona/main` to signal in-flight/failed/completed work. The iOS client listens to that doc via Firestore (listeners reattach across app suspension) and treats listener emissions as authoritative. A small local SwiftData entity (`PendingPersonaJobEntity`) records "we started a job" so cold relaunches can re-attach the listener. SwiftData `PersonaEntity` is created/updated only after the listener observes a `ready` outcome.

**Tech Stack:** Swift 5 / SwiftUI / SwiftData / Swift Testing on iOS 26.2, Firebase Cloud Functions v2 (TypeScript) with Firestore + FCM, Replicate for image generation.

**Reference spec:** `docs/superpowers/specs/2026-05-09-persona-creation-recovery-design.md`

---

## File Map

**Create:**
- `My/Persistence/PendingPersonaJobEntity.swift` — SwiftData entity + `PersonaJobKind` enum
- `My/Persistence/PendingPersonaJobStore.swift` — single-row store wrapper
- `My/Services/PersonaJobObserver.swift` — Firestore listener + parse logic, hidden behind `PersonaJobObserving` protocol
- `MyTests/PersonaJobObserverParseTests.swift` — pure-function tests for the snapshot parser
- `MyTests/PendingPersonaJobStoreTests.swift` — round-trip tests for the local store
- `MyTests/OnboardingViewModelGenerateTests.swift` — generate/regenerate flow tests using a fake observer

**Modify:**
- `cloud-functions-my/functions/src/persona/types.ts` — add `regenerateCount`, `PersonaJob`, update `PersonaDoc` and response types
- `cloud-functions-my/functions/src/persona/onboardCreatePersona.ts` — early doc write, success update with `job: delete`, failure handler
- `cloud-functions-my/functions/src/persona/regeneratePersonaImages.ts` — cap check, job state writes, failure handler
- `My/Models/Persona.swift` — add `regenerateCount: Int` field
- `My/Persistence/PersonaEntity.swift` — add `regenerateCount`, update converters
- `My/Persistence/ChatStore.swift` — register `PendingPersonaJobEntity` in the schema
- `My/Services/FirebasePersonaBackend.swift` — wire `regenerateCount` through `Persona` factory + responses
- `My/Features/Onboarding/OnboardingViewModel.swift` — rewrite `generate`/`regenerateImages`, add `attachExistingJob`, take `PersonaJobObserving` via init
- `My/Features/Onboarding/GeneratingView.swift` — call `attachExistingJob` when launched in recovery mode
- `My/Features/Onboarding/OnboardingFlow.swift` — accept a `pendingJob` seed and start at `.generating` if present
- `My/Features/Onboarding/DoneView.swift` — last-regenerate confirmation dialog + button hidden at cap
- `My/App/MyApp.swift` — own `PendingPersonaJobStore` + observer factory; expose them via environment
- `My/App/RootHost.swift` — pre-launch detection of pending jobs

---

## Task 1: Cloud function types — add regenerateCount + PersonaJob

**Files:**
- Modify: `cloud-functions-my/functions/src/persona/types.ts`

- [ ] **Step 1: Add the `PersonaJob` and `PersonaJobKind` types and update `PersonaDoc` + response types**

Open `cloud-functions-my/functions/src/persona/types.ts`. Append the following types and edit `PersonaDoc`, `OnboardCreatePersonaResponse`, `RegeneratePersonaImagesResponse`:

```ts
export type PersonaJobKind = "create" | "regenerateImages";
export type PersonaJobStatus = "running" | "failed";

export interface PersonaJob {
  kind: PersonaJobKind;
  status: PersonaJobStatus;
  startedAt: FirebaseFirestore.Timestamp;
  error?: string;
}
```

Update `PersonaDoc`:

```ts
export interface PersonaDoc extends PersonaImageSet {
  displayName: string;
  relationship: Relationship;
  age: number;
  gender: Gender;
  personalityTraits: string[];
  interests: string[];
  textingStyle: TextingStyle;
  textingFrequency: TextingFrequency;
  appearancePrompt: string;
  backstory?: PersonaBackstory;
  referenceStoragePath: string;
  referenceURL: string;
  createdAt: FirebaseFirestore.Timestamp;
  updatedAt: FirebaseFirestore.Timestamp;

  // Number of completed regenerates (0..3). Server-enforced cap.
  regenerateCount: number;

  // Transient job state — present only while a job is running or after a
  // terminal failure. Removed by the function on successful completion.
  job?: PersonaJob;
}
```

Update both response types to also carry `regenerateCount`:

```ts
export interface OnboardCreatePersonaResponse extends PersonaImageSet {
  personaId: "main";
  referenceStoragePath: string;
  referenceURL: string;
  regenerateCount: number;
}

export interface RegeneratePersonaImagesResponse extends PersonaImageSet {
  personaId: "main";
  regenerateCount: number;
}
```

- [ ] **Step 2: Build the cloud-function package**

Run from `cloud-functions-my/functions/`:

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run build
```

Expected: zero TypeScript errors. Existing call sites of `OnboardCreatePersonaResponse` and `RegeneratePersonaImagesResponse` will now error because they don't yet emit `regenerateCount` — that's expected and is fixed in the next task.

- [ ] **Step 3: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/persona/types.ts
git commit -m "Add PersonaJob and regenerateCount to persona function types"
```

---

## Task 2: Cloud function — onboardCreatePersona job lifecycle

**Files:**
- Modify: `cloud-functions-my/functions/src/persona/onboardCreatePersona.ts`

- [ ] **Step 1: Replace the bottom of `runOnboard` to do an early `set` then a final `update`**

Find the end of `runOnboard` in `cloud-functions-my/functions/src/persona/onboardCreatePersona.ts`. The function currently does a single `getFirestore().doc(...).set(...)` at the very end (around line 261). Restructure so the doc is written upfront with `job: { status: "running" }` and the final write is an `update` that delete-fields the `job`.

Replace from `// Bucket cleanup runs in parallel...` (currently around line 199) through the closing of `runOnboard` with this block:

```ts
async function runOnboard(args: {
  uid: string;
  input: PersonaInput;
}): Promise<OnboardCreatePersonaResponse> {
  const {uid, input} = args;
  const docRef = getFirestore().doc(`users/${uid}/persona/main`);

  // Write the doc upfront so the iOS client's Firestore listener has
  // something to attach to even if the network call dies before we return.
  // This wipes any prior orphaned state on this UID — onboarding is the
  // only place a fresh persona is born, so `set` (not `update`) is correct.
  await docRef.set({
    ...input,
    regenerateCount: 0,
    job: {
      kind: "create",
      status: "running",
      startedAt: FieldValue.serverTimestamp(),
    },
  });

  // Bucket cleanup runs in parallel with the slowest single Replicate call;
  // savePersonaImage uses UUID-suffixed filenames, so the in-flight delete
  // can't race the new reference write.
  const cleanupPromise = deletePriorPersonaAssets(uid);

  const replicate = makeReplicateClient(REPLICATE_API_TOKEN.value());
  const openai = new OpenAI({apiKey: OPENAI_API_KEY.value()});

  // 1) Reference sheet (slowest single Replicate call, ~30s) runs in
  //    parallel with backstory generation (one OpenAI call, ~5s) so the
  //    text generation hides under the image's wall-clock cost.
  logger.info("onboardCreatePersona: generating reference + backstory", {uid});
  const [referenceBytes, backstory] = await Promise.all([
    generateReferenceWithSanitizeRetry({replicate, openai, input, uid}),
    generateBackstory({input, uid, openai}),
  ]);

  // Surface any cleanup failure before we start saving new files.
  await cleanupPromise;

  const reference = await savePersonaImage({
    uid,
    bytes: referenceBytes,
    kind: "reference",
  });

  const referenceInputURI = bytesToDataURI(referenceBytes);

  logger.info("onboardCreatePersona: generating headshot + full body", {uid});
  const [headshot, fullBody] = await Promise.all([
    runReplicateImage(replicate, {
      prompt: buildHeadshotPrompt(input),
      aspectRatio: "1:1",
      quality: "medium",
      inputImages: [referenceInputURI],
      uid,
    }).then((bytes) =>
      savePersonaImage({uid, bytes, kind: "headshot"})
    ),
    runReplicateImage(replicate, {
      prompt: buildFullBodyPrompt(input),
      aspectRatio: "2:3",
      quality: "medium",
      inputImages: [referenceInputURI],
      uid,
    }).then((bytes) =>
      savePersonaImage({uid, bytes, kind: "fullbody"})
    ),
  ]);

  const now = FieldValue.serverTimestamp();
  // Final write replaces `job` with a delete sentinel and fills in all
  // generated fields. lifeClock seed runs in parallel — independent write.
  await Promise.all([
    docRef.update({
      backstory,
      referenceStoragePath: reference.storagePath,
      referenceURL: reference.signedURL,
      headshotStoragePath: headshot.storagePath,
      headshotURL: headshot.signedURL,
      fullBodyStoragePath: fullBody.storagePath,
      fullBodyURL: fullBody.signedURL,
      createdAt: now,
      updatedAt: now,
      job: FieldValue.delete(),
    }),
    mirrorToLifeClock(uid, {textingFrequency: input.textingFrequency}),
  ]);

  logger.info("onboardCreatePersona: complete", {
    uid,
    reference: reference.storagePath,
    headshot: headshot.storagePath,
    fullBody: fullBody.storagePath,
  });

  await sendPersonaReadyPush(uid, input.displayName);

  return {
    personaId: "main",
    referenceURL: reference.signedURL,
    referenceStoragePath: reference.storagePath,
    headshotURL: headshot.signedURL,
    headshotStoragePath: headshot.storagePath,
    fullBodyURL: fullBody.signedURL,
    fullBodyStoragePath: fullBody.storagePath,
    regenerateCount: 0,
  };
}
```

- [ ] **Step 2: Replace the outer `onboardCreatePersona` handler so failures write `job.status = "failed"` before re-throwing**

Replace the existing `onboardCreatePersona` export (the `onCall(...)` block, around lines 152–191) with:

```ts
export const onboardCreatePersona = onCall(
  {
    region: "us-central1",
    secrets: [REPLICATE_API_TOKEN, OPENAI_API_KEY],
    timeoutSeconds: 600,
    memory: "1GiB",
  },
  async (request): Promise<OnboardCreatePersonaResponse> => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "Sign in first.");
    }

    const input = validate(request.data);

    logger.info("onboardCreatePersona: starting", {
      uid,
      displayName: input.displayName,
      gender: input.gender,
      relationship: input.relationship,
      emulated: process.env.FUNCTIONS_EMULATOR === "true",
    });

    try {
      return await runOnboard({uid, input});
    } catch (err) {
      // Translate sensitive-content failures to a friendlier user message
      // first; everything else carries its own message through.
      let userMessage: string;
      let outboundError: HttpsError;
      if (err instanceof SensitiveContentError) {
        logger.warn("onboardCreatePersona: persistent sensitive content", {uid});
        userMessage = "We couldn't generate this persona. Please describe the appearance differently.";
        outboundError = new HttpsError("failed-precondition", userMessage);
      } else if (err instanceof HttpsError) {
        userMessage = err.message;
        outboundError = err;
      } else {
        userMessage = "Generation failed.";
        outboundError = new HttpsError("internal", userMessage);
      }

      // Best-effort failure write so the iOS listener can resolve to .failed.
      // Swallow update errors — if Firestore is itself down, we still rethrow
      // the original cause to the caller.
      await getFirestore()
        .doc(`users/${uid}/persona/main`)
        .update({
          job: {
            kind: "create",
            status: "failed",
            startedAt: FieldValue.serverTimestamp(),
            error: userMessage,
          },
        })
        .catch((updateErr) => {
          logger.error("onboardCreatePersona: failure-state write failed", {
            uid,
            updateErr,
          });
        });

      throw outboundError;
    }
  }
);
```

- [ ] **Step 3: Build to verify**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run build
```

Expected: zero TypeScript errors.

- [ ] **Step 4: Run lint**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run lint
```

Expected: lint passes (or only stylistic warnings unrelated to this change).

- [ ] **Step 5: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/persona/onboardCreatePersona.ts
git commit -m "Persist onboardCreatePersona job state to persona doc"
```

---

## Task 3: Cloud function — regeneratePersonaImages cap + job state

**Files:**
- Modify: `cloud-functions-my/functions/src/persona/regeneratePersonaImages.ts`

- [ ] **Step 1: Replace the existing `regeneratePersonaImages` body to enforce the cap and write job state**

Replace the entire `export const regeneratePersonaImages = onCall(...)` block in `cloud-functions-my/functions/src/persona/regeneratePersonaImages.ts` with:

```ts
export const regeneratePersonaImages = onCall(
  {
    region: "us-central1",
    secrets: [REPLICATE_API_TOKEN],
    timeoutSeconds: 600,
    memory: "1GiB",
  },
  async (request): Promise<RegeneratePersonaImagesResponse> => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "Sign in first.");
    }

    const docRef = getFirestore().doc(`users/${uid}/persona/main`);
    const personaSnap = await docRef.get();
    const persona = personaSnap.data() as PersonaDoc | undefined;
    if (!persona) {
      throw new HttpsError(
        "failed-precondition",
        "Persona not found. Onboard the persona first."
      );
    }

    const currentCount = persona.regenerateCount ?? 0;
    if (currentCount >= 3) {
      throw new HttpsError(
        "failed-precondition",
        "You've reached the regenerate limit."
      );
    }

    logger.info("regeneratePersonaImages: starting", {uid, currentCount});

    // Mark the doc as in-flight so the iOS listener can attach.
    await docRef.update({
      job: {
        kind: "regenerateImages",
        status: "running",
        startedAt: FieldValue.serverTimestamp(),
      },
    });

    try {
      // Pull the reference up front so a missing/orphaned reference fails
      // *before* we burn any Replicate runs.
      const referenceInputURI = await downloadPersonaReferenceAsDataURI(
        persona.referenceStoragePath
      );

      const replicate = makeReplicateClient(REPLICATE_API_TOKEN.value());
      const cleanupPromise = deletePersonaDerivedAssets(uid);

      logger.info("regeneratePersonaImages: generating headshot + full body", {uid});
      const [headshotBytes, fullBodyBytes] = await Promise.all([
        runReplicateImage(replicate, {
          prompt: buildHeadshotPrompt(persona),
          aspectRatio: "1:1",
          quality: "medium",
          inputImages: [referenceInputURI],
          uid,
        }),
        runReplicateImage(replicate, {
          prompt: buildFullBodyPrompt(persona),
          aspectRatio: "2:3",
          quality: "medium",
          inputImages: [referenceInputURI],
          uid,
        }),
      ]);

      await cleanupPromise;

      const [headshot, fullBody] = await Promise.all([
        savePersonaImage({uid, bytes: headshotBytes, kind: "headshot"}),
        savePersonaImage({uid, bytes: fullBodyBytes, kind: "fullbody"}),
      ]);

      await docRef.update({
        headshotStoragePath: headshot.storagePath,
        headshotURL: headshot.signedURL,
        fullBodyStoragePath: fullBody.storagePath,
        fullBodyURL: fullBody.signedURL,
        regenerateCount: FieldValue.increment(1),
        updatedAt: FieldValue.serverTimestamp(),
        job: FieldValue.delete(),
      });

      logger.info("regeneratePersonaImages: complete", {
        uid,
        headshot: headshot.storagePath,
        fullBody: fullBody.storagePath,
      });

      return {
        personaId: "main",
        headshotURL: headshot.signedURL,
        headshotStoragePath: headshot.storagePath,
        fullBodyURL: fullBody.signedURL,
        fullBodyStoragePath: fullBody.storagePath,
        regenerateCount: currentCount + 1,
      };
    } catch (err) {
      let userMessage: string;
      let outboundError: HttpsError;
      if (err instanceof SensitiveContentError) {
        logger.warn("regeneratePersonaImages: sensitive content", {uid});
        userMessage = "We couldn't regenerate this persona's images. Try again later.";
        outboundError = new HttpsError("failed-precondition", userMessage);
      } else if (err instanceof HttpsError) {
        userMessage = err.message;
        outboundError = err;
      } else {
        userMessage = "Regenerate failed.";
        outboundError = new HttpsError("internal", userMessage);
      }

      await docRef
        .update({
          job: {
            kind: "regenerateImages",
            status: "failed",
            startedAt: FieldValue.serverTimestamp(),
            error: userMessage,
          },
        })
        .catch((updateErr) => {
          logger.error("regeneratePersonaImages: failure-state write failed", {
            uid,
            updateErr,
          });
        });

      throw outboundError;
    }
  }
);
```

- [ ] **Step 2: Build + lint**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run build && npm run lint
```

Expected: both succeed.

- [ ] **Step 3: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/persona/regeneratePersonaImages.ts
git commit -m "Cap regenerates at 3 and persist job state through the persona doc"
```

---

## Task 4: iOS — `regenerateCount` field on `Persona` and `PersonaEntity`

**Files:**
- Modify: `My/Models/Persona.swift`
- Modify: `My/Persistence/PersonaEntity.swift`
- Modify: `My/Services/FirebasePersonaBackend.swift`

- [ ] **Step 1: Add `regenerateCount` to `Persona`**

Open `My/Models/Persona.swift`. Add the field below `var updatedAt: Date` and before the `displayTagline` accessor:

```swift
    var updatedAt: Date

    /// Number of regenerate attempts the user has consumed for this persona
    /// (0..3). Mirrored from the server-authoritative count on the Firestore
    /// persona doc; UI uses it for the "last regenerate" confirmation only.
    var regenerateCount: Int = 0
```

Update `Persona.preview` to include `regenerateCount: 0` in the initializer (keep insertion order to match the property declaration):

```swift
        fullBodyURL: nil,
        createdAt: .now,
        updatedAt: .now,
        regenerateCount: 0
    )
```

- [ ] **Step 2: Add `regenerateCount` to `PersonaEntity`**

Open `My/Persistence/PersonaEntity.swift`. Add the stored property near the bottom of the property list (after `updatedAt`) so it slots into the existing block:

```swift
    var updatedAt: Date
    /// Mirrored from the Firestore persona doc; default `0` covers existing
    /// SwiftData rows written before this field was introduced.
    var regenerateCount: Int = 0
```

Update the `init` parameter list to include `regenerateCount`. Replace the existing init signature with:

```swift
    init(
        id: String,
        displayName: String,
        relationshipRaw: String,
        age: Int?,
        genderRaw: String,
        personalityTraits: [String],
        interests: [String],
        textingStyleRaw: String,
        textingFrequencyRaw: String,
        appearancePrompt: String,
        backstoryData: Data?,
        referenceStoragePath: String?,
        headshotStoragePath: String?,
        headshotURL: URL?,
        fullBodyStoragePath: String?,
        fullBodyURL: URL?,
        createdAt: Date,
        updatedAt: Date,
        regenerateCount: Int
    ) {
```

Inside the init body, append `self.regenerateCount = regenerateCount` after `self.updatedAt = updatedAt`.

In the `convenience init(from persona: Persona)`, pass `regenerateCount: 0` initially (the immediate `update(from:)` call will overwrite it):

```swift
            createdAt: persona.createdAt,
            updatedAt: persona.updatedAt,
            regenerateCount: 0
        )
        update(from: persona)
```

In `update(from persona: Persona)`, append:

```swift
        regenerateCount = persona.regenerateCount
```

In `toPersona()`, pass `regenerateCount: regenerateCount` at the end of the `Persona(...)` initializer call:

```swift
            createdAt: createdAt,
            updatedAt: updatedAt,
            regenerateCount: regenerateCount
        )
```

- [ ] **Step 3: Wire `regenerateCount` through `FirebasePersonaBackend`**

Open `My/Services/FirebasePersonaBackend.swift`. Add `regenerateCount: Int` to both response structs:

```swift
struct OnboardCreatePersonaResponse: DecodableResponse {
    let personaId: String
    let referenceURL: String
    let referenceStoragePath: String
    let headshotURL: String
    let headshotStoragePath: String
    let fullBodyURL: String
    let fullBodyStoragePath: String
    let regenerateCount: Int
}

struct RegeneratePersonaImagesResponse: DecodableResponse {
    let personaId: String
    let headshotURL: String
    let headshotStoragePath: String
    let fullBodyURL: String
    let fullBodyStoragePath: String
    let regenerateCount: Int
}
```

In the `persona(from response:, snapshot:)` helper, set `regenerateCount: response.regenerateCount` at the end of the `Persona(...)` initializer:

```swift
            createdAt: now,
            updatedAt: now,
            regenerateCount: response.regenerateCount
        )
```

In `regeneratePersonaImages` (the protocol method, around line 24), set `regenerateCount: response.regenerateCount` at the end of the `Persona(...)` initializer call.

- [ ] **Step 4: Build the iOS app**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'generic/platform=iOS Simulator' build
```

Expected: BUILD SUCCEEDED. (SwiftData additive change — no migration code required because of the default value.)

- [ ] **Step 5: Commit**

```bash
git add My/Models/Persona.swift My/Persistence/PersonaEntity.swift My/Services/FirebasePersonaBackend.swift
git commit -m "Add regenerateCount field to Persona model and backend wire shape"
```

---

## Task 5: iOS — `PendingPersonaJobEntity` SwiftData model + schema registration

**Files:**
- Create: `My/Persistence/PendingPersonaJobEntity.swift`
- Modify: `My/Persistence/ChatStore.swift`

- [ ] **Step 1: Create the entity file**

Create `My/Persistence/PendingPersonaJobEntity.swift` with:

```swift
import Foundation
import SwiftData

/// Local-only signal that a persona job (create or regenerate) was started
/// in this install. Persists across app kills so we can re-attach the
/// Firestore listener on cold launch instead of routing the user to
/// onboarding-from-scratch and orphaning the in-flight server-side work.
///
/// Single-row store — there's only ever one in-flight job per device. The
/// row is evicted on success, terminal failure, or user-initiated reset.
@Model
final class PendingPersonaJobEntity {
    @Attribute(.unique) var id: String
    var kindRaw: String
    /// JSON-encoded `PersonaInput.Snapshot`. Present only when `kindRaw ==
    /// "create"` — used to seed the OnboardingViewModel on cold launch so
    /// `GeneratingView` can render the right name and a retry has the data.
    var inputSnapshotData: Data?
    var startedAt: Date

    init(
        id: String = "main",
        kindRaw: String,
        inputSnapshotData: Data?,
        startedAt: Date
    ) {
        self.id = id
        self.kindRaw = kindRaw
        self.inputSnapshotData = inputSnapshotData
        self.startedAt = startedAt
    }
}

enum PersonaJobKind: String, Sendable {
    case create
    case regenerateImages
}
```

- [ ] **Step 2: Register the entity in both `ChatStore` schema constructors**

Open `My/Persistence/ChatStore.swift`. In `makeContainer()`, add `PendingPersonaJobEntity.self` to the schema array:

```swift
    static nonisolated func makeContainer() -> ModelContainer {
        let schema = Schema([
            ChatMessageEntity.self,
            MemoryEntity.self,
            PersonaEntity.self,
            PersonaImageEntity.self,
            PersonaSelfFactEntity.self,
            PendingPersonaJobEntity.self,
        ])
```

Do the same in `makeInMemoryContainer()`:

```swift
    static nonisolated func makeInMemoryContainer() -> ModelContainer {
        let schema = Schema([
            ChatMessageEntity.self,
            MemoryEntity.self,
            PersonaEntity.self,
            PersonaImageEntity.self,
            PersonaSelfFactEntity.self,
            PendingPersonaJobEntity.self,
        ])
```

- [ ] **Step 3: Build to verify schema registers cleanly**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'generic/platform=iOS Simulator' build
```

Expected: BUILD SUCCEEDED. The new entity must also be added to the Xcode project's compile sources — if the build fails with "Cannot find PendingPersonaJobEntity in scope", run:

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'generic/platform=iOS Simulator' build 2>&1 | grep -i "compile sources\|cannot find"
```

…and then add the file to the `My` target via Xcode. (Most often `xcodebuild` picks up new files in the source tree automatically; confirm by running the build a second time.)

- [ ] **Step 4: Commit**

```bash
git add My/Persistence/PendingPersonaJobEntity.swift My/Persistence/ChatStore.swift My.xcodeproj/project.pbxproj
git commit -m "Add PendingPersonaJobEntity for cross-launch persona job recovery"
```

---

## Task 6: iOS — `PendingPersonaJobStore` + tests

**Files:**
- Create: `My/Persistence/PendingPersonaJobStore.swift`
- Create: `MyTests/PendingPersonaJobStoreTests.swift`

- [ ] **Step 1: Write the failing test**

Create `MyTests/PendingPersonaJobStoreTests.swift`:

```swift
import Foundation
import SwiftData
import Testing
@testable import My

@MainActor
struct PendingPersonaJobStoreTests {
    private static func makeStore() -> PendingPersonaJobStore {
        PendingPersonaJobStore(container: ChatStore.makeInMemoryContainer())
    }

    private static func sampleSnapshot() -> PersonaInput.Snapshot {
        PersonaInput.Snapshot(
            displayName: "Mira",
            relationship: .friend,
            age: 28,
            gender: .woman,
            personalityTraits: ["warm", "curious"],
            interests: ["coffee", "reading"],
            textingStyle: .casual,
            textingFrequency: .medium,
            appearancePrompt: "warm smile, brown hair, candid"
        )
    }

    @Test func storesAndReadsCreateJob() throws {
        let store = Self.makeStore()
        let snapshot = Self.sampleSnapshot()
        try store.markPending(.create, inputSnapshot: snapshot)

        let pending = try store.current()
        #expect(pending != nil)
        #expect(pending?.kind == .create)
        #expect(pending?.inputSnapshot == snapshot)
    }

    @Test func storesAndReadsRegenerateJobWithoutSnapshot() throws {
        let store = Self.makeStore()
        try store.markPending(.regenerateImages, inputSnapshot: nil)

        let pending = try store.current()
        #expect(pending != nil)
        #expect(pending?.kind == .regenerateImages)
        #expect(pending?.inputSnapshot == nil)
    }

    @Test func clearRemovesRow() throws {
        let store = Self.makeStore()
        try store.markPending(.create, inputSnapshot: Self.sampleSnapshot())
        try store.clear()
        #expect(try store.current() == nil)
    }

    @Test func markPendingOverwritesPriorRow() throws {
        let store = Self.makeStore()
        try store.markPending(.create, inputSnapshot: Self.sampleSnapshot())
        try store.markPending(.regenerateImages, inputSnapshot: nil)

        let pending = try store.current()
        #expect(pending?.kind == .regenerateImages)
        #expect(pending?.inputSnapshot == nil)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  test -only-testing:MyTests/PendingPersonaJobStoreTests
```

Expected: build fails with "Cannot find 'PendingPersonaJobStore' in scope" or similar — that's our cue.

- [ ] **Step 3: Write `PersonaInput.Snapshot` Codable conformance**

Open `My/Models/PersonaInput.swift`. Make `PersonaInput.Snapshot` `Codable`:

```swift
    struct Snapshot: Sendable, Equatable, Codable {
```

The contained types (`Relationship`, `Gender`, `TextingStyle`, `TextingFrequency`) are `String`-backed RawRepresentable enums and are already implicitly Codable. `Set<String>` is Codable. No extra conformances needed.

- [ ] **Step 4: Create the store**

Create `My/Persistence/PendingPersonaJobStore.swift`:

```swift
import Foundation
import OSLog
import SwiftData

/// Read/write wrapper for the singleton `PendingPersonaJobEntity`. Used to
/// signal "an in-flight persona job exists" across app suspension and kill
/// so cold-launch recovery can re-attach the Firestore listener instead of
/// routing the user to a fresh onboarding flow.
@MainActor
final class PendingPersonaJobStore {
    struct Pending: Equatable {
        let kind: PersonaJobKind
        let inputSnapshot: PersonaInput.Snapshot?
        let startedAt: Date
    }

    let container: ModelContainer

    init(container: ModelContainer) {
        self.container = container
    }

    private var context: ModelContext { container.mainContext }
    private static let singletonId = "main"

    func current() throws -> Pending? {
        guard let entity = try fetchEntity() else { return nil }
        guard let kind = PersonaJobKind(rawValue: entity.kindRaw) else {
            // Garbage from a prior schema — drop it.
            context.delete(entity)
            try context.save()
            return nil
        }
        let snapshot = entity.inputSnapshotData.flatMap {
            try? JSONDecoder().decode(PersonaInput.Snapshot.self, from: $0)
        }
        return Pending(kind: kind, inputSnapshot: snapshot, startedAt: entity.startedAt)
    }

    func markPending(_ kind: PersonaJobKind, inputSnapshot: PersonaInput.Snapshot?) throws {
        let snapshotData = try inputSnapshot.map { try JSONEncoder().encode($0) }
        if let entity = try fetchEntity() {
            entity.kindRaw = kind.rawValue
            entity.inputSnapshotData = snapshotData
            entity.startedAt = .now
        } else {
            let entity = PendingPersonaJobEntity(
                id: Self.singletonId,
                kindRaw: kind.rawValue,
                inputSnapshotData: snapshotData,
                startedAt: .now
            )
            context.insert(entity)
        }
        try context.save()
    }

    func clear() throws {
        guard let entity = try fetchEntity() else { return }
        context.delete(entity)
        try context.save()
    }

    private func fetchEntity() throws -> PendingPersonaJobEntity? {
        var descriptor = FetchDescriptor<PendingPersonaJobEntity>(
            predicate: #Predicate { $0.id == "main" }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}
```

- [ ] **Step 5: Run the tests**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  test -only-testing:MyTests/PendingPersonaJobStoreTests
```

Expected: 4 tests pass.

- [ ] **Step 6: Commit**

```bash
git add My/Persistence/PendingPersonaJobStore.swift MyTests/PendingPersonaJobStoreTests.swift My/Models/PersonaInput.swift My.xcodeproj/project.pbxproj
git commit -m "Add PendingPersonaJobStore with snapshot round-trip tests"
```

---

## Task 7: iOS — `PersonaJobObserver` + parser tests

**Files:**
- Create: `My/Services/PersonaJobObserver.swift`
- Create: `MyTests/PersonaJobObserverParseTests.swift`

- [ ] **Step 1: Write the failing parser tests**

Create `MyTests/PersonaJobObserverParseTests.swift`:

```swift
import Foundation
import Testing
@testable import My

struct PersonaJobObserverParseTests {
    private static func runningCreateDoc() -> [String: Any] {
        [
            "displayName": "Mira",
            "relationship": "friend",
            "age": 28,
            "gender": "woman",
            "personalityTraits": ["warm", "curious"],
            "interests": ["coffee", "reading"],
            "textingStyle": "casual",
            "textingFrequency": "medium",
            "appearancePrompt": "warm smile, brown hair",
            "regenerateCount": 0,
            "job": [
                "kind": "create",
                "status": "running",
            ],
        ]
    }

    private static func readyDoc(regenerateCount: Int = 0) -> [String: Any] {
        [
            "displayName": "Mira",
            "relationship": "friend",
            "age": 28,
            "gender": "woman",
            "personalityTraits": ["warm", "curious"],
            "interests": ["coffee", "reading"],
            "textingStyle": "casual",
            "textingFrequency": "medium",
            "appearancePrompt": "warm smile, brown hair",
            "referenceStoragePath": "personas/u1/reference-abc.png",
            "referenceURL": "https://example.com/reference.png",
            "headshotStoragePath": "personas/u1/headshot-def.png",
            "headshotURL": "https://example.com/headshot.png",
            "fullBodyStoragePath": "personas/u1/fullbody-ghi.png",
            "fullBodyURL": "https://example.com/fullbody.png",
            "regenerateCount": regenerateCount,
        ]
    }

    @Test func runningCreateEmitsRunning() {
        let outcome = PersonaJobObserver.parse(
            data: Self.runningCreateDoc(),
            expectedKind: .create
        )
        #expect(outcome == .running)
    }

    @Test func absentJobAfterCreateEmitsReadyAfterCreate() {
        let outcome = PersonaJobObserver.parse(
            data: Self.readyDoc(regenerateCount: 0),
            expectedKind: .create
        )
        guard case .readyAfterCreate(let persona) = outcome else {
            Issue.record("Expected .readyAfterCreate, got \(String(describing: outcome))")
            return
        }
        #expect(persona.displayName == "Mira")
        #expect(persona.regenerateCount == 0)
    }

    @Test func failedCreateEmitsFailedWithMessage() {
        var doc = Self.runningCreateDoc()
        doc["job"] = [
            "kind": "create",
            "status": "failed",
            "error": "Couldn't generate this persona.",
        ]
        let outcome = PersonaJobObserver.parse(data: doc, expectedKind: .create)
        #expect(outcome == .failed(reason: "Couldn't generate this persona."))
    }

    @Test func failedCreateWithoutMessageFallsBackToDefault() {
        var doc = Self.runningCreateDoc()
        doc["job"] = ["kind": "create", "status": "failed"]
        let outcome = PersonaJobObserver.parse(data: doc, expectedKind: .create)
        #expect(outcome == .failed(reason: "Generation failed."))
    }

    @Test func mismatchedJobKindIsIgnored() {
        var doc = Self.runningCreateDoc()
        doc["job"] = ["kind": "regenerateImages", "status": "running"]
        let outcome = PersonaJobObserver.parse(data: doc, expectedKind: .create)
        #expect(outcome == nil)
    }

    @Test func readyAfterRegenerateEmitsURLsAndCount() {
        let outcome = PersonaJobObserver.parse(
            data: Self.readyDoc(regenerateCount: 2),
            expectedKind: .regenerateImages
        )
        guard case .readyAfterRegenerate(let payload) = outcome else {
            Issue.record("Expected .readyAfterRegenerate, got \(String(describing: outcome))")
            return
        }
        #expect(payload.headshotURL.absoluteString == "https://example.com/headshot.png")
        #expect(payload.fullBodyURL.absoluteString == "https://example.com/fullbody.png")
        #expect(payload.regenerateCount == 2)
    }

    @Test func incompleteCreateDocReturnsNil() {
        // Doc was written with `job: running` but client missed the running
        // snapshot and arrived after a fresh `set` that lacks all fields.
        let doc: [String: Any] = ["regenerateCount": 0]
        let outcome = PersonaJobObserver.parse(data: doc, expectedKind: .create)
        #expect(outcome == nil)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  test -only-testing:MyTests/PersonaJobObserverParseTests
```

Expected: build fails with "Cannot find 'PersonaJobObserver' in scope".

- [ ] **Step 3: Create the observer**

Create `My/Services/PersonaJobObserver.swift`:

```swift
import Foundation
import OSLog
import PersonalFirebase

protocol PersonaJobObserving: Sendable {
    @MainActor
    func observe(uid: String, expectedKind: PersonaJobKind) -> AsyncStream<PersonaJobOutcome>
    @MainActor
    func detach()
}

enum PersonaJobOutcome: Sendable, Equatable {
    case running
    case readyAfterCreate(Persona)
    case readyAfterRegenerate(RegeneratePayload)
    case failed(reason: String)

    struct RegeneratePayload: Sendable, Equatable {
        let headshotURL: URL
        let headshotStoragePath: String
        let fullBodyURL: URL
        let fullBodyStoragePath: String
        let regenerateCount: Int
    }
}

/// Subscribes to `users/{uid}/persona/main` and translates snapshot changes
/// into `PersonaJobOutcome` events. The Firestore SDK reattaches its
/// listener on app resume, so this survives backgrounding in a way that the
/// raw HTTPS-callable URLSession does not.
@MainActor
final class PersonaJobObserver: PersonaJobObserving {
    /// 600s function timeout + 60s slack. If neither the function nor the
    /// listener has resolved by then, surface a generation-timeout failure
    /// rather than spin forever.
    static let resolveTimeoutSeconds: TimeInterval = 660

    private var registration: ListenerRegistration?
    private var continuation: AsyncStream<PersonaJobOutcome>.Continuation?
    private var timeoutTask: Task<Void, Never>?

    nonisolated init() {}

    func observe(uid: String, expectedKind: PersonaJobKind) -> AsyncStream<PersonaJobOutcome> {
        detach()
        let docRef = Firestore.firestore().document("users/\(uid)/persona/main")
        return AsyncStream { continuation in
            self.continuation = continuation
            self.registration = docRef.addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    self?.handle(snapshot: snapshot, error: error, expectedKind: expectedKind)
                }
            }
            self.timeoutTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Self.resolveTimeoutSeconds))
                guard !Task.isCancelled else { return }
                await self?.emit(.failed(reason: "Generation timed out."))
            }
            continuation.onTermination = { @Sendable _ in
                Task { @MainActor [weak self] in self?.detach() }
            }
        }
    }

    func detach() {
        registration?.remove()
        registration = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        continuation?.finish()
        continuation = nil
    }

    private func handle(snapshot: DocumentSnapshot?, error: Error?, expectedKind: PersonaJobKind) {
        if let error {
            Log.persona.error("PersonaJobObserver snapshot error: \(error.localizedDescription, privacy: .public)")
            return
        }
        guard let data = snapshot?.data() else { return }
        guard let outcome = Self.parse(data: data, expectedKind: expectedKind) else { return }
        emit(outcome)
        if case .running = outcome { return }
        detach()
    }

    private func emit(_ outcome: PersonaJobOutcome) {
        continuation?.yield(outcome)
    }

    // Pure function — testable without Firebase.
    static func parse(
        data: [String: Any],
        expectedKind: PersonaJobKind
    ) -> PersonaJobOutcome? {
        if let job = data["job"] as? [String: Any] {
            let kindRaw = job["kind"] as? String
            guard kindRaw == expectedKind.rawValue else { return nil }
            switch job["status"] as? String {
            case "running":
                return .running
            case "failed":
                let reason = (job["error"] as? String) ?? "Generation failed."
                return .failed(reason: reason)
            default:
                return nil
            }
        }

        switch expectedKind {
        case .create:
            return parseCreateReady(from: data)
        case .regenerateImages:
            return parseRegenerateReady(from: data)
        }
    }

    private static func parseCreateReady(from data: [String: Any]) -> PersonaJobOutcome? {
        guard let persona = persona(from: data) else { return nil }
        return .readyAfterCreate(persona)
    }

    private static func parseRegenerateReady(from data: [String: Any]) -> PersonaJobOutcome? {
        guard
            let headshotURL = (data["headshotURL"] as? String).flatMap(URL.init(string:)),
            let headshotStoragePath = data["headshotStoragePath"] as? String,
            let fullBodyURL = (data["fullBodyURL"] as? String).flatMap(URL.init(string:)),
            let fullBodyStoragePath = data["fullBodyStoragePath"] as? String
        else { return nil }
        let count = (data["regenerateCount"] as? Int) ?? 0
        return .readyAfterRegenerate(
            PersonaJobOutcome.RegeneratePayload(
                headshotURL: headshotURL,
                headshotStoragePath: headshotStoragePath,
                fullBodyURL: fullBodyURL,
                fullBodyStoragePath: fullBodyStoragePath,
                regenerateCount: count
            )
        )
    }

    private static func persona(from data: [String: Any]) -> Persona? {
        guard
            let displayName = data["displayName"] as? String,
            let relationshipRaw = data["relationship"] as? String,
            let relationship = Relationship(rawValue: relationshipRaw),
            let genderRaw = data["gender"] as? String,
            let gender = Gender(rawValue: genderRaw),
            let textingStyleRaw = data["textingStyle"] as? String,
            let textingStyle = TextingStyle(rawValue: textingStyleRaw),
            let textingFrequencyRaw = data["textingFrequency"] as? String,
            let textingFrequency = TextingFrequency(rawValue: textingFrequencyRaw),
            let appearancePrompt = data["appearancePrompt"] as? String
        else { return nil }

        // Required for the create-ready check. If any of these are missing,
        // the doc is mid-write — keep waiting.
        guard
            let referenceStoragePath = data["referenceStoragePath"] as? String,
            let referenceURL = (data["referenceURL"] as? String).flatMap(URL.init(string:)),
            let headshotStoragePath = data["headshotStoragePath"] as? String,
            let headshotURL = (data["headshotURL"] as? String).flatMap(URL.init(string:)),
            let fullBodyStoragePath = data["fullBodyStoragePath"] as? String,
            let fullBodyURL = (data["fullBodyURL"] as? String).flatMap(URL.init(string:))
        else { return nil }

        let age = (data["age"] as? Int)
        let traits = (data["personalityTraits"] as? [String]) ?? []
        let interests = (data["interests"] as? [String]) ?? []
        let regenerateCount = (data["regenerateCount"] as? Int) ?? 0

        let backstory: PersonaBackstory? = {
            guard let raw = data["backstory"] else { return nil }
            guard let bytes = try? JSONSerialization.data(withJSONObject: raw) else {
                return nil
            }
            return try? JSONDecoder().decode(PersonaBackstory.self, from: bytes)
        }()

        let now = Date.now
        return Persona(
            id: "main",
            displayName: displayName,
            relationship: relationship,
            age: age,
            gender: gender,
            personalityTraits: traits,
            interests: interests,
            textingStyle: textingStyle,
            textingFrequency: textingFrequency,
            appearancePrompt: appearancePrompt,
            backstory: backstory,
            referenceStoragePath: referenceStoragePath,
            referenceURL: referenceURL,
            headshotStoragePath: headshotStoragePath,
            headshotURL: headshotURL,
            fullBodyStoragePath: fullBodyStoragePath,
            fullBodyURL: fullBodyURL,
            createdAt: now,
            updatedAt: now,
            regenerateCount: regenerateCount
        )
    }
}
```

- [ ] **Step 4: Run the parser tests**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  test -only-testing:MyTests/PersonaJobObserverParseTests
```

Expected: all parser tests pass.

- [ ] **Step 5: Commit**

```bash
git add My/Services/PersonaJobObserver.swift MyTests/PersonaJobObserverParseTests.swift My.xcodeproj/project.pbxproj
git commit -m "Add PersonaJobObserver with pure parser tests"
```

---

## Task 8: iOS — `OnboardingViewModel` rewrite using observer + tests

**Files:**
- Modify: `My/Features/Onboarding/OnboardingViewModel.swift`
- Create: `MyTests/OnboardingViewModelGenerateTests.swift`

- [ ] **Step 1: Write a fake observer + failing test**

Create `MyTests/OnboardingViewModelGenerateTests.swift`:

```swift
import Foundation
import Testing
@testable import My

@MainActor
final class FakeJobObserver: PersonaJobObserving, @unchecked Sendable {
    var continuation: AsyncStream<PersonaJobOutcome>.Continuation?
    var observedKinds: [PersonaJobKind] = []

    func observe(uid: String, expectedKind: PersonaJobKind) -> AsyncStream<PersonaJobOutcome> {
        observedKinds.append(expectedKind)
        return AsyncStream { continuation in
            self.continuation = continuation
        }
    }

    func detach() {
        continuation?.finish()
        continuation = nil
    }

    func emit(_ outcome: PersonaJobOutcome) {
        continuation?.yield(outcome)
    }

    func finish() {
        continuation?.finish()
        continuation = nil
    }
}

@MainActor
struct OnboardingViewModelGenerateTests {
    private static func makeViewModel(
        observer: PersonaJobObserving,
        backend: PersonaBackend = MockPersonaBackend()
    ) -> (OnboardingViewModel, PersonaRepository, PendingPersonaJobStore) {
        let container = ChatStore.makeInMemoryContainer()
        let store = PersonaStore(container: container)
        let repo = PersonaRepository(store: store)
        let pendingStore = PendingPersonaJobStore(container: container)
        let vm = OnboardingViewModel(
            personaService: PersonaService(backend: backend),
            personaRepository: repo,
            pendingJobStore: pendingStore,
            observerFactory: { observer }
        )
        vm.input.displayName = "Mira"
        vm.input.relationship = .friend
        vm.input.age = 28
        vm.input.gender = .woman
        vm.input.personalityTraits = ["warm", "curious"]
        vm.input.interests = ["coffee"]
        vm.input.textingStyle = .casual
        vm.input.textingFrequency = .medium
        vm.input.appearancePrompt = "warm smile, brown hair, candid"
        return (vm, repo, pendingStore)
    }

    @Test func generateCompletesWhenObserverEmitsReadyAfterCreate() async throws {
        let observer = FakeJobObserver()
        let (vm, repo, pendingStore) = Self.makeViewModel(observer: observer)

        let task = Task { await vm.generate(uid: "user-1") }
        try await Task.sleep(for: .milliseconds(50))
        observer.emit(.readyAfterCreate(.preview))
        await task.value

        #expect(vm.generationPhase == .complete)
        #expect(repo.persona?.displayName == "Mira") // preview displayName
        #expect(try pendingStore.current() == nil)
    }

    @Test func generateFailsWhenObserverEmitsFailed() async throws {
        let observer = FakeJobObserver()
        let (vm, _, pendingStore) = Self.makeViewModel(observer: observer)

        let task = Task { await vm.generate(uid: "user-1") }
        try await Task.sleep(for: .milliseconds(50))
        observer.emit(.failed(reason: "We couldn't generate this persona."))
        await task.value

        guard case .failed(let message) = vm.generationPhase else {
            Issue.record("Expected .failed, got \(vm.generationPhase)")
            return
        }
        #expect(message == "We couldn't generate this persona.")
        #expect(try pendingStore.current() == nil)
    }

    @Test func generateMarksPendingBeforeObservingAndClearsOnSuccess() async throws {
        let observer = FakeJobObserver()
        let (vm, _, pendingStore) = Self.makeViewModel(observer: observer)

        let task = Task { await vm.generate(uid: "user-1") }
        try await Task.sleep(for: .milliseconds(50))
        // Before listener resolves, pending row is present.
        let mid = try pendingStore.current()
        #expect(mid != nil)
        #expect(mid?.kind == .create)

        observer.emit(.readyAfterCreate(.preview))
        await task.value

        #expect(try pendingStore.current() == nil)
    }
}
```

- [ ] **Step 2: Run to verify failure**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  test -only-testing:MyTests/OnboardingViewModelGenerateTests
```

Expected: build fails on the new initializer signature (extra parameters not yet present).

- [ ] **Step 3: Rewrite `OnboardingViewModel`**

Replace the entire contents of `My/Features/Onboarding/OnboardingViewModel.swift` with:

```swift
import Foundation
import OSLog

enum OnboardingStep: Hashable {
    case ageGate
    case name
    case relationship
    case personality
    case interests
    case style
    case palette
    case appearance
    case review
    case generating
    case done
}

extension OnboardingStep {
    static let totalProgressSteps: Int = 9

    var progressIndex: Int {
        switch self {
        case .ageGate: return 1
        case .name: return 2
        case .relationship: return 3
        case .personality: return 4
        case .interests: return 5
        case .style: return 6
        case .palette: return 7
        case .appearance: return 8
        case .review: return 9
        case .generating, .done: return 0
        }
    }
}

@Observable
@MainActor
final class OnboardingViewModel {
    enum GenerationPhase: Equatable {
        case idle
        case generating
        case complete
        case failed(String)
    }

    enum RegenerationPhase: Equatable {
        case idle
        case regenerating
        case failed(String)
    }

    let input = PersonaInput()
    var generationPhase: GenerationPhase = .idle
    var regenerationPhase: RegenerationPhase = .idle
    var generatedPersona: Persona?

    private let personaService: PersonaService
    private let personaRepository: PersonaRepository
    private let pendingJobStore: PendingPersonaJobStore
    private let observerFactory: () -> PersonaJobObserving
    private var activeObserver: PersonaJobObserving?

    init(
        personaService: PersonaService,
        personaRepository: PersonaRepository,
        pendingJobStore: PendingPersonaJobStore,
        observerFactory: @escaping () -> PersonaJobObserving = { PersonaJobObserver() }
    ) {
        self.personaService = personaService
        self.personaRepository = personaRepository
        self.pendingJobStore = pendingJobStore
        self.observerFactory = observerFactory
    }

    #if DEBUG
    static func preview(backend: PersonaBackend = MockPersonaBackend()) -> OnboardingViewModel {
        let container = ChatStore.makeInMemoryContainer()
        let store = PersonaStore(container: container)
        let repo = PersonaRepository(store: store)
        let pendingStore = PendingPersonaJobStore(container: container)
        return OnboardingViewModel(
            personaService: PersonaService(backend: backend),
            personaRepository: repo,
            pendingJobStore: pendingStore
        )
    }
    #endif

    /// Seed the input from a previously persisted snapshot. Used during
    /// cold-launch recovery so `GeneratingView` knows the persona's name.
    func seed(input snapshot: PersonaInput.Snapshot) {
        input.displayName = snapshot.displayName
        input.relationship = snapshot.relationship
        input.age = snapshot.age
        input.gender = snapshot.gender
        input.personalityTraits = snapshot.personalityTraits
        input.interests = snapshot.interests
        input.textingStyle = snapshot.textingStyle
        input.textingFrequency = snapshot.textingFrequency
        input.appearancePrompt = snapshot.appearancePrompt
    }

    func generate(uid: String) async {
        guard generationPhase != .complete else { return }
        generationPhase = .generating

        let snapshot = input.snapshot
        do {
            try pendingJobStore.markPending(.create, inputSnapshot: snapshot)
        } catch {
            Log.onboarding.error("Pending job persist failed: \(error.localizedDescription, privacy: .public)")
        }

        let observer = observerFactory()
        activeObserver = observer
        let stream = observer.observe(uid: uid, expectedKind: .create)

        let callableTask = Task<Void, Error> { [personaService] in
            _ = try await personaService.onboardCreatePersona(snapshot, uid: uid)
        }

        await consume(stream: stream, callableTask: callableTask, expectedKind: .create)
    }

    /// Re-attach to an in-flight job after a cold launch. Does not invoke
    /// the callable — the cloud function is already running server-side.
    func attachExistingCreateJob(uid: String) async {
        guard generationPhase != .complete else { return }
        generationPhase = .generating

        let observer = observerFactory()
        activeObserver = observer
        let stream = observer.observe(uid: uid, expectedKind: .create)
        let noopTask = Task<Void, Error> { /* no callable to invoke */ }
        await consume(stream: stream, callableTask: noopTask, expectedKind: .create)
    }

    func retry(uid: String) async {
        generationPhase = .idle
        generatedPersona = nil
        await generate(uid: uid)
    }

    func regenerateImages(uid: String) async {
        guard regenerationPhase != .regenerating else { return }
        regenerationPhase = .regenerating

        do {
            try pendingJobStore.markPending(.regenerateImages, inputSnapshot: nil)
        } catch {
            Log.onboarding.error("Pending regenerate persist failed: \(error.localizedDescription, privacy: .public)")
        }

        let observer = observerFactory()
        activeObserver = observer
        let stream = observer.observe(uid: uid, expectedKind: .regenerateImages)

        let snapshot = input.snapshot
        let callableTask = Task<Void, Error> { [personaService] in
            _ = try await personaService.regeneratePersonaImages(uid: uid, snapshot: snapshot)
        }

        var resolved = false
        for await outcome in stream {
            switch outcome {
            case .running:
                continue
            case .readyAfterRegenerate(let payload):
                applyRegenerated(payload: payload)
                regenerationPhase = .idle
                callableTask.cancel()
                resolved = true
            case .failed(let reason):
                regenerationPhase = .failed(reason)
                clearPendingSafely()
                callableTask.cancel()
                resolved = true
            case .readyAfterCreate:
                continue
            }
            if resolved { break }
        }

        if !resolved, case .failure(let error) = await callableTask.result {
            regenerationPhase = .failed(error.localizedDescription)
            clearPendingSafely()
        }

        activeObserver = nil
    }

    private func consume(
        stream: AsyncStream<PersonaJobOutcome>,
        callableTask: Task<Void, Error>,
        expectedKind: PersonaJobKind
    ) async {
        var resolved = false
        for await outcome in stream {
            switch outcome {
            case .running:
                continue
            case .readyAfterCreate(let persona):
                personaRepository.save(persona)
                await PersonaImageHydrator(repository: personaRepository).hydrate(persona: persona)
                generatedPersona = persona
                generationPhase = .complete
                clearPendingSafely()
                callableTask.cancel()
                resolved = true
            case .failed(let reason):
                generationPhase = .failed(reason)
                clearPendingSafely()
                callableTask.cancel()
                resolved = true
            case .readyAfterRegenerate:
                continue // wrong kind
            }
            if resolved { break }
        }

        if !resolved, case .failure(let error) = await callableTask.result {
            generationPhase = .failed(error.localizedDescription)
            clearPendingSafely()
        }

        activeObserver = nil
    }

    private func applyRegenerated(payload: PersonaJobOutcome.RegeneratePayload) {
        guard var current = personaRepository.persona else { return }
        current.headshotURL = payload.headshotURL
        current.headshotStoragePath = payload.headshotStoragePath
        current.fullBodyURL = payload.fullBodyURL
        current.fullBodyStoragePath = payload.fullBodyStoragePath
        current.regenerateCount = payload.regenerateCount
        current.updatedAt = .now
        personaRepository.save(current)
        Task { @MainActor in
            await PersonaImageHydrator(repository: personaRepository).hydrate(persona: current, force: true)
        }
        generatedPersona = current
        clearPendingSafely()
    }

    private func clearPendingSafely() {
        do {
            try pendingJobStore.clear()
        } catch {
            Log.onboarding.error("Pending job clear failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
```

- [ ] **Step 4: Run the view-model tests**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  test -only-testing:MyTests/OnboardingViewModelGenerateTests
```

Expected: 3 tests pass. (One known caveat: `Persona.preview.displayName` is `"Mira"`, matching the seeded input — that's why the first test compares against `"Mira"`.)

- [ ] **Step 5: Build the whole app to catch downstream callers**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'generic/platform=iOS Simulator' build
```

Expected: BUILD SUCCEEDED. Likely callers that need updating: `OnboardingFlow`, `OnboardingViewModel.preview`, all `#Preview` blocks that build an `OnboardingViewModel`. They'll be fixed in later tasks; if the build fails on those right now, save the errors and proceed. The next task (`OnboardingFlow`) addresses the wiring path, and Task 11 (`MyApp`) finishes the environment plumbing.

- [ ] **Step 6: Commit**

```bash
git add My/Features/Onboarding/OnboardingViewModel.swift MyTests/OnboardingViewModelGenerateTests.swift My.xcodeproj/project.pbxproj
git commit -m "Drive OnboardingViewModel from PersonaJobObserver instead of awaited callable"
```

---

## Task 9: iOS — `OnboardingFlow` accepts a pending-job seed and starts at `.generating`

**Files:**
- Modify: `My/Features/Onboarding/OnboardingFlow.swift`

- [ ] **Step 1: Restructure `OnboardingFlow` to accept a pending-job seed**

Replace `My/Features/Onboarding/OnboardingFlow.swift` with:

```swift
import SwiftUI

struct OnboardingFlow: View {
    @Environment(AuthService.self) private var auth
    @Environment(PersonaRepository.self) private var personaRepository
    @State private var vm: OnboardingViewModel
    @State private var path: [OnboardingStep]

    /// Returning to onboarding after an app kill mid-create. The vm is
    /// pre-seeded with the captured input snapshot and the path is pushed
    /// to `.generating`, where `GeneratingView` calls
    /// `attachExistingCreateJob` instead of kicking off a fresh callable.
    let recoveringPendingCreate: Bool

    init(
        personaService: PersonaService,
        personaRepository: PersonaRepository,
        pendingJobStore: PendingPersonaJobStore,
        seedInput: PersonaInput.Snapshot? = nil
    ) {
        let viewModel = OnboardingViewModel(
            personaService: personaService,
            personaRepository: personaRepository,
            pendingJobStore: pendingJobStore
        )
        if let seedInput {
            viewModel.seed(input: seedInput)
        }
        _vm = State(initialValue: viewModel)
        _path = State(initialValue: seedInput == nil ? [] : [.generating])
        self.recoveringPendingCreate = (seedInput != nil)
    }

    var body: some View {
        NavigationStack(path: $path) {
            WelcomeView { path.append(.ageGate) }
                .navigationDestination(for: OnboardingStep.self) { step in
                    destinationView(for: step)
                }
        }
        .environment(vm)
    }

    @ViewBuilder
    private func destinationView(for step: OnboardingStep) -> some View {
        switch step {
        case .ageGate:
            AgeGateView { path.append(.name) }
        case .name:
            PersonaNameView { path.append(.relationship) }
        case .relationship:
            PersonaRelationshipView { path.append(.personality) }
        case .personality:
            PersonaPersonalityView { path.append(.interests) }
        case .interests:
            PersonaInterestsView { path.append(.style) }
        case .style:
            PersonaStyleView { path.append(.palette) }
        case .palette:
            PersonaPaletteView { path.append(.appearance) }
        case .appearance:
            PersonaAppearanceView { path.append(.review) }
        case .review:
            PersonaReviewView { path.append(.generating) }
        case .generating:
            GeneratingView(
                attachExistingJob: recoveringPendingCreate,
                onComplete: { path.append(.done) },
                onRetry: {}
            )
        case .done:
            DoneView { commitPersona() }
        }
    }

    private func commitPersona() {
        personaRepository.markOnboardingCompleted()
    }
}
```

- [ ] **Step 2: Build to surface call-site changes**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'generic/platform=iOS Simulator' build
```

Expected: build fails on `RootHost`/`MyApp` (they pass the old initializer args) and on `GeneratingView` (no `attachExistingJob` parameter yet). These are addressed in Tasks 10–11.

- [ ] **Step 3: Commit**

```bash
git add My/Features/Onboarding/OnboardingFlow.swift
git commit -m "Let OnboardingFlow start at .generating when recovering a pending create"
```

---

## Task 10: iOS — `GeneratingView` honors `attachExistingJob`

**Files:**
- Modify: `My/Features/Onboarding/GeneratingView.swift`

- [ ] **Step 1: Add the `attachExistingJob` parameter and route to the right vm method**

Replace `My/Features/Onboarding/GeneratingView.swift` with:

```swift
import SwiftUI

struct GeneratingView: View {
    @Environment(OnboardingViewModel.self) private var vm
    @Environment(AuthService.self) private var auth
    @Environment(Palette.self) private var palette
    @Environment(PushService.self) private var push
    let attachExistingJob: Bool
    let onComplete: () -> Void
    let onRetry: () -> Void

    @State private var pulseScale: CGFloat = 0.95
    @State private var ripple = false

    init(attachExistingJob: Bool = false, onComplete: @escaping () -> Void, onRetry: @escaping () -> Void) {
        self.attachExistingJob = attachExistingJob
        self.onComplete = onComplete
        self.onRetry = onRetry
    }

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [palette.welcomeBackgroundCenter, Theme.Ink.surface],
                center: .center,
                startRadius: 0,
                endRadius: 600
            )
            .ignoresSafeArea()

            VStack(spacing: 32) {
                Spacer()
                ZStack {
                    ForEach(0..<3, id: \.self) { index in
                        Circle()
                            .stroke(palette.accent, lineWidth: 2)
                            .frame(width: 160, height: 160)
                            .scaleEffect(ripple ? 1.4 : 0.85)
                            .opacity(ripple ? 0 : 0.55)
                            .animation(
                                .easeOut(duration: 2.4)
                                    .repeatForever(autoreverses: false)
                                    .delay(Double(index) * 0.8),
                                value: ripple
                            )
                    }
                    PersonaImage(
                        kind: .headshot,
                        displayName: vm.input.trimmedDisplayName,
                        size: 130
                    )
                    .scaleEffect(pulseScale)
                }
                .onAppear {
                    ripple = true
                    withAnimation(.smooth(duration: 1.6).repeatForever(autoreverses: true)) {
                        pulseScale = 1.05
                    }
                }

                VStack(spacing: 10) {
                    Text(headline)
                        .font(Theme.Typography.serif(size: 22, weight: .medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.Ink.textPrimary)
                    Text(subhead)
                        .font(.callout)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24)

                Spacer()

                if case .failed(let message) = vm.generationPhase {
                    VStack(spacing: 12) {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                        PrimaryButton(title: "Try again") {
                            HapticFeedback.tap()
                            Task { await vm.retry(uid: auth.currentUid ?? "anonymous") }
                        }
                        .padding(.horizontal, 24)
                    }
                    .padding(.bottom, 32)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await push.requestAuthorizationIfNeeded()
            guard vm.generationPhase == .idle else { return }
            if attachExistingJob {
                await vm.attachExistingCreateJob(uid: auth.currentUid ?? "anonymous")
            } else {
                await vm.generate(uid: auth.currentUid ?? "anonymous")
            }
        }
        .onChange(of: vm.generationPhase) { _, new in
            switch new {
            case .complete:
                HapticFeedback.success()
                onComplete()
            case .failed:
                HapticFeedback.error()
            case .idle, .generating:
                break
            }
        }
    }

    private var headline: String {
        switch vm.generationPhase {
        case .idle, .generating: return "Bringing \(name) to life…"
        case .complete: return "Ready."
        case .failed: return "Something went wrong."
        }
    }

    private var subhead: String {
        switch vm.generationPhase {
        case .idle, .generating:
            return "This can take a few minutes — feel free to leave the app. We'll let you know when \(name) is ready."
        case .complete: return ""
        case .failed: return ""
        }
    }

    private var name: String {
        let trimmed = vm.input.trimmedDisplayName
        return trimmed.isEmpty ? "them" : trimmed
    }
}

#if DEBUG
#Preview {
    let container = ChatStore.makeInMemoryContainer()
    let store = PersonaStore(container: container)
    let repo = PersonaRepository(store: store)
    repo.setForPreview(.preview)
    let pendingStore = PendingPersonaJobStore(container: container)
    let vm = OnboardingViewModel(
        personaService: PersonaService(backend: MockPersonaBackend()),
        personaRepository: repo,
        pendingJobStore: pendingStore
    )
    vm.input.displayName = "Mira"
    return NavigationStack {
        GeneratingView(onComplete: {}, onRetry: {})
            .environment(vm)
            .environment(AuthService.preview())
            .environment(repo)
            .environment(Palette())
            .environment(PushService())
    }
    .preferredColorScheme(.dark)
}
#endif
```

- [ ] **Step 2: Commit**

```bash
git add My/Features/Onboarding/GeneratingView.swift
git commit -m "Branch GeneratingView between fresh generate and existing-job attach"
```

---

## Task 11: iOS — `DoneView` regenerate cap UI

**Files:**
- Modify: `My/Features/Onboarding/DoneView.swift`

- [ ] **Step 1: Add the regenerate-cap dialog and disabled state**

Replace the `var body: some View { ... }` block in `My/Features/Onboarding/DoneView.swift` with the version below — the rest of the file (computed properties, preview) stays the same.

Find the existing `var body` and replace it entirely with:

```swift
    var body: some View {
        ZStack {
            RadialGradient(
                colors: [palette.welcomeBackgroundCenter, Theme.Ink.surface],
                center: .center,
                startRadius: 0,
                endRadius: 700
            )
            .ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()

                VStack(spacing: 22) {
                    HStack(alignment: .center, spacing: 16) {
                        PersonaImage(
                            kind: .headshot,
                            displayName: vm.input.trimmedDisplayName,
                            size: 132
                        )
                        .shadow(color: palette.accentDeep.opacity(0.30), radius: 18, x: 0, y: 8)

                        PersonaImage(
                            kind: .fullbody,
                            displayName: vm.input.trimmedDisplayName,
                            size: 140,
                            aspectRatio: 1.5,
                            cornerRadius: 24
                        )
                        .shadow(color: palette.accentDeep.opacity(0.30), radius: 18, x: 0, y: 8)
                    }
                    .opacity(isRegenerating ? 0.45 : 1)
                    .overlay {
                        if isRegenerating {
                            ProgressView()
                                .tint(palette.accent)
                                .scaleEffect(1.3)
                        }
                    }
                    .scaleEffect(appeared ? 1 : 0.8)
                    .opacity(appeared ? 1 : 0)

                    VStack(spacing: 6) {
                        Text(name)
                            .font(Theme.Typography.serif(size: 34, weight: .medium))
                            .foregroundStyle(Theme.Ink.textPrimary)
                        Text(subtitle)
                            .font(.callout)
                            .foregroundStyle(Theme.Ink.textSecondary)
                    }
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 10)
                }

                Spacer()

                VStack(spacing: 14) {
                    if let regenerationError {
                        Text(regenerationError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 8)
                    }

                    PrimaryButton(title: "Say hi to \(name)") {
                        HapticFeedback.success()
                        onSayHi()
                    }

                    regenerateControl
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            withAnimation(.smooth(duration: 0.6)) {
                appeared = true
            }
        }
        .confirmationDialog(
            "This is your last regenerate",
            isPresented: $showLastRegenerateConfirm,
            titleVisibility: .visible
        ) {
            Button("Continue") {
                HapticFeedback.tap()
                Task { await vm.regenerateImages(uid: auth.currentUid ?? "anonymous") }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("After this, the photos are locked.")
        }
    }

    @ViewBuilder
    private var regenerateControl: some View {
        let count = vm.generatedPersona?.regenerateCount ?? 0
        if count >= 3 {
            Text("Regenerate limit reached.")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.Ink.textSecondary)
                .padding(.vertical, 8)
        } else {
            Button {
                HapticFeedback.tap()
                if count == 2 {
                    showLastRegenerateConfirm = true
                } else {
                    Task { await vm.regenerateImages(uid: auth.currentUid ?? "anonymous") }
                }
            } label: {
                HStack(spacing: 6) {
                    if isRegenerating {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Theme.Ink.textSecondary)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    Text(isRegenerating ? "Regenerating…" : "Don't love the photos? Regenerate")
                        .font(.system(size: 14, weight: .medium))
                }
                .foregroundStyle(Theme.Ink.textSecondary)
                .padding(.vertical, 8)
            }
            .disabled(isRegenerating)
        }
    }
```

Add a new `@State` near the existing ones at the top of the struct (next to `@State private var appeared = false`):

```swift
    @State private var showLastRegenerateConfirm = false
```

- [ ] **Step 2: Update the `#Preview` block to use the new initializer**

Find the `#if DEBUG #Preview { ... }` at the bottom of `DoneView.swift`. Replace its body with:

```swift
#if DEBUG
#Preview {
    let container = ChatStore.makeInMemoryContainer()
    let store = PersonaStore(container: container)
    let repo = PersonaRepository(store: store)
    repo.setForPreview(.preview)
    let pendingStore = PendingPersonaJobStore(container: container)
    let vm = OnboardingViewModel(
        personaService: PersonaService(backend: MockPersonaBackend()),
        personaRepository: repo,
        pendingJobStore: pendingStore
    )
    vm.generatedPersona = .preview
    vm.input.displayName = Persona.preview.displayName
    return NavigationStack {
        DoneView(onSayHi: {})
            .environment(vm)
            .environment(AuthService.preview())
            .environment(repo)
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
```

- [ ] **Step 3: Build the app**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'generic/platform=iOS Simulator' build
```

Expected: BUILD SUCCEEDED for the Onboarding sources. (Top-level wiring in `MyApp` is the last remaining gap and is fixed in the next task.)

- [ ] **Step 4: Commit**

```bash
git add My/Features/Onboarding/DoneView.swift
git commit -m "Add regenerate-cap UX to DoneView with last-attempt confirmation"
```

---

## Task 12: iOS — Wire `PendingPersonaJobStore` and cold-launch recovery

**Files:**
- Modify: `My/App/MyApp.swift`
- Modify: `My/App/RootHost.swift`

- [ ] **Step 1: Add `PendingPersonaJobStore` to the dependency graph in `MyApp`**

Open `My/App/MyApp.swift`. Add the property under the existing `@State` declarations:

```swift
    @State private var pendingJobStore: PendingPersonaJobStore
```

In `init()`, after `let personaStore = PersonaStore(container: container)`, add:

```swift
        let pendingJobStore = PendingPersonaJobStore(container: container)
        _pendingJobStore = State(initialValue: pendingJobStore)
```

Inject the store into `RootHost` and the environment by updating the `body` block:

```swift
    var body: some Scene {
        WindowGroup {
            RootHost(
                personaService: personaService,
                pendingJobStore: pendingJobStore
            )
                .environment(auth)
                .environment(authManager)
                .environment(persona)
                .environment(router)
                .environment(chat)
                .environment(memories)
                .environment(personaSelfFacts)
                .environment(palette)
                .environment(push)
                .environment(proactive)
                .environment(pendingJobStore)
                .modelContainer(chatContainer)
                .preferredColorScheme(.dark)
                .tint(palette.accent)
                .task {
                    await push.bootstrap()
                }
                .task(id: auth.currentUid) {
                    guard let uid = auth.currentUid else { return }
                    async let p: () = persona.bootstrap(uid: uid)
                    async let c: () = chat.bootstrap(uid: uid)
                    async let m: () = memories.bootstrap()
                    async let s: () = personaSelfFacts.bootstrap()
                    _ = await (p, c, m, s)
                    // Cold-launch regenerate recovery — fire-and-forget. Onboarding
                    // recovery is wired in RootHost so it can route the navigation
                    // before AppRouter computes a Route.
                    await self.runBackgroundRegenerateRecoveryIfNeeded(uid: uid)
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    guard phase == .active else { return }
                    Task { await proactive.syncTimeZoneIfNeeded() }
                }
        }
    }

    @MainActor
    private func runBackgroundRegenerateRecoveryIfNeeded(uid: String) async {
        guard
            let pending = try? pendingJobStore.current(),
            pending.kind == .regenerateImages
        else { return }
        let observer = PersonaJobObserver()
        let stream = observer.observe(uid: uid, expectedKind: .regenerateImages)
        for await outcome in stream {
            switch outcome {
            case .running:
                continue
            case .readyAfterRegenerate(let payload):
                guard var current = persona.persona else {
                    try? pendingJobStore.clear()
                    return
                }
                current.headshotURL = payload.headshotURL
                current.headshotStoragePath = payload.headshotStoragePath
                current.fullBodyURL = payload.fullBodyURL
                current.fullBodyStoragePath = payload.fullBodyStoragePath
                current.regenerateCount = payload.regenerateCount
                current.updatedAt = .now
                persona.save(current)
                await PersonaImageHydrator(repository: persona).hydrate(persona: current, force: true)
                try? pendingJobStore.clear()
                return
            case .failed:
                try? pendingJobStore.clear()
                return
            case .readyAfterCreate:
                continue
            }
        }
    }
```

- [ ] **Step 2: Update `RootHost` to handle pending-create recovery**

Open `My/App/RootHost.swift` and inspect its current shape. Then replace its body with one that, when a pending `.create` job is detected, hands a seed snapshot to `OnboardingFlow` instead of computing a route from `AppRouter`. The existing `RootHost` already routes between loading / onboarding / chat — preserve that branching and add the seed.

Replace the entire contents of `My/App/RootHost.swift` with:

```swift
import SwiftUI

struct RootHost: View {
    @Environment(AuthService.self) private var auth
    @Environment(PersonaRepository.self) private var personaRepository
    let personaService: PersonaService
    let pendingJobStore: PendingPersonaJobStore

    @State private var pendingCreateSeed: PersonaInput.Snapshot?
    @State private var didCheckPending = false

    var body: some View {
        let route = AppRouter.resolve(
            authState: auth.state,
            personaLoaded: personaRepository.hasLoaded,
            onboardingCompleted: personaRepository.onboardingCompleted
        )

        Group {
            switch route {
            case .loading:
                LoadingView()
            case .onboarding:
                OnboardingFlow(
                    personaService: personaService,
                    personaRepository: personaRepository,
                    pendingJobStore: pendingJobStore,
                    seedInput: pendingCreateSeed
                )
            case .chat:
                ChatView()
            }
        }
        .task(id: personaRepository.hasLoaded) {
            // Once persona bootstrap is done and we know whether the user
            // already has a persona, decide if there's a pending CREATE job
            // to recover. Regenerate recovery is handled in MyApp.
            guard personaRepository.hasLoaded, !didCheckPending else { return }
            didCheckPending = true
            if personaRepository.persona == nil,
               let pending = try? pendingJobStore.current(),
               pending.kind == .create,
               let snapshot = pending.inputSnapshot {
                pendingCreateSeed = snapshot
            }
        }
    }
}

private struct LoadingView: View {
    var body: some View {
        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            ProgressView()
                .tint(.white)
        }
    }
}
```

If `RootHost` previously had a different shape (e.g., a custom `LoadingView` or a different `ChatView` wrapper), preserve those touchpoints in this rewrite. The key additions are:
- The `pendingJobStore` parameter.
- The `pendingCreateSeed` state and `.task(id: personaRepository.hasLoaded)` block.
- Passing `seedInput: pendingCreateSeed` into `OnboardingFlow`.

- [ ] **Step 3: Build the app**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'generic/platform=iOS Simulator' build
```

Expected: BUILD SUCCEEDED.

- [ ] **Step 4: Commit**

```bash
git add My/App/MyApp.swift My/App/RootHost.swift
git commit -m "Wire PendingPersonaJobStore + cold-launch recovery"
```

---

## Task 13: Verify the full build + Swift Testing suite

**Files:** none

- [ ] **Step 1: Clean build**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'generic/platform=iOS Simulator' clean build
```

Expected: BUILD SUCCEEDED.

- [ ] **Step 2: Run all Swift Testing suites**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

Expected: every test passes. Existing suites (`PersonaSelfFactRepositoryTests`, `PersonaBackstoryMigrationTests`, etc.) must still pass — if any fail, treat the regression as a blocker, fix the root cause, and re-run.

- [ ] **Step 3: Run TypeScript build + lint**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run build && npm run lint
```

Expected: both pass.

- [ ] **Step 4: Commit if anything was tweaked during verification**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git status
```

If `git status` shows uncommitted changes (e.g., a small fix surfaced by the tests), commit them with a focused message. Otherwise skip the commit step.

---

## Task 14: Manual smoke test on a real device

**Files:** none

This step is the final acceptance gate. Run on a physical iPhone (not just the simulator) — the bug only reproduces under real iOS suspension.

- [ ] **Step 1: Deploy the cloud functions**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run deploy
```

Expected: both `onboardCreatePersona` and `regeneratePersonaImages` deploy successfully. (User-driven; if the user prefers to deploy manually, skip this step and tell them to deploy before continuing.)

- [ ] **Step 2: Onboard then background**

Run the app on device, complete onboarding through the review screen, tap "Generate". As soon as `GeneratingView` appears, lock the phone screen and wait ~3 minutes. Reopen.

Expected: app lands on `DoneView` with the generated persona, no error UI, no duplicate Replicate burn (verify in Cloud Functions logs that `runOnboard` ran exactly once).

- [ ] **Step 3: Onboard then force-quit**

Repeat onboarding. As soon as `GeneratingView` appears, force-quit from the app switcher. Wait ~3 minutes. Reopen.

Expected: app reopens directly into `GeneratingView`, the listener resolves, lands on `DoneView`. The `personaReady` push notification should also fire — tapping it should bring you to the same `DoneView`.

- [ ] **Step 4: Regenerate to the cap**

From `DoneView` after a fresh onboard, tap regenerate. Verify the count goes to 1 (check Firestore console: `users/{uid}/persona/main` `regenerateCount` = 1). Tap regenerate again — count = 2. Tap regenerate a third time — verify the confirmation dialog appears with "This is your last regenerate". Tap Continue. After completion, count = 3 and the regenerate button is replaced with "Regenerate limit reached." Tapping any further regenerate path should be unreachable.

- [ ] **Step 5: Stale local count attempt (server enforcement)**

Manually set `regenerateCount = 0` on the local `PersonaEntity` (via Xcode's SwiftData inspector or by adding a one-off debug action). Tap regenerate. Verify the cloud function rejects with `failed-precondition` and `DoneView` surfaces "You've reached the regenerate limit." inline.

- [ ] **Step 6: Mark plan complete**

The implementation is shippable when steps 2–5 all pass on device. Note any deviations in the PR description.

---

## Spec coverage check

| Spec section | Implementing task |
|---|---|
| Firestore doc shape (`regenerateCount`, `job` sub-object) | Tasks 1, 2, 3 |
| `onboardCreatePersona` lifecycle | Task 2 |
| `regeneratePersonaImages` lifecycle + cap | Task 3 |
| `PendingPersonaJobEntity` | Task 5 |
| `PersonaJobObserver` (parser + listener) | Task 7 |
| `OnboardingViewModel.generate` rewrite | Task 8 |
| `OnboardingViewModel.regenerateImages` rewrite | Task 8 |
| `OnboardingViewModel.attachExistingCreateJob` | Task 8 |
| Cold-launch recovery (create) | Task 12 |
| Cold-launch recovery (regenerate, silent) | Task 12 |
| `Persona`/`PersonaEntity` `regenerateCount` field | Task 4 |
| `DoneView` regenerate cap UI + confirmation | Task 11 |
| Error-handling matrix | Tasks 2, 3, 7, 8 |
| Swift Testing coverage | Tasks 6, 7, 8, 13 |
| Manual smoke test | Task 14 |
