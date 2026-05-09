import Foundation
import Testing
import SwiftUI
@testable import My

@MainActor
struct RequiresPremiumModifierTests {
    @Test func gateBranchesOnSubscriptionState() {
        // The modifier delegates display to a private internal view; here we
        // verify the branching helper that decides which side to render.
        #expect(RequiresPremiumModifier.shouldShowPaywall(isSubscribed: false) == true)
        #expect(RequiresPremiumModifier.shouldShowPaywall(isSubscribed: true) == false)
    }
}
