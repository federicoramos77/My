#if DEBUG
import SwiftUI
import SwiftData
import UIKit

/// Marketing wrapper around `ChatView` that recreates the production wiring
/// `ChatView.init(chat:persona:auth:turns:)` expects, then drops in the
/// bundled hero portrait so the chat header reads as a real face — not the
/// `PersonaMark` glyph the in-source previews show.
private struct AppStoreChatHost: View {
    let messages: [ChatMessage]
    let memories: [Memory]
    let persona: Persona
    let assets: AppStorePreviewHost.PersonaAssets

    private let container = PreviewSupport.makeContainer()

    var body: some View {
        let palette = Palette()
        let auth = AuthService.preview()
        let memoryRepo = PreviewSupport.memoryRepo(container: container, seed: memories)
        let selfFactRepo = PreviewSupport.personaSelfFactRepo(container: container)
        let personaRepo = AppStorePreviewHost.makePersonaRepo(persona: persona, assets: assets)
        let chatRepo = PreviewSupport.chatRepo(
            container: container,
            memories: memoryRepo,
            personaSelfFacts: selfFactRepo,
            seed: messages
        )
        let chatTurns = PreviewSupport.chatTurns(
            chat: chatRepo,
            persona: personaRepo,
            memories: memoryRepo,
            personaSelfFacts: selfFactRepo
        )
        let vm = ChatViewModel(chat: chatRepo, persona: personaRepo, auth: auth, turns: chatTurns)
        return ChatView(previewViewModel: vm)
            .environment(personaRepo)
            .environment(chatRepo)
            .environment(chatTurns)
            .environment(memoryRepo)
            .environment(selfFactRepo)
            .environment(auth)
            .environment(PersonaService(backend: MockPersonaBackend()))
            .environment(PendingPersonaJobStore(container: container))
            .environment(palette)
            .environment(PersonaService(backend: MockPersonaBackend()))
            .environment(PendingPersonaJobStore(container: container))
            .environment(StoreKitService())
            .preferredColorScheme(.dark)
    }
}

private enum AppStoreChatFixture {
    /// PNG bytes from `Assets.xcassets/Chats/...` for chat-time image messages.
    /// Returns empty `Data` (still valid for `hasImage`) if the asset is missing
    /// so the preview at least renders the empty bubble.
    static func imageData(named asset: String) -> Data {
        UIImage(named: asset)?.pngData() ?? Data()
    }

    /// Mira: realistic single-evening exchange with double-bubble runs, emoji,
    /// and two persona-sent POV photos (a coffee shop and a sunset balcony).
    /// Designed to read as "this is what real texting with Mira looks like" in
    /// a single hero shot.
    static let evening: [ChatMessage] = {
        let now = Date()
        func t(_ secondsAgo: Double) -> Date { now.addingTimeInterval(-secondsAgo) }

        var msgs: [ChatMessage] = []

        // Opening run — assistant double-bubble, user reply
        msgs.append(.assistant(id: "e1", text: "okay so", at: t(1_200)))
        msgs.append(.assistant(id: "e2", text: "I finally tried the bookshop café on rua das flores ☕", at: t(1_195)))
        msgs.append(.assistant(
            id: "e3",
            text: "",
            at: t(1_190),
            image: imageData(named: "01-persona-pov"),
            scene: "ceramic mug of latte on a marble counter, morning light",
            framing: .pov
        ))
        msgs.append(.user(id: "e4", text: "wait that looks so cozy 🥹", at: t(1_120)))
        msgs.append(.user(id: "e5", text: "how was it?", at: t(1_115)))

        // Assistant fires 3 in a row, then a question
        msgs.append(.assistant(id: "e6", text: "honestly so good", at: t(1_080)))
        msgs.append(.assistant(id: "e7", text: "they had that almond croissant you'd lose your mind over", at: t(1_075)))
        msgs.append(.assistant(id: "e8", text: "I read for like two hours and nobody bothered me 📖", at: t(1_070)))
        msgs.append(.assistant(id: "e9", text: "how was deep work today?", at: t(1_010)))

        // User reply
        msgs.append(.user(id: "e10", text: "rough start but I got there", at: t(950)))
        msgs.append(.user(id: "e11", text: "took the long way home through the park", at: t(945)))

        // Assistant warmth + sunset photo
        msgs.append(.assistant(id: "e12", text: "love that for you", at: t(910)))
        msgs.append(.assistant(id: "e13", text: "look at the sky right now from my balcony 🌅", at: t(900)))
        msgs.append(.assistant(
            id: "e14",
            text: "",
            at: t(895),
            image: imageData(named: "02-persona-pov"),
            scene: "sunset over Lisbon rooftops from a small balcony with string lights",
            framing: .pov
        ))

        // Closing exchange
        msgs.append(.user(id: "e15", text: "ok that's unfair, it's grey here", at: t(840)))
        msgs.append(.assistant(id: "e16", text: "come over then 😏", at: t(820)))
        msgs.append(.user(id: "e17", text: "tempting", at: t(800)))
        msgs.append(.assistant(id: "e18", text: "what are you making for dinner?", at: t(760)))

        return msgs
    }()

