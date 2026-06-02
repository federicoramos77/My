#if DEBUG
import SwiftUI
import SwiftData
import UIKit

/// Marketing-only preview scaffolding used by `+AppStore.swift` previews.
/// Pulls together the same repo wiring `PreviewSupport` exposes, plus injects
/// the bundled persona reference images so the persona portrait renders as a
/// real face rather than the `PersonaMark` fallback glyph.
///
/// Kept separate from `Utilities/PreviewSupport.swift` to keep marketing
/// fixtures clearly partitioned from in-Xcode design previews.
enum AppStorePreviewHost {
    /// Asset pair from `Assets.xcassets/personas/` for an App Store hero persona.
    struct PersonaAssets {
        let headshot: String
        let fullbody: String

        /// example-1: warm-portrait female persona (Mira).
        nonisolated static let mira = PersonaAssets(
            headshot: "example-1-headshot",
            fullbody: "example-1-fullbody"
        )

        /// example-4: male persona with curly dark hair + beard (John).
        /// Matches `01-chad-selfie` and `02-chad-selfie` visually.
        nonisolated static let john = PersonaAssets(
            headshot: "example-4-headshot",
            fullbody: "example-4-fullbody"
        )

        /// example-2: dark-haired woman with bangs, black tee, layered
        /// necklaces, small tattoo (Sol). Matches `03-sol-selfie` and
        /// `04-sol-selfie` visually.
        nonisolated static let sol = PersonaAssets(
            headshot: "example-2-headshot",
            fullbody: "example-2-fullbody"
        )
    }

    @MainActor
    static func makePersonaRepo(
        persona: Persona = .preview,
        assets: PersonaAssets = .mira
    ) -> PersonaRepository {
        let repo = PreviewSupport.personaRepo(persona: persona)
        var injected: [PersonaImageKind: UIImage] = [:]
        if let headshot = UIImage(named: assets.headshot) {
            injected[.headshot] = headshot
        }
        if let fullbody = UIImage(named: assets.fullbody) {
            injected[.fullbody] = fullbody
        }
        if !injected.isEmpty {
            repo.setImagesForPreview(injected)
        }
        return repo
    }
}
#endif
