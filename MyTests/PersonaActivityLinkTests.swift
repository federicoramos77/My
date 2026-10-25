import ActivityKit
import Foundation
import Testing
@testable import My

struct PersonaActivityLinkTests {
    @Test @MainActor func openingReadyLinkDismissesEndedActivity() async throws {
        let requestID = UUID().uuidString
        let activity = try Activity<PersonaCreationAttributes>.request(
            attributes: .init(requestID: requestID, personaName: "Tap verification", startedAt: .now),
            content: ActivityContent(state: .init(phase: .generating), staleDate: nil),
            pushType: nil
        )
        let tracker = PersonaCreationActivity()
        let url = try #require(PersonaActivityLink.readyURL(requestID: requestID))
        let otherRequestURL = try #require(PersonaActivityLink.readyURL(requestID: UUID().uuidString))
        await tracker.handleOpenURL(otherRequestURL)
        #expect(activity.activityState == .active)

        await activity.end(
            ActivityContent(state: .init(phase: .ready), staleDate: nil),
            dismissalPolicy: .after(.now.addingTimeInterval(900))
        )
        // Handle immediately: the app's content snapshot may still be generating.
        await tracker.handleOpenURL(url)
        await tracker.finish(requestID: requestID, phase: .ready, headshot: nil)
        for _ in 0..<50 where activity.activityState != .dismissed {
            try await Task.sleep(for: .milliseconds(100))
        }
        let finalState = activity.activityState
        await activity.end(nil, dismissalPolicy: .immediate)
        #expect(finalState == .dismissed)
    }

    @Test func readyLinkPreservesTheSpecificRequest() throws {
        let requestID = UUID().uuidString
        let url = try #require(PersonaActivityLink.readyURL(requestID: requestID))
        #expect(PersonaActivityLink.readyRequestID(from: url) == requestID)
    }

    @Test(arguments: [
        "https://ready?requestID=abc", "my-persona://generating?requestID=abc",
        "my-persona://ready", "my-persona://ready?requestID=",
        "my-persona://ready?requestID=abc&requestID=def",
        "my-persona://ready?requestID=abc%2Fdef", "my-persona://ready/extra?requestID=abc",
        "my-persona://user@ready?requestID=abc", "my-persona://ready?requestID=abc#extra",
    ])
    func unrelatedOrMalformedLinksAreIgnored(raw: String) throws {
        let url = try #require(URL(string: raw))
        #expect(PersonaActivityLink.readyRequestID(from: url) == nil)
    }

    @Test func oversizedRequestCannotMakeALink() {
        #expect(PersonaActivityLink.readyURL(requestID: String(repeating: "a", count: 81)) == nil)
    }
}
