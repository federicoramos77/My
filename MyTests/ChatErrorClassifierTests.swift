import Foundation
import PersonalFirebase
import Testing
@testable import My

struct ChatErrorClassifierTests {
    private func expect(
        _ error: Error,
        is code: String,
        transient: Bool,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let result = ChatErrorClassifier.classify(error)
        #expect(result.code == code, sourceLocation: sourceLocation)
        #expect(result.isTransient == transient, sourceLocation: sourceLocation)
    }

    @Test func handoffErrorIsClassifiedByItsUnderlyingError() {
        expect(ChatHandoffError(underlying: URLError(.notConnectedToInternet)), is: "offline", transient: true)
    }

    @Test func notConnectedIsOffline() {
        expect(URLError(.notConnectedToInternet), is: "offline", transient: true)
    }

    @Test func connectionLostIsOffline() {
        expect(URLError(.networkConnectionLost), is: "offline", transient: true)
    }

    @Test func dataNotAllowedIsOffline() {
        expect(URLError(.dataNotAllowed), is: "offline", transient: true)
    }

    @Test func otherURLErrorIsNetwork() {
        expect(URLError(.timedOut), is: "network", transient: true)
    }

    @Test func functionsUnavailableIsUnavailable() {
        expect(NSError(domain: FunctionsErrorDomain, code: 14), is: "unavailable", transient: true)
    }

    @Test func firestoreUnavailableIsUnavailable() {
        expect(NSError(domain: FirestoreErrorDomain, code: 14), is: "unavailable", transient: true)
    }

    @Test func deadlineExceededIsTimeout() {
        expect(NSError(domain: FunctionsErrorDomain, code: 4), is: "timeout", transient: true)
    }

    @Test func unauthenticatedIsPermanent() {
        expect(NSError(domain: FunctionsErrorDomain, code: 16), is: "unauthenticated", transient: false)
    }

    @Test func consentErrorIsConsent() {
        expect(AIConsentError.permissionRequired, is: "consent", transient: false)
    }

    @Test func moderationNetworkErrorIsUnavailable() {
        expect(ModerationError.network, is: "unavailable", transient: true)
    }

    @Test func anythingElseIsUnknown() {
        expect(NSError(domain: FunctionsErrorDomain, code: 13), is: "unknown", transient: false)
        expect(NSError(domain: "SomethingElse", code: 14), is: "unknown", transient: false)
    }
}
