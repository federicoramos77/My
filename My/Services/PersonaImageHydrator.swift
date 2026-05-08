import Foundation
import OSLog
import UIKit

/// Downloads the persona's user-visible images (headshot + full body) once
/// after onboarding/regenerate completes and persists JPEG-compressed bytes
/// to SwiftData via `PersonaRepository`. After this runs, the app is fully
/// local-first for those images — `PersonaImage` reads bytes from
/// SwiftData, never the network.
///
/// The reference sheet is intentionally not hydrated locally; it's the
/// server's identity blueprint and never displayed to the user.
@MainActor
struct PersonaImageHydrator {
    /// JPEG quality used when re-encoding downloaded images for on-device
    /// storage. 0.85 keeps avatars and full-body portraits visually clean
    /// while collapsing the gpt-image-2 PNGs to a fraction of their size.
    static let jpegQuality: CGFloat = 0.85

    let repository: PersonaRepository

    /// Downloads any image kinds whose URL is set on the persona but whose
    /// bytes aren't yet in SwiftData. Pass `force: true` after a regenerate
    /// to redownload regardless of cache state.
    func hydrate(persona: Persona, force: Bool = false) async {
        await withTaskGroup(of: Void.self) { group in
            for (kind, url) in Self.targets(for: persona) {
                if !force, repository.hasImage(kind: kind) { continue }
                group.addTask { @MainActor in
                    await self.fetchAndStore(kind: kind, url: url)
                }
            }
        }
    }

    private static func targets(for persona: Persona) -> [(PersonaImageKind, URL)] {
        var out: [(PersonaImageKind, URL)] = []
        if let url = persona.headshotURL { out.append((.headshot, url)) }
        if let url = persona.fullBodyURL { out.append((.fullbody, url)) }
        return out
    }

    private func fetchAndStore(kind: PersonaImageKind, url: URL) async {
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                Log.persona.error("Image download non-200 (kind=\(kind.rawValue, privacy: .public), code=\(http.statusCode, privacy: .public)).")
                return
            }
            let encoded = Self.recompressIfPossible(data) ?? data
            repository.setImage(kind: kind, data: encoded)
            Log.persona.info("Persisted persona image kind=\(kind.rawValue, privacy: .public) bytes=\(encoded.count, privacy: .public).")
        } catch {
            Log.persona.error("Image download failed (kind=\(kind.rawValue, privacy: .public)): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// gpt-image-2 returns PNGs. JPEG inputs are passed through unchanged
    /// (the magic-byte sniff avoids a lossy re-encode). Returns nil when
    /// decoding/encoding fails — callers fall back to the raw bytes so the
    /// image still displays.
    private static func recompressIfPossible(_ data: Data) -> Data? {
        if data.starts(with: [0xFF, 0xD8, 0xFF]) { return data }
        guard let image = UIImage(data: data) else { return nil }
        return image.jpegData(compressionQuality: jpegQuality)
    }
}
