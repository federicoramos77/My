import SwiftUI

private struct AIConsentPrompt: ViewModifier {
    @Bindable var request: AIConsentRequest

    func body(content: Content) -> some View {
        content.sheet(isPresented: $request.isPresented, onDismiss: request.didDismiss) {
            NavigationStack {
                AIConsentView(
                    consent: request.consent,
                    allowsDeferral: true,
                    onDecision: request.didChoose
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { request.isPresented = false }
                    }
                }
            }
        }
    }
}

extension View {
    func aiConsentPrompt(_ request: AIConsentRequest) -> some View {
        modifier(AIConsentPrompt(request: request))
    }
}
