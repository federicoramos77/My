import Foundation
import StoreKit
import Observation
import PersonalPackage

@Observable
@MainActor
final class StoreKitService {
    static let subscriptionGroupID = "premium"
    static let weeklyProductID = "premium.weekly"
    static let yearlyProductID = "premium.yearly"

    static func makeConfiguration() -> StoreConfiguration {
        StoreConfiguration(productIDs: [weeklyProductID, yearlyProductID])
    }

    let store: Store

    var isSubscribed: Bool { store.isSubscribed }

    var activeProductID: String? {
        store.purchasedSubscriptions.first?.id
    }

    var activeExpiresAt: Date? {
        // StoreKit 2's `Product.SubscriptionInfo.RenewalState` doesn't expose
        // an expiry directly on `Product`; the actual expiry is on the
        // verified Transaction. We surface the most recent `currentEntitlements`
        // expiration through a one-shot async helper that callers (e.g.
        // EntitlementMirror) refresh on transition.
        nil
    }

    init(store: Store? = nil) {
        self.store = store ?? Store(configuration: StoreKitService.makeConfiguration())
    }
}
