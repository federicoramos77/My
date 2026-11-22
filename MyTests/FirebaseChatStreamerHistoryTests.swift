import Testing
import Foundation
@testable import My

/// Covers `FirebaseChatStreamer.buildHistoryEntries(_:)`. The interesting
/// behavior is which user photos get their bytes shipped inline vs. collapsed
/// to a `[I sent a photo]` placeholder: bytes ride along for any photo in the
/// *unanswered tail* (the run of user messages since the last assistant
/// reply), and earlier photos collapse so the payload stays bounded.
struct FirebaseChatStreamerHistoryTests {
    private static let pngBytes = Data([0x01, 0x02, 0x03])
    private static var pngBase64: String { pngBytes.base64EncodedString() }

    @Test func userPhotoAsLastEntryShipsBytes() {
        let now = Date()
        let photo = userPhoto(id: "p1", now: now)

        let entries = FirebaseChatStreamer.buildHistoryEntries([photo])

        #expect(entries.count == 1)
        #expect(entries[0]["role"] as? String == "user")
        #expect(entries[0]["text"] as? String == "")
        #expect(entries[0]["imageBase64"] as? String == Self.pngBase64)
        #expect(entries[0]["imageMimeType"] as? String == "image/jpeg")
    }

    /// Regression: user sends a photo, then immediately sends a follow-up
    /// text bubble before the persona has replied. The photo is no longer
    /// the last entry — but it IS still in the unanswered tail, so its bytes
    /// must still ship. Previously this stripped the bytes and the model
    /// responded as if to an empty/imaginary photo.
    @Test func photoThenTextBeforeReplyStillShipsPhotoBytes() {
        let now = Date()
        let photo = userPhoto(id: "p1", now: now.addingTimeInterval(-2))
        let followUp = userText(id: "t1", text: "Very good", now: now)

        let entries = FirebaseChatStreamer.buildHistoryEntries([photo, followUp])

        #expect(entries.count == 2)
        // Photo: bytes preserved.
        #expect(entries[0]["role"] as? String == "user")
        #expect(entries[0]["imageBase64"] as? String == Self.pngBase64)
        #expect(entries[0]["imageMimeType"] as? String == "image/jpeg")
        // Follow-up: plain text, no image fields.
        #expect(entries[1]["role"] as? String == "user")
        #expect(entries[1]["text"] as? String == "Very good")
        #expect(entries[1]["imageBase64"] == nil)
    }

    /// Once an assistant reply has landed past a photo, that photo is no
    /// longer "unanswered" — collapse it to the placeholder so future turns
    /// don't keep re-shipping the same megabytes.
    @Test func photoBeforeAssistantReplyCollapsesToPlaceholder() {
        let now = Date()
        let photo = userPhoto(id: "p1", now: now.addingTimeInterval(-300))
        let reply = assistantText(id: "a1", text: "nice", now: now.addingTimeInterval(-200))
        let later = userText(id: "t1", text: "what next?", now: now)

        let entries = FirebaseChatStreamer.buildHistoryEntries([photo, reply, later])

        #expect(entries.count == 3)
        #expect(entries[0]["role"] as? String == "user")
        #expect(entries[0]["text"] as? String == "[I sent a photo]")
        #expect(entries[0]["imageBase64"] == nil)
        #expect(entries[1]["role"] as? String == "assistant")
        #expect(entries[1]["text"] as? String == "nice")
        #expect(entries[2]["role"] as? String == "user")
        #expect(entries[2]["text"] as? String == "what next?")
        #expect(entries[2]["imageBase64"] == nil)
    }

