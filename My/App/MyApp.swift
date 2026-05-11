import SwiftUI
import SwiftData
import PersonalFirebase

@main
struct MyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    private let chatContainer: ModelContainer

    @State private var authManager: AnonymousAuthManager
    @State private var auth: AuthService
    @State private var persona: PersonaRepository
    @State private var router = AppRouter()
    @State private var personaService = PersonaService(backend: FirebasePersonaBackend())
    @State private var chat: ChatRepository
    @State private var memories: MemoryRepository
    @State private var personaSelfFacts: PersonaSelfFactRepository
    @State private var palette = Palette()
    @State private var push: PushService
    @State private var proactive: ProactiveOrchestrator
    @State private var pendingJobStore: PendingPersonaJobStore
    @State private var moderation = ModerationService()
    @State private var storeKit = StoreKitService()
    @State private var entitlementMirror = EntitlementMirror(recorder: CallableEntitlementRecorder())
    @State private var presence = PresenceService()

    init() {
        // Firebase MUST be configured before AnonymousAuthManager is created —
        // its init touches Auth.auth() / Firestore.firestore() immediately.
        FirebaseBootstrap.configure()
        let manager = AnonymousAuthManager()
        _authManager = State(initialValue: manager)
        _auth = State(initialValue: AuthService(manager: manager))

        let container = ChatStore.makeContainer()
        self.chatContainer = container
        let chatStore = ChatStore(container: container)
        let memoryStore = MemoryStore(container: container)
        let personaStore = PersonaStore(container: container)
        let pendingStore = PendingPersonaJobStore(container: container)
        _pendingJobStore = State(initialValue: pendingStore)
        let personaSelfFactStore = PersonaSelfFactStore(container: container)
        let personaRepo = PersonaRepository(store: personaStore)
        _persona = State(initialValue: personaRepo)
        let memoryRepo = MemoryRepository(store: memoryStore)
        _memories = State(initialValue: memoryRepo)
        let selfFactRepo = PersonaSelfFactRepository(store: personaSelfFactStore)
        _personaSelfFacts = State(initialValue: selfFactRepo)
        let repo = ChatRepository(
            store: chatStore,
            streamer: FirebaseChatStreamer(),
            memories: memoryRepo,
            personaSelfFacts: selfFactRepo
        )
        _chat = State(initialValue: repo)

        // Wired in init so the AppDelegate has the PushService before FCM can
        // emit its first token — assigning later in a uid-keyed task races
        // against early `messaging(_:didReceiveRegistrationToken:)` callbacks.
        let pushService = PushService()
        _push = State(initialValue: pushService)

        // Same wire-now-not-later motivation: a silent push can arrive before
        // any SwiftUI .task runs (e.g. cold launch from the OS waking us).
        let orchestrator = ProactiveOrchestrator(
            chat: repo,
            memories: memoryRepo,
            personaSelfFacts: selfFactRepo,
            personaSource: { personaRepo.persona }
        )
        _proactive = State(initialValue: orchestrator)

        // All stored properties initialized — `self.appDelegate` is now safe.
        appDelegate.pushService = pushService
        appDelegate.proactiveOrchestrator = orchestrator
    }

    var body: some Scene {
        WindowGroup {
            RootHost(
                personaService: personaService,
                pendingJobStore: pendingJobStore
            )
                .environment(auth)
                .environment(authManager)
                .environment(persona)
                .environment(personaService)
                .environment(router)
                .environment(chat)
                .environment(memories)
                .environment(personaSelfFacts)
                .environment(pendingJobStore)
                .environment(palette)
                .environment(push)
                .environment(proactive)
                .environment(moderation)
                .environment(storeKit)
                .environment(entitlementMirror)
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
                    await self.runBackgroundRegenerateRecoveryIfNeeded(uid: uid)
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    presence.wireToScenePhase(phase)
                    guard phase == .active else { return }
                    Task { await proactive.syncTimeZoneIfNeeded() }
                    Task { await push.clearDeliveredNotifications() }
                }
                .task(id: storeKit.isSubscribed) {
                    let active = storeKit.isSubscribed
                    let productId = storeKit.activeProductID
                    let expiresAt = storeKit.activeExpiresAt
                    await entitlementMirror.handleChange(
                        active: active,
                        productId: productId,
                        expiresAt: expiresAt
                    )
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
}
