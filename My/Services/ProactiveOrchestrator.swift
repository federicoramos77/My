import Foundation
import OSLog
import PersonalFirebase

/// Coordinates the silent-push wake-up flow and the device → server time-
/// zone sync that feeds the scheduler's local-hour curve.
///
/// When APNs delivers a `kind == "proactive"` payload, `AppDelegate` routes
/// to `handleSilentPush(pingId:)`. This type:
///
/// 1. Snapshots persona / recent chat history / enabled memories on-device.
/// 2. Calls the `proactiveMessage` cloud function with that bundle.
/// 3. If the server returns bubbles (i.e. the ping was the orchestrator's
///    to claim), persists them via `ChatRepository.receiveProactiveReply`.
///
/// Privacy posture: the bundle is wire-only. The server function never
/// writes any of it to Firestore — same pattern as the chat callable.
///
/// Phase 1: no local notification posted yet (Phase 2 wires that). Phase 1
/// also doesn't post-process the `imageHint` field (Phase 3 wires that).
@Observable
@MainActor
final class ProactiveOrchestrator {
    /// Match the function's onCall timeoutSeconds (60s) but stay well
    /// inside the iOS silent-push 30s budget. Anything that takes longer
    /// is dropped on the floor — the next tick re-evaluates.
    private static let callableTimeout: TimeInterval = 25

    private let chat: ChatRepository
    private let memories: MemoryRepository
    private let personaSelfFacts: PersonaSelfFactRepository
    private let bundler: ProactiveContextBundler
    private let personaSource: () -> Persona?

    init(
        chat: ChatRepository,
        memories: MemoryRepository,
        personaSelfFacts: PersonaSelfFactRepository,
        bundler: ProactiveContextBundler = .init(),
        personaSource: @escaping () -> Persona?
    ) {
        self.chat = chat
        self.memories = memories
        self.personaSelfFacts = personaSelfFacts
        self.bundler = bundler
        self.personaSource = personaSource
    }

    /// Invoked by `AppDelegate.application(_:didReceiveRemoteNotification:fetchCompletionHandler:)`
    /// when a silent push with `kind == "proactive"` arrives. Returns when
    /// the work is done or has been definitively dropped (so the caller can
    /// invoke iOS's fetchCompletionHandler).
    func handleSilentPush(pingId: String) async {
        guard let persona = personaSource() else {
            Log.proactive.warning("Drop silent push: no persona loaded yet (ping=\(pingId, privacy: .public)).")
            return
        }

        let bundle = bundler.buildBundle(
            persona: persona,
            history: chat.messages,
            memoryTexts: memories.enabledTexts(for: persona.id),
            personaSelfFactTexts: personaSelfFacts.enabledTexts(for: persona.id)
        )

        var callable: Callable<ProactiveMessageRequest, ProactiveMessageResponse> =
            Functions.functions().httpsCallable(
                "proactiveMessage",
                requestAs: ProactiveMessageRequest.self,
                responseAs: ProactiveMessageResponse.self
            )
        callable.timeoutInterval = Self.callableTimeout

        let request = ProactiveMessageRequest(pingId: pingId, context: bundle)
        let response: ProactiveMessageResponse
        do {
            response = try await callable(request)
        } catch {
            Log.proactive.error("proactiveMessage failed for ping=\(pingId, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return
        }

        if response.alreadyClaimed {
            Log.proactive.info("Ping=\(pingId, privacy: .public) was already claimed; skipping.")
            return
        }

        chat.receiveProactiveReply(
            pingId: pingId,
            bubbles: response.bubbles,
            imageHint: response.imageHint
        )

        Log.proactive.info("Delivered \(response.bubbles.count, privacy: .public) bubble(s) for archetype=\(response.archetype ?? "unknown", privacy: .public).")
    }

    /// Fire-and-forget: ensures the server has the current device IANA time
    /// zone stamped on the persona doc so the proactive scheduler projects
    /// the local-hour curve correctly. Called from `scenePhase == .active`.
    /// De-duped via UserDefaults so the typical no-op transition is free.
    func syncTimeZoneIfNeeded() async {
        let current = TimeZone.current.identifier
        let storeKey = Self.lastSentTimeZoneKey
        let lastSent = UserDefaults.standard.string(forKey: storeKey)
        guard current != lastSent else { return }

        let api = OpenAI<SetUserTimeZoneResponse>(functionName: "setUserTimeZone")
        let context = SetUserTimeZoneContext(timeZone: current)
        guard let response = await api.request(context: context, maxRetries: 1),
              response.ok else {
            Log.proactive.warning("setUserTimeZone failed (tz=\(current, privacy: .public)).")
            return
        }
        UserDefaults.standard.set(current, forKey: storeKey)
        Log.proactive.info("Synced timezone=\(current, privacy: .public) to server.")
    }

    private static let lastSentTimeZoneKey = "proactive.lastSentTimeZone"
}

// MARK: - PersonalFirebase glue

extension SetUserTimeZoneResponse: DecodableResponse {}

private struct SetUserTimeZoneContext: RequestContext {
    let timeZone: String

    var dictionary: [String: any Sendable] {
        ["timeZone": timeZone]
    }
}
