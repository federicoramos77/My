#if DEBUG
import Foundation
import SwiftData
import SwiftUI
import UIKit

/// Shared scaffolding for SwiftUI previews. Each helper builds an in-memory
/// SwiftData container so previews never touch the real persistence layer.
/// Call sites use these instead of inlining the same 5-line repo setup.
enum PreviewSupport {
    /// Fresh in-memory container shared across the repos a preview needs.
    static func makeContainer() -> ModelContainer {
        ChatStore.makeInMemoryContainer()
    }

    /// Top-leading → bottom-trailing linear gradient as a `UIImage`. Used by
    /// preview stubs that need a stand-in for a real photo.
    static func gradientImage(size: CGSize, colors: [UIColor]) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            guard let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors.map(\.cgColor) as CFArray,
                locations: nil
            ) else { return }
            ctx.cgContext.drawLinearGradient(
                gradient,
                start: .zero,
                end: CGPoint(x: size.width, y: size.height),
                options: []
            )
        }
    }

    /// JPEG-encoded variant of `gradientImage(size:colors:)` for previews
    /// that pass `Data` (e.g. `ChatMessage.imageData`).
    static func gradientJPEG(
        size: CGSize,
        colors: [UIColor],
        quality: CGFloat = 0.6
    ) -> Data {
        gradientImage(size: size, colors: colors).jpegData(compressionQuality: quality) ?? Data()
    }

    static func personaRepo(
        container: ModelContainer = makeContainer(),
        persona: Persona? = .preview
    ) -> PersonaRepository {
        let store = PersonaStore(container: container)
        let repo = PersonaRepository(store: store)
        repo.setForPreview(persona)
        return repo
    }

    static func memoryRepo(
        container: ModelContainer = makeContainer(),
        seed: [Memory] = []
    ) -> MemoryRepository {
        let store = MemoryStore(container: container)
        let repo = MemoryRepository(store: store)
        repo.setForPreview(seed)
        return repo
    }

    static func chatRepo(
        container: ModelContainer = makeContainer(),
        memories: MemoryRepository? = nil,
        personaSelfFacts: PersonaSelfFactRepository? = nil,
        seed: [ChatMessage] = []
    ) -> ChatRepository {
        let memRepo = memories ?? memoryRepo(container: container)
        let selfRepo = personaSelfFacts ?? personaSelfFactRepo(container: container)
        let chatStore = ChatStore(container: container)
        let repo = ChatRepository(
            store: chatStore,
            streamer: MockChatStreamer(),
            memories: memRepo,
            personaSelfFacts: selfRepo
        )
        repo.setForPreview(seed)
        return repo
    }

    static func personaSelfFactRepo(
        container: ModelContainer = makeContainer(),
        seed: [PersonaSelfFact] = []
    ) -> PersonaSelfFactRepository {
        let store = PersonaSelfFactStore(container: container)
        let repo = PersonaSelfFactRepository(store: store)
        repo.setForPreview(seed)
        return repo
    }

    static func chatTurns(
        chat: ChatRepository,
        persona: PersonaRepository,
        memories: MemoryRepository,
        personaSelfFacts: PersonaSelfFactRepository
    ) -> ChatTurnCoordinator {
        ChatTurnCoordinator(
            chat: chat,
            persona: persona,
            memories: memories,
            personaSelfFacts: personaSelfFacts,
            moderation: PreviewModeration()
        )
    }
}

/// Passes every message so previews never reach the `moderate` callable.
final class PreviewModeration: ModerationChecking {
    func check(_ text: String) async throws {}
}

// MARK: - Preview seed factories

extension Memory {
    static let previewUserPinned = Memory(
        id: "mem-1",
        text: "Lives in Lisbon, Portugal",
        importance: 1.0,
        createdAt: Date().addingTimeInterval(-86_400 * 14),
        updatedAt: Date().addingTimeInterval(-86_400 * 14),
        source: .auto,
        personaId: Persona.defaultId,
        isEnabled: true
    )

    static let previewAutoHigh = Memory(
        id: "mem-2",
        text: "Has a dog named Maple, age 5",
        importance: 0.85,
        createdAt: Date().addingTimeInterval(-86_400 * 9),
        updatedAt: Date().addingTimeInterval(-86_400 * 9),
        source: .auto,
        personaId: Persona.defaultId,
        isEnabled: true
    )

    static let previewAutoMedium = Memory(
        id: "mem-3",
        text: "Drinks black coffee, no sugar",
        importance: 0.55,
        createdAt: Date().addingTimeInterval(-86_400 * 4),
        updatedAt: Date().addingTimeInterval(-86_400 * 4),
        source: .auto,
        personaId: Persona.defaultId,
        isEnabled: true
    )

    static let previewAutoLowDisabled = Memory(
        id: "mem-4",
        text: "Mentioned a trip to Porto last weekend",
        importance: 0.30,
        createdAt: Date().addingTimeInterval(-86_400 * 2),
        updatedAt: Date().addingTimeInterval(-86_400 * 2),
        source: .auto,
        personaId: Persona.defaultId,
        isEnabled: true
    )

    static let previewSet: [Memory] = [
        .previewUserPinned, .previewAutoHigh, .previewAutoMedium, .previewAutoLowDisabled,
    ]

