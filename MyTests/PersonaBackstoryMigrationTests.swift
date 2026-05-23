import Foundation
import Testing
@testable import My

struct PersonaBackstoryMigrationTests {
    @Test func decodesStructuredFamilyShape() throws {
        let json = """
        {
          "birthday": "1996-04-15",
          "birthplace": "Lisbon, Portugal",
          "currentCity": "Lisbon, Portugal",
          "family": {
            "mother": {
              "name": "Inês",
              "alive": true,
              "occupation": "teacher",
              "relationship": "warm"
            },
            "father": {
              "name": "Rui",
              "alive": true,
              "occupation": "bookshop owner",
              "relationship": "quiet"
            },
            "siblings": [
              { "name": "Tomás", "age": 24, "relationship": "younger brother" }
            ],
            "extended": "Grandparents in Sintra"
          },
          "education": "Lisbon University, design",
          "career": "Junior product designer",
          "closeFriends": [
            { "name": "Sofia", "howMet": "design school" }
          ],
          "currentRelationshipStatus": "single",
          "formativeMoments": ["Berlin gap year"],
          "quirks": ["black coffee"]
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(PersonaBackstory.self, from: json)
        #expect(decoded.family.mother.name == "Inês")
        #expect(decoded.family.father.name == "Rui")
        #expect(decoded.family.siblings.count == 1)
        #expect(decoded.family.siblings.first?.name == "Tomás")
        #expect(decoded.closeFriends.first?.name == "Sofia")
        #expect(decoded.currentRelationshipStatus == "single")
    }

    @Test func decodesLegacyStringFamilyAsPlaceholder() throws {
        // Pre-migration persona doc shape: family is a single free-text
        // string. The decoder should accept it and synthesise an empty
        // structured object so the rest of the app keeps working until the
        // server's chat-callable upgrade path replaces it.
        let json = """
        {
          "birthday": "1996-04-15",
          "birthplace": "Lisbon, Portugal",
          "currentCity": "Lisbon, Portugal",
          "family": "Eldest of two; mom's a teacher.",
          "education": "Studied design",
          "career": "Junior designer",
          "formativeMoments": [],
          "quirks": []
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(PersonaBackstory.self, from: json)
        #expect(decoded.family.mother.name.isEmpty)
        #expect(decoded.family.father.name.isEmpty)
        #expect(decoded.family.siblings.isEmpty)
        #expect(decoded.family.extended == "Eldest of two; mom's a teacher.")
        #expect(decoded.closeFriends.isEmpty)
        #expect(decoded.currentRelationshipStatus.isEmpty)
    }

    @Test func roundTripsThroughEncoderDecoder() throws {
        let original = Persona.preview.backstory!
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(PersonaBackstory.self, from: data)
        #expect(decoded == original)
    }

    @MainActor
    @Test func roundTripsThroughPersonaEntity() throws {
        let container = ChatStore.makeInMemoryContainer()
        let store = PersonaStore(container: container)
        let p = Persona.preview
        try store.upsert(p)
        let reloaded = try #require(try store.load())
        let roundTripped = try #require(reloaded.backstory)
        #expect(roundTripped.family.mother.name == p.backstory?.family.mother.name)
        #expect(roundTripped.closeFriends.count == (p.backstory?.closeFriends.count ?? 0))
        #expect(reloaded.notes == p.notes)
    }
}
