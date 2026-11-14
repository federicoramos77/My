import Foundation
import SwiftData
import Testing
import UIKit
@testable import My

@MainActor
struct PersonaImageHydrationTests {
    private func samplePersona(version: String = "new") -> Persona {
        var persona = Persona.preview
        persona.headshotURL = URL(string: "https://example.com/\(version)-headshot.webp")
        persona.fullBodyURL = URL(string: "https://example.com/\(version)-fullbody.webp")
        return persona
    }

    private func imageData() throws -> Data {
        // Small WebP fixture: the same format returned by custom generation.
        try #require(Data(base64Encoded: "UklGRjwAAABXRUJQVlA4IDAAAADQAQCdASoEAAQAAUAmJaACdLoB+AADsAD+8ut//NgVzXPv9//S4P0uD9Lg/9KQAAA="))
    }

    private func response(_ url: URL, status: Int = 200) throws -> HTTPURLResponse {
        try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
    }

    @Test func bootstrapRecoversBothMissingPhotosAndPersistsDecodableImages() async throws {
        let store = PersonaStore(container: ChatStore.makeInMemoryContainer())
        let persona = samplePersona()
        try store.upsert(persona)
        let data = try imageData()
        var downloads: [URL] = []
        let repo = PersonaRepository(store: store) { url in
            downloads.append(url)
            return (data, try response(url))
        }

        await repo.bootstrap(uid: "test")

        #expect(downloads.count == 2)
        for kind in PersonaImageKind.allCases {
            #expect(repo.image(kind: kind) != nil)
            let persisted = try #require(try store.imageData(personaId: persona.id, kind: kind))
            #expect(UIImage(data: persisted) != nil)
            #expect(persisted.starts(with: [0xFF, 0xD8, 0xFF]))
        }
        let reloaded = PersonaRepository(store: store) { _ in
            Issue.record("Cached photos should not be downloaded on relaunch")
            throw URLError(.notConnectedToInternet)
        }
        await reloaded.bootstrap(uid: "test")
        #expect(reloaded.hasImage(kind: .headshot))
        #expect(reloaded.hasImage(kind: .fullbody))
    }

    @Test func foregroundRecoveryRetriesOnlyMissingPhotoAfterFailure() async throws {
        let store = PersonaStore(container: ChatStore.makeInMemoryContainer())
        let persona = samplePersona()
        try store.upsert(persona)
        let data = try imageData()
        let state = DownloadState(data: data)
        state.failFullBody = true
        var downloads: [URL] = []
        let repo = PersonaRepository(store: store) { url in
            downloads.append(url)
            let status = state.failFullBody && url == persona.fullBodyURL ? 503 : 200
            return (data, try response(url, status: status))
        }
        await repo.bootstrap(uid: "test")
        #expect(repo.hasImage(kind: .headshot))
        #expect(!repo.hasImage(kind: .fullbody))

        downloads = []
        state.failFullBody = false
        await repo.hydrateImages()
        #expect(downloads == [try #require(persona.fullBodyURL)])
        #expect(repo.hasImage(kind: .fullbody))
    }

    @Test func replacementInvalidatesOldPhotosOnDiskAndInMemory() async throws {
        let store = PersonaStore(container: ChatStore.makeInMemoryContainer())
        let data = try imageData()
        let repo = PersonaRepository(store: store) { _ in throw URLError(.notConnectedToInternet) }
        repo.save(samplePersona(version: "old"))
        for kind in PersonaImageKind.allCases { repo.setImage(kind: kind, data: data) }
        repo.save(samplePersona())
        for kind in PersonaImageKind.allCases {
            #expect(!repo.hasImage(kind: kind))
            #expect(try store.imageData(personaId: "main", kind: kind) == nil)
        }

        var downloads = 0
        let reloaded = PersonaRepository(store: store) { url in
            downloads += 1
            return (data, try response(url))
        }
        await reloaded.bootstrap(uid: "test")
        #expect(downloads == 2)
        #expect(reloaded.hasImage(kind: .headshot))
        #expect(reloaded.hasImage(kind: .fullbody))
    }

