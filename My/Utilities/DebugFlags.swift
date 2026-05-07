import Foundation

enum DebugFlags {
    private static let args = Set(CommandLine.arguments)

    static var useFirebaseEmulators: Bool { args.contains("-UseFirebaseEmulators") }
    static var useLiveBackend: Bool { args.contains("-LiveBackend") }
    static var useMockBackend: Bool { !useLiveBackend }

    static var seedFakePersona: Bool { args.contains("-SeedFakePersona") }
    static var skipOnboarding: Bool { args.contains("-SkipOnboarding") }

    static var streamingPaceCharsPerSecond: Double {
        if let raw = args.first(where: { $0.hasPrefix("-StreamingPace=") })?
            .split(separator: "=").last,
           let v = Double(raw) {
            return v
        }
        return 32
    }
}
