import OSLog

enum Log {
    private nonisolated static let subsystem = Bundle.main.bundleIdentifier ?? "com.federicoramos.My"

    nonisolated static let app = os.Logger(subsystem: subsystem, category: "App")
    nonisolated static let auth = os.Logger(subsystem: subsystem, category: "Auth")
    nonisolated static let bootstrap = os.Logger(subsystem: subsystem, category: "Bootstrap")
    nonisolated static let chat = os.Logger(subsystem: subsystem, category: "Chat")
    nonisolated static let push = os.Logger(subsystem: subsystem, category: "Push")
    nonisolated static let onboarding = os.Logger(subsystem: subsystem, category: "Onboarding")
    nonisolated static let persona = os.Logger(subsystem: subsystem, category: "Persona")
    nonisolated static let memory = os.Logger(subsystem: subsystem, category: "Memory")
    nonisolated static let personaSelfFact = os.Logger(subsystem: subsystem, category: "PersonaSelfFact")
    nonisolated static let proactive = os.Logger(subsystem: subsystem, category: "Proactive")
}
