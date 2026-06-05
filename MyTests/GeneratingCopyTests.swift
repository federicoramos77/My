import Foundation
import Testing
@testable import My

struct GeneratingCopyTests {
    @Test func startsOnFirstLine() {
        #expect(GeneratingCopy.stepIndex(forElapsed: 0) == 0)
    }

    @Test func advancesOneLinePerInterval() {
        let interval = GeneratingCopy.stepInterval
        #expect(GeneratingCopy.stepIndex(forElapsed: interval - 0.5) == 0)
        #expect(GeneratingCopy.stepIndex(forElapsed: interval) == 1)
        #expect(GeneratingCopy.stepIndex(forElapsed: interval * 2) == 2)
        #expect(GeneratingCopy.stepIndex(forElapsed: interval * 3 + 1) == 3)
    }

    @Test func holdsOnFinalLine() {
        let lastIndex = GeneratingCopy.steps.count - 1
        let wayPastEnd = GeneratingCopy.stepInterval * Double(GeneratingCopy.steps.count + 20)
        #expect(GeneratingCopy.stepIndex(forElapsed: wayPastEnd) == lastIndex)
        // Exactly reaching the last interval boundary already shows the last line.
        let atLast = GeneratingCopy.stepInterval * Double(lastIndex)
        #expect(GeneratingCopy.stepIndex(forElapsed: atLast) == lastIndex)
    }

    @Test func clampsNegativeElapsedToFirstLine() {
        #expect(GeneratingCopy.stepIndex(forElapsed: -42) == 0)
    }

    @Test func guardsAgainstNonPositiveInterval() {
        #expect(GeneratingCopy.stepIndex(forElapsed: 100, interval: 0) == 0)
    }

    @Test func everyLineIsNonEmpty() {
        #expect(GeneratingCopy.steps.count >= 2)
        #expect(GeneratingCopy.steps.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
    }
}
