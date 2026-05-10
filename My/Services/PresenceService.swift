import Foundation
import OSLog
import PersonalFirebase
import SwiftUI

/// Writes a tiny `users/{uid}/presence/main` document that the `chat` cloud
/// function reads before each bubble. When the app is backgrounded (or has
/// not refreshed presence in the last 10 s — the server's freshness window),
/// the function fires a per-bubble FCM push instead of relying on the
/// Firestore listener alone.
///
/// Throttled to one write per second so rapid scenePhase flips (e.g. the
/// user dragging through the app switcher) don't burn writes.
@Observable
@MainActor
final class PresenceService {
    /// Minimum interval between presence writes. Pairs with the server's
    /// 10-s freshness window — anything more frequent than once a second
    /// is wasted, anything sparser would risk the server treating an
    /// active app as backgrounded.
    private static let minWriteInterval: TimeInterval = 1.0

    private var lastWritten: (foreground: Bool, at: Date)?
    private var pendingWriteTask: Task<Void, Never>?

    func wireToScenePhase(_ phase: ScenePhase) {
        let foreground = phase == .active
        setForeground(foreground)
    }

    /// Records the current foreground state. If a write was made within
    /// `minWriteInterval`, schedules a deferred write so we don't lose the
    /// final state of a fast flip.
    func setForeground(_ foreground: Bool) {
        guard let uid = Auth.auth().currentUser?.uid else { return }

        // Same-state writes are always wasted: scenePhase callbacks only
        // fire on transitions, and the server reads `updatedAt` for
        // freshness — re-stamping it doesn't change the decision the
        // function makes.
        if lastWritten?.foreground == foreground { return }

        if let last = lastWritten,
           Date().timeIntervalSince(last.at) < Self.minWriteInterval {
            // Throttle: schedule the write for after the cooldown so the
            // server eventually sees the latest state.
            schedulePendingWrite(uid: uid, foreground: foreground)
            return
        }

        write(uid: uid, foreground: foreground)
    }

    private func schedulePendingWrite(uid: String, foreground: Bool) {
        pendingWriteTask?.cancel()
        let delay = Self.minWriteInterval
        pendingWriteTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self?.write(uid: uid, foreground: foreground)
            }
        }
    }

    private func write(uid: String, foreground: Bool) {
        lastWritten = (foreground, Date())
        let docRef = Firestore.firestore().document("users/\(uid)/presence/main")
        let payload: [String: Any] = [
            "inForeground": foreground,
            "updatedAt": FieldValue.serverTimestamp(),
        ]
        Task {
            do {
                try await docRef.setData(payload, merge: true)
            } catch {
                Log.chat.warning("Presence write failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
