import Foundation
import UIKit

@MainActor
protocol PersonaCreationActivityTracking {
    func start(requestID: String, personaName: String, startedAt: Date) async -> Bool
    func finish(requestID: String, phase: PersonaCreationAttributes.Phase, headshot: UIImage?) async
}

struct NoopPersonaCreationActivity: PersonaCreationActivityTracking {
    func start(requestID: String, personaName: String, startedAt: Date) async -> Bool { false }
    func finish(requestID: String, phase: PersonaCreationAttributes.Phase, headshot: UIImage?) async {}
}
