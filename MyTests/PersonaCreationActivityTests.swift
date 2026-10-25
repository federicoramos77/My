import Foundation
import Testing
import UIKit
@testable import My

@MainActor
struct PersonaCreationActivityTests {
    @Test func thumbnailAndStateFitActivityKitBudget() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 320)).image { context in
            UIColor.purple.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 240, height: 320))
        }
        let encoded = try #require(PersonaCreationActivity.thumbnail(image))
        let bytes = try #require(Data(base64Encoded: encoded))
        #expect(bytes.count <= 1800)
        #expect(UIImage(data: bytes) != nil)
        let state = PersonaCreationAttributes.ContentState(phase: .ready, headshotBase64: encoded)
        let attributes = PersonaCreationAttributes(requestID: UUID().uuidString, personaName: String(repeating: "M", count: 40), startedAt: .now)
        let encoder = JSONEncoder()
        let total = try encoder.encode(attributes).count + encoder.encode(state).count
        #expect(total < 4096)
        #expect(try JSONDecoder().decode(PersonaCreationAttributes.ContentState.self, from: encoder.encode(state)) == state)
    }

    @Test(arguments: [PersonaCreationAttributes.Phase.ready, .failed, .cancelled])
    func creationEndsActivityWithMatchingRequest(phase: PersonaCreationAttributes.Phase) async throws {
        let container = ChatStore.makeInMemoryContainer()
        let repo = PersonaRepository(store: PersonaStore(container: container))
        let pending = PendingPersonaJobStore(container: container)
        let observer = FakeJobObserver()
        let tracker = RecordingPersonaActivity()
        var replacementCount = 0
        let vm = OnboardingViewModel(
            personaService: PersonaService(backend: MockPersonaBackend()), personaRepository: repo,
            pendingJobStore: pending, observerFactory: { observer }, markCreationConsumed: {}, activityTracker: tracker,
            onCreationSuccess: {
                #expect(repo.persona == nil)
                replacementCount += 1
            }
        )
        vm.input.displayName = "Mira"
        let task = Task { await vm.generate(uid: "test") }
        try await Task.sleep(for: .milliseconds(50))
        let requestID = try #require(pending.current()?.requestID)
        #expect(tracker.startedIDs == [requestID])
        switch phase {
        case .ready: observer.emit(.readyAfterCreate(.preview))
        case .failed: observer.emit(.failed(reason: "Generation failed"))
        case .cancelled: #expect(await vm.cancelCreate())
        default: Issue.record("Unexpected test phase")
        }
        await task.value
        #expect(tracker.finishedIDs == [requestID])
        #expect(tracker.phases == [phase])
        #expect(replacementCount == (phase == .ready ? 1 : 0))
    }
}

@MainActor
private final class RecordingPersonaActivity: PersonaCreationActivityTracking {
    var startedIDs: [String] = []
    var finishedIDs: [String] = []
    var phases: [PersonaCreationAttributes.Phase] = []
    func start(requestID: String, personaName: String, startedAt: Date) async -> Bool {
        startedIDs.append(requestID)
        return true
    }
    func finish(requestID: String, phase: PersonaCreationAttributes.Phase, headshot: UIImage?) async {
        finishedIDs.append(requestID)
        phases.append(phase)
    }
}
