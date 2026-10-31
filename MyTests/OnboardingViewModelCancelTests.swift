import Foundation
import Testing
@testable import My

@MainActor
struct OnboardingViewModelCancelTests {
    private static func makeViewModel(
        observer: PersonaJobObserving
    ) -> (OnboardingViewModel, PersonaRepository, PendingPersonaJobStore) {
        let container = ChatStore.makeInMemoryContainer()
        let store = PersonaStore(container: container)
        let repo = PersonaRepository(store: store)
        let pendingStore = PendingPersonaJobStore(container: container)
        let vm = OnboardingViewModel(
            personaService: PersonaService(backend: MockPersonaBackend()),
            personaRepository: repo,
            pendingJobStore: pendingStore,
            observerFactory: { observer },
            markCreationConsumed: {},
            activityTracker: NoopPersonaCreationActivity()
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
        let observer = FakeJobObserver()
        let (vm, repo, pendingStore) = Self.makeViewModel(observer: observer)

        let task = Task { await vm.generate(uid: "user-1") }
        try await Task.sleep(for: .milliseconds(50))
        observer.emit(.running)
        try await Task.sleep(for: .milliseconds(20))
        #expect(vm.generationPhase == .generating)
        #expect(try pendingStore.current() != nil)

        let cancelled = await vm.cancelCreate()
        #expect(cancelled)
        await task.value

        #expect(vm.generationPhase == .idle)
        #expect(repo.persona == nil)
        #expect(try pendingStore.current() == nil)
    }
}
