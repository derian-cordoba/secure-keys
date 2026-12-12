# Swift safety utilities: plan

Goal: help app code avoid leaking secrets (printing, logging, interpolating, serializing). We also want to know where Swift macros help and where they don't.

## Implementation status

API decision: **option A** (opt-in `--redacted`).

| Phase | Status |
|---|---|
| 1. `Secret` type and guards | Done:<br>- `secure-keys source --redacted` generates `SecureKeys.Secret`, the key-path helpers returning it, and deprecated guards for `print`, `debugPrint`, `DefaultStringInterpolation` and `OSLogInterpolation`.<br>- `source install --redacted` / `--strict`; `--strict` adds `-Werror DeprecatedDeclaration` to `OTHER_SWIFT_FLAGS`.<br>- Tests: `spec/generation/redaction_spec.rb`, plus a strict build of the fixture in `script/test-xcode` that must fail when a secret is interpolated. |
| 2. Lint | Done as **`secure-keys validate lint`** (next to `validate scan`, instead of a top-level `lint`). `SinkRule` and the existing `LineRule` run on `.swift`/`.m`/`.mm` files. |
| 3. Macros | Done in `swift/SecureKeysMacros`:<br>- `@Redacted` / `@Sensitive` and `#obfuscated`.<br>- Tests use Swift Testing with `SwiftSyntaxMacrosGenericTestSupport`, so they also run without XCTest (Command Line Tools).<br>- CI runs `swift test --package-path swift/SecureKeysMacros`.<br>- **Dropped from scope:** `#secretsSelfCheck` (the package cannot see the generated type) and the `Codable` part of `@Redacted` (excluding stored properties breaks synthesized `Decodable` unless they have defaults). |
| 4. 3.0 default | Pending (breaking); 2.0.0 shipped without it |

## TL;DR

