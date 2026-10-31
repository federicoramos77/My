import Foundation
import OSLog
import PersonalFirebase

/// Thin reactive facade over `PersonalFirebase.IdentityManager`. Exposes
/// the routing-friendly `state` enum and a `currentUid` accessor. The manager
/// itself signs in when `signIn()` is called by the app's startup task.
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

    private let manager: IdentityManager?
    private let previewUid: String?

    /// Real wiring — driven by the package's anonymous auth manager.
    init(manager: IdentityManager) {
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

    func signIn() async {
        do {
            try await manager?.ensureSignedIn()
        } catch {
            Log.app.error("Sign-in failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Computed so observers re-evaluate when the shared identity resolves.
    var state: State {
        if let previewUid {
            return .signedIn(uid: previewUid)
        }
        if let uid = manager?.uid {
            return .signedIn(uid: uid)
        }
        return .signingIn
    }

    var currentUid: String? {
        if case .signedIn(let uid) = state { return uid }
        return nil
    }
}
