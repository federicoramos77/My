import Foundation
import Testing
@testable import My

struct GeneratingCopyTests {
    @Test func hasAtLeastTwoLines() {
        #expect(GeneratingCopy.steps.count >= 2)
    }

    @Test func everyLineIsNonEmpty() {
        #expect(GeneratingCopy.steps.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
    }

    @Test func stepIntervalIsPositive() {
        #expect(GeneratingCopy.stepInterval > 0)
    }
}
