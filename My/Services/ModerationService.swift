import Foundation
import PersonalFirebase

enum ModerationError: Error {
    case flagged(categories: [String])
    case network
}

protocol ModerationChecking: AnyObject {
    @MainActor func check(_ text: String) async throws
}

@Observable
@MainActor
final class ModerationService: ModerationChecking {
    func check(_ text: String) async throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try await AIConsentStore.shared.requirePermission()

        let response: ModerateResponse
        do {
            // No identity lookup or retry can intervene between permission
            // checking and sending the text. Auth is established at app startup.
            let callable = Functions.functions().httpsCallable("moderate")
            callable.timeoutInterval = 30
            let result = try await callable.call(["text": trimmed])
            let data = try JSONSerialization.data(withJSONObject: result.data)
            response = try JSONDecoder().decode(ModerateResponse.self, from: data)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ModerationError.network
        }
        if response.flagged {
            throw ModerationError.flagged(categories: response.categories)
        }
    }
}

private struct ModerateResponse: Decodable {
    let flagged: Bool
    let categories: [String]
}
