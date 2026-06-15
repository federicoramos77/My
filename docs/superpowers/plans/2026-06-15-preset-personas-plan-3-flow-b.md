# Preset Personas — Plan 3: Flow B (Create Your Own)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Relocate the questionnaire + blocking `GeneratingView` off the forced first-run path into a Settings-launched, gated (free-once → paywall), cancellable flow that warns before replacing the current persona and, on success, swaps `persona/main` and starts a fresh conversation.

**Architecture:** A new `CreatePersonaFlow` (its own `NavigationStack` + `CreateStep` enum) is presented as a `fullScreenCover` over the chat. It reuses today's questionnaire step views and the existing `GeneratingView` (now extended with a cancel affordance + a "~2 min" expectation) and reuses today's `OnboardingViewModel.generate()` path (now extended with `cancelActiveCreate()`). Entry is the "Create your own" row in `SettingsSheet`, gated by a pure `resolveCreatePersonaAccess(...)` decision over the lifetime `users/{uid}.personasCreated` counter + a local fallback flag + subscription state. On generation success the flow performs a **fresh start**: it carries the consumed free-message count forward (so re-creating never grants a new free batch), wipes the old chat thread + memories + self-facts, and dismisses back to chat showing the new persona. Cancel/failure leaves the current persona and chat fully intact. A kill mid-create is recovered over the chat (not the onboarding route) because the old persona still exists.

**Tech Stack:** SwiftUI (iOS 26.2), `@Observable @MainActor`, SwiftData, `PersonalFirebase` (Firestore reads), StoreKit (`StoreKitService`), Swift Testing.

**Spec:** `docs/superpowers/specs/2026-06-15-preset-personas-onboarding-redesign-design.md`
**Depends on:** Plan 2 (Flow A). Plan 2 leaves the questionnaire step views (`PersonaNameView`…`PersonaReviewView`) reachable only by this plan, parameterizes `OnboardingScreen.totalSteps`, and refactors `NotifyView` to take `personaName`. This plan **assumes those Plan 2 changes are already applied.**

**Build / test commands (run from repo root `/Users/federico/Projects/SwiftProjects/My`):**

```bash
xcodebuild -project My.xcodeproj -scheme My \
  -destination 'generic/platform=iOS Simulator' build

xcodebuild -project My.xcodeproj -scheme My \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

Single test: append `-only-testing:MyTests/<Suite>/<test>`.

---

## File structure

| File | Responsibility |
|---|---|
| `My/Features/CreatePersona/CreatePersonaAccess.swift` | Pure `resolveCreatePersonaAccess(...)` gate decision + `CreatePersonaAccess` enum. |
| `My/Services/PersonaCreationLedger.swift` | Firestore reader for `users/{uid}.personasCreated` + the local `didConsumeFreeCreate` flag keys/helpers. |
| `My/Persistence/ChatQuotaLedger.swift` | Persistent carry-forward of consumed free user-messages (protocol + UserDefaults impl). |
| `My/Features/Onboarding/OnboardingViewModel.swift` | Add `cancelActiveCreate()` + store the active callable task + cancel guard in `consume`. |
| `My/Features/Onboarding/OnboardingStep.swift`* | Renumber `progressIndex`/`totalProgressSteps` for the Flow-B-only questionnaire (no age-gate/palette). *(Enum lives in `OnboardingViewModel.swift`.)* |
| `My/Features/Onboarding/GeneratingView.swift` | Add optional `onCancel` + "~2 min" expectation copy. |
| `My/Features/CreatePersona/CreateStep.swift` | `CreateStep` enum (questionnaire subset + generating). |
| `My/Features/CreatePersona/CreateWarningView.swift` | Replacement-warning screen (flow root, fresh mode). |
| `My/Features/CreatePersona/CreatePersonaFlow.swift` | The `fullScreenCover` flow container; owns the `OnboardingViewModel`; fresh + recover modes; success → fresh-start replace; cancel → teardown. |
| `My/Features/Chat/ChatViewModel.swift` | Base `isOverFreeQuota` on carried + thread count. |
| `My/Features/Chat/ChatView.swift` | Host the create `fullScreenCover` (fresh + recover); thread `onCreatePersona` into Settings; recover detection. |
| `My/Features/Settings/SettingsSheet.swift` | "Create your own" row + gating + paywall, replace the old footer copy. |

Tests: `MyTests/CreatePersonaAccessTests.swift`, `MyTests/ChatQuotaLedgerTests.swift`, `MyTests/OnboardingViewModelCancelTests.swift`, additions to chat-quota coverage.

---

## Task 1: `CreatePersonaAccess` gate decision (TDD)

**Files:**
- Create: `My/Features/CreatePersona/CreatePersonaAccess.swift`
- Test: `MyTests/CreatePersonaAccessTests.swift`

The whole gating policy as one pure, exhaustively-tested function. First custom create is free (even for non-subscribers); after that, subscribers proceed and everyone else hits the paywall.

- [ ] **Step 1: Write the failing test**

```swift
import Testing
@testable import My

struct CreatePersonaAccessTests {
    @Test func firstCreateIsFreeForNonSubscriber() {
        let access = resolveCreatePersonaAccess(
            personasCreated: 0, didConsumeFreeCreateLocally: false, isSubscribed: false
        )
        #expect(access == .freeAllowed)
    }

    @Test func firstCreateIsFreeEvenForSubscriber() {
        let access = resolveCreatePersonaAccess(
            personasCreated: 0, didConsumeFreeCreateLocally: false, isSubscribed: true
        )
        #expect(access == .freeAllowed)
    }

    @Test func afterFreeNonSubscriberHitsPaywall() {
        let access = resolveCreatePersonaAccess(
            personasCreated: 1, didConsumeFreeCreateLocally: false, isSubscribed: false
        )
        #expect(access == .paywall)
    }

    @Test func afterFreeSubscriberProceeds() {
        let access = resolveCreatePersonaAccess(
            personasCreated: 1, didConsumeFreeCreateLocally: false, isSubscribed: true
        )
        #expect(access == .premiumAllowed)
    }

