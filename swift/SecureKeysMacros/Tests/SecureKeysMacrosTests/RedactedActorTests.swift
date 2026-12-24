import SecureKeysMacros
import Testing

// Compiles only if the generated members are nonisolated and don't read isolated state
@Redacted
private actor Session {
    let userID = "demo-user"
    var retries = 0
    lazy var profile = "demo-profile"
    nonisolated(unsafe) var label = "demo-label"
    @Sensitive var token = "not-a-real-password"
}

@Redacted
public actor PublicSession {
    @Sensitive let token = "not-a-real-password"
}

@Suite struct RedactedActorTests {
    @Test func showsAPlaceholderForIsolatedState() {
        let session = Session()
        var dumped = ""
        dump(session, to: &dumped)

        #expect(String(describing: session) == "Session(userID: \"demo-user\", retries: <isolated>, profile: <isolated>, label: \"demo-label\", token: <redacted>)")
        #expect(dumped.contains("retries: \"<isolated>\""), "\(dumped)")
        #expect(!dumped.contains("not-a-real-password"), "\(dumped)")
    }

    @Test func redactsPublicActors() {
        #expect(String(describing: PublicSession()) == "PublicSession(token: <redacted>)")
    }
}
