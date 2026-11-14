import Foundation
import OSLog
import PersonalFirebase

/// Coordinates the device-side half of the proactive flow:
///
/// 1. On app background, snapshots persona + recent chat history + enabled
///    memories and uploads them via `setProactiveContext` so the cron has
///    fresh context to generate from when it next fires.
/// 2. On app foreground, syncs the device IANA time zone to the persona
///    doc so the scheduler's local-hour curve stays accurate.
///
/// The cron itself does generation + alert push + writes the response doc
/// at `users/{uid}/proactiveResponses/{pingId}`. `ProactiveResponseRepository`
/// listens to that collection and routes each new doc into the local chat
/// surface, then deletes the server-side doc.
@Observable
@MainActor
final class ProactiveOrchestrator {
    private let identity: IdentityManager
    private let chat: ChatRepository
    private let memories: MemoryRepository
    private let personaSelfFacts: PersonaSelfFactRepository
    private let bundler: ProactiveContextBundler
    private let personaSource: () -> Persona?
    private var isUploadingContext = false
    private var needsContextUpload = false

    init(
        chat: ChatRepository,
        memories: MemoryRepository,
        personaSelfFacts: PersonaSelfFactRepository,
        bundler: ProactiveContextBundler = .init(),
        identity: IdentityManager? = nil,
        personaSource: @escaping () -> Persona?
    ) {
        self.identity = identity ?? IdentityManager()
        self.chat = chat
        self.memories = memories
        self.personaSelfFacts = personaSelfFacts
        self.bundler = bundler
        self.personaSource = personaSource
    }

    /// Uploads the latest conversational context so the proactive scheduler
    /// has something to generate from when it fires next. Called from
    /// `scenePhase` → `.background` in `MyApp` — the last reliable moment
    /// before iOS may suspend us. The bundle is persisted at
    /// `users/{uid}/proactiveContext/main` with a server-side TTL (~30h).
    /// Each call overwrites the doc; misses on rapid backgrounding are
    /// harmless because only the freshest snapshot matters.
    func uploadContextSnapshot() async {
        // Settings edits and backgrounding can overlap. Finish the current
        // upload before sending the latest choice so an older request cannot
        // overwrite a newer frequency on the server.
        needsContextUpload = true
        guard !isUploadingContext else { return }
        isUploadingContext = true
        defer { isUploadingContext = false }
        while needsContextUpload {
            needsContextUpload = false
            await uploadCurrentContextSnapshot()
        }
    }

    private func uploadCurrentContextSnapshot() async {
        guard AIConsentStore.shared.isGranted else { return }
        guard let persona = personaSource() else {
            Log.proactive.info("Skip context upload: no persona loaded yet.")
            return
        }

        let bundle = bundler.buildBundle(
            persona: persona,
            history: chat.messages,
            memoryTexts: memories.enabledTexts(for: persona.id),
            personaSelfFactTexts: personaSelfFacts.enabledTexts(for: persona.id)
        )

        let callable: Callable<ProactiveContextBundle, SetProactiveContextResponse> =
            Functions.functions().httpsCallable(
                "setProactiveContext",
                requestAs: ProactiveContextBundle.self,
                responseAs: SetProactiveContextResponse.self
            )

        do {
            try await AIConsentStore.shared.requirePermission()
            let response = try await callable(bundle)
            if response.ok {
                Log.proactive.info("Uploaded context snapshot (history=\(bundle.history.count, privacy: .public)).")
            } else {
                Log.proactive.warning("setProactiveContext returned ok=false.")
            }
        } catch {
            Log.proactive.warning("setProactiveContext failed: \(error.localizedDescription, privacy: .public)")
        }
        // Withdrawal is enforced locally. Clear a late upload through the
        // metadata endpoint without adding consent checks to existing functions.
        try? await AIConsentStore.shared.synchronizeAfterContextUpload()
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
        do {
            let response = try await api.request(context: context, identity: identity, maxRetries: 1)
            guard response.ok else {
                Log.proactive.warning("setUserTimeZone returned ok=false.")
                return
            }
        } catch {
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
