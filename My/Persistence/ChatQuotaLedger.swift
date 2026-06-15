import Foundation

/// Persists how many *user* messages have been "consumed" toward the free
/// quota beyond what currently lives in the chat thread. Flow B's fresh-start
/// clears the thread but carries its user-message count here, so re-creating a
/// persona never resets the free-message allowance.
protocol ChatQuotaLedger: Sendable {
    var carriedUserMessageCount: Int { get }
    func carry(_ count: Int)
}

/// UserDefaults-backed production impl. `UserDefaults` is documented
/// thread-safe but isn't marked `Sendable` in the SDK, so the conformance is
/// `@unchecked` — required for the `Sendable` protocol under Swift 6.
struct UserDefaultsChatQuotaLedger: ChatQuotaLedger, @unchecked Sendable {
    private let key = "chatQuota.carriedUserMessages.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var carriedUserMessageCount: Int { defaults.integer(forKey: key) }

    func carry(_ count: Int) {
        defaults.set(carriedUserMessageCount + max(0, count), forKey: key)
    }
}
