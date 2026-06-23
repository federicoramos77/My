import Foundation
import Testing
@testable import My

struct AsyncTimeoutTests {
    @Test func returnsValueWhenOperationFinishesInTime() async {
        let result = await withTimeoutOrNil(.seconds(5)) { 42 }
        #expect(result == 42)
    }

    @Test func returnsNilWhenOperationStalls() async {
        // A stalled read must be cut off and reported as nil so the caller can
        // fall back to local signals instead of blocking the UI forever.
        // Without the bound this test would hang for the full 10s sleep.
        let result: Int? = await withTimeoutOrNil(.milliseconds(50)) {
            try await Task.sleep(for: .seconds(10))
            return 7
        }
        #expect(result == nil)
    }
}
