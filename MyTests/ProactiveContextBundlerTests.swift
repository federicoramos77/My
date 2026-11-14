import Foundation
import Testing
@testable import My

/// Asserts that the bundler clamps to the last 60 chat messages, projects
/// the persona faithfully, and stamps `localNow` in the supplied time zone
/// — these are the wire contracts the cron and Firestore TTL doc rely on.
struct ProactiveContextBundlerTests {
    private static func samplePersona() -> Persona {
        Persona(
            id: "main",
            displayName: "Mira",
            relationship: .friend,
            age: 28,
            gender: .woman,
            personalityTraits: ["warm", "curious"],
            interests: ["coffee"],
            textingStyle: .casual,
            textingFrequency: .medium,
            appearancePrompt: "warm smile, brown hair",
            backstory: nil,
            referenceStoragePath: nil,
            referenceURL: nil,
            headshotStoragePath: nil,
            headshotURL: nil,
            fullBodyStoragePath: nil,
            fullBodyURL: nil,
            createdAt: .now,
            updatedAt: .now,
            regenerateCount: 0
        )
    }

    private static func msg(_ id: String, _ role: ChatMessage.Role, _ text: String) -> ChatMessage {
        ChatMessage(
            id: id,
            role: role,
            text: text,
            createdAt: .now,
            clientCreatedAt: .now,
            status: .sent,
            meta: nil
        )
    }

    @Test func projectsPersonaIntoDTO() {
        let bundler = ProactiveContextBundler()
        let bundle = bundler.buildBundle(
            persona: Self.samplePersona(),
            history: [],
            memoryTexts: [],
            personaSelfFactTexts: []
        )
        #expect(bundle.persona.displayName == "Mira")
        #expect(bundle.persona.relationship == "friend")
        #expect(bundle.persona.gender == "woman")
        #expect(bundle.persona.textingStyle == "casual")
        #expect(bundle.persona.textingFrequency == "medium")
    }

    @Test func bundleKeepsLast60Messages() {
        let bundler = ProactiveContextBundler()
        let history = (0..<75).map { i in
            Self.msg("m\(i)", i % 2 == 0 ? .user : .assistant, "m\(i)")
        }
        let bundle = bundler.buildBundle(
            persona: Self.samplePersona(),
            history: history,
            memoryTexts: [],
            personaSelfFactTexts: []
        )
        #expect(bundle.history.count == 60)
        #expect(bundle.history.first?.text == "m15")
        #expect(bundle.history.last?.text == "m74")
    }

    @Test func bundleExcludesPendingAndFailedMessages() {
        let bundler = ProactiveContextBundler()
        func user(_ id: String, _ status: ChatMessage.Status) -> ChatMessage {
            ChatMessage(
                id: id,
                role: .user,
                text: id,
                createdAt: .now,
                clientCreatedAt: .now,
                status: status,
                meta: nil
            )
        }
        let history = [
            Self.msg("sent", .user, "sent"),
            user("queued", .queued),
            user("checking", .checking),
            user("failed", .failed),
            user("submitted", .submitted),
            Self.msg("reply", .assistant, "reply"),
        ]
        let bundle = bundler.buildBundle(
            persona: Self.samplePersona(),
            history: history,
            memoryTexts: [],
            personaSelfFactTexts: []
        )
        #expect(bundle.history.map(\.text) == ["sent", "submitted", "reply"])
    }

    @Test func passesMemoriesAndSelfFactsThrough() {
        let bundler = ProactiveContextBundler()
        let bundle = bundler.buildBundle(
            persona: Self.samplePersona(),
            history: [],
            memoryTexts: ["loves chai"],
            personaSelfFactTexts: ["my dog Bali"]
        )
        #expect(bundle.memories == ["loves chai"])
        #expect(bundle.personaSelfFacts == ["my dog Bali"])
    }

    @Test func computesLocalHourInGivenTimeZone() {
        let bundler = ProactiveContextBundler()
        // 2026-05-17 23:00:00 UTC == 2026-05-18 01:00 local in Europe/Madrid
        // (UTC+2 in May, no DST shift on that date) and == 11:00 next day
        // in Pacific/Auckland (UTC+12). Pick a zone whose offset is stable.
        let instant = ISO8601DateFormatter().date(from: "2026-05-17T23:00:00Z")!

        let madrid = bundler.buildBundle(
            persona: Self.samplePersona(),
            history: [],
            memoryTexts: [],
            personaSelfFactTexts: [],
            now: instant,
            timeZone: TimeZone(identifier: "Europe/Madrid")!
        )
        #expect(madrid.localNow.hour == 1)

        let utc = bundler.buildBundle(
            persona: Self.samplePersona(),
            history: [],
            memoryTexts: [],
            personaSelfFactTexts: [],
            now: instant,
            timeZone: TimeZone(identifier: "UTC")!
        )
        #expect(utc.localNow.hour == 23)
    }

    @Test func expandsPhotoBubblesToPlaceholderText() {
        let bundler = ProactiveContextBundler()
        let assistantPhoto = ChatMessage(
            id: "a1",
            role: .assistant,
            text: "look at this",
            createdAt: .now,
            clientCreatedAt: .now,
            status: .sent,
            meta: nil,
            imageData: Data([0x00]),
            imageScene: "kitchen at sunrise"
        )
        let userPhoto = ChatMessage(
            id: "u1",
            role: .user,
            text: "",
            createdAt: .now,
            clientCreatedAt: .now,
            status: .sent,
            meta: nil,
            imageData: Data([0x00])
        )
        let bundle = bundler.buildBundle(
            persona: Self.samplePersona(),
            history: [assistantPhoto, userPhoto],
            memoryTexts: [],
            personaSelfFactTexts: []
        )
        #expect(bundle.history[0].text == "look at this\n[I sent a photo: kitchen at sunrise]")
        #expect(bundle.history[1].text == "[I sent a photo]")
    }

    @Test func emitsISOWithFractionalSeconds() {
        let bundler = ProactiveContextBundler()
        let bundle = bundler.buildBundle(
            persona: Self.samplePersona(),
            history: [],
            memoryTexts: [],
            personaSelfFactTexts: []
        )
        // .withFractionalSeconds in the formatter — ISO8601 with millis.
        #expect(bundle.localNow.iso.contains("."))
    }
}
