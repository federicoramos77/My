import SwiftUI
import UIKit

struct NotificationsView: View {
    @Environment(PushService.self) private var push
    @Environment(Palette.self) private var palette
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            Form {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: statusIcon)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(statusColor)
                            .frame(width: 24)
                        Text("Status")
                            .foregroundStyle(Theme.Ink.textPrimary)
                        Spacer()
                        Text(statusLabel)
                            .foregroundStyle(Theme.Ink.textSecondary)
                    }
                    .listRowBackground(Theme.Ink.card)
                }

                Section {
                    Button(action: primaryAction) {
                        HStack(spacing: 12) {
                            Image(systemName: actionIcon)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(palette.accent)
                                .frame(width: 24)
                            Text(actionLabel)
                                .foregroundStyle(Theme.Ink.textPrimary)
                        }
                    }
                    .listRowBackground(Theme.Ink.card)
                } footer: {
                    Text(footerText)
                        .font(.footnote)
                        .foregroundStyle(Theme.Ink.textSecondary)
                }
            }
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task { await push.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await push.refresh() }
            }
        }
    }

    private func primaryAction() {
        HapticFeedback.tap()
        switch push.authStatus {
        case .undetermined:
            Task { await push.requestAuthorizationIfNeeded() }
        case .denied, .granted, .provisional:
            openIOSSettings()
        }
    }

    private func openIOSSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private var statusLabel: String {
        switch push.authStatus {
        case .undetermined: return "Not requested"
        case .denied: return "Off"
        case .granted: return "On"
        case .provisional: return "Quiet only"
        }
    }

    private var statusIcon: String {
        switch push.authStatus {
        case .undetermined: return "bell"
        case .denied: return "bell.slash.fill"
        case .granted: return "bell.fill"
        case .provisional: return "bell.badge"
        }
    }

    private var statusColor: Color {
        switch push.authStatus {
        case .undetermined: return Theme.Ink.textSecondary
        case .denied: return .red
        case .granted, .provisional: return palette.accent
        }
    }

    private var actionIcon: String {
        push.authStatus == .undetermined ? "bell.badge.fill" : "gearshape"
    }

    private var actionLabel: String {
        push.authStatus == .undetermined ? "Notify me" : "Open Settings"
    }

    private var footerText: String {
        switch push.authStatus {
        case .undetermined:
            return "Tap Notify me to allow messages to break through when your persona texts you."
        case .denied:
            return "Notifications are off. Open Settings to turn them back on."
        case .granted:
            return "Notifications are on. Manage delivery options in iOS Settings."
        case .provisional:
            return "Quiet notifications are on — they go to Notification Center without making a sound."
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        NotificationsView()
            .environment(PushService())
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
