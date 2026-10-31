import PersonalDiagnostics

/// Persist operational events without conversation text, persona details, or tokens.
enum AppDiagnostics {
    nonisolated static let lifecycle = DiagnosticLogger(category: "app.lifecycle", retention: .routine)
    nonisolated static let creation = DiagnosticLogger(category: "app.creation", retention: .priority)
    nonisolated static let personaImages = DiagnosticLogger(category: "app.personaImages", retention: .priority)
    nonisolated static let push = DiagnosticLogger(category: "app.push", retention: .priority)
}
