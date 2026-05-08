import SwiftUI

/// Hue-driven, user-selectable palette. The dark scheme is constant; only the
/// accent hue changes. Computed colors derive from OKLCH so the perceived
/// lightness is even across hues.
@Observable
@MainActor
final class Palette {
    var hue: Double {
        didSet {
            UserDefaults.standard.set(hue, forKey: Self.storageKey)
            AppIconController.apply(for: hue)
        }
    }

    private static let storageKey = "palette.hue"

    init() {
        let raw = UserDefaults.standard.object(forKey: Self.storageKey) as? Double
        let valid = HueOption.all.map(\.value)
        if let raw, valid.contains(raw) {
            self.hue = raw
        } else {
            self.hue = HueOption.rose.value
        }
        AppIconController.apply(for: hue)
    }

    /// Soft accent — used for outgoing bubbles, primary CTAs, accent strokes.
    var accent: Color { Color(oklchL: 0.78, c: 0.13, h: hue) }

    /// Deeper accent — used for pressed states, secondary highlights.
    var accentDeep: Color { Color(oklchL: 0.70, c: 0.14, h: hue) }

    /// Translucent accent on dark surfaces.
    var accentSoft: Color { accent.opacity(0.18) }

    /// Center color of the welcome radial gradient.
    var welcomeBackgroundCenter: Color { Color(oklchL: 0.18, c: 0.02, h: hue) }

    /// Foreground that reads against the accent fill (always ink).
    var onAccent: Color { Theme.Ink.surface }
}

struct HueOption: Identifiable, Hashable {
    let id: String
    let name: String
    let value: Double

    static let coral = HueOption(id: "coral", name: "Coral", value: 25)
    static let amber = HueOption(id: "amber", name: "Amber", value: 55)
    static let sage  = HueOption(id: "sage",  name: "Sage",  value: 145)
    static let sky   = HueOption(id: "sky",   name: "Sky",   value: 220)
    static let iris  = HueOption(id: "iris",  name: "Iris",  value: 285)
    static let rose  = HueOption(id: "rose",  name: "Rose",  value: 340)

    static let all: [HueOption] = [.coral, .amber, .sage, .sky, .iris, .rose]

    var swatch: Color { Color(oklchL: 0.78, c: 0.13, h: value) }
    var swatchDeep: Color { Color(oklchL: 0.70, c: 0.14, h: value) }
}
