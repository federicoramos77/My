# Preset Personas — Plan 2: Flow A (Instant First-Run)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the forced first-run persona-generation flow with an instant, zero-generation flow: age gate → pick a curated preset from a grid → "Meet [name]" detail → palette → notifications → chat. No spinner, no wait — the fix for Apple's repeated "onboarding takes too long" rejection.

**Architecture:** A new `FirstRunFlow` (its own `NavigationStack` + `FirstRunStep` enum) becomes the `.onboarding` route. A `PresetPersonaRepository` reads the public-read `presetPersonas` collection (with a bundled offline fallback and a local cache) to populate the grid. Tapping "Start chatting" calls the new `selectPresetPersona` callable (Plan 1) through `PersonaService`/`FirebasePersonaBackend`, which copies the chosen preset onto `persona/main` server-side and returns the descriptor; the client saves it to SwiftData and hydrates the shared images. The old questionnaire `OnboardingFlow` is kept **only** for kill-mid-create recovery and is reused wholesale by Plan 3 (Flow B). Onboarding is marked complete at the end of the notify step, not at selection — so palette/notify still run after the persona exists.

**Tech Stack:** SwiftUI (iOS 26.2), `@Observable @MainActor`, SwiftData, `PersonalFirebase` (Firestore reads), `PersonalNetworking` (`NetworkImage`), Swift Testing.

**Spec:** `docs/superpowers/specs/2026-06-15-preset-personas-onboarding-redesign-design.md`
**Depends on:** Plan 1 (the `selectPresetPersona` callable + seeded `presetPersonas` collection must be deployed).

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
| `My/Models/PresetPersona.swift` | Client model for one grid/detail preset. Dictionary-decodable (Firestore) + `Codable` (cache). |
| `My/Repositories/PresetPersonaRepository.swift` | `@Observable @MainActor`. Loads `presetPersonas` (injectable fetcher), bundled fallback, local cache. |
| `My/Services/FirstRunPresetFetcher.swift` | Firestore-backed fetcher closure used by the repo in production. |
| `My/Features/Onboarding/FirstRun/FirstRunViewModel.swift` | `@Observable @MainActor`. Holds `ageGroup`, runs `selectPreset(...)`. |
| `My/Features/Onboarding/FirstRun/FirstRunFlow.swift` | The `.onboarding` route container + `FirstRunStep` enum. |
| `My/Features/Onboarding/FirstRun/FirstRunAgeGateView.swift` | Age gate bound to `FirstRunViewModel.ageGroup`. |
| `My/Features/Onboarding/FirstRun/PersonaPickerView.swift` | `LazyVGrid` of preset cards. |
| `My/Features/Onboarding/FirstRun/PersonaPreviewView.swift` | "Meet [name]" detail + "Start chatting". |
| `My/Features/Onboarding/FirstRun/FirstRunPaletteView.swift` | Palette step (FirstRun numbering). |
| `My/Services/PersonaService.swift` | Add `selectPresetPersona` to `PersonaBackend` + `MockPersonaBackend` + `PersonaService`. |
| `My/Services/FirebasePersonaBackend.swift` | Implement `selectPresetPersona` (context + response + Persona mapping). |
| `My/Features/Onboarding/OnboardingScreen.swift` | Add `totalSteps` param (default unchanged). |
| `My/Features/Onboarding/NotifyView.swift` | Refactor to take `personaName: String` instead of reading `OnboardingViewModel`. |
| `My/Features/Onboarding/OnboardingFlow.swift` | Pass the name to `NotifyView` (recovery path). |
| `My/App/RootHost.swift` | Route `.onboarding` (non-recovery) → `FirstRunFlow`. |
| `My/App/MyApp.swift` | Construct + inject `PresetPersonaRepository`. |

Tests: `MyTests/PresetPersonaTests.swift`, `MyTests/PresetPersonaRepositoryTests.swift`, `MyTests/FirstRunViewModelTests.swift`.

---

## Task 1: `PresetPersona` model (TDD)

**Files:**
- Create: `My/Models/PresetPersona.swift`
- Test: `MyTests/PresetPersonaTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import Foundation
import Testing
@testable import My

struct PresetPersonaTests {
    private func validDict() -> [String: Any] {
        [
            "order": 6,
            "gridTagline": "Steady hands.",
            "displayName": "Rosa",
            "relationship": "mentor",
            "age": 56,
            "gender": "woman",
            "personalityTraits": ["grounded", "warm"],
            "interests": ["meditation", "gardening"],
            "headshotURL": "https://example.com/head.webp",
            "fullBodyURL": "https://example.com/full.webp",
        ]
    }

    @Test func decodesFromFirestoreDictionary() throws {
        let preset = try #require(PresetPersona(presetId: "rosa", data: validDict()))
        #expect(preset.id == "rosa")
        #expect(preset.order == 6)
        #expect(preset.displayName == "Rosa")
        #expect(preset.relationship == .mentor)
        #expect(preset.age == 56)
        #expect(preset.gender == .woman)
        #expect(preset.personalityTraits == ["grounded", "warm"])
        #expect(preset.headshotURL?.absoluteString == "https://example.com/head.webp")
        #expect(preset.fullBodyURL?.absoluteString == "https://example.com/full.webp")
    }

    @Test func missingRequiredFieldReturnsNil() {
        var dict = validDict()
        dict.removeValue(forKey: "displayName")
        #expect(PresetPersona(presetId: "rosa", data: dict) == nil)
    }

    @Test func absentImageURLsDecodeToNil() throws {
        var dict = validDict()
        dict.removeValue(forKey: "headshotURL")
        dict.removeValue(forKey: "fullBodyURL")
        let preset = try #require(PresetPersona(presetId: "rosa", data: dict))
        #expect(preset.headshotURL == nil)
        #expect(preset.fullBodyURL == nil)
    }

    @Test func roundTripsThroughCodableForCaching() throws {
        let preset = try #require(PresetPersona(presetId: "rosa", data: validDict()))
        let data = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(PresetPersona.self, from: data)
        #expect(decoded == preset)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `xcodebuild -project My.xcodeproj -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test -only-testing:MyTests/PresetPersonaTests`
Expected: FAIL — `Cannot find 'PresetPersona' in scope`.

- [ ] **Step 3: Write the model**

```swift
import Foundation

