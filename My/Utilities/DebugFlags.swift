import Foundation

enum DebugFlags {
    private static let args = Set(CommandLine.arguments)
    private static let env = ProcessInfo.processInfo.environment

    static var useFirebaseEmulators: Bool {
        args.contains("-UseFirebaseEmulators") || envFlag("USE_EMULATORS")
    }
    static var useLiveBackend: Bool { args.contains("-LiveBackend") }
    static var useMockBackend: Bool { !useLiveBackend }

    private static func envFlag(_ name: String) -> Bool {
        guard let raw = env[name]?.lowercased() else { return false }
        return ["1", "true", "yes", "on"].contains(raw)
    }

    static var seedFakePersona: Bool { args.contains("-SeedFakePersona") }
    static var skipOnboarding: Bool { args.contains("-SkipOnboarding") }

    /// Marketing-only: when set (`-AppStoreShot chat-sol` or
    /// `-AppStoreShot=chat-sol`), the app skips its normal root and renders a
    /// full-screen `AppStoreShotScene` so a simulator capture reproduces a hero
    /// screenshot. DEBUG builds only.
    static var appStoreShot: String? {
        let all = CommandLine.arguments
        if let i = all.firstIndex(of: "-AppStoreShot"), i + 1 < all.count {
            return all[i + 1]
        }
        if let inline = all.first(where: { $0.hasPrefix("-AppStoreShot=") }) {
            return String(inline.dropFirst("-AppStoreShot=".count))
        }
        return nil
    }

    static var streamingPaceCharsPerSecond: Double {
        if let raw = args.first(where: { $0.hasPrefix("-StreamingPace=") })?
            .split(separator: "=").last,
           let v = Double(raw) {
            return v
        }
        return 32
    }
}
