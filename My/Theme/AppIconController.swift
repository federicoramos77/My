import UIKit

/// Bridges `Palette.hue` to the iOS alternate-app-icon system. The primary
/// icon is rose (matches the default hue); the other five hues are registered
/// as alternates in the asset catalog.
@MainActor
enum AppIconController {
    static func apply(for hue: Double) {
        let app = UIApplication.shared
        guard app.supportsAlternateIcons else { return }
        let target = iconName(for: hue)
        guard app.alternateIconName != target else { return }
        app.setAlternateIconName(target) { error in
            #if DEBUG
            if let error {
                print("AppIconController: setAlternateIconName failed — \(error)")
            }
            #endif
        }
    }

    private static func iconName(for hue: Double) -> String? {
        let option = HueOption.all.first { $0.value == hue } ?? .rose
        return option == .rose ? nil : "my-\(option.id)"
    }
}
