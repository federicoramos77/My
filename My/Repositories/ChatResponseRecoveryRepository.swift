import Foundation
import OSLog
import PersonalFirebase

/// One-shot recovery for orphan `users/{uid}/chatResponses/{responseId}`
/// docs left behind when the previous session was force-killed (or its
/// URLSession was suspended past iOS's window) before the in-flight
/// `FirebaseChatStreamer` could land bubbles + image into SwiftData.
///
/// The cloud function keeps running past the client disconnect, so by the
/// time the user relaunches the doc is usually complete: all bubbles
/// written, `status: "done"`, and (when applicable) the inline image
/// attached. `attach(uid:)` fetches every doc under the user once and
/// routes the complete ones through `ChatRepository.receiveChatRecovery`,
/// then deletes them. Anything still mid-delivery (`status: "delivering"`,
/// or `done` but image neither present nor failed) is left in place — the
/// TTL backstop reaps it, or the next launch picks it up after the
/// function has finished writing.
///
/// Not a live listener: a fresh chat turn opens its own per-doc snapshot
/// via `FirebaseChatStreamer`, and racing two writers on the same response
/// would risk double-writing bubbles or deleting the doc while the
/// streamer is still consuming it. The relaunch window is the only time
/// orphan recovery is needed.
@Observable
@MainActor
final class ChatResponseRecoveryRepository {
    private let chat: ChatRepository
    private var currentTask: Task<Void, Never>?

    init(chat: ChatRepository) {
        self.chat = chat
    }

    /// Run recovery for the given uid. Safe to call repeatedly; in-flight
    /// work for a prior uid is cancelled when a new uid arrives.
    func attach(uid: String) {
        currentTask?.cancel()
        currentTask = Task { @MainActor [weak self] in
            await self?.recover(uid: uid)
        }
    }

    func detach() {
        currentTask?.cancel()
        currentTask = nil
    }

    private func recover(uid: String) async {
        let collection = Firestore.firestore()
            .collection("users/\(uid)/chatResponses")
        do {
            let snapshot = try await collection.getDocuments()
            for doc in snapshot.documents {
                if Task.isCancelled { return }
                consume(doc)
            }
        } catch {
            Log.chat.warning("chatResponses recovery fetch failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func consume(_ doc: QueryDocumentSnapshot) {
        guard let parsed = Self.parse(data: doc.data()) else {
            Log.chat.warning("Skipping malformed chatResponse doc \(doc.documentID, privacy: .public).")
            doc.reference.delete { _ in }
            return
        }

        // Skip docs still mid-delivery (bubbles streaming, image generating).
        // Leave them for the TTL or a future launch — the in-flight cloud
        // function will finish writing them out.
        guard parsed.isComplete else { return }

        chat.receiveChatRecovery(
            responseId: parsed.responseId,
            bubbles: parsed.bubbles,
            image: parsed.image,
            imageIntentId: parsed.imageIntentId,
            imageScene: parsed.imageScene,
            imageFraming: parsed.imageFraming
        )

        doc.reference.delete { error in
            if let error {
                Log.chat.warning(
                    "chatResponse recovery delete failed for \(parsed.responseId, privacy: .public): \(error.localizedDescription, privacy: .public)"
                )
            }
        }
    }

    struct ParsedResponse: Equatable {
        let responseId: String
        let bubbles: [ProactiveBubble]
        let image: ProactiveImage?
        /// Server-issued intent id from the orphan doc's `image` payload,
        /// when present. Keeps the recovered photo row keyed by the same
        /// canonical id the live `.photo` stream event would land under,
        /// so a live photo + recovery photo dedup through SwiftData's
        /// `.unique` constraint instead of stacking up as two rows.
        let imageIntentId: String?
        let imageScene: String?
        let imageFraming: PhotoFraming?
        /// Recovery should run only when the response is settled:
        /// - `status == "error"` always counts (drop the doc).
        /// - Otherwise `status == "done"` AND either no photo was expected,
        ///   the image landed, or generation gave up.
        let isComplete: Bool
    }

    nonisolated static func parse(data: [String: Any]) -> ParsedResponse? {
        guard let responseId = data["responseId"] as? String else { return nil }
        let status = data["status"] as? String ?? ""

        let bubblesRaw = data["bubbles"] as? [[String: Any]] ?? []
        var bubbles: [ProactiveBubble] = []
        for raw in bubblesRaw {
            guard
                let id = raw["id"] as? String,
                let text = raw["text"] as? String
            else { continue }
            bubbles.append(ProactiveBubble(id: id, text: text, displayDelayMs: 0))
        }

        var image: ProactiveImage?
        var imageIntentId: String?
        var imageScene: String?
        var imageFraming: PhotoFraming?
        if let imageRaw = data["image"] as? [String: Any],
           let base64 = imageRaw["base64Image"] as? String,
           let mimeType = imageRaw["mimeType"] as? String,
           let bytes = Data(base64Encoded: base64) {
            image = ProactiveImage(data: bytes, mimeType: mimeType, caption: nil)
            imageIntentId = imageRaw["intentId"] as? String
            imageScene = imageRaw["scene"] as? String
            if let framingRaw = imageRaw["framing"] as? String {
                imageFraming = PhotoFraming(rawValue: framingRaw)
            }
        }

        let imageFailed = (data["imageFailed"] as? Bool) ?? false
        let hasPhotoIntent = (data["photoIntent"] as? [String: Any]) != nil

        let isComplete: Bool
        if status == "error" {
            isComplete = true
        } else if status == "done" {
            isComplete = !hasPhotoIntent || image != nil || imageFailed
        } else {
            isComplete = false
        }

        return ParsedResponse(
            responseId: responseId,
            bubbles: bubbles,
            image: image,
            imageIntentId: imageIntentId,
            imageScene: imageScene,
            imageFraming: imageFraming,
            isComplete: isComplete
        )
    }
}
