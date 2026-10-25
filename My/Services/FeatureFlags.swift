import Foundation
@preconcurrency import FirebaseRemoteConfig

@Observable
@MainActor
final class FeatureFlags {
    nonisolated static let onboardingCustomPersonaKey = "onboarding_custom_persona_enabled"
    /// Also provides a single compile-time switch for a future build.
    static let onboardingCustomPersonaDefault = true

    private(set) var onboardingCustomPersonaEnabled = onboardingCustomPersonaDefault
    private var remoteConfig: RemoteConfig?
    private var registration: ConfigUpdateListenerRegistration?

    func start() async {
        guard remoteConfig == nil else { return }
        let config = RemoteConfig.remoteConfig()
        config.setDefaults([Self.onboardingCustomPersonaKey: NSNumber(value: Self.onboardingCustomPersonaDefault)])
        let settings = RemoteConfigSettings()
        settings.minimumFetchInterval = 300
        settings.fetchTimeout = 6
        config.configSettings = settings
        remoteConfig = config
        apply(config)
        // A flag change only affects entry points. Never interrupt an active
        // questionnaire, generation, or recovery flow.
        registration = config.addOnConfigUpdateListener { [weak self] update, error in
            guard error == nil, update?.updatedKeys.contains(Self.onboardingCustomPersonaKey) == true else { return }
            Task { @MainActor [weak self] in
                guard let self, let config = self.remoteConfig else { return }
                _ = try? await config.activate()
                self.apply(config)
            }
        }
        _ = try? await config.fetchAndActivate()
        apply(config)
    }

    private func apply(_ config: RemoteConfig) {
        onboardingCustomPersonaEnabled = config.configValue(forKey: Self.onboardingCustomPersonaKey).boolValue
    }
}
