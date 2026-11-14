import Foundation
import Testing
@testable import My

@MainActor
struct ChatFailureCopyTests {
    private typealias Failure = ChatMessage.Failure

    @Test func captionWithoutReasonIsNotDelivered() {
        #expect(ChatFailureCopy.caption(for: Failure(.handoff, code: "offline"), showsReason: false, personaName: "Mira") == "Not delivered")
    }

    @Test func moderationUnavailableIsNotDelivered() {
        #expect(ChatFailureCopy.caption(for: Failure(.moderationUnavailable), showsReason: true, personaName: "Mira") == "Not delivered")
    }

    @Test func offlineHandoffCaption() {
        #expect(ChatFailureCopy.caption(for: Failure(.handoff, code: "offline"), showsReason: true, personaName: "Mira") == "Not delivered: you're offline")
    }

    @Test func unauthenticatedHandoffCaption() {
        #expect(ChatFailureCopy.caption(for: Failure(.handoff, code: "unauthenticated"), showsReason: true, personaName: "Mira") == "Not delivered: couldn't sign you in")
    }

    @Test func consentHandoffCaption() {
        #expect(ChatFailureCopy.caption(for: Failure(.handoff, code: "consent"), showsReason: true, personaName: "Mira") == "Not delivered: AI sharing is off")
    }

    @Test func otherHandoffCaptionNamesThePersona() {
        #expect(ChatFailureCopy.caption(for: Failure(.handoff, code: "unavailable"), showsReason: true, personaName: "Mira") == "Not delivered: couldn't reach Mira")
        #expect(ChatFailureCopy.caption(for: Failure(.handoff, code: "network"), showsReason: true, personaName: "Mira") == "Not delivered: couldn't reach Mira")
    }

    @Test func dailyLimitReplyRow() {
        #expect(ChatFailureCopy.replyRow(for: Failure(.reply, code: "daily_message_limit"), personaName: "Mira") == "Mira is taking a break. Try again tomorrow.")
    }

    @Test func otherReplyRow() {
        #expect(ChatFailureCopy.replyRow(for: Failure(.reply, code: "model_error"), personaName: "Mira") == "Mira couldn't reply")
        #expect(ChatFailureCopy.replyRow(for: Failure(.reply, code: "stall"), personaName: "Mira") == "Mira couldn't reply")
    }

    @Test func actionLabels() {
        #expect(ChatFailureCopy.retry == "Retry")
        #expect(ChatFailureCopy.tryAgain == "Try again")
    }
}
