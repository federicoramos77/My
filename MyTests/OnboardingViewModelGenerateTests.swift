import Foundation
import Testing
@testable import My

@MainActor
final class FakeJobObserver: PersonaJobObserving, @unchecked Sendable {
    var continuation: AsyncStream<PersonaJobOutcome>.Continuation?
    var observedKinds: [PersonaJobKind] = []
    var observedModes: [PersonaJobAttachMode] = []

    func observe(
        uid: String,
        expectedKind: PersonaJobKind,
        mode: PersonaJobAttachMode,
        requestID: String? = nil
    ) -> AsyncStream<PersonaJobOutcome> {
        observedKinds.append(expectedKind)
        observedModes.append(mode)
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
        backend: PersonaBackend = MockPersonaBackend(),
        markCreationConsumed: @escaping @MainActor () -> Void = {}
    ) -> (OnboardingViewModel, PersonaRepository, PendingPersonaJobStore) {
        let container = ChatStore.makeInMemoryContainer()
        let store = PersonaStore(container: container)
        let repo = PersonaRepository(store: store)
        let pendingStore = PendingPersonaJobStore(container: container)
        let vm = OnboardingViewModel(
            personaService: PersonaService(backend: backend),
            personaRepository: repo,
            pendingJobStore: pendingStore,
            observerFactory: { observer },
            markCreationConsumed: markCreationConsumed,
            activityTracker: NoopPersonaCreationActivity()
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
        #expect(repo.persona?.displayName == "Mira")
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
        let mid = try pendingStore.current()
        #expect(mid != nil)
        #expect(mid?.kind == .create)

        observer.emit(.readyAfterCreate(.preview))
        await task.value

        #expect(try pendingStore.current() == nil)
    }

    /// `.generate` is the entry point for the user tapping "Create" — the
    /// doc on the server may still hold the previous install's persona, so
    /// the observer must run in freshStart to filter the stale first snapshot.
    @Test func generateAttachesObserverInFreshStartMode() async throws {
        let observer = FakeJobObserver()
        let (vm, _, _) = Self.makeViewModel(observer: observer)

        let task = Task { await vm.generate(uid: "user-1") }
        try await Task.sleep(for: .milliseconds(50))

        #expect(observer.observedModes == [.freshStart])

        observer.emit(.readyAfterCreate(.preview))
        await task.value
    }

    /// `.attachExistingCreateJob` is the cold-launch recovery path — the
    /// callable was already invoked before the kill, and the doc may already
    /// hold the completed persona we're trying to resume.
    @Test func attachExistingCreateJobUsesResumeExistingMode() async throws {
        let observer = FakeJobObserver()
        let (vm, _, _) = Self.makeViewModel(observer: observer)

        let task = Task { await vm.attachExistingCreateJob(uid: "user-1") }
        try await Task.sleep(for: .milliseconds(50))

        #expect(observer.observedModes == [.resumeExisting])

        observer.emit(.readyAfterCreate(.preview))
        await task.value
    }
    @Test func successConsumesAllowanceBeforeDoneScreenAndOnRecovery() async throws {
        for recover in [false, true] {
            let observer = FakeJobObserver()
            var consumed = false
            let (vm, _, _) = Self.makeViewModel(observer: observer, markCreationConsumed: { consumed = true })
            let task = Task {
                if recover { await vm.attachExistingCreateJob(uid: "u1") }
                else { await vm.generate(uid: "u1") }
            }
            try await Task.sleep(for: .milliseconds(50))
            #expect(!consumed)
            observer.emit(.readyAfterCreate(.preview))
            await task.value
            #expect(consumed)
        }
    }

    @Test func failureLeavesAllowanceAvailable() async throws {
        let observer = FakeJobObserver()
        var consumed = false
        let (vm, _, _) = Self.makeViewModel(observer: observer, markCreationConsumed: { consumed = true })
        let task = Task { await vm.generate(uid: "u1") }
        try await Task.sleep(for: .milliseconds(50))
        observer.emit(.failed(reason: "Could not generate"))
        await task.value
        #expect(!consumed)
    }

}
