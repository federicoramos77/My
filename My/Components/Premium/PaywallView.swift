import SwiftUI
import StoreKit

struct PaywallView: View {
    @Environment(Palette.self) private var palette
    @Environment(StoreKitService.self) private var storeKit
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SubscriptionStoreView(groupID: StoreKitService.subscriptionGroupID) {
            VStack(spacing: 16) {
                Image("paywall-icon-\(currentHueID)")
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 80, height: 80)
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
                    Text("Create more custom personas with Premium.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24)
            }
            .padding(.top, 32)
            .padding(.bottom, 8)
        }
        .softScrollEdges()
        .storeButton(.visible, for: .restorePurchases)
        .storeButton(.visible, for: .policies)
        .storeButton(.visible, for: .redeemCode)
        .storeButton(.hidden, for: .cancellation)
        .subscriptionStoreControlStyle(.prominentPicker)
        .subscriptionStorePolicyDestination(for: .privacyPolicy) {
            PrivacyView()
        }
        .subscriptionStorePolicyDestination(for: .termsOfService) {
            TermsOfServiceView()
        }
        .onChange(of: storeKit.isSubscribed) { _, subscribed in
            if subscribed { dismiss() }
        }
    }

    private var currentHueID: String {
        HueOption.all.first { $0.value == palette.hue }?.id ?? HueOption.rose.id
    }
}

#if DEBUG
#Preview("Paywall") {
    PaywallView()
        .environment(StoreKitService())
        .environment(Palette())
        .preferredColorScheme(.dark)
}
#endif
