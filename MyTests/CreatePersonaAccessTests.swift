import Testing
@testable import My

@MainActor
struct CreatePersonaAccessTests {
    @Test(arguments: [0, 1, 10, 20]) func subscriberCanEnterCreationRegardlessOfLifetimeCount(count: Int) {
        #expect(resolveCreatePersonaAccess(personasCreated: count, didConsumeFreeCreateLocally: true, isSubscribed: true) == .allowed)
    }

    @Test func subscriberWithUnknownCountDefersMonthlyAllowanceToBackend() {
        #expect(resolveCreatePersonaAccess(personasCreated: nil, didConsumeFreeCreateLocally: true, isSubscribed: true) == .allowed)
    }

    @Test func firstCustomCreationIsAllowed() {
        #expect(resolveCreatePersonaAccess(personasCreated: 0, didConsumeFreeCreateLocally: false) == .allowed)
    }

    @Test(arguments: [1, 2, 10]) func lifetimeCounterBlocksAnotherCreation(count: Int) {
        #expect(resolveCreatePersonaAccess(personasCreated: count, didConsumeFreeCreateLocally: false) == .alreadyCreated)
    }

    @Test func localSuccessBlocksBeforeServerRead() {
        #expect(resolveCreatePersonaAccess(personasCreated: nil, didConsumeFreeCreateLocally: true) == .alreadyCreated)
        #expect(resolveCreatePersonaAccess(personasCreated: 0, didConsumeFreeCreateLocally: true) == .alreadyCreated)
    }

    @Test func unknownCountDoesNotGrantCreation() {
        #expect(resolveCreatePersonaAccess(personasCreated: nil, didConsumeFreeCreateLocally: false) == .unavailable)
    }
}