    /// Synthetic memories sized to fill the repo to a target count, for
    /// previews that exercise the "at cap" affordances.
    static func previewCapFiller(count: Int) -> [Memory] {
        let now = Date()
        return (0..<count).map { i in
            Memory(
                id: "cap-\(i)",
                text: "Memory #\(i + 1) — auto-extracted fact about the user",
                importance: Double(i % 7) / 10.0 + 0.3,
                createdAt: now.addingTimeInterval(-Double(i) * 3_600),
                updatedAt: now.addingTimeInterval(-Double(i) * 3_600),
                source: i.isMultiple(of: 4) ? .user : .auto,
                personaId: Persona.defaultId,
                isEnabled: true
            )
        }
    }
}

extension PersonaSelfFact {
    static let previewIdentity = PersonaSelfFact(
        id: "self-1",
        text: "My mom's name is Inês — she's a primary school teacher.",
        importance: 0.95,
        createdAt: Date().addingTimeInterval(-86_400 * 12),
        updatedAt: Date().addingTimeInterval(-86_400 * 12),
        kind: .identity,
        personaId: Persona.defaultId,
        firstMentionedInTurn: "abc123"
    )

    static let previewAnecdote = PersonaSelfFact(
        id: "self-2",
        text: "Got completely lost in Berlin once trying to find a bookshop and ended up at a jazz bar instead. Stayed till 2am.",
        importance: 0.7,
        createdAt: Date().addingTimeInterval(-86_400 * 5),
        updatedAt: Date().addingTimeInterval(-86_400 * 5),
        kind: .anecdote,
        personaId: Persona.defaultId,
        firstMentionedInTurn: "def456"
    )

    static let previewPreference = PersonaSelfFact(
        id: "self-3",
        text: "Can't stand cilantro — tastes like soap.",
        importance: 0.55,
        createdAt: Date().addingTimeInterval(-86_400 * 3),
        updatedAt: Date().addingTimeInterval(-86_400 * 3),
        kind: .preference,
        personaId: Persona.defaultId,
        firstMentionedInTurn: "ghi789"
    )

    static let previewOngoing = PersonaSelfFact(
        id: "self-4",
        text: "Trying to learn piano lately — slow going but enjoying it.",
        importance: 0.5,
        createdAt: Date().addingTimeInterval(-86_400),
        updatedAt: Date().addingTimeInterval(-86_400),
        kind: .ongoing,
        personaId: Persona.defaultId,
        firstMentionedInTurn: "jkl012"
    )

    static let previewSet: [PersonaSelfFact] = [
        .previewIdentity, .previewAnecdote, .previewPreference, .previewOngoing,
    ]
}

extension ChatMessage {
    static let previewConversation: [ChatMessage] = {
        let base = Date().addingTimeInterval(-1_800)
        return [
            ChatMessage(
                id: "c1", role: .assistant,
                text: "hey :) how's your morning going?",
                createdAt: base, clientCreatedAt: base, status: .sent, meta: nil
            ),
            ChatMessage(
                id: "c2", role: .user,
                text: "honestly pretty slow, just got coffee",
                createdAt: base.addingTimeInterval(60),
                clientCreatedAt: base.addingTimeInterval(60),
                status: .sent, meta: nil
            ),
            ChatMessage(
                id: "c3", role: .assistant,
                text: "love that for you",
                createdAt: base.addingTimeInterval(120),
                clientCreatedAt: base.addingTimeInterval(120),
                status: .sent, meta: nil
            ),
            ChatMessage(
                id: "c4", role: .assistant,
                text: "what are you up to today?",
                createdAt: base.addingTimeInterval(122),
                clientCreatedAt: base.addingTimeInterval(122),
                status: .sent, meta: nil
            ),
            ChatMessage(
                id: "c5", role: .user,
                text: "deep work, then maybe a walk",
                createdAt: base.addingTimeInterval(220),
                clientCreatedAt: base.addingTimeInterval(220),
                status: .sent, meta: nil
            ),
        ]
    }()

    static let previewDeliveryFailures: [ChatMessage] = {
        let now = Date()
        func failed(
            _ id: String, _ text: String, secondsAgo: TimeInterval,
            _ failure: ChatMessage.Failure, responseId: String? = nil
        ) -> ChatMessage {
            let date = now.addingTimeInterval(-secondsAgo)
            return ChatMessage(
                id: id, role: .user, text: text,
                createdAt: date, clientCreatedAt: date,
                status: .failed, meta: responseId.map { ChatMessage.Meta(kind: nil, responseId: $0) },
                failure: failure
            )
        }
        return [
            failed("d1", "can you recommend a book for the walk?", secondsAgo: 90,
                   ChatMessage.Failure(.reply, code: "model_error"), responseId: "d1"),
            failed("d2", "also, what's a good podcast", secondsAgo: 60,
                   ChatMessage.Failure(.handoff, code: "offline")),
            failed("d3", "sorry, are you there?", secondsAgo: 40,
                   ChatMessage.Failure(.handoff, code: "offline")),
            failed("d4", "this one never got checked", secondsAgo: 20,
                   ChatMessage.Failure(.moderationUnavailable)),
        ]
    }()

    static let previewSendingFailedPair: [ChatMessage] = {
        let now = Date()
        return [
            ChatMessage(
                id: "f1", role: .user,
                text: "trying to send this",
                createdAt: now.addingTimeInterval(-30),
                clientCreatedAt: now.addingTimeInterval(-30),
                status: .checking, meta: nil
            ),
            ChatMessage(
                id: "f2", role: .user,
                text: "this one didn't go through",
                createdAt: now.addingTimeInterval(-10),
                clientCreatedAt: now.addingTimeInterval(-10),
                status: .failed, meta: nil,
                failure: ChatMessage.Failure(.moderationUnavailable)
            ),
        ]
    }()
}
#endif
