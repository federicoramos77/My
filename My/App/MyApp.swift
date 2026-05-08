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
    @State private var palette = Palette()
    @State private var push: PushService
    @State private var proactive: ProactiveOrchestrator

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
        let personaRepo = PersonaRepository(store: personaStore)
        _persona = State(initialValue: personaRepo)
        let memoryRepo = MemoryRepository(store: memoryStore)
        _memories = State(initialValue: memoryRepo)
        let repo = ChatRepository(
            store: chatStore,
            streamer: FirebaseChatStreamer(),
            memories: memoryRepo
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
            personaSource: { personaRepo.persona }
        )
        _proactive = State(initialValue: orchestrator)

        // All stored properties initialized — `self.appDelegate` is now safe.
        appDelegate.pushService = pushService
        appDelegate.proactiveOrchestrator = orchestrator
    }

    var body: some Scene {
        WindowGroup {
            RootHost(personaService: personaService)
                .environment(auth)
                .environment(authManager)
                .environment(persona)
                .environment(router)
                .environment(chat)
                .environment(memories)
                .environment(palette)
                .environment(push)
                .environment(proactive)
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
                    _ = await (p, c, m)
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    guard phase == .active else { return }
                    Task { await proactive.syncTimeZoneIfNeeded() }
                }
        }
    }
}