    /// Mixed scenario: an old photo the model already saw, then a reply,
    /// then a fresh photo + a text follow-up. Only the fresh photo (in the
    /// unanswered tail) ships bytes.
    @Test func onlyUnansweredTailPhotosShipBytes() {
        let now = Date()
        let oldPhoto = userPhoto(id: "p1", now: now.addingTimeInterval(-600))
        let reply = assistantText(id: "a1", text: "neat book", now: now.addingTimeInterval(-500))
        let newPhoto = userPhoto(id: "p2", now: now.addingTimeInterval(-30))
        let followUp = userText(id: "t1", text: "and this too", now: now)

        let entries = FirebaseChatStreamer.buildHistoryEntries([oldPhoto, reply, newPhoto, followUp])

        #expect(entries.count == 4)
        // Old photo collapsed.
        #expect(entries[0]["text"] as? String == "[I sent a photo]")
        #expect(entries[0]["imageBase64"] == nil)
        // Assistant reply unchanged.
        #expect(entries[1]["role"] as? String == "assistant")
        // New photo: bytes preserved.
        #expect(entries[2]["imageBase64"] as? String == Self.pngBase64)
        #expect(entries[2]["imageMimeType"] as? String == "image/jpeg")
        // Trailing text: plain.
        #expect(entries[3]["text"] as? String == "and this too")
        #expect(entries[3]["imageBase64"] == nil)
    }

    /// Assistant-sent photos always collapse to the placeholder (the bytes
    /// were generated server-side and never need to be reshipped), and if
    /// the persona "described" a scene when sending the photo, that scene
    /// rides along in the placeholder so the persona remembers where it was.
    @Test func assistantPhotoCollapsesWithScene() {
        let now = Date()
        let assistantPhoto = ChatMessage(
            id: "ap1",
            role: .assistant,
            text: "look at this",
            createdAt: now,
            clientCreatedAt: now,
            status: .sent,
            meta: nil,
            imageData: Self.pngBytes,
            imageMimeType: "image/jpeg",
            imageScene: "at my kitchen counter making coffee",
            imageFraming: .selfie
        )

        let entries = FirebaseChatStreamer.buildHistoryEntries([assistantPhoto])

        #expect(entries.count == 1)
        #expect(entries[0]["role"] as? String == "assistant")
        #expect(entries[0]["text"] as? String ==
            "look at this\n[I sent a photo: at my kitchen counter making coffee]")
        #expect(entries[0]["imageBase64"] == nil)
    }

    @Test func entriesCarrySentAtISO() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let messages = [
            userPhoto(id: "p0", now: now.addingTimeInterval(-600)),
            assistantText(id: "a1", text: "nice", now: now.addingTimeInterval(-300)),
            userText(id: "t1", text: "still there?", now: now.addingTimeInterval(-60)),
            userPhoto(id: "p1", now: now),
        ]

        let entries = FirebaseChatStreamer.buildHistoryEntries(messages)

        #expect(entries.count == messages.count)
        for (entry, message) in zip(entries, messages) {
            #expect(entry["sentAtISO"] as? String == ISO8601DateFormatter.chatRequestFormatter.string(from: message.createdAt))
        }
    }

    @Test func historyWindowIs60() {
        let now = Date()
        let seventyFive = (0..<75).map { userText(id: "m\($0)", text: "m\($0)", now: now) }

        let trimmed = FirebaseChatStreamer.trimmedHistory(seventyFive)

        #expect(ChatHistoryWindow.maxTurns == 60)
        #expect(trimmed.count == 60)
        #expect(trimmed.first?.id == "m15")
        #expect(trimmed.last?.id == "m74")
    }

    // MARK: - Helpers

    private func userPhoto(id: String, now: Date) -> ChatMessage {
        ChatMessage(
            id: id,
            role: .user,
            text: "",
            createdAt: now,
            clientCreatedAt: now,
            status: .sent,
            meta: nil,
            imageData: Self.pngBytes,
            imageMimeType: "image/jpeg"
        )
    }

    private func userText(id: String, text: String, now: Date) -> ChatMessage {
        ChatMessage(
            id: id,
            role: .user,
            text: text,
            createdAt: now,
            clientCreatedAt: now,
            status: .sent,
            meta: nil
        )
    }

    private func assistantText(id: String, text: String, now: Date) -> ChatMessage {
        ChatMessage(
            id: id,
            role: .assistant,
            text: text,
            createdAt: now,
            clientCreatedAt: now,
            status: .sent,
            meta: nil
        )
    }
}
