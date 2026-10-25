import Foundation
import SwiftData
import Testing
@testable import My

@MainActor
struct PendingPersonaJobStoreTests {
    private static func makeStore() -> PendingPersonaJobStore {
        PendingPersonaJobStore(container: ChatStore.makeInMemoryContainer())
    }

    private static func sampleSnapshot() -> PersonaInput.Snapshot {
        PersonaInput.Snapshot(
            displayName: "Mira",
            relationship: .friend,
            age: 28,
            gender: .woman,
            personalityTraits: ["warm", "curious"],
            interests: ["coffee", "reading"],
            textingStyle: .casual,
            textingFrequency: .medium,
            appearancePrompt: "warm smile, brown hair, candid",
            notes: "huge Real Madrid fan"
        )
    }

    @Test func storesAndReadsCreateJob() throws {
        let store = Self.makeStore()
        let snapshot = Self.sampleSnapshot()
        try store.markPending(.create, inputSnapshot: snapshot, requestID: "create-123")

        let pending = try store.current()
        #expect(pending != nil)
        #expect(pending?.kind == .create)
        #expect(pending?.inputSnapshot == snapshot)
        #expect(pending?.requestID == "create-123")
    }

    @Test func storesAndReadsRegenerateJobWithoutSnapshot() throws {
        let store = Self.makeStore()
        try store.markPending(.regenerateImages, inputSnapshot: nil)

        let pending = try store.current()
        #expect(pending != nil)
        #expect(pending?.kind == .regenerateImages)
        #expect(pending?.inputSnapshot == nil)
    }

    @Test func clearRemovesRow() throws {
        let store = Self.makeStore()
        try store.markPending(.create, inputSnapshot: Self.sampleSnapshot())
        try store.clear()
        #expect(try store.current() == nil)
    }

    @Test func markPendingOverwritesPriorRow() throws {
        let store = Self.makeStore()
        try store.markPending(.create, inputSnapshot: Self.sampleSnapshot())
        try store.markPending(.regenerateImages, inputSnapshot: nil)

        let pending = try store.current()
        #expect(pending?.kind == .regenerateImages)
        #expect(pending?.inputSnapshot == nil)
    }
}
