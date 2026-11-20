import Foundation
import SwiftData

@Model
final class ChatMessageEntity {
    @Attribute(.unique) var id: String
    var roleRaw: String
    var text: String
    var createdAt: Date
    var clientCreatedAt: Date
    var statusRaw: String
    var metaKind: String?
    var metaResponseId: String?
    @Attribute(.externalStorage) var imageData: Data?
    var imageMimeType: String?
    var imageScene: String?
    /// Raw `PhotoFraming` value ("selfie" / "pov") since SwiftData doesn't
    /// store custom enums directly. Decoded back at the boundary.
    var imageFramingRaw: String?
    var failureRaw: String? = nil

    init(
        id: String,
        roleRaw: String,
        text: String,
        createdAt: Date,
        clientCreatedAt: Date,
        statusRaw: String,
        metaKind: String? = nil,
        metaResponseId: String? = nil,
        imageData: Data? = nil,
        imageMimeType: String? = nil,
        imageScene: String? = nil,
        imageFramingRaw: String? = nil,
        failureRaw: String? = nil
    ) {
        self.id = id
        self.roleRaw = roleRaw
        self.text = text
        self.createdAt = createdAt
        self.clientCreatedAt = clientCreatedAt
        self.statusRaw = statusRaw
        self.metaKind = metaKind
        self.metaResponseId = metaResponseId
        self.imageData = imageData
        self.imageMimeType = imageMimeType
        self.imageScene = imageScene
        self.imageFramingRaw = imageFramingRaw
        self.failureRaw = failureRaw
    }
}

extension ChatMessageEntity {
    convenience init(from message: ChatMessage) {
        self.init(
            id: message.id,
            roleRaw: message.role.rawValue,
            text: message.text,
            createdAt: message.createdAt,
            clientCreatedAt: message.clientCreatedAt,
            statusRaw: message.status.rawValue,
            metaKind: message.meta?.kind,
            metaResponseId: message.meta?.responseId,
            imageData: message.imageData,
            imageMimeType: message.imageMimeType,
            imageScene: message.imageScene,
            imageFramingRaw: message.imageFraming?.rawValue,
            failureRaw: message.failure?.rawValue
        )
    }

    /// 1.1.1 stored an in-flight send as `"sending"`; whatever it was doing
    /// died with that session, so it shows as undelivered instead of being
    /// sent days late.
    private static let legacySendingRaw = "sending"

    func toMessage() -> ChatMessage {
        let role = ChatMessage.Role(rawValue: roleRaw) ?? .assistant
        let status: ChatMessage.Status = statusRaw == Self.legacySendingRaw
            ? (role == .user ? .failed : .sent)
            : ChatMessage.Status(rawValue: statusRaw) ?? .sent
        let meta: ChatMessage.Meta? = (metaKind != nil || metaResponseId != nil)
            ? ChatMessage.Meta(kind: metaKind, responseId: metaResponseId)
            : nil
        let failure: ChatMessage.Failure? = status == .failed
            ? failureRaw.flatMap(ChatMessage.Failure.init(rawValue:)) ?? ChatMessage.Failure(.moderationUnavailable)
            : nil
        return ChatMessage(
            id: id,
            role: role,
            text: text,
            createdAt: createdAt,
            clientCreatedAt: clientCreatedAt,
            status: status,
            meta: meta,
            imageData: imageData,
            imageMimeType: imageMimeType,
            imageScene: imageScene,
            imageFraming: imageFramingRaw.flatMap(PhotoFraming.init(rawValue:)),
            failure: failure
        )
    }
}
