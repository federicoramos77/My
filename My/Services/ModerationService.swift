import Foundation
import PersonalFirebase

enum ModerationError: Error {
    case flagged(categories: [String])
    case network
}

@Observable
@MainActor
final class ModerationService {
    func check(_ text: String) async throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let api = OpenAI<ModerateResponse>(functionName: "moderate")
        guard let response = await api.request(
            context: ModerateContext(text: trimmed),
            maxRetries: 2
        ) else {
            throw ModerationError.network
        }
        if response.flagged {
            throw ModerationError.flagged(categories: response.categories)
        }
    }
}

private struct ModerateContext: RequestContext {
    let text: String
    var dictionary: [String: any Sendable] { ["text": text] }
}

private struct ModerateResponse: DecodableResponse {
    let flagged: Bool
    let categories: [String]
}
