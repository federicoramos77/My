import SwiftUI

struct RequiresPremiumModifier: ViewModifier {
    @Environment(StoreKitService.self) private var storeKit

    func body(content: Content) -> some View {
        if Self.shouldShowPaywall(isSubscribed: storeKit.isSubscribed) {
            PaywallView()
        } else {
            content
        }
    }

    static func shouldShowPaywall(isSubscribed: Bool) -> Bool {
        !isSubscribed
    }
}

extension View {
    /// Replaces the wrapped view with a native `SubscriptionStoreView` when
    /// the user is not subscribed to the `premium` group. Use it on the
    /// content of a `.fullScreenCover` (or a route guard) — applying it
    /// inline to a normally-rendered view will replace that view as soon as
    /// the user is not subscribed.
    func requiresPremium() -> some View {
        modifier(RequiresPremiumModifier())
    }
}

#if DEBUG
#Preview("Paywall") {
    Color.clear
        .requiresPremium()
        .ignoresSafeArea()
        .environment(StoreKitService())
        .environment(Palette())
        .preferredColorScheme(.dark)
}
#endif
