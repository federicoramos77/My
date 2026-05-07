import SwiftUI
import SwiftData
import PersonalFirebase

@main
struct MyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    private let chatContainer: ModelContainer

    @State private var authManager: AnonymousAuthManager
    @State private var auth: AuthService
    @State private var persona = PersonaRepository()
    @State private var router = AppRouter()
    @State private var personaService = PersonaService(backend: FirebasePersonaBackend())
    @State private var chat: ChatRepository
    @State private var palette = Palette()
    @State private var push: PushService

    init() {
        // Firebase MUST be configured before AnonymousAuthManager is created —
        // its init touches Auth.auth() / Firestore.firestore() immediately.
        FirebaseBootstrap.configure()
        let manager = AnonymousAuthManager()
        _authManager = State(initialValue: manager)
        _auth = State(initialValue: AuthService(manager: manager))

        let container = ChatStore.makeContainer()
        self.chatContainer = container
        let store = ChatStore(container: container)
        let repo = ChatRepository(store: store, streamer: FirebaseChatStreamer())
        _chat = State(initialValue: repo)

        // Wired in init so the AppDelegate has the PushService before FCM can
        // emit its first token — assigning later in a uid-keyed task races
        // against early `messaging(_:didReceiveRegistrationToken:)` callbacks.
        let pushService = PushService()
        _push = State(initialValue: pushService)
        appDelegate.pushService = pushService
    }

    var body: some Scene {
        WindowGroup {
            RootHost(personaService: personaService)
                .environment(auth)
                .environment(authManager)
                .environment(persona)
                .environment(router)
                .environment(chat)
                .environment(palette)
                .environment(push)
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
                    _ = await (p, c)
                }
        }
    }
}
