import Foundation
import Testing
import PersonalPackage
@testable import My

@MainActor
struct StoreKitServiceTests {
    @Test func configurationContainsBothProductIds() {
        let config = StoreKitService.makeConfiguration()
        #expect(config.productIDs.contains("premium.weekly"))
        #expect(config.productIDs.contains("premium.yearly"))
        #expect(config.productIDs.count == 2)
    }

    @Test func subscriptionGroupIdMatchesPremium() {
        #expect(StoreKitService.subscriptionGroupID == "premium")
    }
}
