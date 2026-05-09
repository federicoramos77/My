import Foundation
import OSLog
import StoreKit
import PersonalFirebase

@MainActor
protocol EntitlementRecording {
    func record(active: Bool, productId: String?, expiresAt: Date?) async throws
}

@Observable
@MainActor
final class EntitlementMirror {
    private let recorder: any EntitlementRecording
    private var lastSent: Snapshot?

    private struct Snapshot: Equatable {
        let active: Bool
        let productId: String?
        let expiresAt: Date?
    }

    init(recorder: any EntitlementRecording) {
        self.recorder = recorder
    }

    func handleChange(active: Bool, productId: String?, expiresAt: Date?) async {
        let snapshot = Snapshot(active: active, productId: productId, expiresAt: expiresAt)
        if lastSent == snapshot { return }
        do {
            try await recorder.record(active: active, productId: productId, expiresAt: expiresAt)
            lastSent = snapshot
        } catch {
            Log.app.error("EntitlementMirror.record failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

@MainActor
struct CallableEntitlementRecorder: EntitlementRecording {
    enum CallableError: Error { case rejected }

    func record(active: Bool, productId: String?, expiresAt: Date?) async throws {
        let context = RecordEntitlementContext(
            active: active,
            productId: productId,
            expiresAtMs: expiresAt.map { $0.timeIntervalSince1970 * 1000 }
        )
        let api = OpenAI<RecordEntitlementResponse>(functionName: "recordEntitlement")
        guard let response = await api.request(context: context, maxRetries: 3) else {
            throw CallableError.rejected
        }
        guard response.ok else { throw CallableError.rejected }
    }
}

private struct RecordEntitlementContext: RequestContext {
    let active: Bool
    let productId: String?
    let expiresAtMs: Double?

    var dictionary: [String: any Sendable] {
        var dict: [String: any Sendable] = ["active": active]
        if let productId { dict["productId"] = productId }
        if let expiresAtMs { dict["expiresAtMs"] = expiresAtMs }
        return dict
    }
}

private struct RecordEntitlementResponse: DecodableResponse {
    let ok: Bool
}
