# iOS Artifact Alternatives to the Prebuilt XCFramework

Status: **implemented (build-phase mode); XCFramework deprecated** · Date: 2026-12-07

## Implementation status

The plan changed direction during implementation: instead of keeping the XCFramework as the primary artifact, **XCFramework generation is deprecated** and build-phase generation (option C) is the default recommendation.

| Phase | Status |
|---|---|
| 0. Reframe docs | Done: README Security Notes and threat model |
| 1. Leak test + hardening | Done, with a different design than proposed below. Measurements showed enum cases keep their names in reflection metadata even when stripped, so secrets are **static properties of a caseless enum** (no compiler flags needed). Each secret has its own key, split into two XOR shares. `spec/generation/binary_leak_spec.rb` enforces it. |
| 2. SwiftPM binary delivery | Superseded: it only applied to the XCFramework |
| 3. More platforms | Superseded: the generated source compiles for any platform the app targets |
| 4. Build-phase mode | Done: `secure-keys source` and `secure-keys source install`; `SECURE_KEYS_ENV` per build configuration replaces per-configuration frameworks; `script/test-xcode` builds the migrated fixture in CI |
| 4b. Key-path helpers | Done: `key(for: \.name)` and `key(\.name)` take a `KeyPath<SecureKeys.Type, String>` (metatype key paths, Swift 6.1+). A key path to a computed static property refers to the getter's address, so a stripped binary keeps 0 name hits and a printed key path reads `<computed 0x…>`; the leak spec asserts both. Migration from the XCFramework is "delete the import, `.name` → `\.name`". |
| 5. Server-only keys | Done: `server_only` in `.secure-keys.yml`; critical live-credential patterns are refused unless `--allow-production` |
| 6. 3.0 cleanup | Pending (moved from 2.0): remove XCFramework generation and the pbxproj framework-linking code |

Still to verify on a machine with full Xcode (CI runs it): whether a sandboxed Run Script phase can read the Keychain. If it can't, `--disable-script-sandboxing` is the fallback.

## TL;DR

