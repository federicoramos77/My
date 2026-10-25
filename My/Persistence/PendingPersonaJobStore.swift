import Foundation
import OSLog
import SwiftData

/// Read/write wrapper for the singleton `PendingPersonaJobEntity`. Used to
/// signal "an in-flight persona job exists" across app suspension and kill
/// so cold-launch recovery can re-attach the Firestore listener instead of
/// routing the user to a fresh onboarding flow.
///
/// `@Observable` is purely so this can flow through SwiftUI's
/// `@Environment(...self)` injection alongside the other repos — there is
/// no observed state on this class.
@Observable
@MainActor
final class PendingPersonaJobStore {
    struct Pending: Equatable {
        let kind: PersonaJobKind
        let inputSnapshot: PersonaInput.Snapshot?
        let requestID: String?
        let startedAt: Date
    }

    let container: ModelContainer

    init(container: ModelContainer) {
        self.container = container
    }

    private var context: ModelContext { container.mainContext }
    private static let singletonId = "main"

    func current() throws -> Pending? {
        guard let entity = try fetchEntity() else { return nil }
        guard let kind = PersonaJobKind(rawValue: entity.kindRaw) else {
            context.delete(entity)
            try context.save()
            return nil
        }
        let snapshot = entity.inputSnapshotData.flatMap {
            try? JSONDecoder().decode(PersonaInput.Snapshot.self, from: $0)
        }
        return Pending(kind: kind, inputSnapshot: snapshot, requestID: entity.requestID, startedAt: entity.startedAt)
    }

    func markPending(_ kind: PersonaJobKind, inputSnapshot: PersonaInput.Snapshot?, requestID: String? = nil) throws {
        let snapshotData = try inputSnapshot.map { try JSONEncoder().encode($0) }
        if let entity = try fetchEntity() {
            entity.requestID = requestID
            entity.kindRaw = kind.rawValue
            entity.inputSnapshotData = snapshotData
            entity.startedAt = .now
        } else {
            let entity = PendingPersonaJobEntity(
                id: Self.singletonId,
                kindRaw: kind.rawValue,
                inputSnapshotData: snapshotData,
                startedAt: .now
            )
            entity.requestID = requestID
            context.insert(entity)
        }
        try context.save()
    }

    func clear() throws {
        guard let entity = try fetchEntity() else { return }
        context.delete(entity)
        try context.save()
    }

    /// Mirrors the `resetForDelete()` shape used by `PersonaRepository`,
    /// `MemoryRepository`, etc. — swallow + log so callers in the
    /// "Delete data" flow don't have to deal with throws-on-cleanup.
    func resetForDelete() {
        do {
            try clear()
        } catch {
            Log.persona.error("PendingPersonaJobStore clear failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func fetchEntity() throws -> PendingPersonaJobEntity? {
        var descriptor = FetchDescriptor<PendingPersonaJobEntity>(
            predicate: #Predicate { $0.id == "main" }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}
