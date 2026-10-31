import UIKit
import OSLog
import UserNotifications
import PersonalFirebase
import PersonalDiagnostics

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Weak to avoid a retain cycle; `MyApp` keeps the strong reference.
    weak var pushService: PushService?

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
        AppDiagnostics.push.info("APNs registration completed")
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        Log.push.error("APNs registration failed: \(error.localizedDescription, privacy: .public)")
        AppDiagnostics.push.error("APNs registration failed: \(error)")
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
        // - proactive: ProactiveResponseRepository is already streaming the
        //   newly-written response doc into ChatRepository, so the chat
        //   surface reflects the bubbles in real time. The banner is only
        //   useful when the app is backgrounded.
        let info = notification.request.content.userInfo
        if let kind = info["kind"] as? String,
           kind == "personaReady" || kind == "chatBubble" || kind == "proactive" {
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
            PersonaCreationActivity.shared.updateMessagingToken(token)
            await self.pushService?.handleNewToken(token)
        }
    }
}