- **A macro cannot stop `print(key(for: \.apiKey))`.** A macro only sees the code it is attached to or called with. It cannot inspect other call sites in the app. Whole-program rules come from the **type system** and the **compiler**.
- **What works, as measured on Swift 6.4 (see [Experiments](#experiments)):**
  - a `Secret` wrapper type whose `description`, `debugDescription` and `Mirror` are redacted
  - `deprecated` overloads that catch `"\(secret)"`, `Logger().info("\(secret)")` and `print(secret)` at compile time
  - with `-Werror DeprecatedDeclaration` (SE-0443, Swift 6.1), those catches become build errors
- **`unavailable` overloads do not work.** The type checker skips them and silently picks the generic `print(Any...)` or interpolation overload.
- **Macros are worth adding for opt-in utilities on the user's own code:**
  - `@Redacted` for app types that hold tokens
  - `#obfuscated("…")` for non-secret but sensitive literals
- **Macros need a Swift package.** They can't live in the generated file, because a macro has to be built as a SwiftSyntax compiler plugin. They belong in phase 3, after the type-level work.

## 1. What each mechanism can enforce

| Mechanism | Sees | Can block `print(secret)` app-wide | Cost |
|---|---|---|---|
| `Secret` type with redacted description and mirror | every use of the value | Redacts at runtime: `print`, `dump`, `debugPrint`, arrays, `String(describing:)` | None; lives in the generated file |
| `deprecated` overloads (`print`, `DefaultStringInterpolation`, `OSLogInterpolation`) | every call site, through overload resolution | Warns at compile time; fails the build with `-Werror DeprecatedDeclaration` | None; lives in the generated file |
| `unavailable` overloads | — | **No**: the solver skips unavailable overloads | — |
| Swift macro | only its own argument or attached declaration | **No** | SwiftPM package, SwiftSyntax build, Xcode "Trust & Enable" prompt, `-skipMacroValidation` in CI |
| Source scan (`secure-keys lint`, or a SwiftLint custom rule) | text of the whole project | Partly: regex rules such as `print(key(` and `NSLog(…key(` | Gem command or lint config; can produce false positives |

## 2. Proposed design

### 2.1 `Secret` type (generated file)

```swift
public struct Secret: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable, Sendable {
    private let open: @Sendable () -> String
    public var description: String { "<redacted>" }
    public var debugDescription: String { "<redacted>" }
    public var customMirror: Mirror { Mirror(self, children: [:]) }

    /// The one explicit place where the plaintext leaves the wrapper.
    public func reveal() -> String { open() }
    public func withValue<R>(_ body: (String) throws -> R) rethrows -> R { try body(open()) }
}
```

- **Deliberately missing:** `Codable`, `Equatable`/`Hashable` (a comparison would leak information), and `ExpressibleByStringLiteral`.
- **Decrypts on demand:** `open` runs only when the value is read, so plaintext exists only for the duration of `reveal()`/`withValue`.
- **Swift `String` can't be wiped from memory.** We don't claim that it can.

### 2.2 Compile-time guards (generated file)

```swift
extension DefaultStringInterpolation {
    @available(*, deprecated, message: "Secrets must not be interpolated; call reveal() where the value is consumed")
    public mutating func appendInterpolation(_ secret: Secret) { appendLiteral("<redacted>") }
}
extension OSLogInterpolation {          // Logger / os_log
    @available(*, deprecated, message: "Secrets must not be logged")
    public mutating func appendInterpolation(_ secret: Secret) { appendInterpolation("<redacted>") }
}
@available(*, deprecated, message: "Secrets must not be printed")
public func print(_ secret: Secret, separator: String = " ", terminator: String = "\n") { Swift.print("<redacted>") }
```

- Each guard still redacts at runtime, so code that ignores the warning stays safe.
- **Not caught at compile time:** a mixed `print("a", secret)`. It only gets the runtime redaction.

### 2.3 API shape — **decision needed**

Protection only holds while app code holds a `Secret`, not a `String`. `key(for:)` returns `String` today, so `print(key(for: \.x))` can't be caught. Options:

| Option | Call site | Breaks |
|---|---|---|
| **A. Opt-in (recommended for 1.x)**: `secure-keys source --redacted` makes `SecureKeys.x` and `key(for:)` return `Secret` | `key(for: \.apiKey).reveal()` | Only projects that pass the flag |
| B. Additive: keep `key(for:) -> String`, add `secret(for:) -> Secret` | `secret(for: \.apiKey)` | Nothing, but the unsafe path stays the default |
| C. Default in 3.0, together with removing the XCFramework | `key(for: \.apiKey).reveal()` | Every call site, once |

### 2.4 Build setting (installer)

- **New flag:** `secure-keys source install --strict` adds `-Werror DeprecatedDeclaration` to `OTHER_SWIFT_FLAGS` (Swift 6.1+).
- **Opt-in because:** the flag turns *every* deprecation in the target into an error, and Swift has no per-message diagnostic groups.

## 3. Macro utilities (separate package)

All of these ship in a SwiftPM package, `SecureKeysMacros`, that holds no secrets: a macro target plus a small runtime library. Adding it is the user's choice, and the generated file does not depend on it.

| Macro | Kind | What it does | Notes |
|---|---|---|---|
| `@Redacted` | member + extension | On a user's type, generates `description`, `debugDescription` and `customMirror` that hide the properties marked `@Sensitive` (or every `String`/`Secret` property). It also adds a `Codable` conformance that leaves those properties out | For app models such as `Session { accessToken }` that hold *runtime* tokens, not build-time keys |
| `#obfuscated("https://internal.example")` | freestanding expression | Encrypts a string literal at compile time into shares plus ciphertext, using the same scheme as the generated file. Returns `String` (or `Secret`) | Keeps the literal out of `strings`. **Not for secrets:** the literal stays in the repo |
| `#secretsSelfCheck` | freestanding declaration | Emits a debug-only check that every `SecureKeys` property decrypts. Expands to nothing in Release | Catches a stale generated file early |

**Ruled out:**
- `#secureKey("apiKey")` that fetches the value. Macros run sandboxed, with no Keychain, ENV or network. This was already rejected in `ios-artifact-alternatives.md`, option E.
- A "no print" lint macro. A macro has no whole-program view.

**Costs to document:**
- SwiftSyntax build time (newer toolchains can use prebuilt swift-syntax)
- the Xcode macro trust prompt
- `-skipMacroValidation` / `defaults write com.apple.dt.Xcode IDESkipMacroFingerprintValidation` in CI

## 4. Non-macro ideas

- **`secure-keys lint [path]`:** a source scan for:
  - `print(`/`NSLog(`/`Logger`/`debugPrint(`/`dump(` whose arguments contain `key(`, `SecureKeys.` or `.reveal()`
  - secret values hard-coded in `.swift` files, reusing the gem's existing scanner
  
  It can run in CI or as a second build phase, and exits non-zero when it finds something.
- **Debug-only canary:** with `--redacted`, Debug builds could store the revealed values, so a test or helper can assert that they never show up in captured logs.
- **SwiftLint snippet:** a README section with a ready-made `custom_rules` entry for teams already using SwiftLint.

## 5. Phases

| Phase | Scope | Tests |
|---|---|---|
| 1 | `Secret` type and the three deprecated guards in `SecureKeys.swift`, behind `--redacted`; `--strict` installer flag | Renderer spec. Swift compile spec: the redaction output; a deprecation warning for interpolation, `Logger` and `print`; an error with `-Werror DeprecatedDeclaration`. The leak spec, re-run with `--redacted` |
| 2 | `secure-keys lint` (scanner rules for logging sinks, Swift files) | Unit specs on fixture sources, with known true and false positives |
| 3 | `SecureKeysMacros` package: `@Redacted`, `#obfuscated` (`#secretsSelfCheck` optional) | `SwiftSyntaxMacrosTestSupport` expansion tests. Leak spec for `#obfuscated` literals. Fixture app build in `script/test-xcode` |
| 4 | 3.0: make `Secret` the default (option C) and remove the XCFramework | Migration notes in the README |

## Experiments

Run with Swift 6.4.2 on macOS (`swiftc`, `-typecheck`):

| Code | `unavailable` overload | `deprecated` overload | `deprecated` + `-Werror DeprecatedDeclaration` |
|---|---|---|---|
| `"token \(secret)"` | compiles silently | warning | **error** |
| `Logger().info("token \(secret)")` | compiles silently | warning | **error** |
| `print(secret)` | compiles silently | warning | **error** |
| `print("a", secret)` | compiles | compiles (not caught) | compiles (not caught) |

At runtime, the redacted `Secret` printed `<redacted>` for `print`, `debugPrint`, `dump`, `String(describing:)`, `print([secret])` and `print("x", secret)`.
