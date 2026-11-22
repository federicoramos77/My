import Foundation
import Testing
@testable import My

@MainActor
struct ChatViewModelQuotaTests {
    private static func makeHarness(
        ledger: ChatQuotaLedger
    ) -> (vm: ChatViewModel, chatRepo: ChatRepository) {
        let h = makeTurnHarness()
        let vm = ChatViewModel(
            chat: h.chat,
            persona: h.persona,
            auth: AuthService.preview(),
            turns: h.coordinator,
            quotaLedger: ledger
        )
        return (vm, h.chat)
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