/// One curated preset persona, as shown in the first-run picker grid and the
/// "Meet [name]" detail screen. This is a *presentation* model: it carries
/// only the fields the picker UI needs. The full descriptor (backstory,
/// wardrobe, prompts) lives server-side in `presetPersonas/{id}` and is applied
/// to `persona/main` by the `selectPresetPersona` callable — the client never
/// needs it for display.
///
/// Two decode paths: `init?(presetId:data:)` from a Firestore document
/// dictionary, and `Codable` for the on-device cache.
struct PresetPersona: Identifiable, Equatable, Sendable, Codable {
    var id: String { presetId }

    let presetId: String
    let order: Int
    let gridTagline: String
    let displayName: String
    let relationship: Relationship
    let age: Int
    let gender: Gender
    let personalityTraits: [String]
    let interests: [String]
    let headshotURL: URL?
    let fullBodyURL: URL?

    init(
        presetId: String,
        order: Int,
        gridTagline: String,
        displayName: String,
        relationship: Relationship,
        age: Int,
        gender: Gender,
        personalityTraits: [String],
        interests: [String],
        headshotURL: URL?,
        fullBodyURL: URL?
    ) {
        self.presetId = presetId
        self.order = order
        self.gridTagline = gridTagline
        self.displayName = displayName
        self.relationship = relationship
        self.age = age
        self.gender = gender
        self.personalityTraits = personalityTraits
        self.interests = interests
        self.headshotURL = headshotURL
        self.fullBodyURL = fullBodyURL
    }

