import Foundation
import OSLog
import PersonalNetworking

/// Persists the last-fetched preset roster so the grid renders instantly on
/// relaunch, even offline.
protocol PresetPersonaCaching: Sendable {
    func load() -> [PresetPersona]?
    func save(_ presets: [PresetPersona])
}

/// UserDefaults-backed cache (the roster is tiny — 10 small records).
struct UserDefaultsPresetCache: PresetPersonaCaching {
    private let key = "presetPersonas.cache.v1"
    private let defaults = UserDefaults.standard

    func load() -> [PresetPersona]? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode([PresetPersona].self, from: data)
    }

    func save(_ presets: [PresetPersona]) {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        defaults.set(data, forKey: key)
    }
}

@Observable
@MainActor
final class PresetPersonaRepository {
    private(set) var presets: [PresetPersona] = []
    private(set) var hasLoaded = false

    private let cache: PresetPersonaCaching
    private let fetch: @Sendable () async throws -> [PresetPersona]
    private var isLoading = false

    init(
        cache: PresetPersonaCaching = UserDefaultsPresetCache(),
        fetch: @escaping @Sendable () async throws -> [PresetPersona]
    ) {
        self.cache = cache
        self.fetch = fetch
        // Seed synchronously from cache so the first render isn't empty.
        if let cached = cache.load(), !cached.isEmpty {
            presets = cached.sorted { $0.order < $1.order }
        }
    }

    func load() async {
        // Coalesce: the roster is static for a session, so once it's loaded
        // (or a load is in flight) further calls — e.g. the picker's own
        // `.task` after the flow already kicked one off — are no-ops.
        guard !isLoading, !hasLoaded else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched = try await fetch()
            guard !fetched.isEmpty else {
                applyFallbackIfNeeded()
                hasLoaded = true
                prefetchImages()
                return
            }
            let sorted = fetched.sorted { $0.order < $1.order }
            presets = sorted
            cache.save(sorted)
        } catch {
            Log.persona.error("Preset fetch failed: \(error.localizedDescription, privacy: .public)")
            applyFallbackIfNeeded()
        }
        hasLoaded = true
        prefetchImages()
    }

    /// Warm Kingfisher's cache with every roster image — headshots (grid) and
    /// full-body shots (preview) — so those views render instantly instead of
    /// flashing a `ProgressView` while each downloads on appear.
    private func prefetchImages() {
        let urls = presets.flatMap { [$0.headshotURL, $0.fullBodyURL] }.compactMap { $0 }
        guard !urls.isEmpty else { return }
        ImagePrefetcher(urls: urls).start()
    }

    /// Keep whatever the cache seeded; if there's nothing, use the bundled
    /// roster so first-run never dead-ends with an empty grid.
    private func applyFallbackIfNeeded() {
        if presets.isEmpty {
            presets = PresetPersona.bundledFallback
        }
    }
}

extension PresetPersona {
    /// Minimal offline roster (>=1 woman, >=1 man) used only when the network
    /// fetch fails on a cold install with no cache. Image URLs are nil ->
    /// `PersonaImage`/`NetworkImage` shows the monogram placeholder. Selection
    /// still works: `selectPresetPersona` reads the real server doc by id.
    static let bundledFallback: [PresetPersona] = [
        PresetPersona(
            presetId: "mei-lin", order: 1,
            gridTagline: "Your sharp-witted partner in overthinking everything.",
            displayName: "Mei Lin", relationship: .friend, age: 27, gender: .woman,
            personalityTraits: ["witty", "observant", "loyal"],
            interests: ["street food", "film photography", "indie games"],
            headshotURL: nil, fullBodyURL: nil
        ),
        PresetPersona(
            presetId: "marcus", order: 7,
            gridTagline: "Shows up every day. Will make sure you do too.",
            displayName: "Marcus", relationship: .mentor, age: 41, gender: .man,
            personalityTraits: ["motivating", "disciplined", "caring"],
            interests: ["strength training", "nutrition", "basketball"],
            headshotURL: nil, fullBodyURL: nil
        ),
    ]
}
