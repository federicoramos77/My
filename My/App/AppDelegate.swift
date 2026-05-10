import UIKit
import OSLog
import UserNotifications
import PersonalFirebase

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Weak to avoid a retain cycle; `MyApp` keeps the strong reference.
    weak var pushService: PushService?
    weak var proactiveOrchestrator: ProactiveOrchestrator?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        Log.app.info("App launched")
        UNUserNotificationCenter.current().delegate = self
        Messaging.messaging().delegate = self
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        Messaging.messaging().apnsToken = deviceToken
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        Log.push.error("APNs registration failed: \(error.localizedDescription, privacy: .public)")
    }

    /// Silent-push entry point. APNs delivers `kind == "proactive"` payloads
    /// here regardless of foreground state. Anything that isn't ours is a
    /// `.noData` no-op — we don't crowd the existing notification surface.
    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        guard
            let kind = userInfo["kind"] as? String,
            kind == "proactive",
            let pingId = userInfo["pingId"] as? String
        else {
            completionHandler(.noData)
            return
        }

        Task { @MainActor in
            guard let orchestrator = self.proactiveOrchestrator else {
                Log.proactive.warning("Silent push arrived but orchestrator not yet wired (ping=\(pingId, privacy: .public)).")
                completionHandler(.noData)
                return
            }
            await orchestrator.handleSilentPush(pingId: pingId)
            completionHandler(.newData)
        }
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // Suppress foreground banners for our own pushes when the app is
        // already showing the relevant UI:
        // - personaReady: the await is resolving and the UI is about to
        //   transition; banner over DoneView double-announces the event.
        // - chatBubble: bubbles are already rendering live from the
        //   response-doc listener; a banner would duplicate that.
        let info = notification.request.content.userInfo
        if let kind = info["kind"] as? String,
           kind == "personaReady" || kind == "chatBubble" {
            completionHandler([])
            return
        }
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}

extension AppDelegate: MessagingDelegate {
    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let token = fcmToken else { return }
        Task { @MainActor in
            await self.pushService?.handleNewToken(token)
        }
    }
}
