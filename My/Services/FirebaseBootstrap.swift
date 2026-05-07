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

    private static func wireEmulators() {
        let host = "127.0.0.1"

        Auth.auth().useEmulator(withHost: host, port: 9099)

        let firestore = Firestore.firestore()
        let firestoreSettings = firestore.settings
        firestoreSettings.host = "\(host):8080"
        firestoreSettings.isSSLEnabled = false
        firestoreSettings.cacheSettings = MemoryCacheSettings()
        firestore.settings = firestoreSettings

        Functions.functions().useEmulator(withHost: host, port: 5001)
        Storage.storage().useEmulator(withHost: host, port: 9199)

        Log.bootstrap.info("Firebase routed to local emulators at \(host, privacy: .public).")
    }
}
