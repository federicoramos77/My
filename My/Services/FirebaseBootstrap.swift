import Foundation
import OSLog
import PersonalFirebase

enum FirebaseBootstrap {
    private static var didConfigure = false

    /// Configures `FirebaseApp` and (in DEBUG) routes the SDK at the local
    /// emulator suite. Idempotent — safe to call multiple times.
    /// MUST be called before any code touches `Auth`, `Firestore`, `Functions`,
    /// or `Storage` (e.g. before `AnonymousAuthManager()` is constructed).
    static func configure() {
        guard !didConfigure else { return }
        didConfigure = true

        FirebaseApp.configure()
        Log.bootstrap.info("FirebaseApp configured.")

        if DebugFlags.useFirebaseEmulators {
            wireEmulators()
        }
    }

    // Only Functions is emulated. Auth, Firestore, and Storage all hit the
    // real project — emulator-issued JWTs can't authenticate against
    // production Firestore/Storage, so we keep auth real to avoid the
    // token mismatch.
    private static func wireEmulators() {
        let host = "127.0.0.1"
        Functions.functions().useEmulator(withHost: host, port: 5001)

        let banner = "[Firebase] Emulating Functions:5001 at \(host); " + "Auth + Firestore + Storage go to production."
        print(banner)
        Log.bootstrap.notice("\(banner, privacy: .public)")
    }
}
