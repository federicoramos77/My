import Foundation
import PersonalFirebase
import Testing
@testable import My

struct ReplyDocStateTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func freshGeneratingDocIsLive() {
        let state = ReplyDocState(data: ["status": "generating", "claimedAt": Timestamp(date: now - 120)], now: now)
        #expect(state == .live)
    }

    @Test func freshDeliveringDocIsLive() {
        let state = ReplyDocState(data: ["status": "delivering", "claimedAt": Timestamp(date: now - 30)], now: now)
        #expect(state == .live)
    }

    @Test func staleGeneratingDocIsReclaimable() {
        let state = ReplyDocState(data: ["status": "generating", "claimedAt": Timestamp(date: now - 700)], now: now)
        #expect(state == .reclaimable)
    }

    @Test func generatingDocWithoutTimestampIsReclaimable() {
        #expect(ReplyDocState(data: ["status": "generating"], now: now) == .reclaimable)
    }

    @Test func legacyDocFallsBackToCreatedAt() {
        let fresh = ReplyDocState(data: ["status": "delivering", "createdAt": Timestamp(date: now - 60)], now: now)
        let stale = ReplyDocState(data: ["status": "delivering", "createdAt": Timestamp(date: now - 900)], now: now)
        #expect(fresh == .live)
        #expect(stale == .reclaimable)
    }

    @Test func acceptsPlainDates() {
        #expect(ReplyDocState(data: ["status": "generating", "claimedAt": now - 120], now: now) == .live)
    }

    @Test func errorDocIsReclaimable() {
        let state = ReplyDocState(data: ["status": "error", "claimedAt": Timestamp(date: now - 5)], now: now)
        #expect(state == .reclaimable)
    }

    @Test func doneDocIsDone() {
        let state = ReplyDocState(data: ["status": "done", "claimedAt": Timestamp(date: now - 5000)], now: now)
        #expect(state == .done)
    }

    @Test func missingDocIsMissing() {
        #expect(ReplyDocState(data: nil, now: now) == .missing)
    }
}
