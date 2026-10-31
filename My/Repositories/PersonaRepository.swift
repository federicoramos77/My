import Foundation
import OSLog
import PersonalDiagnostics
import UIKit

/// Source of truth for the persona descriptor and its images.
///
/// Local-first: SwiftData is the canonical store. The Firestore copy at
/// `users/{uid}/persona/main` exists only as a server-side ledger so the
/// backend can clean up Storage assets and (future) cloned voice IDs when
/// the user deletes their data — the client never reads state back from it.
@Observable
@MainActor
final class PersonaRepository {
    private(set) var persona: Persona?
    private(set) var hasLoaded: Bool = false
    /// `true` once the user has either committed onboarding in this session
    /// OR a persona was loaded from SwiftData at launch (returning user).
    /// Drives the `AppRouter` transition to chat.
    private(set) var onboardingCompleted: Bool = false
    /// Decoded once at write/load so view bodies never re-decode JPEG bytes.
    private(set) var imagesByKind: [PersonaImageKind: UIImage] = [:]

    private let store: PersonaStore
    private let downloadImage: PersonaImageHydrator.Download

    init(
        store: PersonaStore,
        downloadImage: @escaping PersonaImageHydrator.Download = { try await URLSession.shared.data(from: $0) }
    ) {
        self.store = store
        self.downloadImage = downloadImage
    }

    func bootstrap(uid: String) async {
        do {
            persona = try store.load()
        } catch {
            Log.persona.error("Persona load failed: \(error.localizedDescription, privacy: .public)")
            persona = nil
        }
        if persona != nil {
            onboardingCompleted = true
        }
        loadAllImagesIntoCache()
        hasLoaded = true

        if DebugFlags.seedFakePersona, persona == nil {
            persona = .preview
            onboardingCompleted = true
            Log.persona.info("PersonaRepository seeded with preview persona (debug flag).")
        }

        Log.persona.info(
            "Persona bootstrap: \(self.persona?.displayName ?? "nil", privacy: .public) (committed=\(self.onboardingCompleted, privacy: .public))"
        )
        await hydrateImages()
    }

    /// Also called when the app returns to the foreground, so an interrupted
    /// download never leaves a successfully created persona permanently blank.
    func hydrateImages(force: Bool = false) async {
        guard let persona else { return }
        await PersonaImageHydrator(repository: self, download: downloadImage)
            .hydrate(persona: persona, force: force)
    }

    func save(_ persona: Persona) {
        do {
            try store.upsert(persona)
            for kind in PersonaImageKind.allCases
            where self.persona?.id != persona.id || self.persona?.imageURL(for: kind) != persona.imageURL(for: kind) {
                imagesByKind[kind] = nil
            }
            self.persona = persona
        } catch {
            Log.persona.error("Persona save failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    @discardableResult
    func setImage(kind: PersonaImageKind, data: Data) -> Bool {
        guard let personaId = persona?.id, let image = UIImage(data: data) else { return false }
        do {
            try store.setImage(personaId: personaId, kind: kind, data: data)
            imagesByKind[kind] = image
            return true
        } catch {
            AppDiagnostics.personaImages.error("Image save failed kind=\(kind.rawValue, privacy: .public): \(error)")
            return false
        }
    }

    /// Persist before publishing so Settings never shows an unsaved choice.
    func updateTextingFrequency(_ frequency: TextingFrequency) throws {
        guard var updated = persona, updated.textingFrequency != frequency else { return }
        updated.textingFrequency = frequency
        try store.upsert(updated)
        persona = updated
    }

    func image(kind: PersonaImageKind) -> UIImage? {
        imagesByKind[kind]
    }

    func hasImage(kind: PersonaImageKind) -> Bool {
        imagesByKind[kind] != nil
    }

    func markOnboardingCompleted() {
        onboardingCompleted = true
        Log.persona.info("Onboarding committed by user.")
    }

    /// Wipes the local persona descriptor and all image rows. Server-side
    /// cleanup of the Firestore doc and Storage assets is performed inline
    /// by the `deleteUserData` callable — `DeleteDataView` invokes that
    /// before calling `resetForDelete`.
    func resetForDelete() {
        do {
            try store.deleteAll()
        } catch {
            Log.persona.error("Persona deleteAll failed: \(error.localizedDescription, privacy: .public)")
        }
        persona = nil
        onboardingCompleted = false
        imagesByKind = [:]
        Log.persona.info("Persona repo reset (delete data).")
    }

    func setForPreview(_ p: Persona?) {
        persona = p
        onboardingCompleted = (p != nil)
        hasLoaded = true
    }

    #if DEBUG
    func setImagesForPreview(_ images: [PersonaImageKind: UIImage]) {
        imagesByKind = images
    }
    #endif

    private func loadAllImagesIntoCache() {
        guard let personaId = persona?.id else {
            imagesByKind = [:]
            return
        }
        var next: [PersonaImageKind: UIImage] = [:]
        for kind in PersonaImageKind.allCases {
            if let data = try? store.imageData(personaId: personaId, kind: kind),
               let image = UIImage(data: data) {
                next[kind] = image
            }
        }
        imagesByKind = next
    }
}
