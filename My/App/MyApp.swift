import SwiftUI
import SwiftData
import PersonalFirebase
import PersonalPackage
import PersonalDiagnostics

@main
struct MyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let chatContainer: ModelContainer

    @State private var authManager: IdentityManager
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
    @State private var proactiveResponses: ProactiveResponseRepository
    @State private var chatRecovery: ChatResponseRecoveryRepository
    @State private var pendingJobStore: PendingPersonaJobStore
    @State private var presets: PresetPersonaRepository
    @State private var moderation: ModerationService
    @State private var storeKit = StoreKitService()
    @State private var entitlementMirror: EntitlementMirror
    @State private var presence = PresenceService()
    @State private var featureFlags = FeatureFlags()

    init() {
        PersonalDiagnostics.start()
        AppDiagnostics.lifecycle.info("App services initializing")
        // Configure Firebase before wiring services that use its SDKs.
        FirebaseBootstrap.configure()
        let manager = IdentityManager()
        _authManager = State(initialValue: manager)
        _auth = State(initialValue: AuthService(manager: manager))
        _moderation = State(initialValue: ModerationService())
        _entitlementMirror = State(initialValue: EntitlementMirror(recorder: CallableEntitlementRecorder(identity: manager)))

        #if DEBUG
        let container = DebugFlags.appStoreShot == nil
            ? ChatStore.makeContainer()
            : ChatStore.makeInMemoryContainer()
        #else
        let container = ChatStore.makeContainer()
        #endif
        self.chatContainer = container
        let chatStore = ChatStore(container: container)
        let memoryStore = MemoryStore(container: container)
        let personaStore = PersonaStore(container: container)
        let pendingStore = PendingPersonaJobStore(container: container)
        _pendingJobStore = State(initialValue: pendingStore)
        let presetRepo = PresetPersonaRepository(fetch: FirstRunPresetFetcher.fetch)
        _presets = State(initialValue: presetRepo)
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
        let pushService = PushService(identity: manager)
        _push = State(initialValue: pushService)

        let orchestrator = ProactiveOrchestrator(
            chat: repo,
            memories: memoryRepo,
            personaSelfFacts: selfFactRepo,
            identity: manager,
            personaSource: { personaRepo.persona }
        )
        _proactive = State(initialValue: orchestrator)
        _proactiveResponses = State(
            initialValue: ProactiveResponseRepository(chat: repo)
        )
        _chatRecovery = State(
            initialValue: ChatResponseRecoveryRepository(chat: repo)
        )

        // All stored properties initialized — `self.appDelegate` is now safe.
        appDelegate.pushService = pushService
    }

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if CommandLine.arguments.contains("-PersonaActivityDemo") {
                    PersonaActivityDemoView()
                } else if let shot = DebugFlags.appStoreShot {
                    AppStoreShotScene(name: shot)
                } else {
                    rootHost
                }
                #else
                rootHost
                #endif
            }
            .onOpenURL { url in
                Task { await PersonaCreationActivity.shared.handleOpenURL(url) }
            }
        }
    }

    private var rootHost: some View {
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
                .environment(presets)
                .environment(featureFlags)
                .environment(palette)
                .environment(push)
                .environment(proactive)
                .environment(moderation)
                .environment(storeKit)
                .environment(entitlementMirror)
                .modelContainer(chatContainer)
                .preferredColorScheme(.dark)
                .tint(palette.accent)
                .softScrollEdges()
                .showSplashScreen(
                    background: Theme.Ink.surface,
                    imageName: "paywall-icon-\(HueOption.all.first { $0.value == palette.hue }?.id ?? HueOption.rose.id)",
                    for: reduceMotion ? .milliseconds(300) : .milliseconds(1200)
                )
                .task { await auth.signIn() }
                .task { await featureFlags.start() }
                .task {
                    await push.bootstrap()
                }
                .task(id: auth.currentUid) {
                    proactiveResponses.detach()
                    chatRecovery.detach()
                    guard let uid = auth.currentUid else { return }
                    Task { try? await AIConsentStore.shared.synchronize() }
                    async let p: () = persona.bootstrap(uid: uid)
                    async let c: () = chat.bootstrap(uid: uid)
                    async let m: () = memories.bootstrap()
                    async let s: () = personaSelfFacts.bootstrap()
                    _ = await (p, c, m, s)
                    proactiveResponses.attach(uid: uid)
                    // Run after chat.bootstrap so recovered bubbles upsert
                    // into a populated in-memory list rather than a hollow
                    // pre-load array.
                    chatRecovery.attach(uid: uid)
                    await self.runBackgroundRegenerateRecoveryIfNeeded(uid: uid)
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    presence.wireToScenePhase(phase)
                    switch phase {
                    case .active:
                        Task { try? await AIConsentStore.shared.synchronize() }
                        Task { await proactive.syncTimeZoneIfNeeded() }
                        Task { await push.clearDeliveredNotifications() }
                        Task {
                            guard persona.hasLoaded else { return }
                            await persona.hydrateImages()
                        }
                    case .background:
                        // Last reliable hook before iOS may suspend us: snap
                        // the latest chat tail + memories to the server so
                        // the proactive cron has something to generate from.
                        Task { await proactive.uploadContextSnapshot() }
                    case .inactive:
                        break
                    @unknown default:
                        break
                    }
                }
                .onChange(of: persona.persona?.textingFrequency) { oldValue, newValue in
                    guard oldValue != nil, newValue != nil else { return }
                    Task { await proactive.uploadContextSnapshot() }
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

    @MainActor
    private func runBackgroundRegenerateRecoveryIfNeeded(uid: String) async {
        guard
            let pending = try? pendingJobStore.current(),
            pending.kind == .regenerateImages
        else { return }
        let observer = PersonaJobObserver()
        let stream = observer.observe(uid: uid, expectedKind: .regenerateImages, mode: .resumeExisting)
        for await outcome in stream {
            switch outcome {
            case .running:
                continue
            case .readyAfterRegenerate(let payload):
                guard var current = persona.persona else {
                    try? pendingJobStore.clear()
                    return
                }
                current.apply(regenerate: payload)
                persona.save(current)
                await persona.hydrateImages(force: true)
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

#if DEBUG
#Preview("Vibe splash") {
    Theme.Ink.surface
        .showSplashScreen(
            background: Theme.Ink.surface,
            imageName: "paywall-icon-sage",
            for: .seconds(30)
        )
        .preferredColorScheme(.dark)
}
#endif
