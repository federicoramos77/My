import PersonalFirebase
import Testing
@testable import My

@MainActor
struct AuthServiceTests {
    @Test func startupRestoresExistingIdentityWithoutCreatingAnotherAccount() async {
        let provider = StubAuthProvider(existingUID: "existing-user")
        let service = AuthService(manager: IdentityManager(auth: provider))

        #expect(service.currentUid == nil)
        await service.signIn()

        #expect(service.currentUid == "existing-user")
        #expect(await provider.signInCount == 0)
    }

    @Test func identityResolvedByAnotherServiceUpdatesRouting() async throws {
        let provider = StubAuthProvider(existingUID: nil)
        let identity = IdentityManager(auth: provider)
        let service = AuthService(manager: identity)

        // A callable can resolve the shared identity before the startup task.
        try await identity.ensureSignedIn()
        await service.signIn()

        #expect(service.currentUid == "new-user")
        #expect(await provider.signInCount == 1)
    }
}

private actor StubAuthProvider: AuthProviding {
    let currentUID: String?
    private(set) var signInCount = 0

    init(existingUID: String?) {
        currentUID = existingUID
    }

    func signInAnonymously() async throws -> String {
        signInCount += 1
        return "new-user"
    }
}
