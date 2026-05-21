import Foundation
import OSLog
import PersonalFirebase

/// Subscribes to `users/{uid}/proactiveResponses` and routes each newly-
/// written response doc into the local chat via `ChatRepository.
/// receiveProactiveReply(pingId:bubbles:image:)`, then deletes the
/// server-side doc so it doesn't resurface on relaunch.
///
/// The cron writes a fresh doc each time it fires, push-or-not. On a hit
/// the listener catches it within milliseconds; on a miss the listener
/// picks it up on next app launch (Firestore SDK replays cached + server
/// state on attach). A TTL on `expiresAt` reaps anything the listener
/// never reaches.
@Observable
@MainActor
final class ProactiveResponseRepository {
    private let chat: ChatRepository
    private var registration: ListenerRegistration?
    private var currentUid: String?

    init(chat: ChatRepository) {
        self.chat = chat
    }

    /// Idempotent: calling with the same uid is a no-op while the
    /// listener is alive; calling with a different uid swaps it.
    func attach(uid: String) {
        if currentUid == uid, registration != nil { return }
        detach()
        currentUid = uid
        let collection = Firestore.firestore()
            .collection("users/\(uid)/proactiveResponses")
        registration = collection.addSnapshotListener { [weak self] snapshot, error in
            Task { @MainActor [weak self] in
                self?.handle(snapshot: snapshot, error: error)
            }
        }
        Log.proactive.info("proactiveResponses listener attached (uid=\(uid, privacy: .public)).")
    }

    func detach() {
        registration?.remove()
        registration = nil
        currentUid = nil
    }

    private func handle(snapshot: QuerySnapshot?, error: Error?) {
        if let error {
            Log.proactive.warning("proactiveResponses listener error: \(error.localizedDescription, privacy: .public)")
            return
        }
        guard let snapshot else { return }
        for change in snapshot.documentChanges {
            // `.removed` echoes our own delete (or the TTL sweep) — nothing
            // to do. `.modified` shouldn't happen given the cron writes
            // once, but if it did the bubble IDs would already be present
            // (upsert in ChatRepository keeps it idempotent).
            guard change.type == .added || change.type == .modified else { continue }
            consume(change.document)
        }
    }

    private func consume(_ doc: QueryDocumentSnapshot) {
        guard let parsed = Self.parse(data: doc.data()) else {
            Log.proactive.warning("Skipping malformed proactiveResponse doc \(doc.documentID, privacy: .public).")
            // Still delete so a bad write doesn't loop on every attach.
            doc.reference.delete { _ in }
            return
        }

        chat.receiveProactiveReply(
            pingId: parsed.pingId,
            bubbles: parsed.bubbles,
            image: parsed.image
        )

        // Delete the server-side doc only once both legs (text + image)
        // have landed locally. Photo-moment pings write the doc with
        // `image: null` first and then `.update()` it with the image —
        // deleting on the first `.added` would race with the cron's
        // follow-up write. For text-only pings (image stays null) the
        // doc is deleted on the very first `.added`.
        guard parsed.isComplete else { return }
        doc.reference.delete { error in
            if let error {
                Log.proactive.warning(
                    "proactiveResponse delete failed for \(parsed.pingId, privacy: .public): \(error.localizedDescription, privacy: .public)"
                )
            }
        }
    }

    struct ParsedResponse: Equatable {
        let pingId: String
        let bubbles: [ProactiveBubble]
        let image: ProactiveImage?
        /// Whether the doc represents a finished response.
        ///
        /// - Text-only archetypes (`hasPendingImage == false`): always true.
        /// - Photo-moment: true only once `image` has been attached. The
        ///   archetype field on the doc carries that signal — `image` may
        ///   legitimately still be null while the cron's follow-up pass
        ///   is mid-flight.
        let isComplete: Bool
    }

    nonisolated static func parse(data: [String: Any]) -> ParsedResponse? {
        guard
            let pingId = data["pingId"] as? String,
            let bubblesRaw = data["bubbles"] as? [[String: Any]]
        else { return nil }

        var bubbles: [ProactiveBubble] = []
        for raw in bubblesRaw {
            guard
                let id = raw["id"] as? String,
                let text = raw["text"] as? String,
                let displayDelayMs = FirestoreCoercion.int(raw["displayDelayMs"])
            else { continue }
            bubbles.append(ProactiveBubble(id: id, text: text, displayDelayMs: displayDelayMs))
        }
        guard !bubbles.isEmpty else { return nil }

        let image: ProactiveImage? = {
            guard let imageRaw = data["image"] as? [String: Any] else { return nil }
            guard
                let base64 = imageRaw["base64Image"] as? String,
                let mimeType = imageRaw["mimeType"] as? String,
                let bytes = Data(base64Encoded: base64)
            else { return nil }
            let caption = imageRaw["caption"] as? String
            return ProactiveImage(data: bytes, mimeType: mimeType, caption: caption)
        }()

        let archetype = data["archetype"] as? String
        let hasPendingImage = archetype == "photo-moment" && image == nil

        return ParsedResponse(
            pingId: pingId,
            bubbles: bubbles,
            image: image,
            isComplete: !hasPendingImage
        )
    }
}
