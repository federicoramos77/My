import Foundation
import Testing
@testable import My

@MainActor
struct PresetPersonaRepositoryTests {
    private nonisolated func preset(_ id: String, order: Int) -> PresetPersona {
        PresetPersona(
            presetId: id, order: order, gridTagline: "\(id) line",
            displayName: id.capitalized, relationship: .friend, age: 28,
            gender: .woman, personalityTraits: ["warm"], interests: ["coffee"],
            headshotURL: nil, fullBodyURL: nil
        )
    }

    @Test func loadSortsFetchedPresetsByOrder() async {
        let repo = PresetPersonaRepository(
            cache: InMemoryPresetCache(),
            fetch: { [self.preset("b", order: 2), self.preset("a", order: 1)] }
        )
        await repo.load()
        #expect(repo.presets.map(\.presetId) == ["a", "b"])
    }

    @Test func fetchFailureWithNoCacheUsesBundledFallback() async {
        let repo = PresetPersonaRepository(
            cache: InMemoryPresetCache(),
            fetch: { throw URLError(.notConnectedToInternet) }
        )
        await repo.load()
        #expect(!repo.presets.isEmpty)
        #expect(repo.presets.contains { $0.gender == .woman })
        #expect(repo.presets.contains { $0.gender == .man })
    }

    @Test func fetchFailureFallsBackToCacheWhenPresent() async {
        let cache = InMemoryPresetCache()
        cache.save([preset("a", order: 1)])
        let repo = PresetPersonaRepository(
            cache: cache,
            fetch: { throw URLError(.timedOut) }
        )
        await repo.load()
        #expect(repo.presets.map(\.presetId) == ["a"])
    }

    @Test func successfulFetchUpdatesCache() async {
        let cache = InMemoryPresetCache()
        let repo = PresetPersonaRepository(
            cache: cache,
            fetch: { [self.preset("a", order: 1)] }
        )
        await repo.load()
        #expect(cache.load()?.map(\.presetId) == ["a"])
    }
}

/// Test double for the cache protocol.
final class InMemoryPresetCache: PresetPersonaCaching, @unchecked Sendable {
    private var stored: [PresetPersona]?
    func load() -> [PresetPersona]? { stored }
    func save(_ presets: [PresetPersona]) { stored = presets }
}
