import Foundation
import Testing
@testable import My

@MainActor
struct AIConsentStoreTests {
    private func defaults() -> UserDefaults {
        UserDefaults(suiteName: "AIConsentTests.\(UUID().uuidString)")!
    }

    @Test func freshInstallAndUpgradeNeverAuthorizeOrTransmit() async {
        let storage = defaults()
        // Existing onboarding completion is not AI consent.
        storage.set(true, forKey: "onboardingCompleted")
        var transmissions = 0
        let store = AIConsentStore(defaults: storage, sync: { _ in transmissions += 1 })
        #expect(store.needsDecision)
        #expect(!store.isGranted)
        await #expect(throws: AIConsentError.self) { try await store.requirePermission() }
        #expect(transmissions == 0)
    }

    @Test func affirmativeChoicePersistsVersionAndTimestampAcrossLaunches() async throws {
        let storage = defaults()
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        var synced: [AIConsentRecord] = []
        let store = AIConsentStore(defaults: storage, sync: { synced.append($0) })
        store.choose(.granted, now: date)
        try await store.requirePermission()
        let relaunched = AIConsentStore(defaults: storage, sync: { synced.append($0) })
        #expect(relaunched.isGranted)
        #expect(!relaunched.needsDecision)
        #expect(relaunched.record?.version == AIConsentRecord.currentVersion)
        #expect(relaunched.record?.updatedAt == date)
        try await relaunched.requirePermission()
        #expect(synced.count == 2)
    }

    @Test func declineWithdrawalAndReconsent() async throws {
        let storage = defaults()
        var choices: [AIConsentRecord.Choice] = []
        let store = AIConsentStore(defaults: storage, sync: { choices.append($0.choice) })
        store.choose(.declined)
        #expect(!store.needsDecision)
        await #expect(throws: AIConsentError.self) { try await store.requirePermission() }
        store.choose(.granted)
        try await store.requirePermission()
        store.choose(.withdrawn)
        await #expect(throws: AIConsentError.self) { try await store.requirePermission() }
        try await store.synchronize()
        let relaunched = AIConsentStore(defaults: storage, sync: { choices.append($0.choice) })
        #expect(!relaunched.isGranted)
        #expect(!relaunched.needsDecision)
        relaunched.choose(.granted)
        try await relaunched.requirePermission()
        #expect(choices == [.granted, .withdrawn, .granted])
    }

    @Test func oldOrCorruptRecordsRequireNewDecision() throws {
        let storage = defaults()
        let old = AIConsentRecord(version: "old", choice: .granted, updatedAt: .now)
        storage.set(try JSONEncoder().encode(old), forKey: AIConsentStore.storageKey)
        let store = AIConsentStore(defaults: storage, sync: { _ in })
        #expect(store.needsDecision)
        #expect(!store.isGranted)
        storage.set(Data("broken".utf8), forKey: AIConsentStore.storageKey)
        #expect(AIConsentStore(defaults: storage, sync: { _ in }).needsDecision)
    }

    @Test func offlineGrantBlocksContentAndWithdrawalSurvivesRelaunch() async throws {
        let storage = defaults()
        let store = AIConsentStore(defaults: storage, sync: { _ in throw URLError(.notConnectedToInternet) })
        store.choose(.granted)
        await #expect(throws: URLError.self) { try await store.requirePermission() }
        #expect(store.syncError != nil)
        store.choose(.withdrawn)
        await #expect(throws: URLError.self) { try await store.synchronize() }
        var choice: AIConsentRecord.Choice?
        let relaunched = AIConsentStore(defaults: storage, sync: { choice = $0.choice })
        #expect(!relaunched.isGranted)
        try await relaunched.synchronize()
        #expect(choice == .withdrawn)
    }

    @Test func withdrawalDuringGrantCannotAuthorizeWaitingRequest() async throws {
        var release: CheckedContinuation<Void, Never>?
        var started: CheckedContinuation<Void, Never>?
        var sent: [AIConsentRecord.Choice] = []
        let store = AIConsentStore(defaults: defaults(), sync: { record in
            sent.append(record.choice)
            if record.choice == .granted {
                started?.resume()
                await withCheckedContinuation { release = $0 }
            }
        })
        store.choose(.granted)
        let request = Task {
            await #expect(throws: AIConsentError.self) { try await store.requirePermission() }
        }
        await withCheckedContinuation { started = $0 }
        store.choose(.withdrawn)
        release?.resume()
        _ = await request.value
        #expect(sent == [.granted, .withdrawn])
        #expect(!store.isGranted)
    }

    @Test func timestampsRemainOrderedWhenDeviceClockMovesBack() {
        let store = AIConsentStore(defaults: defaults(), sync: { _ in })
        store.choose(.granted, now: Date(timeIntervalSince1970: 2_000))
        let granted = store.record!.updatedAt
        store.choose(.withdrawn, now: Date(timeIntervalSince1970: 1_000))
        #expect(store.record!.updatedAt > granted)
    }

    @Test func lateContextUploadRepeatsWithdrawalButNormalRequestsDoNotResync() async throws {
        var sent: [AIConsentRecord.Choice] = []
        let store = AIConsentStore(defaults: defaults(), sync: { sent.append($0.choice) })
        store.choose(.granted)
        try await store.requirePermission()
        try await store.requirePermission()
        try await store.synchronizeAfterContextUpload()
        #expect(sent == [.granted])
        store.choose(.withdrawn)
        try await store.synchronize()
        try await store.synchronizeAfterContextUpload()
        #expect(sent == [.granted, .withdrawn, .withdrawn])
        #expect(!store.isGranted)
    }

    @Test func lateContextUploadWaitsForPendingWithdrawalBeforeRepeatingIt() async throws {
        var release: CheckedContinuation<Void, Never>?
        var started: CheckedContinuation<Void, Never>?
        var transmissions = 0
        let store = AIConsentStore(defaults: defaults(), sync: { _ in
            transmissions += 1
            if transmissions == 1 {
                started?.resume()
                await withCheckedContinuation { release = $0 }
            }
        })
        store.choose(.withdrawn)
        let withdrawal = Task { try await store.synchronize() }
        await withCheckedContinuation { started = $0 }
        let cleanup = Task { try await store.synchronizeAfterContextUpload() }
        release?.resume()
        try await withdrawal.value
        try await cleanup.value
        #expect(transmissions == 2)
    }

    @Test func failedInFlightGrantStillSendsNewerWithdrawal() async throws {
        var release: CheckedContinuation<Void, Never>?
        var started: CheckedContinuation<Void, Never>?
        var sent: [AIConsentRecord.Choice] = []
        let store = AIConsentStore(defaults: defaults(), sync: { record in
            sent.append(record.choice)
            if record.choice == .granted {
                started?.resume()
                await withCheckedContinuation { release = $0 }
                throw URLError(.timedOut)
            }
        })
        store.choose(.granted)
        let request = Task { try await store.synchronize() }
        await withCheckedContinuation { started = $0 }
        store.choose(.withdrawn)
        let withdrawal = Task { try await store.synchronize() }
        release?.resume()
        try await request.value
        try await withdrawal.value
        #expect(sent == [.granted, .withdrawn])
        #expect(store.syncError == nil)
    }
}
