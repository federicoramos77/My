import Foundation
import Testing
@testable import My

struct GeneratingCopyTests {
    @Test func hasAtLeastTwoLines() {
        #expect(GeneratingCopy.steps(for: .nonbinary).count >= 2)
    }

    @Test func everyLineIsNonEmpty() {
        #expect(GeneratingCopy.steps(for: .nonbinary).allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
    }

    @Test func copyUsesSelectedGenderAndAgreement() {
        #expect("Who \(Gender.woman.questionWithBe) to you?" == "Who is she to you?")
        #expect("What \(Gender.man.questionWithBe) into?" == "What is he into?")
        #expect("Who \(Gender.nonbinary.questionWithBe) to you?" == "Who are they to you?")
        #expect(GeneratingCopy.steps(for: .woman).contains("Gathering the people she loves…"))
        #expect(GeneratingCopy.steps(for: .woman).contains("Bringing her face into focus…"))
        #expect(GeneratingCopy.steps(for: .man).contains("Gathering the people he loves…"))
        #expect(GeneratingCopy.steps(for: .man).contains("Bringing his face into focus…"))
        #expect(GeneratingCopy.steps(for: .nonbinary).contains("Gathering the people they love…"))
        #expect(GeneratingCopy.steps(for: .nonbinary).contains("Bringing their face into focus…"))
    }

    @Test func stepIntervalIsPositive() {
        #expect(GeneratingCopy.stepInterval > 0)
    }
}
