import Foundation
import Testing
@testable import My

@MainActor
struct AIConsentRequestTests {
    private func make() -> (AIConsentStore, AIConsentRequest) {
        let consent = AIConsentStore(
            defaults: UserDefaults(suiteName: "AIConsentRequestTests.\(UUID().uuidString)")!,
            sync: { _ in }
        )
        return (consent, AIConsentRequest(consent: consent))
    }

    @Test func browsingDoesNotRequestPermissionOrMakeAChoice() {
        let (consent, request) = make()
        #expect(!request.isPresented)
        #expect(consent.record == nil)
    }

    @Test func firstActionWaitsForPermissionAndSheetDismissal() {
        let (consent, request) = make()
        var sends = 0
        request.perform { sends += 1 }
        #expect(request.isPresented)
        #expect(sends == 0)
        consent.choose(.granted)
        request.didChoose()
        #expect(!request.isPresented)
        #expect(sends == 0)
        request.didDismiss()
        request.didDismiss()
        #expect(sends == 1)
    }

    @Test func notNowPreservesDraftAndAllowsAnotherAttempt() {
        let (consent, request) = make()
        var draft = "Hello"
        let send = { draft = "" }
        request.perform(send)
        consent.choose(.declined)
        request.didChoose()
        request.didDismiss()
        #expect(draft == "Hello")
        #expect(!request.isPresented)
        request.perform(send)
        #expect(request.isPresented)
        consent.choose(.granted)
        request.didChoose()
        request.didDismiss()
        #expect(draft.isEmpty)
    }

    @Test func cancelDoesNotAuthorizeOrResumeAction() {
        let (consent, request) = make()
        var sends = 0
        request.perform { sends += 1 }
        request.isPresented = false
        request.didDismiss()
        #expect(sends == 0)
        #expect(consent.record == nil)
    }

    @Test func existingPermissionContinuesWithoutPresenting() {
        let (consent, request) = make()
        consent.choose(.granted)
        var sends = 0
        request.perform { sends += 1 }
        #expect(sends == 1)
        #expect(!request.isPresented)
    }

    @Test func withdrawalDuringDismissalPreventsPendingAction() {
        let (consent, request) = make()
        var sends = 0
        request.perform { sends += 1 }
        consent.choose(.granted)
        request.didChoose()
        consent.choose(.withdrawn)
        request.didDismiss()
        #expect(sends == 0)
    }

    @Test func repeatedTapsCannotReplaceOrDuplicatePendingAction() {
        let (consent, request) = make()
        var sends = 0
        request.perform { sends += 1 }
        request.perform { sends += 10 }
        consent.choose(.granted)
        request.didChoose()
        request.perform { sends += 100 }
        request.didDismiss()
        #expect(sends == 1)
    }
}
