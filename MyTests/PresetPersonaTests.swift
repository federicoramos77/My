import Foundation
import Testing
@testable import My

@MainActor
struct PresetPersonaTests {
    private func validDict() -> [String: Any] {
        [
            "order": 6,
            "gridTagline": "Steady hands.",
            "displayName": "Rosa",
            "relationship": "mentor",
            "age": 56,
            "gender": "woman",
            "personalityTraits": ["grounded", "warm"],
            "interests": ["meditation", "gardening"],
            "headshotURL": "https://example.com/head.webp",
            "fullBodyURL": "https://example.com/full.webp",
        ]
    }

    @Test func decodesFromFirestoreDictionary() throws {
        let preset = try #require(PresetPersona(presetId: "rosa", data: validDict()))
        #expect(preset.id == "rosa")
        #expect(preset.order == 6)
        #expect(preset.displayName == "Rosa")
        #expect(preset.relationship == .mentor)
        #expect(preset.age == 56)
        #expect(preset.gender == .woman)
        #expect(preset.personalityTraits == ["grounded", "warm"])
        #expect(preset.headshotURL?.absoluteString == "https://example.com/head.webp")
        #expect(preset.fullBodyURL?.absoluteString == "https://example.com/full.webp")
    }

    @Test func missingRequiredFieldReturnsNil() {
        var dict = validDict()
        dict.removeValue(forKey: "displayName")
        #expect(PresetPersona(presetId: "rosa", data: dict) == nil)
    }

    @Test func absentImageURLsDecodeToNil() throws {
        var dict = validDict()
        dict.removeValue(forKey: "headshotURL")
        dict.removeValue(forKey: "fullBodyURL")
        let preset = try #require(PresetPersona(presetId: "rosa", data: dict))
        #expect(preset.headshotURL == nil)
        #expect(preset.fullBodyURL == nil)
    }

    @Test func roundTripsThroughCodableForCaching() throws {
        let preset = try #require(PresetPersona(presetId: "rosa", data: validDict()))
        let data = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(PresetPersona.self, from: data)
        #expect(decoded == preset)
    }
}
