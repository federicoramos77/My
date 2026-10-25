import Foundation
import OSLog
import UIKit
import UserNotifications
import PersonalFirebase
import PersonalDiagnostics

@Observable
@MainActor
final class PushService {
    enum AuthStatus {
        case undetermined, denied, granted, provisional
    }

    private let identity: IdentityManager

    init(identity: IdentityManager? = nil) {
        self.identity = identity ?? IdentityManager()
    }

    private(set) var authStatus: AuthStatus = .undetermined
    private(set) var fcmToken: String?

    func bootstrap() async {
        await refreshAuthStatus()
    }

    func refresh() async {
        await refreshAuthStatus()
    }

    /// Triggers the OS prompt only when status is `.undetermined`.
    /// For `.denied`, callers should route the user to iOS Settings instead.
    @discardableResult
    func requestAuthorizationIfNeeded() async -> Bool {
        await refreshAuthStatus()
        guard authStatus == .undetermined else { return authStatus == .granted || authStatus == .provisional }
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(
                options: [.alert, .badge, .sound]
            )
            await refreshAuthStatus()
            if granted {
                UIApplication.shared.registerForRemoteNotifications()
            }
            return granted
        } catch {
            Log.push.error("requestAuthorization failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func handleNewToken(_ token: String) async {
        guard token != fcmToken else { return }
        await uploadToken(token)
    }

    /// Clears the Notification Center tray and resets the app icon badge.
    /// Called when the app becomes active so the user doesn't return to a
    /// stack of pushes they've already seen by opening the app.
    func clearDeliveredNotifications() async {
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        do {
            try await center.setBadgeCount(0)
        } catch {
            Log.push.error("setBadgeCount(0) failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func refreshAuthStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let new: AuthStatus = switch settings.authorizationStatus {
        case .notDetermined: .undetermined
        case .denied: .denied
        case .authorized: .granted
        case .provisional, .ephemeral: .provisional
        @unknown default: .undetermined
        }
        if authStatus != new { authStatus = new }
    }

    private func uploadToken(_ token: String) async {
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let context = RegisterFcmTokenContext(token: token, appVersion: appVersion)
        let api = OpenAI<RegisterFcmTokenResponse>(functionName: "registerFcmToken")
        do {
            let response = try await api.request(context: context, identity: identity, maxRetries: 3)
            guard response.ok else {
                Log.push.error("registerFcmToken returned ok=false")
                return
            }
        } catch {
            Log.push.error("registerFcmToken failed")
            AppDiagnostics.push.error("Push registration failed: \(error)")
            return
        }
        fcmToken = token
        AppDiagnostics.push.info("Push registration completed")
        Log.push.info("FCM token registered with backend")
        #if DEBUG
        print("FCM token: \(token)")
        #endif
    }
}

private struct RegisterFcmTokenContext: RequestContext {
    let token: String
    let appVersion: String

    var dictionary: [String: any Sendable] {
        ["token": token, "appVersion": appVersion]
    }
}

private struct RegisterFcmTokenResponse: DecodableResponse {
    let ok: Bool
}
