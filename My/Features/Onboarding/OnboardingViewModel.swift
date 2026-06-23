import Foundation
import OSLog

enum OnboardingStep: Hashable {
    case ageGate
    case name
    case relationship
    case personality
    case interests
    case notes
    case style
    case palette
    case appearance
    case review
    case generating
    case done
    case notify
}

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
    private var activeCreateTask: Task<Void, Error>?
    private var createCancelled = false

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
        input.notes = snapshot.notes
    }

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

    /// Re-attach to an in-flight job after a cold launch. Does not invoke
    /// the callable — the cloud function is already running server-side.
    func attachExistingCreateJob(uid: String) async {
        guard generationPhase != .complete else { return }
        generationPhase = .generating

        let observer = observerFactory()
        activeObserver = observer
        let stream = observer.observe(uid: uid, expectedKind: .create, mode: .resumeExisting)
        let noopTask = Task<Void, Error> { }
        await consume(stream: stream, callableTask: noopTask, expectedKind: .create)
    }

    func retry(uid: String) async {
        generationPhase = .idle
        generatedPersona = nil
        await generate(uid: uid)
    }

    /// User-initiated cancel of an in-flight Flow-B create. Tears down the
    /// listener + client wait and clears the pending-job record. Deliberately
    /// non-destructive: it does NOT save a persona and does NOT surface a
    /// failure — the current persona/chat stay exactly as they were.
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
        // The doc already carries the current image URLs — without waiting for
        // `job: running` we'd emit `.readyAfterRegenerate` with the *old* URLs
        // and cancel the in-flight callable before it ever wrote new ones.
        let stream = observer.observe(uid: uid, expectedKind: .regenerateImages, mode: .freshStart)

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
                // `force` so a *replacement* persona re-downloads its images.
                // Without it, the previous persona's cached headshot/full-body
                // satisfy `hasImage` and hydration is skipped, leaving the new
                // persona wearing the old one's face. (Matches the regenerate
                // path, which already forces.)
                await PersonaImageHydrator(repository: personaRepository).hydrate(persona: persona, force: true)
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
                continue
            }
            if resolved { break }
        }

        if !resolved, !createCancelled,
           case .failure(let error) = await callableTask.result {
            generationPhase = .failed(error.localizedDescription)
            clearPendingSafely()
        }

        activeObserver = nil
        activeCreateTask = nil
    }

    private func applyRegenerated(payload: PersonaJobOutcome.RegeneratePayload) {
        guard var current = personaRepository.persona else { return }
        current.apply(regenerate: payload)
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
