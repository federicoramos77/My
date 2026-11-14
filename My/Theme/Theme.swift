import SwiftUI

enum Theme {
    enum Ink {
        static let surface: Color = Color(red: 10.0 / 255, green: 10.0 / 255, blue: 11.0 / 255)
        static let surfaceElevated: Color = Color(red: 18.0 / 255, green: 18.0 / 255, blue: 20.0 / 255)
        static let card: Color = Color(red: 28.0 / 255, green: 28.0 / 255, blue: 30.0 / 255)
        static let cardElevated: Color = Color(red: 40.0 / 255, green: 40.0 / 255, blue: 42.0 / 255)
        static let separator: Color = Color.white.opacity(0.08)
        static let separatorStrong: Color = Color.white.opacity(0.10)
        static let outline: Color = Color.white.opacity(0.06)
        static let textPrimary: Color = Color.white
        static let textSecondary: Color = Color.white.opacity(0.62)
        static let textTertiary: Color = Color.white.opacity(0.42)
        static let placeholder: Color = Color.white.opacity(0.32)
        static let dim: Color = Color.white.opacity(0.18)
    }

    enum Bubble {
        static let cornerRadius: CGFloat = 20
        static let maxWidth: CGFloat = 280
        static let horizontalPadding: CGFloat = 14
        static let verticalPadding: CGFloat = 10
    }

    enum Composer {
        static let cornerRadius: CGFloat = 22
        static let buttonHitSize: CGFloat = 44
        static let sendButtonSize: CGFloat = 28
    }

    enum Spacing {
        static let bubbleStreakGap: CGFloat = 4
        static let bubbleAuthorGap: CGFloat = 10
        static let timestampGap: CGFloat = 16
    }

    enum Header {
        static let personaImageSize: CGFloat = 32
        static let nameFont: Font = .system(size: 12, weight: .medium)
        static let chevronFont: Font = .system(size: 11, weight: .semibold)
    }

    enum Typography {
        static func serifItalic(size: CGFloat, weight: Font.Weight = .regular) -> Font {
            .system(size: size, weight: weight, design: .serif).italic()
        }

        static func serif(size: CGFloat, weight: Font.Weight = .regular) -> Font {
            .system(size: size, weight: weight, design: .serif)
        }
    }
}

extension Color {
    /// Convert an OKLCH triple into an sRGB SwiftUI Color.
    /// Reference: https://bottosson.github.io/posts/oklab/
    init(oklchL L: Double, c C: Double, h: Double) {
        let hRad = h * .pi / 180.0
        let a = C * cos(hRad)
        let b = C * sin(hRad)

        let l_ = L + 0.3963377774 * a + 0.2158037573 * b
        let m_ = L - 0.1055613458 * a - 0.0638541728 * b
        let s_ = L - 0.0894841775 * a - 1.2914855480 * b

        let lin_l = l_ * l_ * l_
        let lin_m = m_ * m_ * m_
        let lin_s = s_ * s_ * s_

        let r_lin =  4.0767416621 * lin_l - 3.3077115913 * lin_m + 0.2309699292 * lin_s
        let g_lin = -1.2684380046 * lin_l + 2.6097574011 * lin_m - 0.3413193965 * lin_s
        let b_lin = -0.0041960863 * lin_l - 0.7034186147 * lin_m + 1.7076147010 * lin_s

        func toSRGB(_ x: Double) -> Double {
            let clamped = max(0, min(1, x))
            return clamped <= 0.0031308
                ? 12.92 * clamped
                : 1.055 * pow(clamped, 1.0 / 2.4) - 0.055
        }

        self.init(red: toSRGB(r_lin), green: toSRGB(g_lin), blue: toSRGB(b_lin))
    }
}
