import Foundation
import OSLog
import SwiftData

/// Read/write wrapper for the singleton `PendingPersonaJobEntity`. Used to
/// signal "an in-flight persona job exists" across app suspension and kill
/// so cold-launch recovery can re-attach the Firestore listener instead of
/// routing the user to a fresh onboarding flow.
@MainActor
final class PendingPersonaJobStore {
    struct Pending: Equatable {
        let kind: PersonaJobKind
        let inputSnapshot: PersonaInput.Snapshot?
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
        return Pending(kind: kind, inputSnapshot: snapshot, startedAt: entity.startedAt)
    }

    func markPending(_ kind: PersonaJobKind, inputSnapshot: PersonaInput.Snapshot?) throws {
        let snapshotData = try inputSnapshot.map { try JSONEncoder().encode($0) }
        if let entity = try fetchEntity() {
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
            context.insert(entity)
        }
        try context.save()
    }

    func clear() throws {
        guard let entity = try fetchEntity() else { return }
        context.delete(entity)
        try context.save()
    }

    private func fetchEntity() throws -> PendingPersonaJobEntity? {
        var descriptor = FetchDescriptor<PendingPersonaJobEntity>(
            predicate: #Predicate { $0.id == "main" }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}