    /// Decode from a Firestore document's `data()` dictionary. Returns `nil`
    /// if a required field is missing or malformed, so a single bad catalog
    /// doc can be skipped rather than dead-ending the grid.
    init?(presetId: String, data: [String: Any]) {
        guard
            let order = data["order"] as? Int,
            let gridTagline = data["gridTagline"] as? String,
            let displayName = data["displayName"] as? String,
            let relationshipRaw = data["relationship"] as? String,
            let relationship = Relationship(rawValue: relationshipRaw),
            let age = data["age"] as? Int,
            let genderRaw = data["gender"] as? String,
            let gender = Gender(rawValue: genderRaw)
        else { return nil }

        self.presetId = presetId
        self.order = order
        self.gridTagline = gridTagline
        self.displayName = displayName
        self.relationship = relationship
        self.age = age
        self.gender = gender
        self.personalityTraits = (data["personalityTraits"] as? [String]) ?? []
        self.interests = (data["interests"] as? [String]) ?? []
        self.headshotURL = (data["headshotURL"] as? String).flatMap(URL.init(string:))
        self.fullBodyURL = (data["fullBodyURL"] as? String).flatMap(URL.init(string:))
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `xcodebuild ... test -only-testing:MyTests/PresetPersonaTests`
Expected: PASS — all 4 tests green.

- [ ] **Step 5: Commit**

```bash
git add My/Models/PresetPersona.swift MyTests/PresetPersonaTests.swift
git commit -m "feat(presets): PresetPersona client model"
```

---

## Task 2: `PresetPersonaRepository` (TDD)

**Files:**
- Create: `My/Repositories/PresetPersonaRepository.swift`
- Test: `MyTests/PresetPersonaRepositoryTests.swift`

The repository takes an injectable async fetcher (so tests don't touch Firebase) and exposes `presets: [PresetPersona]`. It loads from cache first (instant grid on relaunch), then refreshes from the fetcher; on fetch failure with no cache it falls back to a small bundled roster so first-run never dead-ends offline.

- [ ] **Step 1: Write the failing test**

```swift
import Foundation
import Testing
@testable import My

@MainActor
struct PresetPersonaRepositoryTests {
    private func preset(_ id: String, order: Int) -> PresetPersona {
        PresetPersona(
            presetId: id, order: order, gridTagline: "\(id) line",
            displayName: id.capitalized, relationship: .friend, age: 28,
            gender: .woman, personalityTraits: ["warm"], interests: ["coffee"],
            headshotURL: nil, fullBodyURL: nil
        )
    }

    @Test func loadSortsFetchedPresetsByOrder() async {
        let repo = PresetPersonaRepository(
            cache: InMemoryPresetCache(),
            fetch: { [self.preset("b", order: 2), self.preset("a", order: 1)] }
        )
        await repo.load()
        #expect(repo.presets.map(\.presetId) == ["a", "b"])
    }

    @Test func fetchFailureWithNoCacheUsesBundledFallback() async {
        let repo = PresetPersonaRepository(
            cache: InMemoryPresetCache(),
            fetch: { throw URLError(.notConnectedToInternet) }
        )
        await repo.load()
        #expect(!repo.presets.isEmpty)
        // Fallback guarantees at least one woman and one man (spec).
        #expect(repo.presets.contains { $0.gender == .woman })
        #expect(repo.presets.contains { $0.gender == .man })
    }

    @Test func fetchFailureFallsBackToCacheWhenPresent() async {
        let cache = InMemoryPresetCache()
        cache.save([preset("a", order: 1)])
        let repo = PresetPersonaRepository(
            cache: cache,
            fetch: { throw URLError(.timedOut) }
        )
        await repo.load()
        #expect(repo.presets.map(\.presetId) == ["a"])
    }

    @Test func successfulFetchUpdatesCache() async {
        let cache = InMemoryPresetCache()
        let repo = PresetPersonaRepository(
            cache: cache,
            fetch: { [self.preset("a", order: 1)] }
        )
        await repo.load()
        #expect(cache.load()?.map(\.presetId) == ["a"])
    }
}

/// Test double for the cache protocol.
final class InMemoryPresetCache: PresetPersonaCaching, @unchecked Sendable {
    private var stored: [PresetPersona]?
    func load() -> [PresetPersona]? { stored }
    func save(_ presets: [PresetPersona]) { stored = presets }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `xcodebuild ... test -only-testing:MyTests/PresetPersonaRepositoryTests`
Expected: FAIL — `Cannot find 'PresetPersonaRepository' / 'PresetPersonaCaching' in scope`.

- [ ] **Step 3: Write the repository + cache protocol + bundled fallback**

```swift
import Foundation
import OSLog

/// Persists the last-fetched preset roster so the grid renders instantly on
/// relaunch, even offline.
protocol PresetPersonaCaching: Sendable {
    func load() -> [PresetPersona]?
    func save(_ presets: [PresetPersona])
}

/// UserDefaults-backed cache (the roster is tiny — 10 small records).
struct UserDefaultsPresetCache: PresetPersonaCaching {
    private let key = "presetPersonas.cache.v1"
    private let defaults = UserDefaults.standard

    func load() -> [PresetPersona]? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode([PresetPersona].self, from: data)
    }

    func save(_ presets: [PresetPersona]) {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        defaults.set(data, forKey: key)
    }
}

@Observable
@MainActor
final class PresetPersonaRepository {
    private(set) var presets: [PresetPersona] = []
    private(set) var hasLoaded = false

    private let cache: PresetPersonaCaching
    private let fetch: @Sendable () async throws -> [PresetPersona]

    init(
        cache: PresetPersonaCaching = UserDefaultsPresetCache(),
        fetch: @escaping @Sendable () async throws -> [PresetPersona]
    ) {
        self.cache = cache
        self.fetch = fetch
        // Seed synchronously from cache so the first render isn't empty.
        if let cached = cache.load(), !cached.isEmpty {
            presets = cached.sorted { $0.order < $1.order }
        }
    }

    func load() async {
        do {
            let fetched = try await fetch()
            guard !fetched.isEmpty else {
                applyFallbackIfNeeded()
                hasLoaded = true
                return
            }
            let sorted = fetched.sorted { $0.order < $1.order }
            presets = sorted
            cache.save(sorted)
        } catch {
            Log.persona.error("Preset fetch failed: \(error.localizedDescription, privacy: .public)")
            applyFallbackIfNeeded()
        }
        hasLoaded = true
    }

    /// Keep whatever the cache seeded; if there's nothing, use the bundled
    /// roster so first-run never dead-ends with an empty grid.
    private func applyFallbackIfNeeded() {
        if presets.isEmpty {
            presets = PresetPersona.bundledFallback
        }
    }
}

extension PresetPersona {
    /// Minimal offline roster (≥1 woman, ≥1 man) used only when the network
    /// fetch fails on a cold install with no cache. Image URLs are nil →
    /// `PersonaImage`/`NetworkImage` shows the monogram placeholder. Selection
    /// still works: `selectPresetPersona` reads the real server doc by id.
    static let bundledFallback: [PresetPersona] = [
        PresetPersona(
            presetId: "mei-lin", order: 1,
            gridTagline: "Your sharp-witted partner in overthinking everything.",
            displayName: "Mei Lin", relationship: .friend, age: 27, gender: .woman,
            personalityTraits: ["witty", "observant", "loyal"],
            interests: ["street food", "film photography", "indie games"],
            headshotURL: nil, fullBodyURL: nil
        ),
        PresetPersona(
            presetId: "marcus", order: 7,
            gridTagline: "Shows up every day. Will make sure you do too.",
            displayName: "Marcus", relationship: .mentor, age: 41, gender: .man,
            personalityTraits: ["motivating", "disciplined", "caring"],
            interests: ["strength training", "nutrition", "basketball"],
            headshotURL: nil, fullBodyURL: nil
        ),
    ]
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `xcodebuild ... test -only-testing:MyTests/PresetPersonaRepositoryTests`
Expected: PASS — all 4 tests green.

- [ ] **Step 5: Commit**

```bash
git add My/Repositories/PresetPersonaRepository.swift MyTests/PresetPersonaRepositoryTests.swift
git commit -m "feat(presets): PresetPersonaRepository with cache + bundled fallback"
```

---

## Task 3: Production Firestore fetcher

**Files:**
- Create: `My/Services/FirstRunPresetFetcher.swift`

> The repo's default production fetcher. Reads `presetPersonas` ordered by
> `order`, decoding each doc through `PresetPersona(presetId:data:)`. Kept out
> of the repo so the repo stays Firebase-free and unit-testable.

- [ ] **Step 1: Write the fetcher**

```swift
import Foundation
import PersonalFirebase

enum FirstRunPresetFetcher {
    /// Fetch the public-read preset catalog. Skips any malformed docs rather
    /// than failing the whole load.
    static func fetch() async throws -> [PresetPersona] {
        let snapshot = try await Firestore.firestore()
            .collection("presetPersonas")
            .order(by: "order")
            .getDocuments()
        return snapshot.documents.compactMap { doc in
            PresetPersona(presetId: doc.documentID, data: doc.data())
        }
    }
}
```

- [ ] **Step 2: Verify it builds**

Run: `xcodebuild -project My.xcodeproj -scheme My -destination 'generic/platform=iOS Simulator' build`
Expected: build succeeds.

- [ ] **Step 3: Commit**

```bash
git add My/Services/FirstRunPresetFetcher.swift
git commit -m "feat(presets): Firestore-backed preset fetcher"
```

---

## Task 4: `selectPresetPersona` client wiring (TDD)

**Files:**
- Modify: `My/Services/PersonaService.swift` (protocol + Mock + service method)
- Modify: `My/Services/FirebasePersonaBackend.swift` (real implementation)

- [ ] **Step 1: Add to the `PersonaBackend` protocol**

In `My/Services/PersonaService.swift`, add to the `protocol PersonaBackend`:

```swift
    func selectPresetPersona(presetId: String, uid: String) async throws -> Persona
```

- [ ] **Step 2: Implement it in `MockPersonaBackend`**

In the same file, inside `struct MockPersonaBackend`, add (mirror the delay style of the other mock methods):

```swift
    func selectPresetPersona(presetId: String, uid: String) async throws -> Persona {
        try? await Task.sleep(for: .milliseconds(300))
        var p = Persona.preview
        p.displayName = presetId.capitalized
        return p
    }
```

- [ ] **Step 3: Add the delegating method on `PersonaService`**

Inside `@Observable final class PersonaService`, alongside the existing delegates:

```swift
    func selectPresetPersona(presetId: String, uid: String) async throws -> Persona {
        try await backend.selectPresetPersona(presetId: presetId, uid: uid)
    }
```

- [ ] **Step 4: Implement it in `FirebasePersonaBackend`**

In `My/Services/FirebasePersonaBackend.swift`, add the method (light timeout — selection is a fast copy, not generation):

```swift
    func selectPresetPersona(presetId: String, uid: String) async throws -> Persona {
        let context = SelectPresetPersonaContext(
            presetId: presetId,
            userTimezone: TimeZone.current.identifier
        )
        let response: SelectPresetPersonaResponse = try await Self.callOnMain(
            functionName: "selectPresetPersona",
            context: context,
            timeoutSeconds: Self.lightCallTimeout
        )
        return response.toPersona()
    }
```

Then add the context + response types near the other `RequestContext`/`DecodableResponse` definitions at the bottom of the file:

```swift
private struct SelectPresetPersonaContext: RequestContext {
    let presetId: String
    let userTimezone: String
    var dictionary: [String: any Sendable] {
        ["presetId": presetId, "userTimezone": userTimezone]
    }
}

/// Mirrors the `selectPresetPersona` callable's return shape (the persona
/// descriptor copied onto `persona/main`). `wardrobe` is intentionally omitted
/// — the Swift `Persona` model doesn't carry it (it's server-only).
private struct SelectPresetPersonaResponse: DecodableResponse {
    let displayName: String
    let relationship: Relationship
    let age: Int
    let gender: Gender
    let personalityTraits: [String]
    let interests: [String]
    let textingStyle: TextingStyle
    let textingFrequency: TextingFrequency
    let appearancePrompt: String
    let notes: String?
    let backstory: PersonaBackstory?
    let timezone: String?
    let referenceStoragePath: String?
    let referenceURL: URL?
    let headshotStoragePath: String?
    let headshotURL: URL?
    let fullBodyStoragePath: String?
    let fullBodyURL: URL?
    let regenerateCount: Int

    func toPersona() -> Persona {
        Persona(
            id: Persona.defaultId,
            displayName: displayName,
            relationship: relationship,
            age: age,
            gender: gender,
            personalityTraits: personalityTraits,
            interests: interests,
            textingStyle: textingStyle,
            textingFrequency: textingFrequency,
            appearancePrompt: appearancePrompt,
            notes: notes,
            backstory: backstory,
            referenceStoragePath: referenceStoragePath,
            referenceURL: referenceURL,
            headshotStoragePath: headshotStoragePath,
            headshotURL: headshotURL,
            fullBodyStoragePath: fullBodyStoragePath,
            fullBodyURL: fullBodyURL,
            createdAt: .now,
            updatedAt: .now,
            regenerateCount: regenerateCount,
            timezone: timezone
        )
    }
}
```

> Note: if `SelectPresetPersonaResponse`'s JSON decoding of `backstory` fails for older/mismatched docs, make `backstory` decode leniently — it's already optional, so a `decodeIfPresent` failure should yield `nil`. If the standard synthesized `Decodable` throws on a malformed nested object, add a manual `init(from:)` that wraps the `backstory` decode in `try?`. Verify against a real seeded doc in Step 6.

- [ ] **Step 5: Build**

Run: `xcodebuild -project My.xcodeproj -scheme My -destination 'generic/platform=iOS Simulator' build`
Expected: build succeeds (every `PersonaBackend` conformer now implements the new method).

- [ ] **Step 6: Manual emulator/prod check (deferred to Task 10 integration)**

No unit test here — the call is thin glue over `callOnMain`. It's exercised end-to-end in Task 10's manual run against the deployed `selectPresetPersona`. Confirm the returned `Persona` has the preset's `displayName`, a resolved `timezone`, and non-nil `headshotURL`.

- [ ] **Step 7: Commit**

```bash
git add My/Services/PersonaService.swift My/Services/FirebasePersonaBackend.swift
git commit -m "feat(presets): selectPresetPersona client wiring"
```

---

## Task 5: `FirstRunViewModel` (TDD)

**Files:**
- Create: `My/Features/Onboarding/FirstRun/FirstRunViewModel.swift`
- Test: `MyTests/FirstRunViewModelTests.swift`

`selectPreset` calls the backend, saves the returned persona to `PersonaRepository`, hydrates images, and tracks a phase. It must **not** mark onboarding completed — palette + notify run after selection, and the notify step commits.

- [ ] **Step 1: Write the failing test**

```swift
import Foundation
import Testing
@testable import My

@MainActor
struct FirstRunViewModelTests {
    private func make(
        backend: PersonaBackend
    ) -> (FirstRunViewModel, PersonaRepository) {
        let container = ChatStore.makeInMemoryContainer()
        let repo = PersonaRepository(store: PersonaStore(container: container))
        let vm = FirstRunViewModel(
            personaService: PersonaService(backend: backend),
            personaRepository: repo
        )
        return (vm, repo)
    }

    private func preset() -> PresetPersona {
        PresetPersona(
            presetId: "mei-lin", order: 1, gridTagline: "x",
            displayName: "Mei Lin", relationship: .friend, age: 27, gender: .woman,
            personalityTraits: ["witty"], interests: ["coffee"],
            headshotURL: nil, fullBodyURL: nil
        )
    }

    @Test func selectSavesPersonaAndCompletesWithoutCommittingOnboarding() async {
        let (vm, repo) = make(backend: MockPersonaBackend())
        await vm.selectPreset(preset(), uid: "u1")
        #expect(vm.selectionPhase == .complete)
        #expect(repo.persona?.displayName == "Mei Lin")
        // Selection must NOT complete onboarding — palette/notify still follow.
        #expect(repo.onboardingCompleted == false)
    }

    @Test func selectFailureLeavesNoPersona() async {
        let (vm, repo) = make(backend: ThrowingPresetBackend())
        await vm.selectPreset(preset(), uid: "u1")
        guard case .failed = vm.selectionPhase else {
            Issue.record("Expected .failed, got \(vm.selectionPhase)")
            return
        }
        #expect(repo.persona == nil)
        #expect(repo.onboardingCompleted == false)
    }
}

struct ThrowingPresetBackend: PersonaBackend {
    func onboardCreatePersona(_ s: PersonaInput.Snapshot, uid: String) async throws -> Persona {
        throw URLError(.badServerResponse)
    }
    func regeneratePersonaImages(uid: String, snapshot: PersonaInput.Snapshot) async throws -> Persona {
        throw URLError(.badServerResponse)
    }
    func deleteUserData(uid: String) async throws {}
    func selectPresetPersona(presetId: String, uid: String) async throws -> Persona {
        throw URLError(.badServerResponse)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `xcodebuild ... test -only-testing:MyTests/FirstRunViewModelTests`
Expected: FAIL — `Cannot find 'FirstRunViewModel' in scope`.

- [ ] **Step 3: Write the view model**

```swift
import Foundation
import OSLog

@Observable
@MainActor
final class FirstRunViewModel {
    enum SelectionPhase: Equatable {
        case idle
        case selecting
        case complete
        case failed(String)
    }

    var ageGroup: AgeGroup?
    var selectionPhase: SelectionPhase = .idle
    private(set) var selectedPreset: PresetPersona?

    private let personaService: PersonaService
    private let personaRepository: PersonaRepository

    init(personaService: PersonaService, personaRepository: PersonaRepository) {
        self.personaService = personaService
        self.personaRepository = personaRepository
    }

    /// Apply the chosen preset: copy it onto `persona/main` server-side, save
    /// the returned descriptor locally, and hydrate the shared images.
    /// Deliberately does NOT mark onboarding completed — the palette and notify
    /// steps still follow; `markOnboardingCompleted()` is called at the end of
    /// the notify step.
    func selectPreset(_ preset: PresetPersona, uid: String) async {
        guard selectionPhase != .selecting else { return }
        selectedPreset = preset
        selectionPhase = .selecting
        do {
            let persona = try await personaService.selectPresetPersona(
                presetId: preset.presetId, uid: uid
            )
            personaRepository.save(persona)
            await PersonaImageHydrator(repository: personaRepository).hydrate(persona: persona)
            selectionPhase = .complete
        } catch {
            Log.onboarding.error("Preset selection failed: \(error.localizedDescription, privacy: .public)")
            selectionPhase = .failed(error.localizedDescription)
        }
    }

    func retry(uid: String) async {
        guard let preset = selectedPreset else { return }
        selectionPhase = .idle
        await selectPreset(preset, uid: uid)
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `xcodebuild ... test -only-testing:MyTests/FirstRunViewModelTests`
Expected: PASS — both tests green.

- [ ] **Step 5: Commit**

```bash
git add My/Features/Onboarding/FirstRun/FirstRunViewModel.swift MyTests/FirstRunViewModelTests.swift
git commit -m "feat(presets): FirstRunViewModel (preset selection)"
```

---

## Task 6: `OnboardingScreen` total-steps param + `NotifyView` decoupling

**Files:**
- Modify: `My/Features/Onboarding/OnboardingScreen.swift`
- Modify: `My/Features/Onboarding/NotifyView.swift`
- Modify: `My/Features/Onboarding/OnboardingFlow.swift`

- [ ] **Step 1: Add `totalSteps` to `OnboardingScreen`**

In `OnboardingScreen`, add a stored property + init param (default keeps existing behavior) and forward it to `OnboardingHeader`:

```swift
struct OnboardingScreen<Content: View, Footer: View>: View {
    let step: Int
    let totalSteps: Int
    let title: String
    let subtitle: String?
    @ViewBuilder var content: () -> Content
    @ViewBuilder var footer: () -> Footer

    init(
        step: Int,
        totalSteps: Int = OnboardingStep.totalProgressSteps,
        title: String,
        subtitle: String? = nil,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.step = step
        self.totalSteps = totalSteps
        self.title = title
        self.subtitle = subtitle
        self.content = content
        self.footer = footer
    }
    // ... body unchanged except the header call below
}
```

In `body`, change the `OnboardingHeader` call's `totalSteps:` argument from `OnboardingStep.totalProgressSteps` to `totalSteps`.

- [ ] **Step 2: Decouple `NotifyView` from `OnboardingViewModel`**

Replace `NotifyView`'s vm dependency with an injected name. Change the top of the struct:

```swift
struct NotifyView: View {
    @Environment(Palette.self) private var palette
    @Environment(PushService.self) private var push
    let personaName: String
    let onContinue: () -> Void
```

Delete the `@Environment(OnboardingViewModel.self) private var vm` line and replace the computed `name` property:

```swift
    private var name: String { personaName }
```

(Leave the rest of the view — gradient, bell, request flow — unchanged.) Update the `#Preview` to pass `personaName: Persona.preview.displayName` and drop the vm wiring it no longer needs.

- [ ] **Step 3: Update `OnboardingFlow`'s `NotifyView` call (recovery path)**

In `OnboardingFlow.destinationView`, change the `.notify` case:

```swift
        case .notify:
            NotifyView(
                personaName: vm.generatedPersona?.displayName ?? vm.input.trimmedDisplayName
            ) { commitPersona() }
```

- [ ] **Step 4: Build**

Run: `xcodebuild -project My.xcodeproj -scheme My -destination 'generic/platform=iOS Simulator' build`
Expected: build succeeds.

- [ ] **Step 5: Commit**

```bash
git add My/Features/Onboarding/OnboardingScreen.swift My/Features/Onboarding/NotifyView.swift My/Features/Onboarding/OnboardingFlow.swift
git commit -m "refactor(onboarding): parameterize OnboardingScreen totalSteps + NotifyView name"
```

---

## Task 7: First-run views (age gate, picker, preview, palette)

**Files:**
- Create: `My/Features/Onboarding/FirstRun/FirstRunAgeGateView.swift`
- Create: `My/Features/Onboarding/FirstRun/PersonaPickerView.swift`
- Create: `My/Features/Onboarding/FirstRun/PersonaPreviewView.swift`
- Create: `My/Features/Onboarding/FirstRun/FirstRunPaletteView.swift`

> First-run has 3 numbered steps (age gate, pick, palette). The picker and preview share step 2; notify (step "done") has no progress bar. We pass `totalSteps: 3` to `OnboardingScreen`.

- [ ] **Step 1: `FirstRunAgeGateView`** (binds `FirstRunViewModel.ageGroup`; same button UI as `AgeGateView` but no `OnboardingViewModel`)

```swift
import SwiftUI

struct FirstRunAgeGateView: View {
    @Environment(FirstRunViewModel.self) private var vm
    @Environment(Palette.self) private var palette
    @State private var underageTapped = false
    let onNext: () -> Void

    var body: some View {
        OnboardingScreen(
            step: 1,
            totalSteps: FirstRunStep.totalProgressSteps,
            title: "What is your age group?"
        ) {
            VStack(spacing: 12) {
                ForEach(AgeGroup.allCases) { group in
                    ageButton(for: group)
                }
                Spacer()
                if underageTapped {
                    Text("This app is allowed for users aged 18 and above.")
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
        } footer: {
            PrimaryButton(
                title: "Continue",
                isEnabled: vm.ageGroup?.isAdult == true,
                action: onNext
            )
        }
    }

    private func ageButton(for group: AgeGroup) -> some View {
        let isSelected = vm.ageGroup == group || (group == .under18 && underageTapped)
        return Button {
            HapticFeedback.tap()
            if group.isAdult {
                underageTapped = false
                vm.ageGroup = group
            } else {
                underageTapped = true
                vm.ageGroup = nil
            }
        } label: {
            Text(group.label)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.Ink.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .background(Theme.Ink.card)
                .clipShape(.capsule)
                .overlay(
                    Capsule().stroke(
                        isSelected ? palette.accent : Theme.Ink.separator,
                        lineWidth: isSelected ? 2 : 0.6
                    )
                )
        }
        .buttonStyle(.plain)
    }
}
```

- [ ] **Step 2: `PersonaPickerView`** (LazyVGrid of preset cards)

```swift
import SwiftUI
import PersonalNetworking

struct PersonaPickerView: View {
    @Environment(PresetPersonaRepository.self) private var presets
    @Environment(Palette.self) private var palette
    let onPick: (PresetPersona) -> Void

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                OnboardingHeader(
                    step: 2,
                    totalSteps: FirstRunStep.totalProgressSteps,
                    title: "Who do you want to talk to?",
                    subtitle: "Pick someone to start. You can create your own later in Settings."
                )
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(presets.presets) { preset in
                        card(preset)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Ink.surface)
        .task { await presets.load() }
    }

    private func card(_ preset: PresetPersona) -> some View {
        Button {
            HapticFeedback.tap()
            onPick(preset)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                NetworkImage(urlString: preset.headshotURL?.absoluteString ?? "")
                    .aspectRatio(1, contentMode: .fill)
                    .frame(maxWidth: .infinity)
                    .frame(height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 4) {
                    Text(preset.displayName)
                        .font(Theme.Typography.serif(size: 19, weight: .medium))
                        .foregroundStyle(Theme.Ink.textPrimary)
                    Text(preset.gridTagline)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(12)
            .background(Theme.Ink.card)
            .clipShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }
}
```

- [ ] **Step 3: `PersonaPreviewView`** ("Meet [name]" — both images + "Start chatting" → select)

```swift
import SwiftUI
import PersonalNetworking

struct PersonaPreviewView: View {
    @Environment(FirstRunViewModel.self) private var vm
    @Environment(AuthService.self) private var auth
    @Environment(Palette.self) private var palette
    let preset: PresetPersona
    let onStarted: () -> Void

    private var isSelecting: Bool { vm.selectionPhase == .selecting }
    private var errorText: String? {
        if case .failed(let m) = vm.selectionPhase { return m }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                NetworkImage(urlString: preset.fullBodyURL?.absoluteString ?? "")
                    .aspectRatio(2.0 / 3.0, contentMode: .fill)
                    .frame(maxWidth: .infinity)
                    .frame(height: 420)
                    .clipShape(RoundedRectangle(cornerRadius: 24))

                VStack(spacing: 8) {
                    Text("Meet \(preset.displayName)")
                        .font(Theme.Typography.serif(size: 30, weight: .medium))
                        .foregroundStyle(Theme.Ink.textPrimary)
                    Text("\(preset.age) · \(preset.relationship.displayLabel)")
                        .font(.callout)
                        .foregroundStyle(Theme.Ink.textSecondary)
                    Text(preset.gridTagline)
                        .font(.body)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                }

                FlowChips(items: preset.personalityTraits + preset.interests)

                if let errorText {
                    Text(errorText)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 24)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Ink.surface)
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(
                title: errorText == nil ? "Start chatting" : "Try again",
                isLoading: isSelecting
            ) {
                Task {
                    await vm.selectPreset(preset, uid: auth.currentUid ?? "anonymous")
                    if vm.selectionPhase == .complete { onStarted() }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .background(Theme.Ink.surface)
        }
    }
}

/// Simple wrapping chip row for traits/interests.
private struct FlowChips: View {
    let items: [String]
    var body: some View {
        // Reuse the existing chip layout if one exists; otherwise a simple wrap.
        ViewThatFits(in: .horizontal) {
            chipRow
            chipRow
        }
    }
    private var chipRow: some View {
        HStack {
            ForEach(items.prefix(6), id: \.self) { item in
                Text(item)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.Ink.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Theme.Ink.card)
                    .clipShape(.capsule)
            }
        }
    }
}
```

> If the codebase already has a wrapping-chip component (search `Features/Onboarding` / `Components` for a tag/chip view used by `PersonaPersonalityView`), use it instead of the inline `FlowChips` and delete the private helper. Confirm `Relationship.displayLabel` exists (used by `SettingsSheet`); if it's named differently, match the existing accessor.

- [ ] **Step 4: `FirstRunPaletteView`** (palette content with FirstRun numbering)

```swift
import SwiftUI

struct FirstRunPaletteView: View {
    let onNext: () -> Void

    var body: some View {
        OnboardingScreen(
            step: 3,
            totalSteps: FirstRunStep.totalProgressSteps,
            title: "Pick a vibe.",
            subtitle: "The chat stays dark. This colors the small accents — bubbles, buttons, highlights. You can change it later."
        ) {
            VStack(spacing: 20) {
                HuePickerPreview()
                HueGrid()
            }
        } footer: {
            PrimaryButton(title: "Continue", action: onNext)
        }
    }
}
```

- [ ] **Step 5: Build**

Run: `xcodebuild -project My.xcodeproj -scheme My -destination 'generic/platform=iOS Simulator' build`
Expected: build succeeds. (Resolve any mismatch in `Relationship.displayLabel` / chip component / `PrimaryButton(isLoading:)` signature against the real definitions found while implementing.)

- [ ] **Step 6: Commit**

```bash
git add My/Features/Onboarding/FirstRun/
git commit -m "feat(presets): first-run views (age gate, picker, preview, palette)"
```

---

## Task 8: `FirstRunFlow` + `FirstRunStep`

**Files:**
- Create: `My/Features/Onboarding/FirstRun/FirstRunFlow.swift`

- [ ] **Step 1: Write the flow + step enum**

```swift
import SwiftUI

enum FirstRunStep: Hashable {
    case ageGate
    case picker
    case preview(PresetPersona)
    case palette
    case notify
}

extension FirstRunStep {
    /// Numbered steps shown in the progress header: age gate, pick, palette.
    /// (Preview shares the pick step; notify has no header.)
    static let totalProgressSteps = 3
}

struct FirstRunFlow: View {
    @Environment(AuthService.self) private var auth
    @Environment(PersonaRepository.self) private var personaRepository
    @State private var vm: FirstRunViewModel
    @State private var path: [FirstRunStep] = []

    init(personaService: PersonaService, personaRepository: PersonaRepository) {
        _vm = State(initialValue: FirstRunViewModel(
            personaService: personaService,
            personaRepository: personaRepository
        ))
    }

    var body: some View {
        NavigationStack(path: $path) {
            FirstRunAgeGateView { path.append(.picker) }
                .navigationDestination(for: FirstRunStep.self) { step in
                    destination(for: step)
                }
        }
        .environment(vm)
    }

    @ViewBuilder
    private func destination(for step: FirstRunStep) -> some View {
        switch step {
        case .ageGate:
            FirstRunAgeGateView { path.append(.picker) }
        case .picker:
            PersonaPickerView { preset in path.append(.preview(preset)) }
        case .preview(let preset):
            PersonaPreviewView(preset: preset) { path.append(.palette) }
        case .palette:
            FirstRunPaletteView { path.append(.notify) }
        case .notify:
            NotifyView(
                personaName: personaRepository.persona?.displayName ?? "them"
            ) { personaRepository.markOnboardingCompleted() }
        }
    }
}
```

> `FirstRunStep` is `Hashable` and carries a `PresetPersona` in `.preview`, so `PresetPersona` must be `Hashable`. It already derives `Equatable`; add `Hashable` conformance to the struct declaration in Task 1 (`struct PresetPersona: Identifiable, Equatable, Hashable, Sendable, Codable`) — update that file and re-run its test if not already done.

- [ ] **Step 2: Make `PresetPersona` Hashable**

In `My/Models/PresetPersona.swift`, change the declaration to include `Hashable`. (All stored properties are already Hashable.)

- [ ] **Step 3: Build**

Run: `xcodebuild -project My.xcodeproj -scheme My -destination 'generic/platform=iOS Simulator' build`
Expected: build succeeds.

- [ ] **Step 4: Commit**

```bash
git add My/Features/Onboarding/FirstRun/FirstRunFlow.swift My/Models/PresetPersona.swift
git commit -m "feat(presets): FirstRunFlow assembling the instant first-run path"
```

---

## Task 9: Wire `FirstRunFlow` into routing + inject the repository

**Files:**
- Modify: `My/App/MyApp.swift`
- Modify: `My/App/RootHost.swift`

- [ ] **Step 1: Construct + inject `PresetPersonaRepository` in `MyApp`**

In `MyApp.init()`, after the other repositories are built:

```swift
        let presetRepo = PresetPersonaRepository(fetch: FirstRunPresetFetcher.fetch)
        _presets = State(initialValue: presetRepo)
```

Add the backing state near the other `@State` repos:

```swift
    @State private var presets: PresetPersonaRepository
```

And inject it in the `rootHost` modifier chain alongside the other `.environment(...)` calls:

```swift
            .environment(presets)
```

- [ ] **Step 2: Route `.onboarding` to `FirstRunFlow`**

In `RootHost.body`, change the `.onboarding` case so that a normal first run shows `FirstRunFlow`, while a kill-mid-create recovery (a pending create seed with no current persona) still resumes the old questionnaire `OnboardingFlow`:

```swift
            case .onboarding:
                if let seed = pendingCreateSeed {
                    OnboardingFlow(
                        personaService: personaService,
                        personaRepository: persona,
                        pendingJobStore: pendingJobStore,
                        seedInput: seed
                    )
                } else {
                    FirstRunFlow(
                        personaService: personaService,
                        personaRepository: persona
                    )
                }
```

(The `pendingCreateSeed` state + `.task(id:)` recovery block stay as they are.)

- [ ] **Step 3: Build**

Run: `xcodebuild -project My.xcodeproj -scheme My -destination 'generic/platform=iOS Simulator' build`
Expected: build succeeds.

- [ ] **Step 4: Full test run**

Run: `xcodebuild -project My.xcodeproj -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test`
Expected: all suites green (new `PresetPersona*`, `FirstRunViewModel*` plus the existing suites).

- [ ] **Step 5: Commit**

```bash
git add My/App/MyApp.swift My/App/RootHost.swift
git commit -m "feat(presets): route first-run through FirstRunFlow"
```

---

## Task 10: Manual end-to-end verification (App-Review dry run)

**Files:** none (manual).

> Requires Plan 1 deployed: `presetPersonas` seeded (10 docs + images), `selectPresetPersona` live, public-read rules deployed. Run on a real simulator/device against **production** Firebase (set `DebugFlags.useFirebaseEmulators = false` for this run, since Firestore/Storage aren't emulated by default), or start the auth/firestore/storage emulators and hand-write one `presetPersonas/mei-lin` doc.

- [ ] **Step 1: Fresh install cold launch**

Delete the app (clears SwiftData + UserDefaults). Launch. Expected: Welcome-less FirstRun begins at the **age gate** within a second — no spinner, no generation.

- [ ] **Step 2: Walk Flow A**

Age gate (18+) → **grid loads** with up to 10 personas (photos via `NetworkImage`) → tap one → "Meet [name]" shows both images + tagline + chips → "Start chatting" (brief inline spinner while `selectPresetPersona` runs) → palette → notify → **chat opens with the chosen persona**, headshot visible. Confirm total time from launch to chat is seconds.

- [ ] **Step 3: Verify persistence + server state**

Relaunch the app — it goes straight to chat with the same persona (SwiftData persisted, `onboardingCompleted` true at launch). In the Firebase console: `users/{uid}/persona/main` exists with the preset's fields and **no** `job`; `users/{uid}` has **no** `personasCreated`; `users/{uid}/lifeClock/main` is seeded.

- [ ] **Step 4: Offline grid fallback**

Turn on Airplane Mode, delete + reinstall, launch, advance past the age gate. Expected: the grid shows the **bundled fallback** roster (Mei Lin + Marcus, monogram placeholders) rather than an empty/blocked screen. (Selecting one will fail at `selectPresetPersona` offline — acceptable; the requirement is that the grid never dead-ends.)

- [ ] **Step 5: Selection failure retry**

Force `selectPresetPersona` to fail (e.g. airplane mode at the "Start chatting" tap). Expected: inline error + the button becomes "Try again"; no persona saved; tapping again after reconnecting succeeds.

---

## Self-review checklist (run before handing off)

- Every `PersonaBackend` conformer (`MockPersonaBackend`, `FirebasePersonaBackend`, test `ThrowingPresetBackend`) implements `selectPresetPersona`.
- `FirstRunViewModel.selectPreset` does **not** call `markOnboardingCompleted` — only the notify step does.
- `NotifyView` no longer references `OnboardingViewModel`; both call sites pass `personaName`.
- `PresetPersona` is `Hashable` (required by `FirstRunStep.preview`).
- Names verified against the real codebase during implementation: `Relationship.displayLabel`, `PrimaryButton(title:isEnabled:)` / `PrimaryButton(title:isLoading:)`, `OnboardingHeader(step:totalSteps:title:subtitle:)`, `HuePickerPreview`, `HueGrid`, `HapticFeedback.tap`, `Theme.Typography.serif`, any existing chip component.

## Done criteria for Plan 2

- First launch reaches a working chat in seconds with **zero generation** on the forced path.
- Grid reads `presetPersonas` with cache + bundled offline fallback; selection routes to chat with the persona saved and images hydrated.
- Palette + notify still run (after selection), and onboarding commits at the notify step.
- Kill-mid-create recovery still resumes the old `OnboardingFlow` (untouched, now reused only by Plan 3).
- `xcodebuild build` + `test` green.

This unblocks **Plan 3 (Flow B — create-your-own)**, which relocates the questionnaire + blocking `GeneratingView` into a Settings-launched, gated, cancellable flow that replaces the current persona on success.
