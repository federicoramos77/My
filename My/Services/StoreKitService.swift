import Foundation
import StoreKit
import Observation
import PersonalPackage

@Observable
@MainActor
final class StoreKitService {
    /// Opaque ID from App Store Connect → Subscriptions → group "Premium".
    /// Must match the `subscriptionGroupID` in `My/Resources/Local.storekit`.
    static let subscriptionGroupID = "22077285"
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

    // TODO: read from `Transaction.currentEntitlements` — `Product` itself doesn't carry expiry, only the verified transaction does. Until then this is a known stub; EntitlementMirror will record `expiresAtMs: nil` for active subscriptions.
    var activeExpiresAt: Date? { nil }

    init(store: Store? = nil) {
        self.store = store ?? Store(configuration: StoreKitService.makeConfiguration())
    }
}
