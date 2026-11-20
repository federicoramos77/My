import Foundation
import OSLog
import PersonalFirebase

/// One awaited pass over the orphan `users/{uid}/chatResponses/{responseId}`
/// docs left behind when the previous session died before the in-flight
/// `FirebaseChatStreamer` landed its bubbles.
///
/// A doc is delivered only while a user message still references it as its
/// turn (see `isReferenced`); delivering marks those messages `.sent` so the
/// coordinator's reconcile never resubmits an answered turn. A doc nobody
/// references (its messages were folded into a newer turn) is deleted
/// undelivered, so the persona never answers the same messages twice. A
/// referenced doc that is still generating is left for reconcile to attach to.
@Observable
@MainActor
final class ChatResponseRecoveryRepository {
    private let chat: ChatRepository

    init(chat: ChatRepository) {
        self.chat = chat
    }

    func recover(uid: String) async {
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

    nonisolated static func isReferenced(responseId: String, in messages: [ChatMessage]) -> Bool {
        messages.contains { referencesTurn($0, responseId: responseId) }
    }

    func deliver(_ parsed: ParsedResponse, responseId: String) {
        let referencingIds = chat.messages
            .filter { Self.referencesTurn($0, responseId: responseId) }
            .map(\.id)

        if parsed.isError, parsed.bubbles.isEmpty, parsed.image == nil {
            chat.setDelivery(
                ids: referencingIds,
                status: .failed,
                failure: ChatMessage.Failure(.reply, code: parsed.errorCode ?? "lost")
            )
            return
        }

        chat.receiveChatRecovery(
            responseId: parsed.responseId,
            bubbles: parsed.bubbles,
            image: parsed.image,
            imageIntentId: parsed.imageIntentId,
            imageScene: parsed.imageScene,
            imageFraming: parsed.imageFraming
        )
        chat.setDelivery(ids: referencingIds, status: .sent)
    }

    private nonisolated static func referencesTurn(_ message: ChatMessage, responseId: String) -> Bool {
        guard message.role == .user else { return false }
        if let referenced = message.meta?.responseId { return referenced == responseId }
        return message.id == responseId
    }

    private func consume(_ doc: QueryDocumentSnapshot) {
        guard let parsed = Self.parse(data: doc.data()) else {
            Log.chat.warning("Skipping malformed chatResponse doc \(doc.documentID, privacy: .public).")
            doc.reference.delete { _ in }
            return
        }

        guard Self.isReferenced(responseId: parsed.responseId, in: chat.messages) else {
            Log.chat.info("Dropping unreferenced chatResponse \(parsed.responseId, privacy: .public).")
            doc.reference.delete { _ in }
            return
        }

        guard parsed.isComplete else { return }

        deliver(parsed, responseId: parsed.responseId)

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
        let isError: Bool
        let errorCode: String?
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
            isComplete: isComplete,
            isError: status == "error",
            errorCode: data["errorCode"] as? String
        )
    }
}
