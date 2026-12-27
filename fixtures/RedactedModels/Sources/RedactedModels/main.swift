import Foundation
import SecureKeysMacros

// Prints each model every way an app might log it. scripts/redaction-check checks that no
// sensitive value (each one contains "CANARY") appears, and that every other field does.
// The values are made up, so `secure-keys:ignore` keeps `validate scan` from reporting them.

let session = Session(userID: "user-42", deviceName: nil, accessToken: "access-CANARY-1", refreshToken: "refresh-CANARY-2", expiresAt: Date(timeIntervalSince1970: 0)) // secure-keys:ignore
let credentials = Credentials(username: "ada", password: "password-CANARY-3") // secure-keys:ignore
let push = PushRegistration(platform: "apns", deviceToken: "device-CANARY-4") // secure-keys:ignore
let profile = Profile(name: "Ada", email: "email-CANARY-5") // secure-keys:ignore
let payment = Billing.PaymentMethod(last4: "4242", cardToken: "card-CANARY-7") // secure-keys:ignore
let store = TokenStore(account: "ada@example.com", bootstrapToken: "bootstrap-CANARY-6") // secure-keys:ignore

print("print:", session)
print("interpolation: \(credentials)")
debugPrint("debugPrint:", push)
print("String(reflecting:):", String(reflecting: profile))
print("String(describing:):", String(describing: store))
print("public extension: \(payment)")
print("dump:")
dump(session)
dump(credentials)

// Not for secrets: the literal stays in this file. It keeps an internal host out of `strings`.
let host = #obfuscated("internal-api.example.net")
print("obfuscated host has \(host.count) characters")
