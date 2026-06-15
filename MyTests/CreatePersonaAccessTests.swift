import Testing
@testable import My

struct CreatePersonaAccessTests {
    @Test func firstCreateIsFreeForNonSubscriber() {
        let access = resolveCreatePersonaAccess(
            personasCreated: 0, didConsumeFreeCreateLocally: false, isSubscribed: false
        )
        #expect(access == .freeAllowed)
    }

    @Test func firstCreateIsFreeEvenForSubscriber() {
        let access = resolveCreatePersonaAccess(
            personasCreated: 0, didConsumeFreeCreateLocally: false, isSubscribed: true
        )
        #expect(access == .freeAllowed)
    }

    @Test func afterFreeNonSubscriberHitsPaywall() {
        let access = resolveCreatePersonaAccess(
            personasCreated: 1, didConsumeFreeCreateLocally: false, isSubscribed: false
        )
        #expect(access == .paywall)
    }

    @Test func afterFreeSubscriberProceeds() {
        let access = resolveCreatePersonaAccess(
            personasCreated: 1, didConsumeFreeCreateLocally: false, isSubscribed: true
        )
        #expect(access == .premiumAllowed)
    }

    @Test func localFlagConsumesFreeWhenServerCounterUnavailable() {
        // Reinstall lost the server counter read (defaulted to 0) but the
        // device already used its free create — the local flag still gates.
        let access = resolveCreatePersonaAccess(
            personasCreated: 0, didConsumeFreeCreateLocally: true, isSubscribed: false
        )
        #expect(access == .paywall)
    }

    @Test func localFlagSubscriberProceeds() {
        let access = resolveCreatePersonaAccess(
            personasCreated: 0, didConsumeFreeCreateLocally: true, isSubscribed: true
        )
        #expect(access == .premiumAllowed)
    }
}
