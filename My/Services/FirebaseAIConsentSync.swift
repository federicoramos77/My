import PersonalFirebase

enum FirebaseAIConsentSync {
    @MainActor
    static func send(_ record: AIConsentRecord) async throws {
        guard Auth.auth().currentUser != nil else {
            throw AIConsentError.permissionRequired
        }
        let callable = Functions.functions().httpsCallable("setAIConsent")
        callable.timeoutInterval = 15
        _ = try await callable.call([
            "version": record.version,
            "choice": record.choice.rawValue,
            "updatedAtMs": (record.updatedAt.timeIntervalSince1970 * 1000).rounded(),
        ])
    }
}