    /// John: late-morning exchange with a selfie attachment. The selfie sits
    /// near the bottom of the fixture on purpose — `ChatView` opens scrolled to
    /// the latest message, so the hero shot must live in the last ~6 messages
    /// to stay visible in the snapshot region.
    static let johnMorning: [ChatMessage] = {
        let now = Date()
        func t(_ secondsAgo: Double) -> Date { now.addingTimeInterval(-secondsAgo) }

        var msgs: [ChatMessage] = []

        // Opening exchange (above the fold)
        msgs.append(.assistant(id: "j1", text: "morning", at: t(1_400)))
        msgs.append(.assistant(id: "j2", text: "what's the plan today?", at: t(1_395)))
        msgs.append(.user(id: "j3", text: "writing all day", at: t(1_340)))
        msgs.append(.user(id: "j4", text: "deadline tuesday 😩", at: t(1_335)))
        msgs.append(.assistant(id: "j5", text: "okay then I'll leave you alone", at: t(1_280)))
        msgs.append(.assistant(id: "j6", text: "but go for a walk at lunch yeah?", at: t(1_275)))
        msgs.append(.user(id: "j7", text: "fine. deal", at: t(1_220)))

        // Visible region — selfie + reactions sit at the bottom
        msgs.append(.assistant(id: "j8", text: "btw quick check-in", at: t(820)))
        msgs.append(.assistant(id: "j9", text: "just got back from the gym, finally tried that new coffee place 😅", at: t(815)))
        msgs.append(.assistant(
            id: "j10",
            text: "",
            at: t(810),
            image: imageData(named: "01-chad-selfie"),
            scene: "post-workout kitchen selfie, soft morning light",
            framing: .selfie
        ))
        msgs.append(.user(id: "j11", text: "okay look at you 💪", at: t(720)))
        msgs.append(.user(id: "j12", text: "I haven't even left the house", at: t(715)))
        msgs.append(.assistant(id: "j13", text: "lol", at: t(660)))
        msgs.append(.assistant(id: "j14", text: "you said the same thing last saturday 😂", at: t(655)))

        return msgs
    }()

    /// Sol: late-afternoon check-in that lands on a rooftop golden-hour selfie.
    /// Same shape as `johnMorning` — the selfie + reactions live in the last
    /// ~6 messages so they stay inside the bottom-anchored snapshot region.
    static let solRooftop: [ChatMessage] = {
        let now = Date()
        func t(_ secondsAgo: Double) -> Date { now.addingTimeInterval(-secondsAgo) }

        var msgs: [ChatMessage] = []

        // Opening exchange (above the fold)
        msgs.append(.assistant(id: "s1", text: "hey you", at: t(1_400)))
        msgs.append(.assistant(id: "s2", text: "did you survive the monday calls 😮‍💨", at: t(1_395)))
        msgs.append(.user(id: "s3", text: "barely lol", at: t(1_340)))
        msgs.append(.user(id: "s4", text: "back to back since 9", at: t(1_335)))
        msgs.append(.assistant(id: "s5", text: "ok that settles it", at: t(1_280)))
        msgs.append(.assistant(id: "s6", text: "you're getting a drink tonight, no arguments", at: t(1_275)))
        msgs.append(.user(id: "s7", text: "you're not wrong", at: t(1_220)))

        // Visible region — selfie + reactions sit at the bottom
        msgs.append(.assistant(id: "s8", text: "made it to the rooftop before the good light disappeared ✨", at: t(820)))
        msgs.append(.assistant(
            id: "s9",
            text: "",
            at: t(815),
            image: imageData(named: "04-sol-selfie"),
            scene: "rooftop bar at golden hour, city skyline behind, drink in hand",
            framing: .selfie
        ))
        msgs.append(.user(id: "s10", text: "okay the sky is showing off 🌇", at: t(720)))
        msgs.append(.user(id: "s11", text: "save me a seat?", at: t(715)))
        msgs.append(.assistant(id: "s12", text: "always", at: t(660)))
        msgs.append(.assistant(id: "s13", text: "first round's on me if you leave now 🍸", at: t(655)))

        return msgs
    }()
}

private extension ChatMessage {
    static func assistant(id: String, text: String, at date: Date) -> ChatMessage {
        ChatMessage(
            id: id, role: .assistant, text: text,
            createdAt: date, clientCreatedAt: date,
            status: .sent, meta: nil
        )
    }

