import SwiftUI

struct PersonaActivityAppearance {
    let hue: Double?

    private var option: HueOption {
        HueOption.all.first { $0.value == hue } ?? .rose
    }

    var accent: Color { option.swatch }
    func iconName(for size: CGFloat) -> String {
        "activity-icon-\(option.id)\(size <= 24 ? "-compact" : "")"
    }
}
