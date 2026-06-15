import Foundation
import PersonalFirebase

enum FirstRunPresetFetcher {
    /// Fetch the public-read preset catalog. Skips any malformed docs rather
    /// than failing the whole load.
    static func fetch() async throws -> [PresetPersona] {
        let snapshot = try await Firestore.firestore()
            .collection("presetPersonas")
            .order(by: "order")
            .getDocuments()
        return snapshot.documents.compactMap { doc in
            PresetPersona(presetId: doc.documentID, data: doc.data())
        }
    }
}
