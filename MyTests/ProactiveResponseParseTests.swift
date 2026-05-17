import Foundation
import Testing
@testable import My

/// Exercises the Firestore-doc → `ParsedResponse` translation that
/// `ProactiveResponseRepository` performs on every newly-written
/// `proactiveResponses/{pingId}` doc. Pure transform — runs without
/// Firestore.
struct ProactiveResponseParseTests {
    private static func bubble(_ id: String, _ text: String, delay: Int = 0) -> [String: Any] {
        ["id": id, "text": text, "displayDelayMs": delay]
    }

    /// 1×1 transparent webp produced by `cwebp -lossless` — small enough to
    /// inline as base64 in test fixtures, large enough to round-trip
    /// through `Data(base64Encoded:)` cleanly.
    private static let tinyWebpBase64: String =
        "UklGRiQAAABXRUJQVlA4IBgAAAAwAQCdASoBAAEAAUAmJZACdLoB+AAA/v//AA=="

    @Test func parsesMinimalTextOnlyDocAsComplete() {
        let doc: [String: Any] = [
            "pingId": "p1",
            "archetype": "spontaneous",
            "bubbles": [Self.bubble("b1", "hey"), Self.bubble("b2", "you up?", delay: 1500)],
        ]
        let parsed = ProactiveResponseRepository.parse(data: doc)
        #expect(parsed?.pingId == "p1")
        #expect(parsed?.bubbles.count == 2)
        #expect(parsed?.bubbles[0].text == "hey")
        #expect(parsed?.bubbles[1].displayDelayMs == 1500)
        #expect(parsed?.image == nil)
        // No image expected for non-photo archetypes — doc is finished.
        #expect(parsed?.isComplete == true)
    }

    @Test func parsesInlineImageWhenPresent() {
        let doc: [String: Any] = [
            "pingId": "p2",
            "archetype": "photo-moment",
            "bubbles": [Self.bubble("b1", "look")],
            "image": [
                "base64Image": Self.tinyWebpBase64,
                "mimeType": "image/webp",
                "caption": "saw this",
            ],
        ]
        let parsed = ProactiveResponseRepository.parse(data: doc)
        #expect(parsed?.image?.mimeType == "image/webp")
        #expect(parsed?.image?.caption == "saw this")
        #expect((parsed?.image?.data.count ?? 0) > 0)
        #expect(parsed?.isComplete == true)
    }

    @Test func photoMomentWithoutImageYetIsPending() {
        // First `.added` snapshot for a photo-moment ping: text is there,
        // the cron's follow-up pass hasn't attached the image yet.
        let doc: [String: Any] = [
            "pingId": "p3",
            "archetype": "photo-moment",
            "bubbles": [Self.bubble("b1", "snap incoming")],
        ]
        let parsed = ProactiveResponseRepository.parse(data: doc)
        #expect(parsed?.image == nil)
        #expect(parsed?.isComplete == false)
    }

    @Test func tolerantImageWithoutCaption() {
        let doc: [String: Any] = [
            "pingId": "p4",
            "archetype": "photo-moment",
            "bubbles": [Self.bubble("b1", "yo")],
            "image": [
                "base64Image": Self.tinyWebpBase64,
                "mimeType": "image/webp",
            ],
        ]
        let parsed = ProactiveResponseRepository.parse(data: doc)
        #expect(parsed?.image?.caption == nil)
        #expect(parsed?.isComplete == true)
    }

    @Test func dropsMalformedBubblesButKeepsRest() {
        let doc: [String: Any] = [
            "pingId": "p5",
            "archetype": "spontaneous",
            "bubbles": [
                Self.bubble("b1", "first"),
                ["id": "b2", "text": "missing delay"], // dropped
                Self.bubble("b3", "third", delay: 800),
            ],
        ]
        let parsed = ProactiveResponseRepository.parse(data: doc)
        #expect(parsed?.bubbles.count == 2)
        #expect(parsed?.bubbles.map(\.id) == ["b1", "b3"])
    }

    @Test func returnsNilWhenAllBubblesMalformed() {
        let doc: [String: Any] = [
            "pingId": "p6",
            "bubbles": [["id": "only"]],
        ]
        #expect(ProactiveResponseRepository.parse(data: doc) == nil)
    }

    @Test func returnsNilWhenPingIdMissing() {
        let doc: [String: Any] = [
            "bubbles": [Self.bubble("b1", "hi")],
        ]
        #expect(ProactiveResponseRepository.parse(data: doc) == nil)
    }

    @Test func returnsNilWhenBubblesMissing() {
        let doc: [String: Any] = ["pingId": "p7"]
        #expect(ProactiveResponseRepository.parse(data: doc) == nil)
    }

    @Test func malformedImagePayloadDoesNotPoisonParse() {
        let doc: [String: Any] = [
            "pingId": "p8",
            "archetype": "photo-moment",
            "bubbles": [Self.bubble("b1", "hi")],
            "image": [
                // Missing base64Image — image dropped silently.
                "mimeType": "image/webp",
            ],
        ]
        let parsed = ProactiveResponseRepository.parse(data: doc)
        #expect(parsed != nil)
        #expect(parsed?.image == nil)
        // photo-moment + no image = still pending the follow-up update.
        #expect(parsed?.isComplete == false)
    }
}
