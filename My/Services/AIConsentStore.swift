import Foundation

@Observable
@MainActor
final class AIConsentStore {
    static let shared = AIConsentStore(sync: FirebaseAIConsentSync.send)
    static let storageKey = "privacy.aiConsent"

    private(set) var record: AIConsentRecord?
    private(set) var isSyncing = false
    private(set) var syncError: String?
    private let defaults: UserDefaults
    private let sync: @MainActor (AIConsentRecord) async throws -> Void
    private var syncTask: Task<Void, Error>?
    private var syncID: UUID?
    private var syncingRecord: AIConsentRecord?
    private var syncedRecord: AIConsentRecord?

    init(defaults: UserDefaults = .standard,
         sync: @escaping @MainActor (AIConsentRecord) async throws -> Void) {
        self.defaults = defaults
        self.sync = sync
        if let data = defaults.data(forKey: Self.storageKey) {
            record = try? JSONDecoder().decode(AIConsentRecord.self, from: data)
        }
    }

    var needsDecision: Bool { record?.version != AIConsentRecord.currentVersion }
    var isGranted: Bool { !needsDecision && record?.choice == .granted }

    func choose(_ choice: AIConsentRecord.Choice, now: Date = .now) {
        // Monotonic milliseconds prevent a delayed grant from overwriting a
        // later withdrawal on the server, even if the device clock goes back.
        let timestamp = max(now.timeIntervalSince1970 * 1000,
                            (record?.updatedAt.timeIntervalSince1970 ?? 0) * 1000 + 1).rounded(.up)
        let next = AIConsentRecord(version: AIConsentRecord.currentVersion, choice: choice,
                                   updatedAt: Date(timeIntervalSince1970: timestamp / 1000))
        guard let data = try? JSONEncoder().encode(next) else { return }
        defaults.set(data, forKey: Self.storageKey)
        record = next
        syncError = nil
    }

    /// Serialize metadata-only updates and always finish with the latest choice.
    /// A launch never trusts a previous launch's remote acknowledgement.
    func synchronize() async throws {
        while let latest = record, latest != syncedRecord {
            if syncTask == nil {
                syncID = UUID()
                syncingRecord = latest
                isSyncing = true
                syncTask = Task { try await self.sync(latest) }
            }
            guard let task = syncTask, let sent = syncingRecord else { return }
            let id = syncID
            do {
                try await task.value
                if syncID == id {
                    syncedRecord = sent
                    syncTask = nil
                    isSyncing = false
                    syncError = nil
                }
            } catch {
                if syncID == id {
                    syncTask = nil
                    isSyncing = false
                }
                // Even a failed/ambiguous grant must be followed by a newer
                // withdrawal. All concurrent callers join that latest update.
                if record != sent { continue }
                syncError = isGranted
                    ? "Your choice is saved on this device. Connect to the internet to enable AI features."
                    : "AI is paused on this device. Connect to the internet to stop scheduled messages on the server."
                throw error
            }
        }
    }

    /// Call at the transport boundary, after any other asynchronous preparation.
    func requirePermission() async throws {
        guard isGranted else { throw AIConsentError.permissionRequired }
        let authorizedRecord = record
        try await synchronize()
        try Task.checkCancellation()
        guard isGranted, record == authorizedRecord else {
            throw AIConsentError.permissionRequired
        }
    }

    /// A context upload started before withdrawal can finish after the server
    /// cleared its saved input. Repeat the latest refusal after that upload.
    func synchronizeAfterContextUpload() async throws {
        guard record != nil, !isGranted else { return }
        // Join any pending update before invalidating its acknowledgement.
        try? await synchronize()
        guard !isGranted else { return }
        syncedRecord = nil
        try await synchronize()
    }
}
