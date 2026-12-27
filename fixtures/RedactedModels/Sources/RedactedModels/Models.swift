import Foundation
import SecureKeysMacros

// Values the app receives at runtime (tokens, passwords), as opposed to the build-time secrets
// secure-keys generates. Each @Sensitive property prints as <redacted>: in print, dump,
// debugPrint, string interpolation, String(describing:) and String(reflecting:).

/// A signed-in session: the user ID is fine in a log, the tokens aren't. An optional property
/// compiles without a warning ("implicitly coerced from 'String?' to 'Any'")
@Redacted
struct Session {
    let userID: String
    let deviceName: String?
    @Sensitive let accessToken: String
    @Sensitive var refreshToken: String
    let expiresAt: Date
}

/// A class, with the attribute written with its module's name
@Redacted
final class Credentials {
    let username: String
    @SecureKeysMacros.Sensitive let password: String

    init(username: String, password: String) {
        self.username = username
        self.password = password
    }
}

/// The escaped spelling is found too
@Redacted
struct PushRegistration {
    let platform: String
    @`Sensitive` let deviceToken: String
}

/// A struct with a lazy property, which shows as <lazy> because reading it would change the struct
@Redacted
struct Profile {
    let name: String
    @Sensitive let email: String
    lazy var initials: String = String(name.prefix(1))
}

/// An actor: a var shows as <isolated>, since reading it needs await
@Redacted
actor TokenStore {
    let account: String
    @Sensitive let bootstrapToken: String
    var lastRefresh: Date?

    init(account: String, bootstrapToken: String) {
        self.account = account
        self.bootstrapToken = bootstrapToken
    }
}

/// A namespace for an SDK's public types: a type in a public extension is public too, so its
/// description must be
public enum Billing {}

public extension Billing {
    @Redacted
    struct PaymentMethod {
        public let last4: String
        @Sensitive public let cardToken: String

        public init(last4: String, cardToken: String) {
            self.last4 = last4
            self.cardToken = cardToken
        }
    }
}