    @Test func descriptorOnlyUpdatePreservesPhotos() throws {
        let store = PersonaStore(container: ChatStore.makeInMemoryContainer())
        let repo = PersonaRepository(store: store)
        var persona = samplePersona()
        repo.save(persona)
        let data = try imageData()
        for kind in PersonaImageKind.allCases { repo.setImage(kind: kind, data: data) }
        persona.textingFrequency = .low
        repo.save(persona)
        for kind in PersonaImageKind.allCases {
            #expect(repo.hasImage(kind: kind))
            #expect(try store.imageData(personaId: persona.id, kind: kind) == data)
        }
    }

    @Test func invalidImageBytesAreNotCachedAndCanBeRetried() async throws {
        let store = PersonaStore(container: ChatStore.makeInMemoryContainer())
        try store.upsert(samplePersona())
        let state = DownloadState(data: Data("not an image".utf8))
        let repo = PersonaRepository(store: store) { url in (state.data, try response(url)) }
        await repo.bootstrap(uid: "test")
        for kind in PersonaImageKind.allCases {
            #expect(!repo.hasImage(kind: kind))
            #expect(try store.imageData(personaId: "main", kind: kind) == nil)
        }
        state.data = try imageData()
        await repo.hydrateImages()
        #expect(repo.hasImage(kind: .headshot))
        #expect(repo.hasImage(kind: .fullbody))
    }

    @Test(arguments: [false, true])
    func lateDownloadCannotWriteAfterReplacementOrDeletion(delete: Bool) async throws {
        let store = PersonaStore(container: ChatStore.makeInMemoryContainer())
        let repo = PersonaRepository(store: store)
        let old = samplePersona(version: "old")
        repo.save(old)
        let data = try imageData()
        let hydrator = PersonaImageHydrator(repository: repo) { url in
            if delete { repo.resetForDelete() }
            else { repo.save(samplePersona()) }
            return (data, try response(url))
        }
        await hydrator.hydrate(persona: old)
        for kind in PersonaImageKind.allCases {
            #expect(!repo.hasImage(kind: kind))
            #expect(try store.imageData(personaId: "main", kind: kind) == nil)
        }
    }

    @Test func cancelledDownloadsRemainRecoverable() async throws {
        let store = PersonaStore(container: ChatStore.makeInMemoryContainer())
        let data = try imageData()
        let state = DownloadState(data: data)
        state.cancel = true
        let repo = PersonaRepository(store: store) { url in
            if state.cancel { withUnsafeCurrentTask { $0?.cancel() } }
            return (data, try response(url))
        }
        repo.save(samplePersona())
        await repo.hydrateImages()
        #expect(!repo.hasImage(kind: .headshot))
        #expect(!repo.hasImage(kind: .fullbody))

        state.cancel = false
        await repo.hydrateImages()
        #expect(repo.hasImage(kind: .headshot))
        #expect(repo.hasImage(kind: .fullbody))
    }

    @Test(arguments: [false, true])
    func replacementWaitsForPhotosBeforePublishingCompletion(recover: Bool) async throws {
        let container = ChatStore.makeInMemoryContainer()
        let store = PersonaStore(container: container)
        let data = try imageData()
        var phase: (() -> OnboardingViewModel.GenerationPhase)?
        var downloads = 0
        let repo = PersonaRepository(store: store) { url in
            #expect(phase?() == .generating, "Navigating to Done cancels the generating view's task")
            downloads += 1
            return (data, try response(url))
        }
        repo.save(samplePersona(version: "old"))
        for kind in PersonaImageKind.allCases { repo.setImage(kind: kind, data: data) }
        let observer = FakeJobObserver()
        let vm = OnboardingViewModel(
            personaService: PersonaService(backend: MockPersonaBackend()),
            personaRepository: repo, pendingJobStore: PendingPersonaJobStore(container: container),
            observerFactory: { observer }, markCreationConsumed: {},
            activityTracker: NoopPersonaCreationActivity()
        )
        phase = { vm.generationPhase }
        let task = Task {
            if recover { await vm.attachExistingCreateJob(uid: "test") }
            else { await vm.generate(uid: "test") }
        }
        // Yield until the fake observer is attached, without any network calls.
        while observer.continuation == nil { await Task.yield() }
        observer.emit(.readyAfterCreate(samplePersona()))
        await task.value
        #expect(downloads == 2)
        #expect(vm.generationPhase == .complete)
        #expect(repo.hasImage(kind: .headshot))
        #expect(repo.hasImage(kind: .fullbody))
    }
}

@MainActor
private final class DownloadState {
    var data: Data
    var failFullBody = false
    var cancel = false

    init(data: Data) {
        self.data = data
    }
}
