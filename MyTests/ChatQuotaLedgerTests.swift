import Testing
@testable import My

struct ChatQuotaLedgerTests {
    @Test func carryAccumulates() {
        let ledger = InMemoryChatQuotaLedger()
        #expect(ledger.carriedUserMessageCount == 0)
        ledger.carry(4)
        ledger.carry(3)
        #expect(ledger.carriedUserMessageCount == 7)
    }

    @Test func carryIgnoresNegative() {
        let ledger = InMemoryChatQuotaLedger()
        ledger.carry(-5)
        #expect(ledger.carriedUserMessageCount == 0)
    }
}

/// Test double mirroring the UserDefaults impl without touching disk.
final class InMemoryChatQuotaLedger: ChatQuotaLedger, @unchecked Sendable {
    private var value = 0
    var carriedUserMessageCount: Int { value }
    func carry(_ count: Int) { value += max(0, count) }
}
