import Foundation
import PersonalFirebase

/// The `chat` callable failed and no response doc appeared within the
/// handoff grace, so the server never took the turn.
nonisolated struct ChatHandoffError: Error {
    let underlying: Error
}

/// Maps chat transport errors to the stable codes stored in
/// `ChatMessage.Failure` and logged, plus whether an automatic retry is worth it.
nonisolated enum ChatErrorClassifier {
    static func classify(_ error: Error) -> (code: String, isTransient: Bool) {
        if let handoff = error as? ChatHandoffError {
            return classify(handoff.underlying)
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                return ("offline", true)
            default:
                return ("network", true)
            }
        }
        if error is AIConsentError {
            return ("consent", false)
        }
        if case .network? = error as? ModerationError {
            return ("unavailable", true)
        }
        let nsError = error as NSError
        guard nsError.domain == FunctionsErrorDomain || nsError.domain == FirestoreErrorDomain else {
            return ("unknown", false)
        }
        // Functions and Firestore share the gRPC status code numbering.
        switch nsError.code {
        case 14: return ("unavailable", true)
        case 4: return ("timeout", true)
        case 16: return ("unauthenticated", false)
        default: return ("unknown", false)
        }
    }
}
