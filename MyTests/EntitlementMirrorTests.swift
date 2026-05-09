import Foundation
import Testing
@testable import My

@MainActor
struct EntitlementMirrorTests {
    @Test func recordsOnFirstActivation() async {
        let recorder = StubRecorder()
        let mirror = EntitlementMirror(recorder: recorder)
        await mirror.handleChange(active: true, productId: "premium.weekly", expiresAt: Date(timeIntervalSince1970: 1_735_689_600))
        #expect(recorder.calls.count == 1)
        #expect(recorder.calls[0].active == true)
        #expect(recorder.calls[0].productId == "premium.weekly")
    }

    @Test func ignoresIdenticalRepeats() async {
        let recorder = StubRecorder()
        let mirror = EntitlementMirror(recorder: recorder)
        await mirror.handleChange(active: true, productId: "premium.weekly", expiresAt: Date(timeIntervalSince1970: 1_735_689_600))
        await mirror.handleChange(active: true, productId: "premium.weekly", expiresAt: Date(timeIntervalSince1970: 1_735_689_600))
        #expect(recorder.calls.count == 1)
    }

    @Test func recordsOnTransitionFromActiveToInactive() async {
        let recorder = StubRecorder()
        let mirror = EntitlementMirror(recorder: recorder)
        await mirror.handleChange(active: true, productId: "premium.weekly", expiresAt: nil)
        await mirror.handleChange(active: false, productId: nil, expiresAt: nil)
        #expect(recorder.calls.count == 2)
        #expect(recorder.calls[1].active == false)
        #expect(recorder.calls[1].productId == nil)
    }

    @Test func recordsOnProductChange() async {
        let recorder = StubRecorder()
        let mirror = EntitlementMirror(recorder: recorder)
        await mirror.handleChange(active: true, productId: "premium.weekly", expiresAt: nil)
        await mirror.handleChange(active: true, productId: "premium.yearly", expiresAt: nil)
        #expect(recorder.calls.count == 2)
        #expect(recorder.calls[1].productId == "premium.yearly")
    }
}

@MainActor
private final class StubRecorder: EntitlementRecording {
    struct Call {
        let active: Bool
        let productId: String?
        let expiresAt: Date?
    }
    var calls: [Call] = []
    func record(active: Bool, productId: String?, expiresAt: Date?) async throws {
        calls.append(.init(active: active, productId: productId, expiresAt: expiresAt))
    }
}
