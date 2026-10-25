import ActivityKit
import Foundation
import OSLog
import PersonalFirebase
import UIKit

@MainActor
final class PersonaCreationActivity: PersonaCreationActivityTracking {
    static let shared = PersonaCreationActivity()
    private var openedReadyRequestIDs: Set<String> = []
    private var tokenTasks: [String: Task<Void, Never>] = [:]
    private var registrationTasks: [String: Task<Void, Never>] = [:]
    private var messagingToken: String?

    func start(requestID: String, personaName: String, startedAt: Date) async -> Bool {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return false }
        if let existing = Activity<PersonaCreationAttributes>.activities.first(where: { $0.attributes.requestID == requestID }) {
            guard existing.activityState == .active || existing.activityState == .stale else { return false }
            observeToken(existing)
            return true
        }
        guard UIApplication.shared.applicationState == .active else { return false }
        do {
            let activity = try Activity.request(
                attributes: PersonaCreationAttributes(requestID: requestID, personaName: personaName, startedAt: startedAt, hue: Palette.savedHue),
                content: ActivityContent(state: .init(phase: .generating), staleDate: startedAt.addingTimeInterval(660)),
                pushType: .token
            )
            // APNs registration does not request permission for notification banners.
            UIApplication.shared.registerForRemoteNotifications()
            observeToken(activity)
            return true
        } catch {
            Log.onboarding.info("Live Activity unavailable: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func finish(requestID: String, phase: PersonaCreationAttributes.Phase, headshot: UIImage?) async {
        for activity in Activity<PersonaCreationAttributes>.activities where activity.attributes.requestID == requestID {
            let thumbnail = headshot.flatMap(Self.thumbnail)
            let state = PersonaCreationAttributes.ContentState(phase: phase, headshotBase64: thumbnail)
            await activity.end(
                ActivityContent(state: state, staleDate: nil),
                dismissalPolicy: phase == .cancelled || openedReadyRequestIDs.contains(requestID) ? .immediate : .after(.now.addingTimeInterval(15 * 60))
            )
        }
        tokenTasks.removeValue(forKey: requestID)?.cancel()
        registrationTasks.removeValue(forKey: requestID)?.cancel()
    }

    func handleOpenURL(_ url: URL) async {
        guard let requestID = PersonaActivityLink.readyRequestID(from: url) else { return }
        // Only the ready widget emits this URL. ActivityKit's in-process
        // content can lag behind the widget, so don't re-check its phase here.
        // A pending image hydration must also retain immediate dismissal.
        openedReadyRequestIDs.insert(requestID)
        for activity in Activity<PersonaCreationAttributes>.activities
        where activity.attributes.requestID == requestID {
            await activity.end(nil, dismissalPolicy: .immediate)
            tokenTasks.removeValue(forKey: requestID)?.cancel()
            registrationTasks.removeValue(forKey: requestID)?.cancel()
        }
    }

    func reconcile(pendingRequestID: String?) async {
        for activity in Activity<PersonaCreationAttributes>.activities {
            guard activity.attributes.requestID != pendingRequestID,
                  activity.activityState == .active || activity.activityState == .stale else { continue }
            await finish(requestID: activity.attributes.requestID, phase: .cancelled, headshot: nil)
        }
    }

    /// Reuse Messaging's automatic registration and token refresh delegate.
    /// Keep the existing FCM transport; register() requires a separate FID migration.
    func updateMessagingToken(_ token: String) {
        messagingToken = token
        for activity in Activity<PersonaCreationAttributes>.activities {
            if let activityToken = activity.pushToken {
                register(activity, token: activityToken)
            }
        }
    }

    private func observeToken(_ activity: Activity<PersonaCreationAttributes>) {
        let requestID = activity.attributes.requestID
        guard tokenTasks[requestID] == nil else { return }
        if let token = activity.pushToken { register(activity, token: token) }
        tokenTasks[requestID] = Task {
            for await token in activity.pushTokenUpdates {
                guard !Task.isCancelled else { return }
                register(activity, token: token)
            }
        }
    }

    private func register(_ activity: Activity<PersonaCreationAttributes>, token: Data) {
        guard let fcmToken = messagingToken,
              activity.activityState == .active || activity.activityState == .stale else { return }
        let requestID = activity.attributes.requestID
        registrationTasks.removeValue(forKey: requestID)?.cancel()
        registrationTasks[requestID] = Task {
            // Either token may arrive first; registration starts once both exist.
            for attempt in 0..<3 {
                guard !Task.isCancelled else { return }
                do {
                    let callable = Functions.functions().httpsCallable("registerPersonaActivity")
                    callable.timeoutInterval = 10
                    _ = try await callable.call([
                        "requestID": requestID,
                        "liveActivityToken": token.map { String(format: "%02x", $0) }.joined(),
                        "fcmToken": fcmToken,
                    ])
                    break
                } catch {
                    guard !Task.isCancelled else { return }
                    Log.onboarding.info("Live Activity registration attempt \(attempt + 1) failed")
                    try? await Task.sleep(for: .seconds(2))
                }
            }
        }
    }

    /// Base64 stays under 2.4 KB, leaving room for attributes and APNs metadata.
    static func thumbnail(_ image: UIImage) -> String? {
        for side in [96.0, 72.0, 48.0] {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let size = CGSize(width: side, height: side)
            let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                let scale = max(side / image.size.width, side / image.size.height)
                let width = image.size.width * scale
                let height = image.size.height * scale
                image.draw(in: CGRect(x: (side - width) / 2, y: (side - height) / 2, width: width, height: height))
            }
            for quality in [0.6, 0.4, 0.25] {
                if let data = small.jpegData(compressionQuality: quality), data.count <= 1800 {
                    return data.base64EncodedString()
                }
            }
        }
        return nil
    }
}
