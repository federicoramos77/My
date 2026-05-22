import Foundation

/// Coercion helpers for raw `[String: Any]` Firestore document values.
///
/// JS numbers arrive from the Firestore SDK as `NSNumber` backed by `Double`
/// even when the server wrote an integer literal; `as? Int` silently fails
/// on those `NSNumber`s, so any field decoded that way is at constant risk
/// of being discarded as "malformed." Routing all numeric reads through
/// this helper keeps that rule in one place.
enum FirestoreCoercion {
    /// Returns `nil` only when the value is missing or non-numeric.
    nonisolated static func int(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let d = value as? Double { return Int(d) }
        return nil
    }

    /// Returns `fallback` when the value is missing or non-numeric.
    nonisolated static func double(_ value: Any?, fallback: Double) -> Double {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        return fallback
    }
}
