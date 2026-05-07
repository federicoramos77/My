import Foundation
import OSLog
import PersonalFirebase

/// Thin reactive facade over `PersonalFirebase.AnonymousAuthManager`. Exposes
/// the routing-friendly `state` enum and a `currentUid` accessor. The manager
/// itself does the real signing-in (asynchronously on init).
///
/// In DEBUG previews / unit tests, use `AuthService.preview(uid:)` to bypass
/// Firebase entirely.
@Observable
@MainActor
final class AuthService {
    enum State: Equatable {
        case signingIn
        case signedIn(uid: String)
    }

    private let manager: AnonymousAuthManager?
    private let previewUid: String?

    /// Real wiring — driven by the package's anonymous auth manager.
    init(manager: AnonymousAuthManager) {
        self.manager = manager
        self.previewUid = nil
    }

    /// Preview / test wiring — fixed uid, no Firebase contact.
    private init(previewUid: String) {
        self.manager = nil
        self.previewUid = previewUid
    }

    static func preview(uid: String = "preview-uid") -> AuthService {
        AuthService(previewUid: uid)
    }

    /// Computed so that observers re-evaluate when `manager.firebaseUser`
    /// flips from nil → User after the async sign-in completes.
    var state: State {
        if let previewUid {
            return .signedIn(uid: previewUid)
        }
        if let uid = manager?.firebaseUser?.uid {
            return .signedIn(uid: uid)
        }
        return .signingIn
    }

    var currentUid: String? {
        if case .signedIn(let uid) = state { return uid }
        return nil
    }
}
