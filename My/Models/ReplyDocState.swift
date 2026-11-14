import Foundation
import PersonalFirebase

/// What `users/{uid}/chatResponses/{turnId}` says about a turn, mirroring the
/// server's claim decision in `claimResponse.ts`: a `live` doc is still being
/// answered; an `errored` one is re-claimed by the next kickoff; a
/// `reclaimable` one looks stale by the device clock, but only the server's
/// clock decides whether it is re-claimed.
nonisolated enum ReplyDocState: Equatable, Sendable {
    case missing
    case live
    case done
    case errored
    case reclaimable

    /// Function timeout (600 s) plus margin; matches `CLAIM_STALE_MS`.
    static let claimStaleAfter: TimeInterval = 660

    init(data: [String: Any]?, now: Date) {
        guard let data else {
            self = .missing
            return
        }
        switch data["status"] as? String {
        case "done":
            self = .done
        case "error":
            self = .errored
        case "generating", "delivering":
            guard let claimedAt = Self.date(data["claimedAt"]) ?? Self.date(data["createdAt"]),
                  now.timeIntervalSince(claimedAt) < Self.claimStaleAfter
            else {
                self = .reclaimable
                return
            }
            self = .live
        default:
            self = .reclaimable
        }
    }

    private static func date(_ value: Any?) -> Date? {
        if let timestamp = value as? Timestamp {
            return timestamp.dateValue()
        }
        return value as? Date
    }
}
