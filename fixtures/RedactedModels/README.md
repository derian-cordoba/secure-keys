# RedactedModels

The optional `SecureKeysMacros` package (in [`swift/SecureKeysMacros`](../../swift/SecureKeysMacros)), used on the kind of values an app receives at runtime: sessions, passwords, push tokens. The secrets secure-keys generates at build time are covered by `source --redacted` instead.

- `@Redacted` on a struct, class or actor generates `description`, `debugDescription` and `customMirror`.
- Each property marked `@Sensitive` shows as `<redacted>`.
- `#obfuscated("…")` keeps a string literal, such as an internal host, out of the binary's `strings`.

```swift
@Redacted
struct Session {
    let userID: String
    @Sensitive let accessToken: String
    @Sensitive var refreshToken: String
    let expiresAt: Date
}

print(session)
// Session(userID: "user-42", accessToken: <redacted>, refreshToken: <redacted>, expiresAt: 1970-01-01 00:00:00 +0000)
```

## Run it

You need a Mac with Swift 6. The Command Line Tools are enough, and secure-keys isn't needed. The first build downloads swift-syntax and takes a few minutes.

```bash
make redaction-check
```

The script builds the package in release mode, with warnings as errors for its own target (as apps that treat warnings as errors do), runs it, and checks the output. Every sensitive value contains `CANARY`, so the check is simply that `CANARY` never appears, while every other field does:

```text
Sensitive values, every way an app might log them
  ✓ no sensitive value in print, interpolation, debugPrint, String(describing:), String(reflecting:) or dump
  ✓ a struct keeps its other fields, an optional one too
      Session(userID: "user-42", deviceName: nil, accessToken: <redacted>, refreshToken: <redacted>, expiresAt: 1970-01-01 00:00:00 +0000)
  ✓ a class, with @SecureKeysMacros.Sensitive
      Credentials(username: "ada", password: <redacted>)
  ✓ the escaped spelling, @`Sensitive`
      PushRegistration(platform: "apns", deviceToken: <redacted>)
  ✓ a lazy var shows as <lazy>
      Profile(name: "Ada", email: <redacted>, initials: <lazy>)
  ✓ an actor's var shows as <isolated>
      TokenStore(account: "ada@example.com", bootstrapToken: <redacted>, lastRefresh: <isolated>)
  ✓ a type in a public extension
      public extension: Billing.PaymentMethod(last4: "4242", cardToken: <redacted>)
  ✓ dump shows the placeholder too
      - password: "<redacted>"

#obfuscated
  ✓ the host isn't in the binary's strings
  ✓ the app reads it back
      obfuscated host has 24 characters

No sensitive value left the models.
```

`make run` only prints the models.

## What each model shows

| Model | Kind | What it shows |
|---|---|---|
| `Session` | struct | The usual case: the tokens are hidden, the user ID and expiry date aren't. The optional `deviceName` compiles without a warning (#105) |
| `Credentials` | class | `@SecureKeysMacros.Sensitive`, written with its module's name. Before 3.6.0 this spelling wasn't recognized, and the password was printed ([GHSA-g72j-j7p9-62g8](https://github.com/derian-cordoba/secure-keys/security/advisories/GHSA-g72j-j7p9-62g8)) |
| `PushRegistration` | struct | ``@`Sensitive` ``, the escaped spelling, which is recognized too |
| `Profile` | struct | A `lazy var` shows as `<lazy>`, because reading it would change the struct |
| `Billing.PaymentMethod` | struct in a `public extension` | Public because of its extension, so the generated `description` is public too (#104) |
| `TokenStore` | actor | A `var` shows as `<isolated>`, because reading it needs `await`. A `let` must be `Sendable` or `@Sensitive` |

`@Redacted` doesn't change `Codable`, so leave sensitive properties out of encoding yourself. `#obfuscated` isn't for secrets: the literal stays in your source code and in git.

## Use it in your app

Add the package with **File → Add Package Dependencies → Add Local…**, choosing `swift/SecureKeysMacros` in your copy of this repository. Or add it as a path dependency, as `Package.swift` does here. Then `import SecureKeysMacros`.

## Files

```text
RedactedModels/
├── Package.swift                 depends on ../../swift/SecureKeysMacros
├── Sources/RedactedModels/
│   ├── Models.swift              the six models
│   └── main.swift                prints each one every way an app might log it
├── Makefile
└── scripts/redaction-check
```
