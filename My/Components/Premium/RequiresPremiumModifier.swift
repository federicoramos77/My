import SwiftUI
import StoreKit

struct RequiresPremiumModifier: ViewModifier {
    @Environment(StoreKitService.self) private var storeKit
    @Environment(Palette.self) private var palette

    func body(content: Content) -> some View {
        if Self.shouldShowPaywall(isSubscribed: storeKit.isSubscribed) {
            SubscriptionStoreView(groupID: StoreKitService.subscriptionGroupID) {
                VStack(spacing: 16) {
                    Image("paywall-icon-\(currentHueID)")
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 96, height: 96)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    VStack(spacing: 6) {
                        Text("Keep the conversation going")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(Theme.Ink.textPrimary)
                            .multilineTextAlignment(.center)
                        Text("Send messages, share photos, and let your persona remember what matters to you.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.Ink.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 24)
                }
                .padding(.top, 32)
                .padding(.bottom, 8)
            }
            .storeButton(.visible, for: .restorePurchases)
            .storeButton(.visible, for: .policies)
            .storeButton(.visible, for: .redeemCode)
            .storeButton(.hidden, for: .cancellation)
            .subscriptionStoreControlStyle(.prominentPicker)
        } else {
            content
        }
    }

    static func shouldShowPaywall(isSubscribed: Bool) -> Bool {
        !isSubscribed
    }

    private var currentHueID: String {
        HueOption.all.first { $0.value == palette.hue }?.id ?? HueOption.rose.id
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
