import Foundation
import Testing
import SwiftData
@testable import My

@MainActor
struct ChatViewModelQuotaTests {
    /// Constructs a ChatViewModel wired to in-memory SwiftData and a fixed
    /// quota ledger, returning both the VM and the underlying ChatRepository
    /// so tests can seed messages directly.
    private static func makeHarness(
        ledger: ChatQuotaLedger
    ) -> (vm: ChatViewModel, chatRepo: ChatRepository) {
        let container = ChatStore.makeInMemoryContainer()
        let chatStore = ChatStore(container: container)
        let memStore = MemoryStore(container: container)
        let selfStore = PersonaSelfFactStore(container: container)
        let memories = MemoryRepository(store: memStore)
        let personaSelfFacts = PersonaSelfFactRepository(store: selfStore)
        let chatRepo = ChatRepository(
            store: chatStore,
            streamer: MockChatStreamer(),
            memories: memories,
            personaSelfFacts: personaSelfFacts
        )
        let personaStore = PersonaStore(container: container)
        let personaRepo = PersonaRepository(store: personaStore)
        let auth = AuthService.preview()
        let moderation = ModerationService()
        let vm = ChatViewModel(
            chat: chatRepo,
            persona: personaRepo,
            auth: auth,
            memories: memories,
            personaSelfFacts: personaSelfFacts,
            moderation: moderation,
            quotaLedger: ledger
        )
        return (vm, chatRepo)
    }

    @Test func carriedCountCountsTowardFreeQuota() {
        let ledger = InMemoryChatQuotaLedger()
        ledger.carry(ChatViewModel.freeMessageQuota - 2)

        let (vm, chatRepo) = Self.makeHarness(ledger: ledger)

        // Seed 2 user messages directly into the chat repo (no backend call).
        let now = Date()
        chatRepo.append(ChatMessage(
            id: "msg-1",
            role: .user,
            text: "hello",
            createdAt: now,
            clientCreatedAt: now,
            status: .sent,
            meta: nil
        ))
        #expect(vm.userMessageCount == ChatViewModel.freeMessageQuota - 1)
        #expect(!vm.isOverFreeQuota)
        chatRepo.append(ChatMessage(
            id: "msg-2",
            role: .user,
            text: "world",
            createdAt: now,
            clientCreatedAt: now,
            status: .sent,
            meta: nil
        ))

        #expect(vm.userMessageCount == ChatViewModel.freeMessageQuota)
        #expect(vm.isOverFreeQuota == true)
    }
}
