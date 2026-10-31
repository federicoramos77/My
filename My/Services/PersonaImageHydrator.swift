import Foundation
import PersonalDiagnostics
import UIKit

/// Downloads and persists the user-visible photos. Rendering stays local-first;
/// failed downloads can be retried from the saved descriptor without generating again.
@MainActor
struct PersonaImageHydrator {
    typealias Download = @MainActor (URL) async throws -> (Data, URLResponse)
    static let jpegQuality: CGFloat = 0.85

    let repository: PersonaRepository
    var download: Download = { try await URLSession.shared.data(from: $0) }

    func hydrate(persona: Persona, force: Bool = false) async {
        await withTaskGroup(of: Void.self) { group in
            for kind in PersonaImageKind.allCases {
                guard let url = persona.imageURL(for: kind),
                      url.scheme == "https" || url.scheme == "http" else { continue }
                if !force, repository.hasImage(kind: kind) { continue }
                group.addTask { @MainActor in
                    await fetchAndStore(kind: kind, url: url, personaID: persona.id)
                }
            }
        }
    }

    private func fetchAndStore(kind: PersonaImageKind, url: URL, personaID: String) async {
        do {
            try Task.checkCancellation()
            AppDiagnostics.personaImages.info("Downloading persona image kind=\(kind.rawValue, privacy: .public)")
            let (data, response) = try await download(url)
            try Task.checkCancellation()
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                AppDiagnostics.personaImages.error("Image download failed kind=\(kind.rawValue, privacy: .public) status=\(http.statusCode)")
                return
            }
            guard let image = UIImage(data: data) else {
                AppDiagnostics.personaImages.error("Image decoding failed kind=\(kind.rawValue, privacy: .public) bytes=\(data.count)")
                return
            }
            // Every persona uses the ID "main". Check its image URL as well so
            // a late download cannot overwrite a replacement or regenerated photo.
            guard repository.persona?.id == personaID,
                  repository.persona?.imageURL(for: kind) == url else { return }
            let encoded = data.starts(with: [0xFF, 0xD8, 0xFF])
                ? data : (image.jpegData(compressionQuality: Self.jpegQuality) ?? data)
            if repository.setImage(kind: kind, data: encoded) {
                AppDiagnostics.personaImages.info("Persisted persona image kind=\(kind.rawValue, privacy: .public) bytes=\(encoded.count)")
            }
        } catch {
            // Error descriptions and download URLs can contain Storage tokens.
            AppDiagnostics.personaImages.error("Image download interrupted kind=\(kind.rawValue, privacy: .public): \(error)")
        }
    }
}
