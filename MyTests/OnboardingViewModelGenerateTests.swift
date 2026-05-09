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
}