    static func user(id: String, text: String, at date: Date) -> ChatMessage {
        ChatMessage(
            id: id, role: .user, text: text,
            createdAt: date, clientCreatedAt: date,
            status: .sent, meta: nil
        )
    }

    static func assistant(
        id: String,
        text: String,
        at date: Date,
        image: Data,
        scene: String,
        framing: PhotoFraming
    ) -> ChatMessage {
        ChatMessage(
            id: id, role: .assistant, text: text,
            createdAt: date, clientCreatedAt: date,
            status: .sent, meta: nil,
            imageData: image,
            imageMimeType: "image/png",
            imageScene: scene,
            imageFraming: framing
        )
    }
}

/// John persona — male, curly dark hair, beard. Used by the selfie-chat hero
/// because the bundled selfie assets visually match him.
private let appStoreJohnPersona = Persona(
    id: "main",
    displayName: "John",
    relationship: .friend,
    age: 34,
    gender: .man,
    personalityTraits: ["loyal", "playful", "supportive", "confident"],
    interests: ["fitness", "coffee", "writing"],
    textingStyle: .casual,
    textingFrequency: .high,
    appearancePrompt: "curly dark hair, short beard, warm smile",
    backstory: nil,
    referenceStoragePath: nil,
    referenceURL: nil,
    headshotStoragePath: nil,
    headshotURL: nil,
    fullBodyStoragePath: nil,
    fullBodyURL: nil,
    createdAt: .now,
    updatedAt: .now,
    regenerateCount: 0,
    timezone: "Europe/Lisbon"
)

/// Sol persona — dark-haired woman with bangs, black tee, layered necklaces,
/// small tattoo. Used by the rooftop selfie-chat hero because the bundled
/// `example-2` portrait + `04-sol-selfie` asset visually match her.
private let appStoreSolPersona = Persona(
    id: "main",
    displayName: "Sol",
    relationship: .friend,
    age: 31,
    gender: .woman,
    personalityTraits: ["warm", "witty", "spontaneous", "grounded"],
    interests: ["photography", "city walks", "wine bars"],
    textingStyle: .casual,
    textingFrequency: .high,
    appearancePrompt: "short dark hair with bangs, black tee, layered necklaces, small forearm tattoo",
    backstory: nil,
    referenceStoragePath: nil,
    referenceURL: nil,
    headshotStoragePath: nil,
    headshotURL: nil,
    fullBodyStoragePath: nil,
    fullBodyURL: nil,
    createdAt: .now,
    updatedAt: .now,
    regenerateCount: 0,
    timezone: "Europe/Lisbon"
)

/// Full-screen marketing host driven by the `-AppStoreShot <name>` launch arg
/// (see `DebugFlags.appStoreShot`). Renders the selected fixture with the
/// system status bar + home indicator hidden so a simulator capture matches the
/// clean RenderPreview canvas the other hero screenshots were rendered at.
struct AppStoreShotScene: View {
    let name: String

    var body: some View {
        Group {
            switch name {
            case "personality":
                AppStorePreviewHost.personality
            case "interests":
                AppStorePreviewHost.interests
            case "persona-ready":
                AppStorePreviewHost.personaReady
            case "memories":
                AppStorePreviewHost.memories
            case "chat-sol":
                AppStoreChatHost(
                    messages: AppStoreChatFixture.solRooftop,
                    memories: Memory.previewSet,
                    persona: appStoreSolPersona,
                    assets: .sol
                )
            case "chat-selfie":
                AppStoreChatHost(
                    messages: AppStoreChatFixture.johnMorning,
                    memories: Memory.previewSet,
                    persona: appStoreJohnPersona,
                    assets: .john
                )
            case "chat":
                AppStoreChatHost(
                    messages: AppStoreChatFixture.evening,
                    memories: Memory.previewSet,
                    persona: .preview,
                    assets: .mira
                )
            default:
                Text("Unknown App Store scene: \(name)")
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
        .task {
            guard let token = ProcessInfo.processInfo.environment["MY_SCREENSHOT_RUN"] else { return }
            let receipt = URL.cachesDirectory.appending(path: "my-screenshot-ready")
            try? Data("\(token):\(name)".utf8).write(to: receipt, options: .atomic)
        }
    }
}

#Preview("AppStore – Chat") {
    AppStoreChatHost(
        messages: AppStoreChatFixture.evening,
        memories: Memory.previewSet,
        persona: .preview,
        assets: .mira
    )
}

#Preview("AppStore – Chat selfie") {
    AppStoreChatHost(
        messages: AppStoreChatFixture.johnMorning,
        memories: Memory.previewSet,
        persona: appStoreJohnPersona,
        assets: .john
    )
}

#Preview("AppStore – Chat Sol") {
    AppStoreChatHost(
        messages: AppStoreChatFixture.solRooftop,
        memories: Memory.previewSet,
        persona: appStoreSolPersona,
        assets: .sol
    )
}
#endif
