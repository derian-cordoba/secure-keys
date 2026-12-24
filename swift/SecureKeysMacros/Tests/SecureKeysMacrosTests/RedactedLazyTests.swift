import SecureKeysMacros
import Testing

// Compiles only if the generated getters don't read the lazy property: that would mutate the struct
@Redacted
private struct LazyStruct {
    let userID = "demo-user"
    lazy var profile: String = "demo-profile"
    @Sensitive lazy var token: String = "not-a-real-password"
}

@Redacted
private final class LazyClass {
    lazy var profile: String = "demo-profile"
    @Sensitive let token = "not-a-real-password"
}

@Suite struct RedactedLazyTests {
    @Test func showsAPlaceholderInStructs() {
        let value = LazyStruct()
        var dumped = ""
        dump(value, to: &dumped)

        #expect(String(describing: value) == "LazyStruct(userID: \"demo-user\", profile: <lazy>, token: <redacted>)")
        #expect(dumped.contains("profile: \"<lazy>\""), "\(dumped)")
        #expect(!dumped.contains("not-a-real-password"), "\(dumped)")
    }

    @Test func readsTheValueInClasses() {
        #expect(String(describing: LazyClass()) == "LazyClass(profile: \"demo-profile\", token: <redacted>)")
    }
}