- **Compiling the secrets into an XCFramework does not hide them in the shipped app.** We compiled the generated `SecureKeys.swift` with `swiftc -O` as a static library. The 32-byte AES key and the ciphertext both sit in the binary as contiguous byte runs, and the key names show up with `strings` (see [Evidence](#evidence)). A source package compiled into the app produces the same bytes, so for the shipped IPA, *XCFramework vs. source makes no difference*.
- What the XCFramework really gives us is a **repo and workspace property**: no decodable Swift source (key + ciphertext as literals) stays in the project tree, and nobody can commit it by accident. That property is worth keeping, but it isn't the only way to get it.
- **Recommendation:**
  1. Keep a compiled static binary, but **ship it through a local SwiftPM package (`.binaryTarget(path:)`)** instead of editing the user's `.pbxproj`.
  2. **Harden the generated code**, because that is what actually changes what an attacker sees.
  3. Add a **build-phase generation mode** as an opt-in alternative for teams that don't want a prebuilt binary.
  4. Document **App Attest / App Check + backend proxy** for secrets that must never reach a device.
- **Rejected:** Swift macros and SwiftPM build tool plugins. Both run in a sandbox that blocks the Keychain, the environment and file access, so they cannot get the secrets without putting a decodable file on disk (which defeats the goal).

## 1. What the current pipeline produces

From `lib/secure_keys/infrastructure/generation/`:

| Step | Detail |
|---|---|
| Source | `SecureKeys.swift`: `private let _buildKey: [UInt8] = [...]` plus `public enum SecureKey: String` with one case per secret, each holding ciphertext, IV and tag literals. `SecretDecoder.swift` calls `CryptoKit.AES.GCM.open`. |
| Build | A temporary `.xcodeproj` (Xcodeproj gem), `MACH_O_TYPE=staticlib`, `BUILD_LIBRARY_FOR_DISTRIBUTION=YES`, run through `xcodebuild` **twice** (`iphoneos`, `iphonesimulator`), then `-create-xcframework`. |
| Platforms | **iOS device + iOS simulator only.** The template `Package.swift` declares `.macOS(.v10_15)`, but no macOS, Mac Catalyst, visionOS or tvOS slice is ever built. |
| Cleanup | Generated Swift sources are deleted after the build (`Workspace#clean`). Only the `.xcframework` stays, under the gitignored `.secure-keys/`. |
| Integration | The user's `.pbxproj` is edited with the Xcodeproj gem: link phase, framework search paths, and choosing an artifact per configuration. |

Current costs: a full Xcode is needed (`xcodebuild`), there are two platform builds per configuration, the user's project file gets edited, platforms are missing, and every Xcode update risks Swift module interface (`.swiftinterface`) compatibility issues.

## 2. Threat model: who sees what

| Adversary | Source package in repo | Prebuilt XCFramework | Build-time generated source |
|---|---|---|---|
| Someone browsing the repo / PR / CI logs | **Key + ciphertext as literals** (decodable) | Nothing (gitignored, binary) | Nothing (only in DerivedData) |
| Someone with the dev machine | Same as their Keychain access | Same | Same |
| Someone with the IPA (static analysis) | Key + ciphertext + names | **Key + ciphertext + names** (same bytes) | Key + ciphertext + names |
| Someone with a jailbroken device or Frida | Plaintext (hook `AES.GCM.open`) | Plaintext | Plaintext |

Conclusions:

1. The only row where the XCFramework beats a source package is the first one: the repo.
2. Against the IPA, **only hardening of the generated code** changes the outcome, and only by raising the cost.
3. Against runtime hooking, nothing on the client helps. High-value secrets must stay on a server.

## 3. Options evaluated

### A. Prebuilt binary, delivered as a local SwiftPM package — **recommended (integration)**

Generate `.secure-keys/Package/Package.swift` with a binary target pointing at the XCFramework next to it:

```swift
// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SecureKeys",
    platforms: [.iOS(.v13)],
    products: [.library(name: "SecureKeys", targets: ["SecureKeys"])],
    targets: [.binaryTarget(name: "SecureKeys", path: "SecureKeys.xcframework")]
)
```

The user adds the local package once (Xcode › Add Package Dependencies › Add Local…). After that, regenerating only swaps the binary, and `.pbxproj` is never edited by the tool again.

- **Keeps** the "no decodable source in the tree" property.
- **Removes** the Xcodeproj-gem mutation of user projects (the riskiest code: `project_integration.rb`, `xcodeproj.rb`). It also works natively with Tuist, XcodeGen and pure-SPM apps.
- **Multi-environment:** one package per environment output (`.secure-keys/<env>/Package`), or a single package whose binary is swapped per environment by `secure-keys env generate`. Per-*configuration* selection (Debug vs. Release artifacts) is not something SwiftPM can express. Keep the existing pbxproj path for that case, or move it to the build-phase mode (option C).
- **Caveats:**
  - The binary-target path must be relative to `Package.swift`. Absolute paths have crashed Xcode in the past.
  - A binary target can't declare its own dependencies (not an issue: CryptoKit is a system framework).
  - One forum report says a static binary-target XCFramework linked into several targets fails in an Xcode 27 beta while working in 26.x. Track it before making this the default.

### B. Prebuilt binary, more platforms — **recommended (fix)**

Whatever the delivery, add slices for `macosx`, Mac Catalyst (`-destination 'generic/platform=macOS,variant=Mac Catalyst'`) and `xros`/`xrsimulator`, controlled by config (`platforms:` in `.secure-keys.yml`). Keep **static** linking: there is no extra bundle in the app, and the linker can dead-strip and drop local symbols.

### C. Build-phase generation (no prebuilt binary) — **recommended as opt-in mode**

A Run Script phase (`secure-keys swift-source --output "$DERIVED_FILE_DIR/SecureKeys.swift"`) generates the encrypted source on every build, and the target compiles it directly.

- Source exists **only in DerivedData**. Anyone who can read DerivedData can already read the Keychain or CI environment the values came from, so nothing new is exposed.
- No `xcodebuild` sub-builds, no XCFramework, **every platform and architecture for free**. Each build gets a fresh AES key, and Debug/Release selection is just the `$CONFIGURATION` variable.
- **Constraints to spike:**
  - `ENABLE_USER_SCRIPT_SANDBOXING` (on by default in new projects since Xcode 15) needs declared input/output files. The output must be in `DERIVED_FILE_DIR`, and it has to actually be compiled into the target.
  - Check that `security find-generic-password` (Keychain) works from a sandboxed script phase.
  - Needs Ruby at build time on every dev machine and CI runner (already true for running the CLI today).
- Needs a one-time project edit (adding the phase). That stays a documented manual step or a one-shot `secure-keys install-build-phase`.

### D. SwiftPM build tool plugin — **rejected for this goal**

A plugin could generate the source into its work directory at build time (prior art: [SwiftSecretKeys](https://github.com/MatheusMBispo/SwiftSecretKeys)). But build tool plugins run in a sandbox with **no network and no writes outside the plugin work directory**, environment variables are not reliably forwarded from Xcode, and the Keychain is not reachable. The plugin would need an input file holding the secrets (or key + ciphertext) inside the package, which is exactly the decodable on-disk artifact we want to avoid. There is also no supported way to opt out of the sandbox for plugins used from an Xcode project.

### E. Swift macros (`#secureKey("apiKey")`) — **rejected**

Macro expansion runs in a sandboxed compiler plugin with **no file system or network access**, by design (deterministic, cacheable builds). The only input a macro has is the source text, so the secret would have to be a literal in source. That gives obfuscation of literals, not secret injection. Macros also bring a `swift-syntax` dependency and its build-time cost.

### F. Info.plist / `.xcconfig` values — **rejected**

Plaintext in the app bundle and usually in the repo. Strictly worse than today.

### G. Don't ship the secret: App Attest / App Check + backend proxy — **recommended guidance (separate tier)**

For anything with billing or data impact (`sk_live_…`, admin tokens, signing keys), the app should call your backend. The backend checks an App Attest assertion (or a Firebase App Check token) and makes the call with a server-held secret. This is the only option that survives runtime hooking. secure-keys can't implement the backend, but it can:

- document the pattern, and
- let `.secure-keys.yml` mark keys as `server_only: true`, refusing to embed them (the validator already rates `sk_live_` as `:critical`).

## 4. Hardening the generated code (applies to A, B and C)

Measured on the current template (see [Evidence](#evidence)):

| Measure | Effect measured | Cost |
|---|---|---|
| Drop `: String` raw values from `SecureKey`, and compile with `-Xfrontend -disable-reflection-metadata` (or the `SWIFT_REFLECTION_METADATA_LEVEL` build setting; check which values it accepts) | Key names went from visible to **0 hits** in `strings` and `nm` | **Breaking:** `String.secretKey` / `SecureKey(rawValue:)` go away, so this needs a major version. Raw values alone keep names visible even with reflection disabled. |
| Split the AES key into ≥2 masked shares, combined at runtime behind an `@inline(never)` function so the optimizer can't constant-fold it | Removes the contiguous 32-byte key (to verify with the leak test below) | Low |
| Per-secret key derived with HKDF from the shares plus a per-secret salt | No single key decrypts everything | Low |
| Neutral `fatalError` messages, no `CryptoKit` wrapper names in public API | Fewer anchors for reverse engineers | Trivial |
| **Binary leak test in CI** (`spec/` + macOS runner): compile the generated sources with `swiftc -O` and assert that the key bytes, ciphertext and secret names are **not** contiguous in the output | Turns the guarantees above into regression tests | Low (runs where `swiftc` is installed) |

Runtime hooking (Frida on `AES.GCM.open`, or reading the returned `String`) still defeats all of this. Say so plainly in the README and point to option G.

## 5. Plan

| Phase | Scope | Deliverables | Exit criteria |
|---|---|---|---|
| **0. Reframe** | Docs | README "Security model" section with the threat-model table, plus server-only guidance (G) | Reviewed; no claim that compiling hides values |
| **1. Leak test + hardening** | `writer_templates`, templates, `framework_project.rb` | Binary leak spec; key shares + HKDF per secret; reflection metadata off; raw-value enum kept behind a `legacy_string_api` flag until 2.0 | Leak spec green: no contiguous key, ciphertext or names (with the flag off) |
| **2. SwiftPM delivery** | New `Swift::BinaryPackage` writer; CLI `--integration spm\|xcodeproj` (default `xcodeproj` in 1.x) | `.secure-keys/[env/]Package/Package.swift` wrapping the XCFramework; fixture app switched to the local package; `script/test-xcode` covers it | Fixtures build on device + simulator via SPM, with no `.pbxproj` changes |
| **3. Platforms** | `xcframework.rb`, config | `platforms:` option (iOS default; macOS, Catalyst, visionOS opt-in); template `Package.swift` platforms match the slices actually built | `-create-xcframework` output contains the requested slices; a macOS fixture builds |
| **4. Build-phase mode (spike → feature)** | New `secure-keys swift-source` command | Spike: sandboxed script + Keychain + `DERIVED_FILE_DIR` compilation on Xcode 26. If it works: command, docs, one-shot installer | Spike report; if positive, a fixture app builds with no prebuilt binary |
| **5. Server-only keys** | Config + validator | `server_only: true` key flag; generation refuses `:critical` matches unless `--allow-production` | Spec coverage; README section |
| **6. 2.0 cleanup** | Breaking | Default integration `spm`; drop `String` raw-value API; consider deprecating the pbxproj editing path | Migration guide |

Suggested order: 0 → 1 → 2 can ship in 1.x without breaking anyone. 4 is independent and can start in parallel as a time-boxed spike.

## Evidence

Reproduced on 2026-12-07 with Command Line Tools `swiftc` (no full Xcode available on the test machine):

1. Encrypted `sk_live_SUPER_SECRET_VALUE_42` with `SecureKeys::OpenSSL::Cipher` and rendered the real `SecureKeys.swift` template with the case `stripeSecretKey`.
2. `swiftc -O -parse-as-library -emit-library -static` with `SecretDecoder.swift` and `KeyAccess.swift`, which gives `libSecureKeys.a`, the same object kind the XCFramework wraps.
3. Results:
   - `strings -a libSecureKeys.a` lists `stripeSecretKey`.
   - The hex dump contains the **full 32-byte AES key** and the **full ciphertext** as contiguous runs.
   - With `-disable-reflection-metadata` alone, the name is still present (1 hit, from the `String` raw value).
   - With raw values removed **and** reflection metadata disabled: **0** hits in `strings` and `nm`.

Steps 1–3 should become the leak test in phase 1.

## References

- Apple: [Distributing binary frameworks as Swift packages](https://developer.apple.com/documentation/xcode/distributing-binary-frameworks-as-swift-packages)
- Apple: [Establishing your app's integrity (App Attest)](https://developer.apple.com/documentation/devicecheck/establishing-your-app-s-integrity)
- Firebase: [Protect custom backend resources with App Check](https://firebase.google.com/docs/app-check/ios/custom-resource)
- Apple: [Creating build rules for custom file types (`DERIVED_FILE_DIR`)](https://developer.apple.com/documentation/xcode/creating-build-rules-for-custom-file-types)
- Xcode build script sandboxing: [indiestack.com](https://indiestack.com/2023/06/xcode-build-script-sandboxing), [Apple forums](https://developer.apple.com/forums/thread/708282)
- SwiftPM plugin sandbox: [WWDC22 Meet Swift Package plugins](https://developer.apple.com/videos/play/wwdc2022/110359/), [Explicit BuildTool sandbox permissions pitch](https://forums.swift.org/t/pitch-swiftpm-plugins-explicit-buildtool-sandbox-permissions/68963)
- Macro sandbox: [Macros sandbox – read files and access network](https://forums.swift.org/t/macros-sandbox-read-files-and-access-network/73264)
- Reflection metadata: [Unable to remove types metadata and method names](https://forums.swift.org/t/unable-to-remove-types-metadata-and-methods-names-from-compiled-binary/70778), [Apple forums: Disabling Reflection Metadata Level](https://developer.apple.com/forums/thread/720932)
- Static binary target in multiple targets (Xcode 27 beta report): [Apple forums thread 839012](https://developer.apple.com/forums/thread/839012)
- Local binary target pitfalls: [Swift Forums](https://forums.swift.org/t/issue-with-local-binarytarget-and-local-package/68726)
- Prior art (SwiftPM plugin approach): [SwiftSecretKeys](https://github.com/MatheusMBispo/SwiftSecretKeys)
