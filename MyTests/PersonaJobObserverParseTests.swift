import Foundation
import Testing
@testable import My

struct PersonaJobObserverParseTests {
    private static func runningCreateDoc() -> [String: Any] {
        [
            "displayName": "Mira",
            "relationship": "friend",
            "age": 28,
            "gender": "woman",
            "personalityTraits": ["warm", "curious"],
            "interests": ["coffee", "reading"],
            "textingStyle": "casual",
            "textingFrequency": "medium",
            "appearancePrompt": "warm smile, brown hair",
            "regenerateCount": 0,
            "job": [
                "kind": "create",
                "status": "running",
            ],
        ]
    }

    private static func readyDoc(regenerateCount: Int = 0) -> [String: Any] {
        [
            "displayName": "Mira",
            "relationship": "friend",
            "age": 28,
            "gender": "woman",
            "personalityTraits": ["warm", "curious"],
            "interests": ["coffee", "reading"],
            "textingStyle": "casual",
            "textingFrequency": "medium",
            "appearancePrompt": "warm smile, brown hair",
            "referenceStoragePath": "personas/u1/reference-abc.png",
            "referenceURL": "https://example.com/reference.png",
            "headshotStoragePath": "personas/u1/headshot-def.png",
            "headshotURL": "https://example.com/headshot.png",
            "fullBodyStoragePath": "personas/u1/fullbody-ghi.png",
            "fullBodyURL": "https://example.com/fullbody.png",
            "regenerateCount": regenerateCount,
        ]
    }

    @Test func runningCreateEmitsRunning() {
        let outcome = PersonaJobObserver.parse(
            data: Self.runningCreateDoc(),
            expectedKind: .create
        )
        #expect(outcome == .running)
    }

    @Test func absentJobAfterCreateEmitsReadyAfterCreate() {
        let outcome = PersonaJobObserver.parse(
            data: Self.readyDoc(regenerateCount: 0),
            expectedKind: .create
        )
        guard case .readyAfterCreate(let persona) = outcome else {
            Issue.record("Expected .readyAfterCreate, got \(String(describing: outcome))")
            return
        }
        #expect(persona.displayName == "Mira")
        #expect(persona.regenerateCount == 0)
    }

    @Test func failedCreateEmitsFailedWithMessage() {
        var doc = Self.runningCreateDoc()
        doc["job"] = [
            "kind": "create",
            "status": "failed",
            "error": "Couldn't generate this persona.",
        ]
        let outcome = PersonaJobObserver.parse(data: doc, expectedKind: .create)
        #expect(outcome == .failed(reason: "Couldn't generate this persona."))
    }

    @Test func failedCreateWithoutMessageFallsBackToDefault() {
        var doc = Self.runningCreateDoc()
        doc["job"] = ["kind": "create", "status": "failed"]
        let outcome = PersonaJobObserver.parse(data: doc, expectedKind: .create)
        #expect(outcome == .failed(reason: "Generation failed."))
    }

    @Test func mismatchedJobKindIsIgnored() {
        var doc = Self.runningCreateDoc()
        doc["job"] = ["kind": "regenerateImages", "status": "running"]
        let outcome = PersonaJobObserver.parse(data: doc, expectedKind: .create)
        #expect(outcome == nil)
    }

    @Test func readyAfterRegenerateEmitsURLsAndCount() {
        let outcome = PersonaJobObserver.parse(
            data: Self.readyDoc(regenerateCount: 2),
            expectedKind: .regenerateImages
        )
        guard case .readyAfterRegenerate(let payload) = outcome else {
            Issue.record("Expected .readyAfterRegenerate, got \(String(describing: outcome))")
            return
        }
        #expect(payload.headshotURL.absoluteString == "https://example.com/headshot.png")
        #expect(payload.fullBodyURL.absoluteString == "https://example.com/fullbody.png")
        #expect(payload.regenerateCount == 2)
    }

    @Test func incompleteCreateDocReturnsNil() {
        let doc: [String: Any] = ["regenerateCount": 0]
        let outcome = PersonaJobObserver.parse(data: doc, expectedKind: .create)
        #expect(outcome == nil)
    }
}
