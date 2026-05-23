import SwiftUI

/// Onboarding "generating" halo. A single `TimelineView` clock drives every
/// animated quantity — ambient bloom, ring emission, portrait distortion,
/// breathing, and specular orbit — so the whole composition pulses as one
/// organism. There is no `repeatForever` and no `@State`-animated value,
/// which is why the rings cannot drift out of phase with the portrait pulse
/// the way the previous implementation did.
struct PersonaGeneratingHalo: View {
    let displayName: String
    let accent: Color
    let accentSoft: Color
    let portraitSize: CGFloat
    let period: Double
    let ringCount: Int
    let ringExpansion: CGFloat
    let rippleAmplitude: Float
    let bloomIntensity: Double
    let specularStrength: Double

    @State private var anchor: Date = .init()

    // Shipping defaults = "Aquatic" preset (preview #5).
    // Leans on the Metal ripple shader; restrained rings keep focus on the
    // portrait while the distortion + warm specular do the heavy lifting.
    init(
        displayName: String,
        accent: Color,
        accentSoft: Color,
        portraitSize: CGFloat = 130,
        period: Double = 4.0,
        ringCount: Int = 3,
        ringExpansion: CGFloat = 1.7,
        rippleAmplitude: Float = 5.0,
        bloomIntensity: Double = 0.85,
        specularStrength: Double = 0.34
    ) {
        self.displayName = displayName
        self.accent = accent
        self.accentSoft = accentSoft
        self.portraitSize = portraitSize
        self.period = period
        self.ringCount = ringCount
        self.ringExpansion = ringExpansion
        self.rippleAmplitude = rippleAmplitude
        self.bloomIntensity = bloomIntensity
        self.specularStrength = specularStrength
    }

    private static let minRingScale: CGFloat = 0.78

    var body: some View {
        TimelineView(.animation) { context in
            let elapsed = max(0, context.date.timeIntervalSince(anchor))
            // Wrap to preserve Float precision inside the shader.
            let t = elapsed.truncatingRemainder(dividingBy: 1024.0)
            let breatheAngle = (t / period) * 2 * .pi
            let breathe = 1.0 + sin(breatheAngle) * 0.025
            let bloomBreathe = 1.0 + sin(breatheAngle) * 0.06

            ZStack {
                ambientBloom(scale: bloomBreathe)
                ringsLayer(t: t)
                portrait(t: t, breathe: breathe)
            }
            .compositingGroup()
        }
        .frame(width: portraitSize * 2.4, height: portraitSize * 2.4)
    }

    private func ambientBloom(scale: Double) -> some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [
                        accent.opacity(0.42 * bloomIntensity),
                        accent.opacity(0.18 * bloomIntensity),
                        .clear
                    ],
                    center: .center,
                    startRadius: 0,
                    endRadius: portraitSize * 1.05
                )
            )
            .frame(width: portraitSize * 2.2, height: portraitSize * 2.2)
            .blur(radius: 28)
            .scaleEffect(scale)
            .blendMode(.plusLighter)
    }

    @ViewBuilder
    private func ringsLayer(t: Double) -> some View {
        ZStack {
            ForEach(0..<ringCount, id: \.self) { index in
                ringView(index: index, t: t)
            }
        }
    }

    private func ringView(index: Int, t: Double) -> some View {
        let stagger = period / Double(ringCount)
        let raw = (t + Double(index) * stagger).truncatingRemainder(dividingBy: period)
        let phase = raw / period
        // sin(π·phase) — zero at both ends, peak at midlife. No snap at the
        // cycle boundary, which is what made the previous first ring read as
        // static.
        let envelope = sin(phase * .pi)
        let scale = Self.minRingScale + CGFloat(phase) * (ringExpansion - Self.minRingScale)
        let lineWidth = max(0.4, 2.0 - phase * 1.6)
        let blurAmount = phase * 5.0

        return Circle()
            .stroke(accent, lineWidth: lineWidth)
            .frame(width: portraitSize, height: portraitSize)
            .scaleEffect(scale)
            .opacity(envelope * 0.6)
            .blur(radius: blurAmount)
            .blendMode(.plusLighter)
    }

    private func portrait(t: Double, breathe: Double) -> some View {
        let orbitPeriod = period * 2.0
        let orbitAngle = (t / orbitPeriod) * 2 * .pi
        let orbitRadius = portraitSize * 0.32

        return ZStack {
            Circle()
                .stroke(accentSoft, lineWidth: 1.2)
                .frame(width: portraitSize + 6, height: portraitSize + 6)
                .blur(radius: 1.2)

            PersonaImage(
                kind: .headshot,
                displayName: displayName,
                size: portraitSize
            )
            .distortionEffect(
                ShaderLibrary.personaRipple(
                    .float2(Float(portraitSize), Float(portraitSize)),
                    .float(Float(t)),
                    .float(rippleAmplitude)
                ),
                maxSampleOffset: CGSize(
                    width: CGFloat(rippleAmplitude) + 2,
                    height: CGFloat(rippleAmplitude) + 2
                )
            )
            .overlay {
                Circle()
                    .fill(.white.opacity(specularStrength))
                    .frame(width: portraitSize * 0.42, height: portraitSize * 0.42)
                    .blur(radius: 22)
                    .blendMode(.plusLighter)
                    .offset(
                        x: cos(orbitAngle) * orbitRadius,
                        y: sin(orbitAngle) * orbitRadius
                    )
            }
            .mask(Circle())
            .scaleEffect(breathe)
        }
    }
}

