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
        // Must match the `subscriptionGroupID` in the .storekit config files
        // (Local.storekit / Connect.storekit) — the real App Store Connect group id.
        #expect(StoreKitService.subscriptionGroupID == "22077285")
    }
}
