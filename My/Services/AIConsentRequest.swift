import Foundation

/// Presents permission only in response to an action, then resumes that action
/// after the sheet closes. Dismissing or declining leaves the original screen intact.
@Observable
@MainActor
final class AIConsentRequest {
    var isPresented = false
    let consent: AIConsentStore

    @ObservationIgnored private var pendingAction: (@MainActor () -> Void)?
    @ObservationIgnored private var shouldResume = false

    init(consent: AIConsentStore? = nil) {
        self.consent = consent ?? .shared
    }

    func perform(_ action: @escaping @MainActor () -> Void) {
        guard pendingAction == nil else { return }
        if consent.isGranted {
            action()
        } else {
            pendingAction = action
            shouldResume = false
            isPresented = true
        }
    }

    func didChoose() {
        shouldResume = consent.isGranted
        isPresented = false
    }

    func didDismiss() {
        let action = pendingAction
        let resume = shouldResume && consent.isGranted
        pendingAction = nil
        shouldResume = false
        isPresented = false
        if resume { action?() }
    }
}
