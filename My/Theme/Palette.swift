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

    static var savedHue: Double {
        let raw = UserDefaults.standard.object(forKey: storageKey) as? Double
        return HueOption.all.first { $0.value == raw }?.value ?? HueOption.rose.value
    }

    init() {
        self.hue = Self.savedHue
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