#if DEBUG
// 1 — Subtle: gentle ring count, light ripple, soft bloom. Calm choice.
#Preview("1 · Subtle") {
    let container = ChatStore.makeInMemoryContainer()
    let store = PersonaStore(container: container)
    let repo = PersonaRepository(store: store)
    repo.setForPreview(.preview)
    let palette = Palette()
    return ZStack {
        RadialGradient(
            colors: [palette.welcomeBackgroundCenter, Theme.Ink.surface],
            center: .center,
            startRadius: 0,
            endRadius: 600
        )
        .ignoresSafeArea()
        PersonaGeneratingHalo(
            displayName: "Mira",
            accent: palette.accent,
            accentSoft: palette.accentSoft,
            period: 5.0,
            ringCount: 3,
            ringExpansion: 1.6,
            rippleAmplitude: 1.2,
            bloomIntensity: 0.7,
            specularStrength: 0.14
        )
    }
    .environment(repo)
    .environment(palette)
    .preferredColorScheme(.dark)
}

// 2 — Default: the values shipping into GeneratingView today.
#Preview("2 · Default") {
    let container = ChatStore.makeInMemoryContainer()
    let store = PersonaStore(container: container)
    let repo = PersonaRepository(store: store)
    repo.setForPreview(.preview)
    let palette = Palette()
    return ZStack {
        RadialGradient(
            colors: [palette.welcomeBackgroundCenter, Theme.Ink.surface],
            center: .center,
            startRadius: 0,
            endRadius: 600
        )
        .ignoresSafeArea()
        PersonaGeneratingHalo(
            displayName: "Mira",
            accent: palette.accent,
            accentSoft: palette.accentSoft
        )
    }
    .environment(repo)
    .environment(palette)
    .preferredColorScheme(.dark)
}

// 3 — Lush: more rings, bigger bloom, slow rhythm. Premium / meditative.
#Preview("3 · Lush") {
    let container = ChatStore.makeInMemoryContainer()
    let store = PersonaStore(container: container)
    let repo = PersonaRepository(store: store)
    repo.setForPreview(.preview)
    let palette = Palette()
    return ZStack {
        RadialGradient(
            colors: [palette.welcomeBackgroundCenter, Theme.Ink.surface],
            center: .center,
            startRadius: 0,
            endRadius: 600
        )
        .ignoresSafeArea()
        PersonaGeneratingHalo(
            displayName: "Mira",
            accent: palette.accent,
            accentSoft: palette.accentSoft,
            period: 6.5,
            ringCount: 6,
            ringExpansion: 2.05,
            rippleAmplitude: 1.8,
            bloomIntensity: 1.4,
            specularStrength: 0.28
        )
    }
    .environment(repo)
    .environment(palette)
    .preferredColorScheme(.dark)
}

// 4 — Dynamic: fast rings, strong ripple, hot specular. Energetic.
#Preview("4 · Dynamic") {
    let container = ChatStore.makeInMemoryContainer()
    let store = PersonaStore(container: container)
    let repo = PersonaRepository(store: store)
    repo.setForPreview(.preview)
    let palette = Palette()
    return ZStack {
        RadialGradient(
            colors: [palette.welcomeBackgroundCenter, Theme.Ink.surface],
            center: .center,
            startRadius: 0,
            endRadius: 600
        )
        .ignoresSafeArea()
        PersonaGeneratingHalo(
            displayName: "Mira",
            accent: palette.accent,
            accentSoft: palette.accentSoft,
            period: 2.6,
            ringCount: 5,
            ringExpansion: 2.1,
            rippleAmplitude: 3.2,
            bloomIntensity: 1.15,
            specularStrength: 0.32
        )
    }
    .environment(repo)
    .environment(palette)
    .preferredColorScheme(.dark)
}

// 5 — Aquatic: leans on the shader. Strong distortion, restrained rings.
#Preview("5 · Aquatic") {
    let container = ChatStore.makeInMemoryContainer()
    let store = PersonaStore(container: container)
    let repo = PersonaRepository(store: store)
    repo.setForPreview(.preview)
    let palette = Palette()
    return ZStack {
        RadialGradient(
            colors: [palette.welcomeBackgroundCenter, Theme.Ink.surface],
            center: .center,
            startRadius: 0,
            endRadius: 600
        )
        .ignoresSafeArea()
        PersonaGeneratingHalo(
            displayName: "Mira",
            accent: palette.accent,
            accentSoft: palette.accentSoft,
            period: 4.0,
            ringCount: 3,
            ringExpansion: 1.7,
            rippleAmplitude: 5.0,
            bloomIntensity: 0.85,
            specularStrength: 0.34
        )
    }
    .environment(repo)
    .environment(palette)
    .preferredColorScheme(.dark)
}
#endif