    @Test func localFlagConsumesFreeWhenServerCounterUnavailable() {
        // Reinstall lost the server counter read (defaulted to 0) but the
        // device already used its free create — the local flag still gates.
        let access = resolveCreatePersonaAccess(
            personasCreated: 0, didConsumeFreeCreateLocally: true, isSubscribed: false
        )
        #expect(access == .paywall)
    }

    @Test func localFlagSubscriberProceeds() {
        let access = resolveCreatePersonaAccess(
            personasCreated: 0, didConsumeFreeCreateLocally: true, isSubscribed: true
        )
        #expect(access == .premiumAllowed)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `xcodebuild ... test -only-testing:MyTests/CreatePersonaAccessTests`
Expected: FAIL — `Cannot find 'resolveCreatePersonaAccess' / 'CreatePersonaAccess' in scope`.

- [ ] **Step 3: Write the gate**

```swift
import Foundation

/// Outcome of the "Create your own" gating decision.
enum CreatePersonaAccess: Equatable {
    /// First custom create — always free, even for non-subscribers.
    case freeAllowed
    /// Free create already consumed, but the user is subscribed.
    case premiumAllowed
    /// Free create already consumed and not subscribed — show the paywall.
    case paywall
}

/// Pure gating policy for Flow B (create-your-own).
///
/// - `personasCreated`: the authoritative lifetime counter at
///   `users/{uid}.personasCreated` (bumped by `onboardCreatePersona`, *not* by
///   `selectPresetPersona`; survives data-delete). Read from Firestore.
/// - `didConsumeFreeCreateLocally`: a device-local fallback flag, set after a
///   successful create. Covers the offline / pre-read window and a server-read
///   failure without granting an extra free create.
/// - `isSubscribed`: current StoreKit entitlement.
///
/// The free create is granted only when *neither* signal says it's been used.
func resolveCreatePersonaAccess(
    personasCreated: Int,
    didConsumeFreeCreateLocally: Bool,
    isSubscribed: Bool
) -> CreatePersonaAccess {
    let hasConsumedFree = personasCreated >= 1 || didConsumeFreeCreateLocally
    if !hasConsumedFree { return .freeAllowed }
    return isSubscribed ? .premiumAllowed : .paywall
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `xcodebuild ... test -only-testing:MyTests/CreatePersonaAccessTests`
Expected: PASS — all 6 tests green.

- [ ] **Step 5: Commit**

```bash
git add My/Features/CreatePersona/CreatePersonaAccess.swift MyTests/CreatePersonaAccessTests.swift
git commit -m "feat(create): CreatePersonaAccess gating policy"
```

---

## Task 2: `PersonaCreationLedger` (server read + local flag)

**Files:**
- Create: `My/Services/PersonaCreationLedger.swift`

> Thin Firestore read of the lifetime counter plus the local free-create flag's
> canonical key + accessors. Kept out of `CreatePersonaAccess` so that file stays
> a pure, Firebase-free decision. No unit test — it's glue over `getDocument()`
> and `UserDefaults`; exercised in Task 9's manual run.

- [ ] **Step 1: Write the reader + flag helpers**

```swift
import Foundation
import PersonalFirebase

/// Reads the lifetime `personasCreated` counter and owns the local
/// "free create consumed" fallback flag used by `resolveCreatePersonaAccess`.
enum PersonaCreationLedger {
    private static let didConsumeFreeCreateKey = "createPersona.didConsumeFreeCreate.v1"

    /// Authoritative lifetime count from `users/{uid}`. Absent field → 0.
    static func personasCreated(uid: String) async throws -> Int {
        let snapshot = try await Firestore.firestore()
            .document("users/\(uid)")
            .getDocument()
        return FirestoreCoercion.int(snapshot.data()?["personasCreated"]) ?? 0
    }

    /// Device-local fallback signal that a free create was already used.
    static var didConsumeFreeCreate: Bool {
        UserDefaults.standard.bool(forKey: didConsumeFreeCreateKey)
    }

    /// Set once a Flow-B create succeeds. Idempotent.
    static func markFreeCreateConsumed() {
        UserDefaults.standard.set(true, forKey: didConsumeFreeCreateKey)
    }
}
```

> `FirestoreCoercion.int(_:)` is the same helper `PersonaJobObserver` uses to read
> numeric Firestore fields — confirm its name during implementation and match it.

- [ ] **Step 2: Build**

Run: `xcodebuild -project My.xcodeproj -scheme My -destination 'generic/platform=iOS Simulator' build`
Expected: build succeeds.

- [ ] **Step 3: Commit**

```bash
git add My/Services/PersonaCreationLedger.swift
git commit -m "feat(create): PersonaCreationLedger (server counter + local flag)"
```

---

## Task 3: `ChatQuotaLedger` carry-forward (TDD)

**Files:**
- Create: `My/Persistence/ChatQuotaLedger.swift`
- Test: `MyTests/ChatQuotaLedgerTests.swift`

The free-message quota is computed from `userMessageCount`. Flow B clears the chat thread on a fresh start, which would otherwise reset that count to 0 and hand out a fresh batch of free messages ("farming"). This ledger persists the count of cleared user messages so the quota is lifetime, not per-thread.

- [ ] **Step 1: Write the failing test**

```swift
import Testing
@testable import My

struct ChatQuotaLedgerTests {
    @Test func carryAccumulates() {
        let ledger = InMemoryChatQuotaLedger()
        #expect(ledger.carriedUserMessageCount == 0)
        ledger.carry(4)
        ledger.carry(3)
        #expect(ledger.carriedUserMessageCount == 7)
    }

    @Test func carryIgnoresNegative() {
        let ledger = InMemoryChatQuotaLedger()
        ledger.carry(-5)
        #expect(ledger.carriedUserMessageCount == 0)
    }
}

/// Test double mirroring the UserDefaults impl without touching disk.
final class InMemoryChatQuotaLedger: ChatQuotaLedger, @unchecked Sendable {
    private var value = 0
    var carriedUserMessageCount: Int { value }
    func carry(_ count: Int) { value += max(0, count) }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `xcodebuild ... test -only-testing:MyTests/ChatQuotaLedgerTests`
Expected: FAIL — `Cannot find 'ChatQuotaLedger' in scope`.

- [ ] **Step 3: Write the ledger**

```swift
import Foundation

/// Persists how many *user* messages have been "consumed" toward the free
/// quota beyond what currently lives in the chat thread. Flow B's fresh-start
/// clears the thread but carries its user-message count here, so re-creating a
/// persona never resets the free-message allowance.
protocol ChatQuotaLedger: Sendable {
    var carriedUserMessageCount: Int { get }
    func carry(_ count: Int)
}

/// UserDefaults-backed production impl.
struct UserDefaultsChatQuotaLedger: ChatQuotaLedger {
    private let key = "chatQuota.carriedUserMessages.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var carriedUserMessageCount: Int { defaults.integer(forKey: key) }

    func carry(_ count: Int) {
        defaults.set(carriedUserMessageCount + max(0, count), forKey: key)
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `xcodebuild ... test -only-testing:MyTests/ChatQuotaLedgerTests`
Expected: PASS — both tests green.

- [ ] **Step 5: Commit**

```bash
git add My/Persistence/ChatQuotaLedger.swift MyTests/ChatQuotaLedgerTests.swift
git commit -m "feat(create): ChatQuotaLedger carry-forward for free quota"
```

---

## Task 4: Base `isOverFreeQuota` on carried + thread count (TDD)

**Files:**
- Modify: `My/Features/Chat/ChatViewModel.swift`
- Test: `MyTests/ChatQuotaLedgerTests.swift` (add a suite, or a new file `MyTests/ChatViewModelQuotaTests.swift`)

`ChatViewModel.userMessageCount` currently counts only the in-thread user messages. Add a `ChatQuotaLedger` dependency (defaulted so existing call sites are unaffected) and include the carried count.

- [ ] **Step 1: Read the current quota code**

In `My/Features/Chat/ChatViewModel.swift` the relevant block is:

```swift
    static let freeMessageQuota = 10

    var userMessageCount: Int {
        chat.messages.lazy.filter { $0.role == .user }.count
    }

    var isOverFreeQuota: Bool {
        userMessageCount >= Self.freeMessageQuota
    }
```

- [ ] **Step 2: Add the ledger dependency**

Add a stored property and an init parameter (default keeps every existing call site working). Find the existing `init(...)` of `ChatViewModel` and add the parameter + assignment:

```swift
    private let quotaLedger: ChatQuotaLedger

    init(
        // ...existing parameters unchanged...
        quotaLedger: ChatQuotaLedger = UserDefaultsChatQuotaLedger()
    ) {
        // ...existing assignments unchanged...
        self.quotaLedger = quotaLedger
    }
```

> The `#if DEBUG init(previewViewModel:)` path constructs the VM elsewhere — leave
> it; the defaulted parameter means no preview/test call site needs editing unless
> it wants to inject a fake ledger.

- [ ] **Step 3: Include the carried count**

```swift
    var userMessageCount: Int {
        quotaLedger.carriedUserMessageCount
            + chat.messages.lazy.filter { $0.role == .user }.count
    }
```

(`isOverFreeQuota` is unchanged — it already reads `userMessageCount`.)

- [ ] **Step 4: Write the failing test**

Create `MyTests/ChatViewModelQuotaTests.swift`. Construct a `ChatViewModel` with an injected `InMemoryChatQuotaLedger` and a chat repo seeded with user messages, and assert the carry adds in. Match the real `ChatViewModel.init` signature found in Step 2 (fill the other dependencies as the existing tests/factories do — search `MyTests` for an existing `ChatViewModel(` construction to mirror).

```swift
import Foundation
import Testing
@testable import My

@MainActor
struct ChatViewModelQuotaTests {
    @Test func carriedCountCountsTowardFreeQuota() async {
        let container = ChatStore.makeInMemoryContainer()
        let chat = ChatRepository(
            store: ChatStore(container: container),
            streamer: MockChatBackend(),
            memories: MemoryRepository(/* mirror existing test construction */),
            personaSelfFacts: PersonaSelfFactRepository(/* mirror */)
        )
        chat.setForPreview([
            ChatMessage(role: .user, text: "1"),
            ChatMessage(role: .user, text: "2"),
        ])
        let ledger = InMemoryChatQuotaLedger()
        ledger.carry(8)

        let vm = ChatViewModel(
            chat: chat,
            // ...other dependencies mirrored from the real init...
            quotaLedger: ledger
        )

        #expect(vm.userMessageCount == 10)
        #expect(vm.isOverFreeQuota == true)
    }
}
```

> If wiring a full `ChatViewModel` in a unit test is heavy (many dependencies),
> prefer reusing an existing `ChatViewModel` test factory in `MyTests` if one
> exists. If none exists and construction is impractical, drop this VM-level test
> and rely on `ChatQuotaLedgerTests` (Task 3) for the carry math plus Task 9's
> manual quota check — note the omission in the commit message. Do **not** leave a
> non-compiling test in the suite.

- [ ] **Step 5: Run the test**

Run: `xcodebuild ... test -only-testing:MyTests/ChatViewModelQuotaTests`
Expected: PASS (or, if dropped per the note, run the Task 3 suite green and skip).

- [ ] **Step 6: Build the full app**

Run: `xcodebuild -project My.xcodeproj -scheme My -destination 'generic/platform=iOS Simulator' build`
Expected: build succeeds.

- [ ] **Step 7: Commit**

```bash
git add My/Features/Chat/ChatViewModel.swift MyTests/ChatViewModelQuotaTests.swift
git commit -m "feat(create): free quota counts carried-forward user messages"
```

---

## Task 5: `OnboardingViewModel.cancelActiveCreate()` (TDD)

**Files:**
- Modify: `My/Features/Onboarding/OnboardingViewModel.swift`
- Test: `MyTests/OnboardingViewModelCancelTests.swift`

Flow B's `GeneratingView` needs a cancel that tears down the in-flight job, clears the pending-job record, and leaves the **current** persona untouched (no save, no `.failed`).

- [ ] **Step 1: Write the failing test**

```swift
import Foundation
import Testing
@testable import My

@MainActor
struct OnboardingViewModelCancelTests {
    private static func makeViewModel(
        observer: PersonaJobObserving
    ) -> (OnboardingViewModel, PersonaRepository, PendingPersonaJobStore) {
        let container = ChatStore.makeInMemoryContainer()
        let repo = PersonaRepository(store: PersonaStore(container: container))
        let pendingStore = PendingPersonaJobStore(container: container)
        let vm = OnboardingViewModel(
            personaService: PersonaService(backend: MockPersonaBackend()),
            personaRepository: repo,
            pendingJobStore: pendingStore,
            observerFactory: { observer }
        )
        vm.input.displayName = "Mira"
        vm.input.relationship = .friend
        vm.input.age = 28
        vm.input.gender = .woman
        vm.input.personalityTraits = ["warm"]
        vm.input.interests = ["coffee"]
        vm.input.textingStyle = .casual
        vm.input.textingFrequency = .medium
        vm.input.appearancePrompt = "warm smile, brown hair, candid"
        return (vm, repo, pendingStore)
    }

    @Test func cancelMidCreateIsNonDestructive() async throws {
        let observer = FakeJobObserver()   // from OnboardingViewModelGenerateTests
        let (vm, repo, pendingStore) = Self.makeViewModel(observer: observer)

        let task = Task { await vm.generate(uid: "user-1") }
        try await Task.sleep(for: .milliseconds(50))
        observer.emit(.running)
        try await Task.sleep(for: .milliseconds(20))
        #expect(vm.generationPhase == .generating)
        #expect(try pendingStore.current() != nil)

        vm.cancelActiveCreate()
        await task.value

        #expect(vm.generationPhase == .idle)
        #expect(repo.persona == nil)             // current persona untouched (none here)
        #expect(try pendingStore.current() == nil)  // pending job cleared
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `xcodebuild ... test -only-testing:MyTests/OnboardingViewModelCancelTests`
Expected: FAIL — `Value of type 'OnboardingViewModel' has no member 'cancelActiveCreate'`.

- [ ] **Step 3: Add cancel state + method, and guard `consume`**

In `OnboardingViewModel`, add two stored properties next to `activeObserver`:

```swift
    private var activeObserver: PersonaJobObserving?
    private var activeCreateTask: Task<Void, Error>?
    private var createCancelled = false
```

In `generate(uid:)`, reset the cancel flag at the top and retain the callable task. Change the body so it reads:

```swift
    func generate(uid: String) async {
        guard generationPhase != .complete else { return }
        createCancelled = false
        generationPhase = .generating

        let snapshot = input.snapshot
        do {
            try pendingJobStore.markPending(.create, inputSnapshot: snapshot)
        } catch {
            Log.onboarding.error("Pending job persist failed: \(error.localizedDescription, privacy: .public)")
        }

        let observer = observerFactory()
        activeObserver = observer
        let stream = observer.observe(uid: uid, expectedKind: .create, mode: .freshStart)

        let callableTask = Task<Void, Error> { [personaService] in
            _ = try await personaService.onboardCreatePersona(snapshot, uid: uid)
        }
        activeCreateTask = callableTask

        await consume(stream: stream, callableTask: callableTask, expectedKind: .create)
    }
```

Add the cancel method (place it after `retry(uid:)`):

```swift
    /// User-initiated cancel of an in-flight Flow-B create. Tears down the
    /// listener + client wait and clears the pending-job record. Deliberately
    /// non-destructive: it does NOT save a persona and does NOT surface a
    /// failure — the current persona/chat stay exactly as they were.
    ///
    /// The server-side `onboardCreatePersona` may still finish and overwrite the
    /// Firestore `persona/main` ledger, but the app is local-first (no listener
    /// reads that doc back), so the on-device persona is unaffected.
    func cancelActiveCreate() {
        createCancelled = true
        activeObserver?.detach()
        activeCreateTask?.cancel()
        clearPendingSafely()
        generationPhase = .idle
        generatedPersona = nil
        activeObserver = nil
        activeCreateTask = nil
    }
```

In `consume(...)`, guard the trailing "callable failed" branch so a cancel-induced `CancellationError` doesn't flip the phase to `.failed`:

```swift
        if !resolved, !createCancelled,
           case .failure(let error) = await callableTask.result {
            generationPhase = .failed(error.localizedDescription)
            clearPendingSafely()
        }

        activeObserver = nil
        activeCreateTask = nil
```

(The `.readyAfterCreate` / `.failed` / loop body are unchanged. `cancelActiveCreate()` finishes the observer's stream via `detach()`, so the `for await` loop exits with `resolved == false`; the guard then prevents the cancelled callable from being reported as a failure.)

- [ ] **Step 4: Run the test to verify it passes**

Run: `xcodebuild ... test -only-testing:MyTests/OnboardingViewModelCancelTests`
Expected: PASS.

- [ ] **Step 5: Re-run the existing generate suite (no regression)**

Run: `xcodebuild ... test -only-testing:MyTests/OnboardingViewModelGenerateTests`
Expected: PASS — all existing generate/recovery tests still green.

- [ ] **Step 6: Commit**

```bash
git add My/Features/Onboarding/OnboardingViewModel.swift MyTests/OnboardingViewModelCancelTests.swift
git commit -m "feat(create): cancelActiveCreate (non-destructive cancel)"
```

---

## Task 6: Renumber `OnboardingStep` for the Flow-B questionnaire (TDD)

**Files:**
- Modify: `My/Features/Onboarding/OnboardingViewModel.swift` (the `OnboardingStep` extension)
- Test: `MyTests/OnboardingStepProgressTests.swift`

After Plan 2 the questionnaire step views (`PersonaNameView`…`PersonaReviewView`) are reachable **only** from Flow B, which has no age-gate and no palette step. Renumber `progressIndex` so the progress header reads 1…8 across the eight questionnaire steps, and set `totalProgressSteps = 8`. The views need no change — each already calls `OnboardingScreen(step: OnboardingStep.X.progressIndex)` and (post-Plan-2) `OnboardingScreen.totalSteps` defaults to `OnboardingStep.totalProgressSteps`.

> Plan 2 changed `OnboardingScreen` to accept `totalSteps` defaulting to
> `OnboardingStep.totalProgressSteps` and `FirstRunFlow` passes its own
> `FirstRunStep.totalProgressSteps`. Changing `OnboardingStep.totalProgressSteps`
> here therefore only affects the questionnaire views (correct) and not Flow A.

- [ ] **Step 1: Write the failing test**

```swift
import Testing
@testable import My

struct OnboardingStepProgressTests {
    @Test func questionnaireStepsAreNumberedOneThroughEight() {
        #expect(OnboardingStep.totalProgressSteps == 8)
        #expect(OnboardingStep.name.progressIndex == 1)
        #expect(OnboardingStep.relationship.progressIndex == 2)
        #expect(OnboardingStep.personality.progressIndex == 3)
        #expect(OnboardingStep.interests.progressIndex == 4)
        #expect(OnboardingStep.notes.progressIndex == 5)
        #expect(OnboardingStep.style.progressIndex == 6)
        #expect(OnboardingStep.appearance.progressIndex == 7)
        #expect(OnboardingStep.review.progressIndex == 8)
    }

    @Test func nonQuestionnaireStepsHaveNoProgress() {
        #expect(OnboardingStep.ageGate.progressIndex == 0)
        #expect(OnboardingStep.palette.progressIndex == 0)
        #expect(OnboardingStep.generating.progressIndex == 0)
        #expect(OnboardingStep.done.progressIndex == 0)
        #expect(OnboardingStep.notify.progressIndex == 0)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `xcodebuild ... test -only-testing:MyTests/OnboardingStepProgressTests`
Expected: FAIL — old numbering (`name == 2`, `totalProgressSteps == 10`).

- [ ] **Step 3: Renumber the extension**

Replace the `extension OnboardingStep { ... }` in `OnboardingViewModel.swift` with:

```swift
extension OnboardingStep {
    /// The eight questionnaire steps shown in Flow B (create-your-own). Age-gate
    /// and palette are Flow-A/app-level and are not part of this header.
    static let totalProgressSteps: Int = 8

    var progressIndex: Int {
        switch self {
        case .name: return 1
        case .relationship: return 2
        case .personality: return 3
        case .interests: return 4
        case .notes: return 5
        case .style: return 6
        case .appearance: return 7
        case .review: return 8
        case .ageGate, .palette, .generating, .done, .notify: return 0
        }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `xcodebuild ... test -only-testing:MyTests/OnboardingStepProgressTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add My/Features/Onboarding/OnboardingViewModel.swift MyTests/OnboardingStepProgressTests.swift
git commit -m "refactor(create): renumber questionnaire steps 1-8 for Flow B"
```

---

## Task 7: `GeneratingView` cancel affordance + "~2 min" expectation

**Files:**
- Modify: `My/Features/Onboarding/GeneratingView.swift`

Add an optional `onCancel`. When present (Flow B), show a "~2 minutes" expectation line and a "Cancel" button while generating. When `nil` (the recovery `OnboardingFlow` path), the view is unchanged.

- [ ] **Step 1: Add the parameter**

Change the stored properties + init:

```swift
struct GeneratingView: View {
    @Environment(OnboardingViewModel.self) private var vm
    @Environment(AuthService.self) private var auth
    @Environment(Palette.self) private var palette
    @Environment(PushService.self) private var push
    let attachExistingJob: Bool
    let onComplete: () -> Void
    let onRetry: () -> Void
    let onCancel: (() -> Void)?

    @State private var isRequestingPush = false

    init(
        attachExistingJob: Bool = false,
        onComplete: @escaping () -> Void,
        onRetry: @escaping () -> Void,
        onCancel: (() -> Void)? = nil
    ) {
        self.attachExistingJob = attachExistingJob
        self.onComplete = onComplete
        self.onRetry = onRetry
        self.onCancel = onCancel
    }
```

(The defaulted `onCancel: nil` means the existing `OnboardingFlow` call site — `GeneratingView(attachExistingJob:onComplete:onRetry:)` — keeps compiling unchanged.)

- [ ] **Step 2: Show the expectation copy + cancel button**

In `body`, inside the bottom area, add the expectation line and a cancel control gated on `showCancelControls`. Insert this block **after** the push opt-in / confirmation block and **before** the `if case .failed` block:

```swift
                if showCancelControls {
                    VStack(spacing: 14) {
                        Text("This usually takes about 2 minutes. You can keep waiting or cancel.")
                            .font(.footnote)
                            .foregroundStyle(Theme.Ink.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        Button {
                            HapticFeedback.tap(.light)
                            onCancel?()
                        } label: {
                            Text("Cancel")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.Ink.textSecondary)
                                .padding(.vertical, 10)
                                .padding(.horizontal, 28)
                                .background(Theme.Ink.card, in: Capsule())
                        }
                    }
                    .padding(.bottom, 24)
                    .transition(.opacity)
                }
```

Add the computed gate near the other `should…` computed properties:

```swift
    private var showCancelControls: Bool {
        guard onCancel != nil else { return false }
        switch vm.generationPhase {
        case .idle, .generating: return true
        case .complete, .failed: return false
        }
    }
```

- [ ] **Step 3: Build**

Run: `xcodebuild -project My.xcodeproj -scheme My -destination 'generic/platform=iOS Simulator' build`
Expected: build succeeds. Confirm `HapticFeedback.tap(.light)` matches the signature used elsewhere (e.g. `NotifyView`); if `tap` takes no argument, use `HapticFeedback.tap()`.

- [ ] **Step 4: Commit**

```bash
git add My/Features/Onboarding/GeneratingView.swift
git commit -m "feat(create): GeneratingView cancel affordance + 2-min expectation"
```

---

## Task 8: `CreateStep`, `CreateWarningView`, and `CreatePersonaFlow`

**Files:**
- Create: `My/Features/CreatePersona/CreateStep.swift`
- Create: `My/Features/CreatePersona/CreateWarningView.swift`
- Create: `My/Features/CreatePersona/CreatePersonaFlow.swift`

The flow container is presented as a `fullScreenCover` over chat. It owns its own `OnboardingViewModel` (like `OnboardingFlow` does), drives a `CreateStep` path, reuses the questionnaire views + `GeneratingView`, and on success performs the fresh-start replace.

- [ ] **Step 1: `CreateStep`**

```swift
import Foundation

/// The Flow-B (create-your-own) steps. A subset of the questionnaire — no
/// age-gate, palette, done, or notify (those are Flow A / app-level). The
/// reveal is `GeneratingView`'s own "Ready." state; success dismisses the flow.
enum CreateStep: Hashable {
    case name
    case relationship
    case personality
    case interests
    case notes
    case style
    case appearance
    case review
    case generating
}
```

- [ ] **Step 2: `CreateWarningView`** (the flow root in `.fresh` mode)

```swift
import SwiftUI

/// Destructive-action warning shown before the questionnaire. Creating a new
/// persona permanently replaces the current one and clears the conversation.
struct CreateWarningView: View {
    @Environment(Palette.self) private var palette
    let currentPersonaName: String
    let onContinue: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer()
                ZStack {
                    Circle()
                        .fill(palette.accent.opacity(0.18))
                        .frame(width: 120, height: 120)
                    Image(systemName: "person.crop.circle.badge.plus")
                        .font(.system(size: 48, weight: .semibold))
                        .foregroundStyle(palette.accent)
                }
                VStack(spacing: 14) {
                    Text("Create someone new")
                        .font(Theme.Typography.serif(size: 30, weight: .medium))
                        .foregroundStyle(Theme.Ink.textPrimary)
                        .multilineTextAlignment(.center)
                    Text("This permanently replaces \(currentPersonaName) and clears your conversation with them. It can't be undone.")
                        .font(.callout)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                        .padding(.horizontal, 24)
                    Text("Creating takes about 2 minutes once you've answered a few questions.")
                        .font(.footnote)
                        .foregroundStyle(Theme.Ink.textTertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .padding(.top, 4)
                }
                .padding(.top, 32)
                Spacer()
                VStack(spacing: 12) {
                    PrimaryButton(title: "Create new") {
                        HapticFeedback.tap()
                        onContinue()
                    }
                    Button {
                        HapticFeedback.tap(.light)
                        onCancel()
                    } label: {
                        Text("Keep \(currentPersonaName)")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.Ink.textSecondary)
                            .padding(.vertical, 8)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
        }
    }
}
```

- [ ] **Step 3: `CreatePersonaFlow`**

```swift
import SwiftUI

/// Flow B — create-your-own, presented as a `fullScreenCover` over chat.
///
/// - `.fresh`: warning → questionnaire → generating. On success, replaces the
///   current persona and starts a fresh conversation.
/// - `.recover`: a kill mid-create resumed over chat (the old persona still
///   exists, so this is reached from `ChatView`, not the onboarding route). The
///   path starts at `.generating` in attach-existing mode.
struct CreatePersonaFlow: View {
    enum Mode: Equatable { case fresh, recover }

    let mode: Mode
    let onDismiss: () -> Void

    @Environment(PersonaRepository.self) private var personaRepository
    @Environment(ChatRepository.self) private var chat
    @Environment(MemoryRepository.self) private var memories
    @Environment(PersonaSelfFactRepository.self) private var personaSelfFacts

    @State private var vm: OnboardingViewModel
    @State private var path: [CreateStep]

    init(
        mode: Mode,
        personaService: PersonaService,
        personaRepository: PersonaRepository,
        pendingJobStore: PendingPersonaJobStore,
        onDismiss: @escaping () -> Void
    ) {
        self.mode = mode
        self.onDismiss = onDismiss
        _vm = State(initialValue: OnboardingViewModel(
            personaService: personaService,
            personaRepository: personaRepository,
            pendingJobStore: pendingJobStore
        ))
        _path = State(initialValue: mode == .recover ? [.generating] : [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            root
                .navigationDestination(for: CreateStep.self) { step in
                    destination(for: step)
                }
        }
        .environment(vm)
        .interactiveDismissDisabled()
    }

    @ViewBuilder
    private var root: some View {
        if mode == .recover {
            // Covered immediately by the pushed `.generating` destination.
            Theme.Ink.surface.ignoresSafeArea()
                .toolbar(.hidden, for: .navigationBar)
        } else {
            CreateWarningView(
                currentPersonaName: personaRepository.persona?.displayName ?? "your current persona",
                onContinue: { path.append(.name) },
                onCancel: { onDismiss() }
            )
        }
    }

    @ViewBuilder
    private func destination(for step: CreateStep) -> some View {
        switch step {
        case .name:
            PersonaNameView { path.append(.relationship) }
        case .relationship:
            PersonaRelationshipView { path.append(.personality) }
        case .personality:
            PersonaPersonalityView { path.append(.interests) }
        case .interests:
            PersonaInterestsView { path.append(.notes) }
        case .notes:
            PersonaNotesView { path.append(.style) }
        case .style:
            PersonaStyleView { path.append(.appearance) }
        case .appearance:
            PersonaAppearanceView { path.append(.review) }
        case .review:
            PersonaReviewView { path.append(.generating) }
        case .generating:
            GeneratingView(
                attachExistingJob: mode == .recover,
                onComplete: { finishSuccess() },
                onRetry: {},
                onCancel: { cancel() }
            )
        }
    }

    /// The VM's success path already saved + hydrated the new persona. Now make
    /// it a fresh start: carry the consumed free-message count forward so a new
    /// persona never grants another free batch, then wipe the old thread,
    /// memories, and self-facts, mark the free create as consumed, and dismiss.
    private func finishSuccess() {
        let userCount = chat.messages.lazy.filter { $0.role == .user }.count
        UserDefaultsChatQuotaLedger().carry(userCount)
        chat.deleteAllLocalMessages()
        memories.resetForDelete()
        personaSelfFacts.resetForDelete()
        PersonaCreationLedger.markFreeCreateConsumed()
        onDismiss()
    }

    private func cancel() {
        vm.cancelActiveCreate()
        onDismiss()
    }
}
```

> Verify the questionnaire view initializers take a single trailing `onNext: () -> Void`
> closure (as `PersonaNameView` does). If any (e.g. `PersonaStyleView`,
> `PersonaAppearanceView`, `PersonaReviewView`) use a different label, match it.
> `MemoryRepository.resetForDelete()` and `PersonaSelfFactRepository.resetForDelete()`
> are the same methods `DeleteDataView` calls — confirm the names.

- [ ] **Step 4: Build**

Run: `xcodebuild -project My.xcodeproj -scheme My -destination 'generic/platform=iOS Simulator' build`
Expected: build succeeds.

- [ ] **Step 5: Commit**

```bash
git add My/Features/CreatePersona/CreateStep.swift My/Features/CreatePersona/CreateWarningView.swift My/Features/CreatePersona/CreatePersonaFlow.swift
git commit -m "feat(create): CreatePersonaFlow (warning -> questionnaire -> generating)"
```

---

## Task 9: Settings entry + gating, and host the flow over chat

**Files:**
- Modify: `My/Features/Settings/SettingsSheet.swift`
- Modify: `My/Features/Chat/ChatView.swift`

Wire the user-facing entry point: a "Create your own" row in Settings that gates on access, then either shows the paywall or asks the parent (ChatView) to present `CreatePersonaFlow`. ChatView hosts the `fullScreenCover` (both fresh and kill-recovery).

- [ ] **Step 1: Add the create entry + gating to `SettingsSheet`**

Add an `onCreatePersona` callback (defaulted for previews), `AuthService` from the environment, and local gating state:

```swift
struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PersonaRepository.self) private var personaRepo
    @Environment(Palette.self) private var palette
    @Environment(StoreKitService.self) private var storeKit
    @Environment(AuthService.self) private var auth

    var onCreatePersona: () -> Void = {}

    @State private var showPaywall = false
    @State private var isCheckingAccess = false
```

In the main `Section` (e.g. directly above the `Premium` button), add the row:

```swift
                        Button {
                            Task { await handleCreateTapped() }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "person.crop.circle.badge.plus")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(palette.accent)
                                    .frame(width: 24)
                                Text("Create your own")
                                    .foregroundStyle(Theme.Ink.textPrimary)
                                Spacer()
                                if isCheckingAccess {
                                    ProgressView().tint(Theme.Ink.textTertiary)
                                } else {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Theme.Ink.textTertiary)
                                }
                            }
                        }
                        .disabled(isCheckingAccess)
                        .listRowBackground(Theme.Ink.card)
```

Add the gating handler as a method on the view:

```swift
    private func handleCreateTapped() async {
        guard !isCheckingAccess else { return }
        isCheckingAccess = true
        defer { isCheckingAccess = false }

        let uid = auth.currentUid
        let serverCount: Int
        if let uid {
            serverCount = (try? await PersonaCreationLedger.personasCreated(uid: uid)) ?? 0
        } else {
            serverCount = 0
        }

        let access = resolveCreatePersonaAccess(
            personasCreated: serverCount,
            didConsumeFreeCreateLocally: PersonaCreationLedger.didConsumeFreeCreate,
            isSubscribed: storeKit.isSubscribed
        )

        switch access {
        case .freeAllowed, .premiumAllowed:
            dismiss()
            onCreatePersona()
        case .paywall:
            showPaywall = true
        }
    }
```

- [ ] **Step 2: Replace the now-obsolete footer copy**

The bottom `Section`'s footer currently says *"My supports one person at a time. To create someone new, tap Delete all data and start over."* — that path is replaced by the new row. Change it to:

```swift
                    } footer: {
                        Text("Creating someone new replaces your current persona and clears your conversation with them.")
                            .font(.footnote)
                            .foregroundStyle(Theme.Ink.textSecondary)
                    }
```

Update the three `#Preview`s to pass nothing new (the `onCreatePersona` default `{}` covers them) — they already construct `SettingsSheet()` and keep working.

- [ ] **Step 3: Host `CreatePersonaFlow` in `ChatView`**

Add the presentation state + dependencies. At the top of `ChatView` add:

```swift
    @Environment(PersonaService.self) private var personaService
    @Environment(PendingPersonaJobStore.self) private var pendingJobStore
    @Environment(ChatRepository.self) private var chatRepo
    @Environment(MemoryRepository.self) private var memoriesRepo
    @Environment(PersonaSelfFactRepository.self) private var personaSelfFactsRepo

    @State private var createFlow: CreateFlowPresentation?
```

> `personaService`, `pendingJobStore`, `chat`, `memories`, `personaSelfFacts` are
> all injected into the environment in `MyApp.rootHost` — no `init`/`RootHost`
> change is needed. (`ChatView` already reads `personaRepo` from the environment.)
> The repo `@Environment` handles here exist so `CreatePersonaFlow`'s `@Environment`
> lookups resolve; they don't replace the `init`-provided `vm` dependencies.

Add the presentation enum at file scope (bottom of `ChatView.swift` or its own small file):

```swift
enum CreateFlowPresentation: Identifiable {
    case fresh
    case recover
    var id: String {
        switch self {
        case .fresh: return "fresh"
        case .recover: return "recover"
        }
    }
    var mode: CreatePersonaFlow.Mode {
        switch self {
        case .fresh: return .fresh
        case .recover: return .recover
        }
    }
}
```

Change the Settings sheet to pass the callback, and add the create `fullScreenCover`. Update the `.sheet(isPresented: $showSettings)` block:

```swift
                .sheet(isPresented: $showSettings) {
                    SettingsSheet(onCreatePersona: { createFlow = .fresh })
                }
```

Add a `fullScreenCover` alongside the existing paywall one (after the `.fullScreenCover(isPresented: Bindable(vm).showPaywall)`):

```swift
        .fullScreenCover(item: $createFlow) { presentation in
            CreatePersonaFlow(
                mode: presentation.mode,
                personaService: personaService,
                personaRepository: personaRepo,
                pendingJobStore: pendingJobStore,
                onDismiss: { createFlow = nil }
            )
        }
```

- [ ] **Step 4: Recover a kill-mid-create over chat**

Extend the existing root `.task` so that, when a persona already exists and a pending `.create` job is recorded, the flow resumes over chat:

```swift
        .task {
            await vm.bootstrap()
            if createFlow == nil,
               personaRepo.persona != nil,
               let pending = try? pendingJobStore.current(),
               pending.kind == .create {
                createFlow = .recover
            }
        }
```

> This complements `RootHost`'s existing recovery, which only fires when
> `persona == nil` (legacy / pre-update mid-create). In the new design the old
> persona is preserved during Flow B, so a kill mid-create lands here instead.

- [ ] **Step 5: Build**

Run: `xcodebuild -project My.xcodeproj -scheme My -destination 'generic/platform=iOS Simulator' build`
Expected: build succeeds.

- [ ] **Step 6: Full test run**

Run: `xcodebuild -project My.xcodeproj -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test`
Expected: all suites green (new `CreatePersonaAccessTests`, `ChatQuotaLedgerTests`, `OnboardingViewModelCancelTests`, `OnboardingStepProgressTests`, plus existing suites).

- [ ] **Step 7: Commit**

```bash
git add My/Features/Settings/SettingsSheet.swift My/Features/Chat/ChatView.swift
git commit -m "feat(create): Settings entry + gating + host CreatePersonaFlow over chat"
```

---

## Task 10: Manual end-to-end verification (App-Review dry run for Flow B)

**Files:** none (manual).

> Run against **production** Firebase (or auth/firestore/storage emulators) with
> Plan 1 + Plan 2 in place. Replicate calls are real even on the emulator.

- [ ] **Step 1: Forced path stays instant (the Apple fix)**

Fresh install → cold launch → Flow A (age gate → grid → Meet → palette → notify → chat) reaches chat in seconds. Confirm there is **no** blocking generate screen anywhere on this path.

- [ ] **Step 2: First create is free**

From chat → Settings → "Create your own". With `personasCreated == 0`, expect **no paywall** — straight to the replacement warning ("This permanently replaces [name]…"). Continue → questionnaire (8 steps, progress reads 1…8) → Review → Generating shows "about 2 minutes" + a Cancel button.

- [ ] **Step 3: Cancel is non-destructive**

On the Generating screen, tap **Cancel**. Expect: return to chat with the **same** persona and the **same** conversation intact. Re-open Settings → "Create your own" still reachable.

- [ ] **Step 4: Successful create replaces + fresh start**

Run a create to completion. Expect: "Ready." → flow dismisses to chat showing the **new** persona (new headshot in the chat header), and the conversation is **empty** (old thread cleared). In the Firebase console: `users/{uid}/persona/main` holds the new persona; `users/{uid}.personasCreated` incremented.

- [ ] **Step 5: Free quota not farmable**

Before creating, send messages until the paywall appears at the 10-message cap (free, non-subscriber). Then do the one free create. After the fresh start, send a message — expect the paywall **still** gates at the cap (the carried count persisted); creating did **not** hand out a new free batch.

- [ ] **Step 6: Second create requires premium**

After the free create (`personasCreated == 1`), Settings → "Create your own" now presents the **paywall** for a non-subscriber. As a subscriber, it proceeds to the warning.

- [ ] **Step 7: Kill mid-create recovery**

Start a create, reach Generating, then force-quit the app while it's running. Relaunch. Expect: the app opens to chat (old persona) and **automatically re-presents** the Generating screen (recover mode) resuming the job; on completion it replaces + fresh-starts as in Step 4. (If the server job already finished during the kill, recovery resolves immediately.)

---

## Self-review checklist (run before handing off)

- `resolveCreatePersonaAccess` is the single source of gating truth; the first create is free even for subscribers; the local flag + server counter both gate subsequent creates.
- `cancelActiveCreate()` never saves a persona and never flips to `.failed` (the `consume` guard `!createCancelled` is in place); the existing generate/recovery tests still pass.
- Fresh-start order in `finishSuccess()`: **carry the quota first**, then clear chat/memories/self-facts, then `markFreeCreateConsumed()`, then dismiss.
- The free quota persists across a create (carried count) — re-creating does not reset it.
- `GeneratingView`'s new `onCancel` defaults to `nil`, so the recovery `OnboardingFlow` call site is unchanged and shows no cancel control.
- Questionnaire renumbered 1…8; Flow A's `FirstRunStep.totalProgressSteps` (=3) is untouched.
- Kill-mid-create recovery: `persona == nil` → `RootHost`/`OnboardingFlow` (legacy); `persona != nil` → `ChatView`/`CreatePersonaFlow(.recover)` (new). The two are mutually exclusive by route.
- Names verified against the real codebase during implementation: questionnaire view initializers (`PersonaStyleView`/`PersonaAppearanceView`/`PersonaReviewView` trailing `onNext`), `MemoryRepository.resetForDelete()`, `PersonaSelfFactRepository.resetForDelete()`, `ChatRepository.deleteAllLocalMessages()`, `FirestoreCoercion.int(_:)`, `HapticFeedback.tap(_:)`, `Relationship.label`, `PrimaryButton(title:)` / `PrimaryButton(title:isEnabled:)` / `PrimaryButton(title:isLoading:)`, the `ChatViewModel.init` signature.

## Done criteria for Plan 3

- "Create your own" lives in Settings, always visible, gated free-once → paywall.
- A destructive-action warning precedes the questionnaire; the questionnaire (no age-gate/palette) reuses the existing step views numbered 1…8.
- Generation is blocking but **cancellable**, with a clear "~2 min" expectation; cancel/failure leaves the current persona + chat intact.
- On success, the new persona replaces `persona/main` and the conversation is cleared (fresh start), without resetting the free-message quota.
- Kill-mid-create resumes over chat and commits the replacement only on success.
- `xcodebuild build` + `test` green.

This completes the three-plan redesign: **Plan 1** seeds the preset backend, **Plan 2** makes first-run instant (removing generation from the forced path — the Apple fix), and **Plan 3** relocates custom creation into a gated, cancellable, off-path Settings flow.
