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
    var hasLiveActivity = false
    var isCancelling = false
    var cancellationError: String?

    private let personaService: PersonaService
    private let personaRepository: PersonaRepository
    private let pendingJobStore: PendingPersonaJobStore
    private let observerFactory: () -> PersonaJobObserving
    private var activeObserver: PersonaJobObserving?
    private var activeCreateTask: Task<Void, Error>?
    private var createCancelled = false
    private var activeRequestID: String?
    private var activeUid: String?
    private let onCreationSuccess: @MainActor () -> Void
    private let activityTracker: PersonaCreationActivityTracking
    private let markCreationConsumed: @MainActor () -> Void

    init(
        personaService: PersonaService,
        personaRepository: PersonaRepository,
        pendingJobStore: PendingPersonaJobStore,
        observerFactory: @escaping () -> PersonaJobObserving = { PersonaJobObserver() },
        markCreationConsumed: (@MainActor () -> Void)? = nil,
        activityTracker: PersonaCreationActivityTracking? = nil,
        onCreationSuccess: @escaping @MainActor () -> Void = {}
    ) {
        self.personaService = personaService
        self.personaRepository = personaRepository
        self.pendingJobStore = pendingJobStore
        self.observerFactory = observerFactory
        self.onCreationSuccess = onCreationSuccess
        self.activityTracker = activityTracker ?? PersonaCreationActivity.shared
        self.markCreationConsumed = markCreationConsumed ?? { PersonaCreationLedger.markFreeCreateConsumed() }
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
        guard generationPhase != .complete, generationPhase != .generating else { return }
        createCancelled = false
        cancellationError = nil
        let requestID = UUID().uuidString
        activeRequestID = requestID
        activeUid = uid
        generationPhase = .generating

        let snapshot = input.snapshot
        do {
            try pendingJobStore.markPending(.create, inputSnapshot: snapshot, requestID: requestID)
        } catch {
            generationPhase = .failed("We couldn't save your creation progress. Please try again.")
            return
        }

        hasLiveActivity = await activityTracker.start(requestID: requestID, personaName: snapshot.displayName, startedAt: .now)
        guard !createCancelled, activeRequestID == requestID else { return }
        let observer = observerFactory()
        activeObserver = observer
        let stream = observer.observe(uid: uid, expectedKind: .create, mode: .freshStart, requestID: requestID)

        let callableTask = Task<Void, Error> { [personaService] in
            do {
                _ = try await personaService.onboardCreatePersona(snapshot, uid: uid, requestID: requestID)
            } catch {
                // Access rejection can happen before a job document exists.
                // End the listener immediately instead of waiting eleven minutes.
                if case PersonaBackendError.creationRejected = error,
                   self.activeRequestID == requestID,
                   !self.createCancelled, !self.isCancelling, self.generationPhase != .complete {
                    self.generationPhase = .failed(error.localizedDescription)
                    self.clearPendingSafely()
                    observer.detach()
                    await self.activityTracker.finish(requestID: requestID, phase: .failed, headshot: nil)
                }
                throw error
            }
        }
        activeCreateTask = callableTask

        await consume(stream: stream, callableTask: callableTask, expectedKind: .create)
    }

    /// Re-attach to an in-flight job after a cold launch. Does not invoke
    /// the callable — the cloud function is already running server-side.
    func attachExistingCreateJob(uid: String) async {
        guard generationPhase != .complete else { return }
        generationPhase = .generating
        activeUid = uid
        activeRequestID = (try? pendingJobStore.current())?.requestID
        if let pending = try? pendingJobStore.current() {
            if let snapshot = pending.inputSnapshot { seed(input: snapshot) }
            if let requestID = pending.requestID {
                hasLiveActivity = await activityTracker.start(requestID: requestID, personaName: input.trimmedDisplayName, startedAt: pending.startedAt)
            }
        }

        let observer = observerFactory()
        activeObserver = observer
        let stream = observer.observe(uid: uid, expectedKind: .create, mode: .resumeExisting, requestID: activeRequestID)
        let noopTask = Task<Void, Error> { }
        await consume(stream: stream, callableTask: noopTask, expectedKind: .create)
    }

    func retry(uid: String) async {
        generationPhase = .idle
        generatedPersona = nil
        await generate(uid: uid)
    }

    /// Wait for server acknowledgement before leaving. This keeps a late
    /// generation from replacing a preset chosen after cancellation.
    func cancelCreate() async -> Bool {
        guard !isCancelling else { return false }
        if generationPhase == .complete { return false }
        guard let uid = activeUid, let requestID = activeRequestID else {
            cancelActiveCreate()
            return true
        }
        isCancelling = true
        // Removing the job restores the prior persona on the server. Detach
        // first so that snapshot cannot be mistaken for the new persona.
        activeObserver?.detach()
        cancellationError = nil
        defer { isCancelling = false }
        do {
            let completed = try await personaService.cancelPersonaCreation(uid: uid, requestID: requestID)
            if completed {
                Task { await self.attachExistingCreateJob(uid: uid) }
                return false
            }
            await activityTracker.finish(requestID: requestID, phase: .cancelled, headshot: nil)
            cancelActiveCreate()
            return true
        } catch {
            cancellationError = "Couldn't cancel yet. Check your connection and try again."
            Task { await self.attachExistingCreateJob(uid: uid) }
            return false
        }
    }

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
        let stream = observer.observe(uid: uid, expectedKind: .regenerateImages, mode: .freshStart, requestID: nil)

        let snapshot = input.snapshot
        let callableTask = Task<Void, Error> { [personaService] in
            do {
                _ = try await personaService.regeneratePersonaImages(uid: uid, snapshot: snapshot)
            } catch {
                if case PersonaBackendError.creationRejected = error {
                    self.regenerationPhase = .failed(error.localizedDescription)
                    self.clearPendingSafely()
                    observer.detach()
                }
                throw error
            }
        }

        var resolved = false
        for await outcome in stream {
            guard !createCancelled else { break }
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
        let consumedRequestID = activeRequestID
        var resolved = false
        for await outcome in stream {
            guard !createCancelled, activeRequestID == consumedRequestID else { break }
            switch outcome {
            case .running:
                continue
            case .readyAfterCreate(let persona):
                markCreationConsumed()
                onCreationSuccess()
                personaRepository.save(persona)
                generatedPersona = persona
                clearPendingSafely()
                // Hydrate before leaving this screen. If interrupted, the saved
                // descriptor lets launch/foreground recovery retry the downloads.
                await personaRepository.hydrateImages(force: true)
                if let requestID = activeRequestID {
                    await activityTracker.finish(requestID: requestID, phase: .ready, headshot: personaRepository.image(kind: .headshot))
                }
                // Publish completion last: navigation removes GeneratingView
                // and cancels its task, including any unfinished downloads.
                generationPhase = .complete
                callableTask.cancel()
                resolved = true
            case .failed(let reason):
                clearPendingSafely()
                callableTask.cancel()
                resolved = true
                generationPhase = .failed(reason)
                if let requestID = consumedRequestID {
                    await activityTracker.finish(requestID: requestID, phase: .failed, headshot: nil)
                }
            case .readyAfterRegenerate:
                continue
            }
            if resolved { break }
        }

        if !resolved, !createCancelled, !isCancelling, activeRequestID == consumedRequestID,
           case .failure(let error) = await callableTask.result {
            generationPhase = .failed(error.localizedDescription)
            clearPendingSafely()
        }

        if !isCancelling, activeRequestID == consumedRequestID {
            activeObserver = nil
            activeCreateTask = nil
        }
    }

    private func applyRegenerated(payload: PersonaJobOutcome.RegeneratePayload) {
        guard var current = personaRepository.persona else { return }
        current.apply(regenerate: payload)
        personaRepository.save(current)
        Task { @MainActor in
            await personaRepository.hydrateImages(force: true)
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
