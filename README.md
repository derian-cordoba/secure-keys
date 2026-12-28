# secure-keys: build-time secret encryption for Apple apps

<div style="display: flex; gap: 10px; padding-bottom: 20px;">
  <img src="https://img.shields.io/badge/version-3.7.1-cyan" alt="SecureKeys version">
  <img src="https://img.shields.io/badge/iOS-^13.0-blue" alt="iOS version 13.0">
  <img src="https://img.shields.io/badge/Ruby-^3.3.6-red" alt="Ruby version 3.3.6">
  <img src="https://img.shields.io/badge/Swift-6.1%2B%20for%20key%20paths-orange" alt="Swift 6.1+ for key paths">
  <a href="https://scorecard.dev/viewer/?uri=github.com/derian-cordoba/secure-keys"><img src="https://api.scorecard.dev/projects/github.com/derian-cordoba/secure-keys/badge" alt="OpenSSF Scorecard"></a>
</div>

`secure-keys` is a Ruby CLI that puts secrets into Apple apps without keeping them in your repository.

- It reads the secret values from the **macOS Keychain** on developer machines and from **environment variables** in CI.
- It encrypts each value with **its own AES-256-GCM key**.
- An Xcode build phase regenerates a git-ignored Swift file on every build, and that file is compiled straight into your app.

```swift
// No import, no framework: the generated type lives in your app module
let apiKey = key(for: \.apiKey)
```

> [!NOTE]
> **3.0 removed the prebuilt XCFramework mode** (bare `secure-keys`, `--xcframework`, `env generate`). Anyone with the app binary could read the key and ciphertext out of a compiled framework. See [Migrating from the XCFramework](#migrating-from-the-xcframework), or stay on `~> 2.1` until you can.

> For an interactive tour (build pipeline, generated file, redacted mode, lint playground), see the GitHub Pages site built from [`docs/index.html`](docs/index.html). The step-by-step guide is [`docs/guide.html`](docs/guide.html) on the same site.

## Contents

- [How it works](#how-it-works)
- [Requirements](#requirements)
- [Installation](#installation)
- [Quick start](#quick-start)
- [Choosing a mode](#choosing-a-mode)
- [Build-phase mode (recommended)](#build-phase-mode-recommended)
- [Redacted mode](#redacted-mode)
- [Providing secrets: Keychain and CI](#providing-secrets-keychain-and-ci)
- [Multiple environments](#multiple-environments)
- [Organization policy](#organization-policy)
- [Key rotation](#key-rotation)
- [fastlane](#fastlane)
- [Secret-access analytics](#secret-access-analytics)
- [Secret scanning and linting](#secret-scanning-and-linting)
- [Swift macros (optional package)](#swift-macros-optional-package)
- [Security model](#security-model)
- [Migrating from the XCFramework](#migrating-from-the-xcframework)
- [CLI reference](#cli-reference)
- [Ruby API](#ruby-api)
- [Troubleshooting](#troubleshooting)
- [Contributing](#contributing)

## How it works

```mermaid
flowchart LR
    subgraph sources["Secret sources (never in git)"]
        KC["macOS Keychain<br/>local builds"]
        ENV["Environment variables<br/>CI builds"]
    end
    YML[".secure-keys.yml<br/>optional"]
    CLI["secure-keys source<br/>runs as the first build phase"]
    GEN[".secure-keys/Generated/SecureKeys.swift<br/>git-ignored, 0600"]
    APP["Your app binary"]

    KC --> CLI
    ENV --> CLI
    YML -. "environment, key list,<br/>server_only" .-> CLI
    CLI -- "AES-256-GCM,<br/>one key per secret" --> GEN
    GEN -- "Compile Sources" --> APP
```

On every build:

1. Xcode runs the `[secure-keys] Generate secrets` phase before anything is compiled.
2. `secure-keys source` reads the list of secret names, then each value, from the Keychain (local) or the environment (CI).
3. It refuses to embed anything listed under `server_only` and anything that looks like a live production credential (for example `sk_live_…`), unless you pass `--allow-production`.
4. It encrypts each value with a fresh random AES-256-GCM key, splits that key into two XOR shares, and atomically writes `SecureKeys.swift`.
5. Swift compiles that file together with the rest of your app.

`secure-keys` does not create third-party API keys (GitHub, Firebase, Stripe, AWS…). You create them with each provider, and `secure-keys` only carries them into the app.

## Requirements

| Requirement | Version |
|---|---|
| macOS | 11.0 or later |
| Ruby | 3.3 or later |
| Xcode | Full Xcode, selected with `xcode-select`. Key-path helpers and `--strict` need Xcode 16.3 / Swift 6.1 or later |
| Deployment target | iOS 13, macOS 10.15, tvOS 13, watchOS 6 (CryptoKit) |

## Installation

```bash
# Homebrew
brew tap derian-cordoba/secure-keys
brew install derian-cordoba/secure-keys/secure-keys

# RubyGems
gem install secure-keys

# Bundler (then run the phase with your Ruby manager's bundle, by absolute path, such as
# --command "$HOME/.rbenv/shims/bundle exec secure-keys": see Troubleshooting)
bundle add secure-keys
```

### Verifying a release

Starting with 3.2.0, releases are built and published by GitHub Actions with [RubyGems trusted publishing](https://guides.rubygems.org/trusted-publishing/), without a stored API key. Each one comes with:

- a **Sigstore attestation on RubyGems.org**, shown as provenance on the gem's page;
- a **SLSA build provenance** and an **SBOM attestation** on GitHub;
- **Release assets**: the `.gem`, a CycloneDX SBOM (`secure-keys-X.Y.Z.cdx.json`) listing the gems a user installs, `SHA256SUMS`, and the Sigstore bundle.

To check that a gem was built from this repository by the release workflow:

```bash
gem fetch secure-keys --version X.Y.Z
gh attestation verify secure-keys-X.Y.Z.gem --repo derian-cordoba/secure-keys
gh attestation verify secure-keys-X.Y.Z.gem --repo derian-cordoba/secure-keys --predicate-type https://cyclonedx.org/bom
```

## Quick start

**1. Store the secrets in your Keychain.** Each command asks for the value without echoing it.

```bash
secure-keys keys add apiKey
secure-keys keys add githubToken
```

**2. Install the build phase** from the folder that contains your `.xcodeproj`:

```bash
secure-keys source install --target YourApp
```

```text
Installed the secure-keys build phase in target 'YourApp' (YourApp.xcodeproj)
Next: remove `import SecureKeys` and change `key(for: .name)` to `key(for: \.name)` (or use `SecureKeys.name`).
```

**3. Build and use the secrets.**

```swift
let apiKey = key(for: \.apiKey)          // String
let token  = SecureKeys.githubToken      // same thing, without the helper
```

## Choosing a mode

```mermaid
flowchart TD
    A{"Is the secret high value?<br/>live payment key, admin token,<br/>signing key"} -- yes --> S["Keep it on your server<br/>list it under server_only"]
    A -- no --> B{"Do you want the compiler<br/>to stop secrets reaching<br/>print or Logger?"}
    B -- no --> P["source install<br/>secrets are String"]
    B -- "warnings are enough" --> R["source install --redacted<br/>secrets are SecureKeys.Secret"]
    B -- "fail the build" --> X["source install --strict<br/>--redacted + -Werror DeprecatedDeclaration"]
```

| | Default | `--redacted` | `--strict` |
|---|:---:|:---:|:---:|
| Secret type | `String` | `SecureKeys.Secret` | `SecureKeys.Secret` |
| Read the value | `key(for: \.apiKey)` | `key(for: \.apiKey).reveal()` | `key(for: \.apiKey).reveal()` |
| `print(secret)` at runtime | prints the value | `<redacted>` | `<redacted>` |
| `print(secret)` / `"\(secret)"` / `Logger` at compile time | nothing | warning | **build error** |
| Names, plaintext and keys kept out of the binary | ✅ | ✅ | ✅ |
| Changes to your build settings | none | none | adds to `OTHER_SWIFT_FLAGS` |

## Build-phase mode (recommended)

### What the installer changes

`secure-keys source install` edits your `.xcodeproj` and is safe to run again. You can review the result with `git diff YourApp.xcodeproj`.

**Both project formats are supported.** A classic `project.pbxproj` is edited with the [xcodeproj](https://github.com/CocoaPods/Xcodeproj) gem. A project saved in **Xcode 27's format** (a JSON `project.xcproj`) is edited directly: secure-keys changes only its own phase, file entry and settings, and keeps everything else in the file as it was. It then asks Xcode (`xcodebuild -convert-project`, Xcode 27.2 or later) to format the file, so `git diff` shows only those lines. Without Xcode 27.2, the file is still valid, and a warning says that Xcode will reformat it the next time it saves the project. `uninstall` and `doctor` read both formats too.

```mermaid
flowchart LR
    subgraph target["Target YourApp: Build Phases (in order)"]
        direction TB
        P0["1. [secure-keys] Generate secrets<br/>NEW, always runs first"]
        P1["2. Compile Sources<br/>+ .secure-keys/Generated/SecureKeys.swift"]
        P2["3. Link Binary With Libraries<br/>legacy SecureKeys*.xcframework removed"]
        P3["4. Copy Bundle Resources"]
        P0 --> P1 --> P2 --> P3
    end
```

- **The phase runs on every build.** Xcode can't track changes in the Keychain or the environment, so the phase can't be skipped as up to date. It runs `secure-keys source --output "$SCRIPT_OUTPUT_FILE_0"` and adds the usual Ruby version-manager shims (rbenv, asdf, mise, Homebrew) to `PATH`. They go **first** when the only Ruby on the starting `PATH` is macOS's `/usr/bin/ruby` (Ruby 2.6), as in a build started from Xcode, so `bundle exec secure-keys` runs your Ruby manager's `bundle`. When the caller already chose a Ruby (fastlane, CI, `xcodebuild` from a shell), they go last and that Ruby wins.
- **An unchanged build leaves the file alone.** Before writing, `source` renders the current values with the existing file's keys and nonces. When the result is byte-for-byte the same, the file isn't touched, so Xcode doesn't recompile it or relink the app. Any change (a value, a name, their order, `--redacted`, the access level, the type name or the secure-keys version) writes a new file with fresh random keys and nonces.
- **The generated file stays local.** `.secure-keys/Generated/SecureKeys.swift` is git-ignored through `.secure-keys/.gitignore`, written with `0600` permissions, and replaced atomically.
- **It works with Xcode's script sandbox** (`ENABLE_USER_SCRIPT_SANDBOXING`, on by default), which lets a phase create only the files it declares. The phase declares the generated file, `.secure-keys/.gitignore`, and `.secure-keys/access-ids.json` when analytics is on.
- **A placeholder until the first build.** `install` writes a `SecureKeys.swift` with only a comment, so Xcode doesn't show the file as missing (in red) before you build. The first build replaces it.
- **Build settings:**
  - `SECURE_KEYS_ENV` is set per configuration when you pass `--environments`.
  - `ENABLE_USER_SCRIPT_SANDBOXING = NO` is set when you pass `--disable-script-sandboxing`.
  - `-Werror DeprecatedDeclaration` is added to `OTHER_SWIFT_FLAGS` when you pass `--strict`, once only.

### A build, step by step

```mermaid
sequenceDiagram
    autonumber
    participant X as Xcode
    participant P as Run Script phase
    participant C as secure-keys source
    participant S as Keychain / ENV
    participant F as SecureKeys.swift
    participant SW as swiftc

    X->>P: build target
    P->>C: source --output $SCRIPT_OUTPUT_FILE_0
    C->>S: read the name list (identifier)
    C->>S: read each value
    C->>C: reject server_only keys and live credentials
    C->>C: AES-256-GCM seal, split each key into 2 shares
    C->>F: atomic write (0600)
    X->>SW: compile app sources + SecureKeys.swift
```

### Install options

| Option | Purpose |
|---|---|
| `-t, --target NAME` | Target that compiles the secrets (required) |
| `--xcodeproj PATH` | Project to edit (default: the first `*.xcodeproj` in the current folder) |
| `--environments Debug=development,Release=production` | Sets `SECURE_KEYS_ENV` per build configuration, which picks an environment from `.secure-keys.yml` |
| `--command "bundle exec secure-keys"` | Command the phase runs (default `secure-keys`). The `SECURE_KEYS_COMMAND` build setting or environment variable overrides it |
| `-o, --output PATH` | Generated file, relative to the project folder |
| `--disable-script-sandboxing` | Sets `ENABLE_USER_SCRIPT_SANDBOXING = NO`, for setups where a sandboxed script can't reach the Keychain |
| `--redacted` | Generates `SecureKeys.Secret` values (see [Redacted mode](#redacted-mode)) |
| `--strict` | `--redacted`, plus `-Werror DeprecatedDeclaration`, so printing or logging a secret fails the build |

`secure-keys source` without `install` writes the file once. This is what the phase runs, and you can also run it yourself:

```bash
secure-keys source --env production --output Generated/SecureKeys.swift
secure-keys source --access-level public --type-name AppSecrets   # for a framework target
```

### Removing the build phase

`secure-keys source uninstall --target YourApp` reverses `install` for that target. It's safe to run again.

```bash
secure-keys source uninstall --target YourApp           # keep the generated file
secure-keys source uninstall --target YourApp --clean   # also delete it (and .secure-keys/ once empty)
```

- **Removed:**
  - the `[secure-keys] Generate secrets` phase;
  - the generated file from Compile Sources (its file reference stays while another target still compiles it);
  - `SECURE_KEYS_ENV`;
  - the `-Werror DeprecatedDeclaration` flags that `--strict` added (your other Swift flags stay).
- **Left as is:**
  - `ENABLE_USER_SCRIPT_SANDBOXING`, because `install` doesn't record whether it or you set it to `NO`. The command tells you where it's still `NO`.
  - Your Keychain entries and `.secure-keys.yml`.

Remove the code that reads `SecureKeys` before the next build.

### Adding the build phase by hand

`install` is the easy way, but generation itself doesn't touch the project, so a phase added by hand works the same way, in either project format:

1. **Add the phase.** Select the app target, open **Build Phases**, click **+** → **New Run Script Phase**, name it `[secure-keys] Generate secrets`, and drag it to the top, before **Compile Sources**.
2. **Paste the script.** Keep **Shell** as `/bin/sh`:

   ```sh
   set -e
   case "$(command -v ruby)" in ""|/usr/bin/ruby) export PATH="$HOME/.rbenv/shims:$HOME/.asdf/shims:$HOME/.local/share/mise/shims:/opt/homebrew/bin:/usr/local/bin:$PATH" ;; *) export PATH="$PATH:$HOME/.rbenv/shims:$HOME/.asdf/shims:$HOME/.local/share/mise/shims:/opt/homebrew/bin:/usr/local/bin" ;; esac
   cd "$SRCROOT"
   # Set SECURE_KEYS_COMMAND (e.g. "bundle exec secure-keys") to override the command.
   # SECURE_KEYS_ENV selects an environment from .secure-keys.yml; set it per build configuration.
   ${SECURE_KEYS_COMMAND:-secure-keys} source --output "$SCRIPT_OUTPUT_FILE_0"
   ```

   Add `--redacted` at the end of the last line for [redacted mode](#redacted-mode).
3. **Set the phase's options:**
   - **Output Files:** `$(SRCROOT)/.secure-keys/Generated/SecureKeys.swift`
   - **Input Files:** `$(SRCROOT)/.secure-keys.yml`, when you have one.
   - Uncheck **Based on dependency analysis**, so the phase runs on every build, and **Show environment variables in build log**.
4. **Compile the generated file.** Run `secure-keys source` once in the project folder to create it, then add `.secure-keys/Generated/SecureKeys.swift` to the target (**File → Add Files**, with the target checked). It stays git-ignored.
5. **Optional build settings** on the target:
   - `SECURE_KEYS_ENV` per configuration, to pick an environment from `.secure-keys.yml`;
   - `ENABLE_USER_SCRIPT_SANDBOXING = NO`, if the sandboxed script can't reach the Keychain or your secret manager;
   - `-Werror DeprecatedDeclaration` in **Other Swift Flags**, for `--strict`.

To remove it, delete the phase and the file reference, and the settings you added.

### Projects generated by Tuist or XcodeGen

[Tuist](https://tuist.dev) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) write the `.xcodeproj` from a manifest, so a phase added by `source install` is gone the next time the project is generated. Declare the phase in the manifest instead. `secure-keys source phase` prints it, with exactly what `install` would add: the script, its input and output files (the outputs that Xcode's script sandbox needs), the generated file to compile, and the build settings for `--environments`, `--strict` and `--disable-script-sandboxing`. It takes the same options as `install`, reads `.secure-keys.yml` from the current folder, and doesn't touch any project.

```bash
secure-keys source phase --format xcodegen --target MyApp   # a project.yml snippet
secure-keys source phase --format tuist                     # a Project.swift snippet
secure-keys source phase --format json                      # for other tools
secure-keys source phase                                    # the bare script
```

**XcodeGen.** Merge the snippet into the app target in `project.yml`. The generated file is listed with `optional: true`, so XcodeGen adds it before it exists, and the phase writes it before anything compiles:

```yaml
targets:
  MyApp:
    sources:
      - path: MyApp
      - path: ".secure-keys/Generated/SecureKeys.swift"
        optional: true
    preBuildScripts:
      - name: "[secure-keys] Generate secrets"
        basedOnDependencyAnalysis: false
        outputFiles:
          - "$(SRCROOT)/.secure-keys/Generated/SecureKeys.swift"
          - "$(SRCROOT)/.secure-keys/.gitignore"
        script: |
          # the script that `secure-keys source phase` prints
```

**Tuist.** Add the snippet's `.pre(...)` to the target's `scripts`, and the generated file to its `sources`. Tuist only adds files that exist when it generates the project, and `.secure-keys/` is git-ignored, so write a placeholder before **every** `tuist generate`, including in CI (it does nothing when the file exists):

```bash
secure-keys source phase --placeholder && tuist generate
```

Without it, Tuist leaves the generated file out of Compile Sources without a warning, and the build fails on `SecureKeys`.

Keep the phase's name, `[secure-keys] Generate secrets`: `secure-keys doctor` finds the phase by name, and checks the generated project like any other. After a secure-keys upgrade, print the phase again: the script can change between releases.

### The Swift API

```swift
// Key-path helpers (Swift 6.1 / Xcode 16.3+)
let apiKey = key(for: \.apiKey)
let token  = key(\.githubToken)

// The namespace directly (any Swift version)
let same = SecureKeys.apiKey
```

- **Checked at compile time.** The key path is a `KeyPath<SecureKeys.Type, String>`, so a misspelled name doesn't compile and Xcode autocompletes after `\.`.
- **Nothing leaks from a printed key path.** In a stripped build it reads `\SecureKeys.Type.<computed 0x…>`.
- **Names become Swift identifiers.** Secret names are camelized: `api-key` becomes `SecureKeys.apiKey`. Swift keywords are escaped with backticks.

### Anatomy of the generated file

This is real output for two **fake** values, shortened. It is regenerated with new keys on every build.

```swift
// Generated by secure-keys v2.0.0. Do not edit and do not commit this file.
import CryptoKit
import Foundation

@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
internal enum SecureKeys {                     // ① caseless enum: no cases, so no names in reflection metadata
    internal static var `apiKey`: String {     // ② decrypted on each read, never stored
        _secureKeysOpen(
            [0x8c, 0x39, 0xdf, 0x51, /* … */],   // ciphertext
            [0x18, 0xc5, 0xc2, 0xeb, /* … */],   // 96-bit nonce
            [0x3e, 0x00, 0x51, 0x6e, /* … */],   // 128-bit GCM tag
            _sk0a,                               // ③ first half of this secret's key…
            _sk0b                                // …second half, at the other end of the file
        )
    }
}

internal func key(for keyPath: KeyPath<SecureKeys.Type, String>) -> String { SecureKeys.self[keyPath: keyPath] }

private let _sk0a: [UInt8] = [/* 32 random bytes */]           // ③ share A

@inline(never)
private func _secureKeysOpen(/* … */) -> String { /* A XOR B, then AES.GCM.open */ }

private let _sk0b: [UInt8] = [/* 32 bytes: key XOR share A */] // ③ share B
```

`spec/generation/binary_leak_spec.rb` compiles this output with `swiftc -O`, strips the binary, and fails if any secret name, plaintext value or AES key appears in it.

## Redacted mode

With `--redacted` (or `install --strict`), each secret is a `SecureKeys.Secret` instead of a `String`. The plaintext only comes out where your code explicitly asks for it.

```mermaid
flowchart LR
    S["SecureKeys.Secret"] -- "reveal()" --> V["String<br/>use it right away"]
    S -- "withValue { … }" --> V
    S -- "print / dump / interpolation /<br/>Logger / String(describing:)" --> R["#lt;redacted#gt;<br/>+ compile-time warning or error"]
```

```swift
let apiKey = key(for: \.apiKey)                                        // SecureKeys.Secret

request.setValue(apiKey.reveal(), forHTTPHeaderField: "X-Api-Key")    // ✅ explicit
apiKey.withValue { Analytics.configure(token: $0) }                   // ✅ scoped

print(apiKey)                       // ⚠️ "Secrets must not be printed"       → prints <redacted>
let s = "key=\(apiKey)"             // ⚠️ "Secrets must not be interpolated"  → key=<redacted>
logger.info("key: \(apiKey)")       // ⚠️ "Secrets must not be logged"        → key: <redacted>
print("a", apiKey)                  // no warning (see below)                  → a <redacted>
```

Each ⚠️ becomes a **build error** with `--strict`:

```text
Client.swift:12:5: error: 'print(_:separator:terminator:)' is deprecated: Secrets must not be printed
```

| Call | Runtime | Compile time | With `--strict` |
|---|---|---|---|
| `print(secret)`, `debugPrint(secret)` | `<redacted>` | warning | error |
| `"\(secret)"` | `<redacted>` | warning | error |
| `Logger().info("\(secret)")` | `<redacted>` | warning | error |
| `print("a", secret)`, `dump(secret)`, `[secret]` | `<redacted>` | — | — (use [`validate lint`](#lint-swift-sources)) |
| `secret.reveal()` | plaintext | — | — |

Notes:

- `-Werror DeprecatedDeclaration` (Swift 6.1, SE-0443) applies to **every** deprecation in the target. That's why `--strict` is opt-in.
- `Secret` is deliberately not `Codable`, `Equatable` or `Hashable`. In this mode, `Secret` can't be used as a secret name.
- `spec/generation/redaction_spec.rb` compiles the output and checks the runtime redaction, the warnings and the `-Werror` errors.

## Providing secrets: Keychain and CI

```mermaid
flowchart TD
    Q{"CI detected?<br/>CI=true, GITHUB_ACTIONS…<br/>or --ci"} -- no --> K["Keychain<br/>service = identifier<br/>default: secure-keys"]
    Q -- yes --> E["Environment variables"]
    K --> L1["list entry: 'apiKey,githubToken'"]
    K --> V1["one entry per value"]
    E --> L2["SECURE_KEYS_IDENTIFIER=apiKey,githubToken"]
    E --> V2["apiKey → apiKey, APIKEY,<br/>SECURE_KEYS_APIKEY"]
```

### Local: Keychain

`secure-keys keys` stores secrets in the layout that `secure-keys source` reads. Values are read from a hidden prompt, or from stdin when piped, and never from an argument, so they stay out of shell history and `ps` output.

```bash
secure-keys keys add apiKey                     # prompts for the value
pbpaste | secure-keys keys add apiKey --update  # replace an existing value
secure-keys keys list                           # names, and when each value last changed
secure-keys keys rotate apiKey                  # replace a value with a different one
secure-keys keys remove apiKey

# Custom identifier and delimiter, or an environment from .secure-keys.yml
secure-keys keys add apiKey --identifier my-app-secrets --delimiter "|"
secure-keys keys add apiKey --env development
```

- **`add`** refuses an existing secret unless you pass `--update`. It also refuses names that aren't valid Swift identifiers, that map to the same Swift property as a listed name, or that equal the identifier: that entry holds the name list, which `keys add` maintains for you.
- **With `--env`**, the environment's `identifier` and `delimiter` are used. If the environment lists `keys:`, that list stays the source of truth: `add` only stores the value, and warns when the name isn't listed. Environments with `source: environment` are refused.

<details>
<summary>The Keychain layout, for scripts or <code>security</code></summary>

The name list is a generic password whose account **and** service are the identifier (default `secure-keys`). Each value is a generic password whose account is the identifier and whose service is the secret name.

```bash
security add-generic-password -a "secure-keys" -s "secure-keys" -w "githubToken,apiKey"
security add-generic-password -a "secure-keys" -s "githubToken" -w "your-github-token"
security add-generic-password -a "secure-keys" -s "apiKey"      -w "your-api-key"
```

Add `-U` to update an existing entry. Note that `-w value` puts the value in your shell history.

</details>

### CI: environment variables

CI mode turns on automatically when common CI variables are present (`CI=true`, `GITHUB_ACTIONS=true`…). You can also force it with `--ci`.

- **The name list** is read from `SECURE_KEYS_IDENTIFIER`, from the variable named by `--identifier`, or from `keys:` in `.secure-keys.yml`.
- **Each value** is looked up under its exact name first, then the normalized name (`-` becomes `_`, then uppercased), then that name with the `SECURE_KEYS_` prefix.

| Secret name | Variables tried, in order |
|---|---|
| `apiKey` | `apiKey` → `APIKEY` → `SECURE_KEYS_APIKEY` |
| `github-token` | `github-token` → `GITHUB_TOKEN` → `SECURE_KEYS_GITHUB_TOKEN` |

**GitHub Actions example.** The `derian-cordoba/secure-keys` action sets up Ruby, installs secure-keys (through Bundler when your `Gemfile.lock` lists it), points the build phase at it with `SECURE_KEYS_COMMAND`, and runs `secure-keys doctor`. `xcodebuild` passes the job's environment through to the build phase:

```yaml
jobs:
  build:
    runs-on: macos-latest
    env:
      SECURE_KEYS_IDENTIFIER: apiKey,githubToken
      APIKEY: ${{ secrets.APP_API_KEY }}
      GITHUBTOKEN: ${{ secrets.APP_GITHUB_TOKEN }}
    steps:
      - uses: actions/checkout@v5
      - uses: derian-cordoba/secure-keys@v3   # fails fast, before a long build
        with:
          target: YourApp
      - run: |
          xcodebuild -project YourApp.xcodeproj -scheme YourApp \
            -destination 'generic/platform=iOS Simulator' build
```

Set the secrets on the job, as above, so `doctor` sees them too. The action's inputs:

| Input | Default | |
|---|---|---|
| `version` | follows the action's ref | The gem version: `@v3.4.0` installs 3.4.0, `@v3` the newest 3.x. Ignored when the gem comes from your `Gemfile.lock` |
| `install` | `auto` | `bundler` or `gem` to force one; `auto` uses Bundler when `Gemfile.lock` lists secure-keys |
| `ruby-version` | `.ruby-version`, `.tool-versions`, or 3.3 | Any Ruby 3.3 or later |
| `setup-ruby` | `true` | `false` when an earlier step already set up Ruby |
| `doctor` | `true` | Run `secure-keys doctor` |
| `policy-pull` | `true` | Run `secure-keys policy pull` first when `.secure-keys-policy.yml` extends a central policy |
| `doctor-sarif` | | A path where `doctor` also writes its problems as SARIF, for GitHub code scanning (3.8.0+; see below) |
| `target`, `environment` | | Passed to `doctor` as `--target` and `--env` |
| `working-directory` | `.` | The folder with your `.xcodeproj` (and `Gemfile`) |

Its outputs are `command` (also exported as `SECURE_KEYS_COMMAND`), `version`, and `doctor-sarif`, the SARIF file's absolute path. For the strictest supply chain, pin the action to a commit SHA, as you would any third-party action.

**`doctor`'s problems on the Security tab.** With `doctor-sarif`, the action also writes [`doctor --format sarif`](#troubleshooting), before `doctor` fails the step, and `upload-sarif` turns it into code scanning alerts that outlive the job's log. The job needs `security-events: write`:

```yaml
    permissions:
      contents: read
      security-events: write
    steps:
      - uses: actions/checkout@v5
      - uses: derian-cordoba/secure-keys@v3
        id: secure-keys
        with:
          target: YourApp
          environment: production
          doctor-sarif: doctor.sarif
      - uses: github/codeql-action/upload-sarif@v3
        if: always() && steps.secure-keys.outputs.doctor-sarif != ''
        with:
          sarif_file: ${{ steps.secure-keys.outputs.doctor-sarif }}
```

Without the action, set up Ruby yourself and set `SECURE_KEYS_COMMAND` for the build:

```yaml
      - uses: ruby/setup-ruby@v1
        with:
          bundler-cache: true
      - name: Build
        env:
          SECURE_KEYS_COMMAND: bundle exec secure-keys
        run: |
          bundle exec secure-keys doctor
          xcodebuild -project YourApp.xcodeproj -scheme YourApp \
            -destination 'generic/platform=iOS Simulator' build
```

**GitLab CI and Bitrise.** A GitLab CI template and a Bitrise Step do what the action does: install secure-keys, export `SECURE_KEYS_COMMAND`, and run `doctor`. Both need Ruby 3.3 or later on the runner. The [GitLab CI and Bitrise page](https://derian-cordoba.github.io/secure-keys/ci.html) has every variable and input.

```yaml
# .gitlab-ci.yml: include the template at a release tag (3.5.0 or later), then extend its hidden jobs
include:
  - remote: https://raw.githubusercontent.com/derian-cordoba/secure-keys/v3.5.0/ci/gitlab/secure-keys.gitlab-ci.yml

build:
  extends: .secure-keys            # installs, exports SECURE_KEYS_COMMAND, runs doctor
  variables:
    SECURE_KEYS_SETUP_TARGET: YourApp
  script:
    - xcodebuild -project YourApp.xcodeproj -scheme YourApp -destination 'generic/platform=iOS Simulator' build
```

```yaml
# bitrise.yml: the Step goes before the one that builds
- git::https://github.com/derian-cordoba/bitrise-step-secure-keys.git@1.0.0:
    inputs:
      - target: YourApp
- xcode-archive@5: {}
```

`.secure-keys-scan` in the GitLab template runs `validate scan` in a Linux container and keeps the JSON report. The template is [`ci/gitlab/secure-keys.gitlab-ci.yml`](ci/gitlab/secure-keys.gitlab-ci.yml), and the Step lives in [derian-cordoba/bitrise-step-secure-keys](https://github.com/derian-cordoba/bitrise-step-secure-keys).

### Loading a .env file

`--env-file PATH` (or the `SECURE_KEYS_ENV_FILE` variable, which you can set as an Xcode build setting) loads variables from a dotenv file before anything reads the environment. Variables that are already set win over the file, so CI secrets are never replaced by it. A missing file is an error.

```bash
secure-keys source --env-file .env.development
SECURE_KEYS_ENV_FILE=ci.env secure-keys doctor
secure-keys source --no-env-file      # load no file at all
```

Nothing else is loaded: since 3.0, a `.env` in the current folder is no longer picked up implicitly. The build phase runs from `$SRCROOT`, so a stray `.env` there could supply secret values without you noticing. Pass `--env-file .env` if its values are meant for secure-keys; `secure-keys doctor` warns when it finds a `.env` it didn't load, and reports which file a run loaded.

### 1Password: `source: 1password`

> New in 3.2.0.

Read every secret from one 1Password item, with one field per secret labeled like its name in `keys:`. secure-keys runs `op item get` **once per build** for all of them, and finds `op` on `PATH` or in the Homebrew folders, so it also works in builds started from Xcode.

```yaml
# .secure-keys.yml
environments:
  production:
    source: 1password
    1password:
      vault: Mobile
      item: iOS Production
      section: Keys                 # optional: only fields in this section
      account: my-team.1password.com   # optional: when op is signed in to several accounts
      cli: /usr/local/bin/op        # optional: default op, looked up on PATH and in Homebrew's folders
    keys: [apiKey, mapsKey]
```

- **Sign in once.** On a Mac, turn on *Integrate with 1Password CLI* in the 1Password app (Settings → Developer), and `op` unlocks with Touch ID during the build. In CI, set `OP_SERVICE_ACCOUNT_TOKEN` for a [service account](docs/secret-managers.md#1password) that can read the vault.
- **Errors name the item and the field**: a missing field (`has no field labeled 'mapsKey'`), a label used in several sections (set `section:`), or `op`'s own first error line, such as an item that doesn't exist. Values are never printed, not even when `op` prints something unexpected.
- The item is read with its values (`--reveal`) into memory only. `doctor` checks every secret with the same single call.
- `op` must not wait for input; it is stopped after 30 seconds (time enough for Touch ID).

### AWS Secrets Manager: `source: aws`

> New in 3.6.0.

Read every secret from one AWS Secrets Manager secret whose value is a JSON object of names and values (the console's *key/value* secret). secure-keys calls AWS itself, **once per build**, without the AWS CLI or SDK, and in CI it signs in with the job's OIDC token, so no AWS keys are stored anywhere.

```yaml
# .secure-keys.yml
environments:
  production:
    source: aws
    aws:
      secret: mobile/ios/production   # its name or ARN
      region: us-east-1               # optional with an ARN, or with AWS_REGION
      role: arn:aws:iam::123456789012:role/secure-keys-ci   # optional: assumed in CI with the job's OIDC token
      profile: mobile                 # optional: the AWS CLI profile used on a Mac
    keys: [apiKey, mapsKey]
```

Credentials come from the first of these that is available:

1. **A role and an OIDC token**, for CI. `role:` (or `AWS_ROLE_ARN`) is assumed with STS `AssumeRoleWithWebIdentity`, using GitHub Actions' token (the job needs `permissions: id-token: write`), `SECURE_KEYS_AWS_WEB_IDENTITY_TOKEN` (GitLab CI's `id_tokens:`, or any CI that issues one) or `AWS_WEB_IDENTITY_TOKEN_FILE`. The role's trust policy decides which repositories and branches may assume it; the token's audience is `sts.amazonaws.com`.
2. **`AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`** (and `AWS_SESSION_TOKEN`), as `aws-actions/configure-aws-credentials` or any CI sets them.
3. **The AWS CLI's profile**, for a Mac: `aws configure export-credentials` resolves `profile:` (or `AWS_PROFILE`, or the default profile), including IAM Identity Center (SSO) after `aws sso login`. It needs AWS CLI 2.9 or later, found on `PATH` or in the Homebrew folders.

The role, or the user, needs `secretsmanager:GetSecretValue` on the secret (and `kms:Decrypt` with a customer managed key):

```yaml
# .github/workflows/release.yml
permissions:
  id-token: write   # lets the job ask GitHub for an OIDC token
  contents: read
```

- **Errors name AWS's error**, such as `AccessDenied` from STS, or `ResourceNotFoundException` and where the credentials came from, and a missing key (`has no key 'mapsKey'`). Values are never printed, not even when AWS answers something unexpected.
- The secret is read into memory only. `doctor` checks every secret with the same single call.
- `AWS_ENDPOINT_URL_SECRETS_MANAGER`, `AWS_ENDPOINT_URL_STS` and `AWS_ENDPOINT_URL` replace AWS's endpoints, as in the AWS SDKs: for a VPC endpoint, or LocalStack. `https_proxy` is honoured.

### HashiCorp Vault: `source: vault`

> New in 3.6.0.

Read every secret from one Vault KV secret, with one key per secret name. secure-keys calls Vault's HTTP API itself, **once per build**, without the `vault` CLI, and in CI it logs in with the job's OIDC token, so no Vault token is stored anywhere.

```yaml
# .secure-keys.yml
environments:
  production:
    source: vault
    vault:
      address: https://vault.example.com:8200   # optional with VAULT_ADDR
      path: mobile/ios/production               # the secret, under the mount
      mount: secret                             # optional: the KV mount (default secret)
      kv_version: 2                             # optional: 1 or 2 (default 2)
      namespace: admin                          # optional: Vault Enterprise or HCP Vault, or VAULT_NAMESPACE
      role: secure-keys-ci                      # optional: the JWT role CI logs in to with its OIDC token
      auth_mount: jwt                           # optional: where the JWT auth method is mounted (default jwt)
      audience: vault                           # optional: the audience the role expects (default vault)
    keys: [apiKey, mapsKey]
```

The token comes from the first of these that is available:

1. **A JWT role and an OIDC token**, for CI: `role:` is logged in to at `auth/<auth_mount>/login`, with GitHub Actions' token for `audience:` (the job needs `permissions: id-token: write`) or `SECURE_KEYS_VAULT_ID_TOKEN` (GitLab CI's `id_tokens:`, or any CI that issues one). The role's `bound_audiences` and `bound_claims` decide which repositories and branches may log in.
2. **`VAULT_TOKEN`**, as `hashicorp/vault-action` or any CI sets it.
3. **`~/.vault-token`**, which `vault login` writes on a Mac.

The token's policy needs `read` on the secret (`secret/data/mobile/ios/production` for KV v2). `VAULT_CACERT` points to a PEM file of certificate authorities, for a Vault with a private CA.

- **Errors name Vault's own message**, such as `permission denied` or a claim that doesn't match the role, the path and where the token came from, and a missing key (`has no key 'mapsKey'`). Values and tokens are never printed.
- The secret is read into memory only. `doctor` checks every secret with the same single call.

### External secret managers: `source: command`

> New in 3.2.0.

An environment can read each value by running your secret manager's CLI, so the values stay in 1Password, AWS, Vault or wherever your team keeps them, and each developer and CI job uses the sign-in they already have (SSO, Touch ID, an AWS profile, an OIDC role). Put `{name}` where the secret's name goes:

```yaml
# .secure-keys.yml
environments:
  production:
    source: command
    command: op read "op://Mobile/iOS Production/{name}"
    keys: [apiKey, mapsKey]          # required: only these are read and embedded
    server_only: [stripeSecretKey]
```

`secure-keys source --env production` runs the command once per name in `keys:` and embeds what it prints, without its final newline. `{name}` is the name exactly as written in `keys:`.

The table shows the command for each manager. [`docs/secret-managers.md`](docs/secret-managers.md) has a full recipe for each one: how to organize the secrets, signing in on a Mac, a wrapper script for teams, the permissions to grant, and a GitHub Actions job that signs in with OIDC instead of stored keys.

| Manager | `command:` |
|---|---|
| 1Password | `op read "op://Mobile/iOS Production/{name}"`, though [`source: 1password`](#1password-source-1password) reads them all in one call |
| AWS Secrets Manager | `aws secretsmanager get-secret-value --secret-id mobile/ios/{name} --query SecretString --output text`, though [`source: aws`](#aws-secrets-manager-source-aws) reads them all in one call, with OIDC in CI |
| AWS Systems Manager Parameter Store | `aws ssm get-parameter --name /mobile/ios/{name} --with-decryption --query Parameter.Value --output text` |
| HashiCorp Vault (KV v2) | `vault kv get -mount=secret -field={name} mobile/ios`, though [`source: vault`](#hashicorp-vault-source-vault) reads them all in one call, with OIDC in CI |
| Doppler | `doppler secrets get {name} --plain --project ios --config prd` |
| Infisical | `infisical secrets get {name} --plain --env=prod --path=/ios --projectId=<id>` (keep `--plain`) |
| Google Secret Manager | `gcloud secrets versions access latest --secret={name} --project=my-project` |
| Azure Key Vault | `az keyvault secret show --vault-name my-vault --name {name} --query value -o tsv` |

- **No shell is involved.** The command is split into arguments like a shell would (quotes work), `{name}` is replaced inside each argument, and the program is run directly. Pipes, `$VARIABLES` and `~` are not expanded; wrap the command in a script if you need them.
- **Use an absolute path in Xcode, or a wrapper script.** Builds started from Xcode run their phases with a minimal `PATH`, so write `/opt/homebrew/bin/op`, not `op`. A relative path such as `scripts/read-secret {name}` runs a script from the project folder, which can set `PATH` and variables and unpack JSON. See [the wrapper script](docs/secret-managers.md#the-wrapper-script).
- **The program must not wait for input.** Its standard input is closed, and it is stopped after 30 seconds. Sign in beforehand (`op signin`, `aws sso login`, `vault login`), or use the manager's service-account or CI integration.
- **Errors show the program's name, its exit status and the first line of its error output**, never the full command. Values are never printed.
- **Every build runs the command for every secret**, so a network round trip per secret is added to each build. Consider the Keychain (`source: keychain`) for the configuration you build all day, and a command for Release and CI.
- **User script sandboxing** can block the CLI from reading its configuration and sign-in state, as it can block the Keychain. If the phase fails that way, reinstall it with `--disable-script-sandboxing`; `doctor` warns when sandboxing is on.
- `secure-keys doctor --env production` runs the command for each secret and reports the ones that fail, with the program's error. `secure-keys keys` manages the Keychain only, so it refuses a command environment.

[`fixtures/SecretManagers`](fixtures/SecretManagers) reads the same secrets with `source: command`, `1password`, `aws` and `vault`, against local stand-ins for each, so `make managers-check` needs no account or network.

## Multiple environments

Use one `.secure-keys.yml` for every environment. Each build configuration picks its environment through the `SECURE_KEYS_ENV` build setting.

```mermaid
flowchart LR
    D["Debug"] -- "SECURE_KEYS_ENV=development" --> DEV["development<br/>source: keychain"]
    R["Release"] -- "SECURE_KEYS_ENV=production" --> PROD["production<br/>source: environment"]
    DEV --> F["SecureKeys.swift"]
    PROD --> F
```

```bash
secure-keys env init                       # writes a .secure-keys.yml template
secure-keys source install --target YourApp --environments Debug=development,Release=production
```

```yaml
# .secure-keys.yml
environments:
  development:
    identifier: my-app-dev      # Keychain service (local) or env var holding the key list (CI)
    source: keychain
    keys: [apiKey, debugToken, analyticsKey]

  production:
    identifier: my-app-prod
    source: environment
    keys: [apiKey, analyticsKey]
    server_only: [stripeSecretKey]   # source refuses to embed these
```

| Field | Purpose |
|---|---|
| `identifier` | Keychain service name (local), or the environment variable holding the key list (CI). In CI, `my-app-prod` is read as `MY_APP_PROD` |
| `delimiter` | Separator for key lists stored as one string (default `,`) |
| `source` | `keychain`, `environment`, `command` ([external secret managers](#external-secret-managers-source-command)), `1password` ([1Password](#1password-source-1password)), `aws` ([AWS Secrets Manager](#aws-secrets-manager-source-aws)) or `vault` ([HashiCorp Vault](#hashicorp-vault-source-vault)). Any other value is an error |
| `command` | With `source: command`, the command that prints one secret's value, with `{name}` where the name goes |
| `1password` | With `source: 1password`: `vault` and `item` (required), `section`, `account` and `cli` |
| `aws` | With `source: aws`: `secret` (required), `region`, `role` and `profile` |
| `vault` | With `source: vault`: `path` (required), `address`, `mount`, `kv_version`, `namespace`, `role`, `auth_mount` and `audience` |
| `keys` | Secret names, as a YAML list or a delimited string. Required with `source: command`, `source: 1password`, `source: aws` and `source: vault` |
| `server_only` | Names that must never be embedded in an app |

Other `env` commands:

```bash
secure-keys env list                          # environment names
secure-keys env diff development production   # compare config and key lists
```

```text
Comparing: development → production
──────────────────────────────────────────────────────────────────────
    Configuration: identical

    Keys (development: 3, production: 2):
        ✓ apiKey
        ✓ analyticsKey
        − debugToken (only in development)
──────────────────────────────────────────────────────────────────────
```

## Organization policy

> New in 3.6.0.

A security team sets the rules once, in `.secure-keys-policy.yml`, and every app follows them. The build fails, `source install` and `source phase` refuse, and `doctor` reports each broken rule with its fix. Every section is optional; a rule that isn't set restricts nothing.

```yaml
# .secure-keys-policy.yml
version: 1

sources:
  allowed: [keychain, aws, vault, 1password]   # what any environment may read from
  ci: [aws, vault]                             # what CI builds must read from: no plain CI variables

secrets:
  forbidden: ["*SecretKey", "stripe*"]         # names no app embeds (case-insensitive globs)

generation:
  allow_production: false       # refuse --allow-production
  script_sandboxing: required   # refuse --disable-script-sandboxing, and a target with the sandbox off
  redaction: strict             # the least: none (default), redacted or strict

analytics: forbidden            # allowed (default), forbidden or required

rotation:
  max_age: 180d                 # no secret older, and no project limit above it (see Key rotation)
  unknown_age: fail             # allow (default) or fail a secret whose source keeps no change date
  enforce: doctor               # doctor (default) or build: also fail builds on an overdue secret

secure_keys:
  minimum_version: 3.6.0
```

| Command | Checks |
|---|---|
| The build (`secure-keys source`) | Sources, names, `--allow-production`, analytics and the version. In a build started by Xcode, also the target's sandbox and `--strict` flags, from the build settings Xcode gives the phase |
| `source install`, `source phase` | The sandbox and redaction options, analytics and the version, before touching the project |
| `doctor` | Everything, with each target's build settings, in an *Organization policy* group |

- **Where it is read from:** `--policy PATH` or `SECURE_KEYS_POLICY` (the file must exist), else `.secure-keys-policy.yml` in the current folder, which is the project folder in the build phase.
- **Strict parsing:** an unknown version, section or key, or an invalid value, is an error, so a typo never turns a rule off.
- **No way around it from the command line.** Protect the file with `CODEOWNERS` and code-owner review, or have CI check out a central policy repository and copy its file over `.secure-keys-policy.yml`, so app teams can't loosen it. The [documentation site](https://derian-cordoba.github.io/secure-keys/policy.html) has both setups.
- **The build phase lists the policy as an input.** Xcode's user script sandbox lets the phase read only the files it declares, so `source install` and `source phase` add `.secure-keys-policy.yml` to the phase's inputs when the file exists. Commit the policy before installing the phase, or install it again afterwards; `doctor` fails a sandboxed phase that doesn't list it. For the same reason, a sandboxed build can't read a `SECURE_KEYS_POLICY` outside the project: copy that file over `.secure-keys-policy.yml` instead. A policy the build can't read fails the build; it is never skipped.
- **A complete example.** [`fixtures/EnterpriseApp`](fixtures/EnterpriseApp) builds Debug from the Keychain, Staging from Vault and Release from AWS under a strict policy, and `make policy-check` breaks each rule to show the refusal.
- Errors name the file and every broken rule at once, never a secret value: `The organization policy (.secure-keys-policy.yml) forbids this: CI builds must read secrets from aws or vault, not 'environment'`.

### A central policy: `extends:`

> New in 3.7.0.

With many apps, keep one policy that the security team owns and have each repository's file extend it. The central policy is a floor: the repository's file can only tighten it.

```yaml
# .secure-keys-policy.yml in the app's repository
version: 1
extends:
  url: https://security.example.com/secure-keys/base.yml
  sha256: 9f2c…                  # optional: pin the exact file
  token_env: ORG_POLICY_TOKEN    # optional: a variable holding a bearer token, for a private host
# or: extends: { path: ../org-policy/base.yml }   # relative to this file (a submodule, a CI checkout)

secrets:
  forbidden: ["legacy*"]         # adds to the central list
```

- **Builds never touch the network.** `secure-keys policy pull` downloads the central policy into the git-ignored `.secure-keys/policy/` folder, and every command reads that copy. Without one, the build fails with `run 'secure-keys policy pull'`. The GitHub Action (`policy-pull: true`, the default) and the GitLab template (`SECURE_KEYS_SETUP_POLICY_PULL`) pull before `doctor` whenever the file has `extends:`. Pull locally when `doctor` says the copy is more than 7 days old.
- **From a private GitHub repository:** the raw URL (`https://raw.githubusercontent.com/ORG/REPO/main/base.yml`) or the API URL (`https://api.github.com/repos/ORG/REPO/contents/base.yml`, also on GitHub Enterprise Server), with a fine-grained token that can read the repository's contents in `token_env:`. A page URL (`github.com/…/blob/…`) serves a web page and is refused. GitHub answers 404 for a file the token can't read, and `pull` says to check the path and the token.
- **Tampering fails.** A pulled copy that doesn't match `sha256:`, or that changed after it was pulled, is an error. `pull` refuses a download that doesn't match the pin, isn't valid, or contradicts the repository's file, and keeps nothing. Only HTTPS is accepted, without redirects or credentials in the URL, up to 64 KiB.
- **The tightest value wins.** `sources` keep only the sources both allow, `secrets.forbidden` adds up, `false`, `required`, the stronger redaction, `fail` and `build` win, the shorter `max_age` and the later `minimum_version` win. Two files that contradict each other (no source in common, analytics both forbidden and required) are an error.
- **The build phase lists the central policy too:** `.secure-keys/policy/base.yml` and `lock.json`, or the `path:`. `doctor` fails a sandboxed phase that doesn't.
- **One level:** a central policy can't extend another.

Where to keep it:

| Host | `extends:` |
|---|---|
| A private GitHub repository | `url: https://raw.githubusercontent.com/ORG/REPO/main/secure-keys/base.yml` |
| GitHub's API (also GitHub Enterprise Server) | `url: https://api.github.com/repos/ORG/REPO/contents/secure-keys/base.yml` |
| A private GitLab project | `url: https://gitlab.com/api/v4/projects/ORG%2FREPO/repository/files/secure-keys%2Fbase.yml/raw?ref=main` |
| Any HTTPS server | `url: https://security.example.com/secure-keys/base.yml` |
| A git submodule, or a checkout CI makes | `path: org-policy/base.yml` |

The first time, and in CI before every build:

```bash
export ORG_POLICY_TOKEN=…                  # a token that can read the policy
secure-keys policy pull                    # prints the sha256, to pin it if you want
secure-keys source install --target App    # once: the phase now lists the copy as an input
```

```yaml
# .github/workflows/release.yml
- uses: derian-cordoba/secure-keys@v3      # policy pull, then doctor
  env:
    ORG_POLICY_TOKEN: ${{ secrets.ORG_POLICY_TOKEN }}
```

Without a pin, every pull takes the current file, so a new rule reaches each app at its next CI run, and `doctor` warns about a copy more than 7 days old. With `sha256:`, a change reaches an app only when its repository updates the pin, in a reviewed pull request. Point a pinned URL at a tag or a commit, not a branch.

### Exceptions

> New in 3.7.0.

When an app can't follow a rule yet, an exception lets it through, with a ticket, an owner and an expiry date. It lives in the repository's file, which `CODEOWNERS` gives to the security team, so every exception is approved in a pull request.

```yaml
exceptions:
  - rule: secrets.forbidden           # a rule id, below
    names: [legacyStripeKey]          # optional scope: names, configurations, targets
    reason: Moving the charge call to the backend
    ticket: SEC-1234
    owner: payments-team
    expires: 2027-03-31               # the last day it applies
```

- **Never hidden.** The build prints `warning: policy exception SEC-1234 waives secrets.forbidden (legacyStripeKey) until 2027-03-31: …`, which Xcode shows as a build warning. `doctor` shows the waived rule as a warning, warns 14 days before an exception expires, and warns about an expired one. Once it expires, the rule fails again.
- **Scoped.** With `names:` (for `secrets.forbidden` and the `rotation` rules) or `configurations:` (for `generation.script_sandboxing`), only those are waived and the rest of the rule still applies. With `targets:` (for `generation.script_sandboxing` and `generation.redaction`), it applies only to those Xcode targets. Without a scope it waives the whole rule. A scope on any other rule is an error.
- **Rule ids:** `sources.allowed`, `sources.ci`, `secrets.forbidden`, `generation.allow_production`, `generation.script_sandboxing`, `generation.redaction`, `analytics.mode`, `rotation.max_age`, `rotation.overdue`, `rotation.unknown_age`, `secure_keys.minimum_version`.
- **The central policy sets the rules for exceptions:**

  ```yaml
  # base.yml
  exceptions_policy:
    local: allowed        # or forbidden: no exceptions in repositories
    max_days: 90          # none may expire later than this many days from today
    not_waivable: [secure_keys.minimum_version]
  ```

  A file that breaks them is an error. A file without `extends:` may set `exceptions_policy:` for itself. Exceptions in the central policy aren't supported yet.

One exception of each kind:

```yaml
exceptions:
  - rule: sources.ci                     # the whole rule, while the release job moves to Vault
    reason: Moving the release job to Vault with OIDC
    ticket: SEC-1188
    owner: mobile-platform
    expires: 2027-01-31
  - rule: generation.script_sandboxing   # Debug builds only; Release keeps the sandbox
    configurations: [Debug]
    reason: The Debug-only mock server writes outside the sandbox
    ticket: SEC-1301
    owner: mobile-platform
    expires: 2027-01-05
  - rule: generation.redaction           # one target only
    targets: [WeatherWidget]
    reason: The widget logs through a vendor SDK that prints its arguments
    ticket: SEC-1320
    owner: widgets-team
    expires: 2027-02-15
  - rule: rotation.max_age               # one key may keep a longer limit than the cap
    names: [mapsKey]
    reason: The maps vendor rotates keys yearly
    ticket: SEC-1402
    owner: maps-team
    expires: 2027-03-01
```

What `doctor` shows, with one exception in force and one ending soon:

```text
Organization policy
  ! secrets             waived by SEC-1234 (payments-team, until 2027-02-25) for legacySecretKey (Moving the charge call to the backend)
      → Allowed until 2027-02-25 by exception SEC-1234 in the organization policy; fix it before then, or the rule applies again
  ! Exception SEC-1301  expires in 9 days (2027-01-05): generation.script_sandboxing applies again after that
      → Fix what generation.script_sandboxing reports before the exception ends, or ask mobile-platform to renew SEC-1301 with whoever owns the policy
```

`secure-keys policy show` prints the policy in effect: where it comes from, every rule and each exception with its state (`--format json` for audits):

```text
Organization policy: .secure-keys-policy.yml (extends ../org/base.yml)
Central policy: ../org/base.yml

Rules:
  secure_keys.minimum_version  3.6.0
  sources.allowed              keychain, command, vault, aws
  secrets.forbidden            *SecretKey, *AdminToken, legacy*
  generation.allow_production  false
  generation.redaction         redacted
  analytics                    forbidden
  rotation.max_age             90d

Exceptions:
  SEC-1234  secrets.forbidden (legacySecretKey), payments-team, until 2027-02-25 [active]
    Moving the charge call to the backend
```

The [documentation site](https://derian-cordoba.github.io/secure-keys/policy.html#central) has more: hosting on GitHub and GitLab, pinning, CI, how the two files combine, every error message, and the life of an exception.

Three fixtures run all of this end to end: [`fixtures/CentralPolicy`](fixtures/CentralPolicy) (`make central-check`: pulling from a stand-in host, tampering, merging), [`fixtures/PolicyExceptions`](fixtures/PolicyExceptions) (`make exceptions-check`: every scope, date boundary and malformed entry) and [`fixtures/CentralPolicyApp`](fixtures/CentralPolicyApp) (`make sandbox-check`: real Xcode builds inside the script sandbox). The first two run on Linux too.

## Key rotation

> New in 3.6.0.

Assume a key shipped in an app will leak eventually, and rotate it on a schedule. secure-keys tracks how old each value is, from the date its store records when the value last changed. It never reads the value for that.

```yaml
# .secure-keys.yml
environments:
  production:
    source: aws
    aws:
      secret: mobile/ios/production
    keys: [apiKey, mapsKey, sentryDsn]
    rotation:
      max_age: 90d          # every secret of the environment
      keys:
        sentryDsn: 180d     # one secret's own limit
```

A limit is a whole number followed by a unit. Letter case and a space before the unit don't matter (`90D`, `90 d`):

| `max_age` | Means | Due soon from | Overdue after |
|---|---|---|---|
| `1min` | 1 minute | 45 seconds | 60 seconds |
| `30min` | 30 minutes | 22 minutes 30 seconds | 30 minutes |
| `12h` | 12 hours | 9 hours | 12 hours |
| `7d` | 7 days | 5 days 6 hours | 7 days |
| `90d`, or the number `90` | 90 days | 76 days | 90 days |
| `12w` | 12 weeks (84 days) | 70 days | 84 days |
| `1y` | 365 days | 351 days | 365 days |

- **Due soon** starts 14 days before the limit, or in its last quarter when the limit is shorter than 56 days. **Overdue** means older than the limit, even by one second.
- `min` and `h` are for trying the schedule out (see `fixtures/RotationClock` below). A real key wants days, weeks or years.
- **Refused:** seconds (`30s`), a bare `m` (`3m` could mean minutes or months: write `3min`, or `90d` for about three months), fractions (`1.5d`, so write `36h`), and zero (`0d`). Each is a configuration error, never a silent default.
- **The policy's `rotation.max_age` takes the same values,** and the two are compared exactly: under a `180d` cap, `26w` (182 days) is refused and `25w` (175 days) passes.
- **Ages are reported in words,** rounded down: `45 seconds`, `1 minute 3 seconds` (minutes keep their seconds under an hour), `23 hours`, `100 days`. A value changed less than a day ago also shows the time, in UTC: `changed 49 seconds ago (2026-12-24 06:37 UTC)`. `doctor --format json` and the inventory give exact seconds instead: `"age_seconds": 2592000, "max_age_seconds": 7776000` is 30 days old against a 90-day limit.

| Source | Where the date comes from |
|---|---|
| `keychain` | The Keychain item's modification date (no access prompt) |
| `aws` | The current version's `CreatedDate`, from the same `GetSecretValue` call |
| `vault` | KV v2's `metadata.created_time`, from the same read (KV v1 keeps none) |
| `1password` | The item's `updated_at`, from the same `op item get` |
| `environment`, `command` | None: the age is unknown |

Each date is for the whole secret or item. With AWS, Vault and 1Password, the names it holds share one date.

- **`doctor`** has a *Rotation* group. It passes a recent secret, warns 14 days before the limit (or a quarter of a shorter one), and fails an overdue secret with the way to rotate it. `doctor --format json` adds a `rotation` list (name, status, `changed_at`, `age_seconds`, `max_age_seconds`) for compliance dashboards.
- **The build warns** about an overdue or soon-due secret and still builds, so an old key never blocks a hotfix. In Xcode, the warning shows as a build warning. The organization policy can make it fail the build instead (`rotation.enforce: build`).
- **`secure-keys keys rotate apiKey`** replaces a Keychain value with a different one, from a hidden prompt or stdin. It refuses the same value, since rotating means a new value from the provider. For a secret manager, it prints where to change the value, keeping it out of shell history: `vault kv patch … apiKey=-`, or `aws secretsmanager put-secret-value --secret-string file://…`.
- **`secure-keys keys list`** shows when each value changed, and whether it's due or overdue.
- **The inventory.** Each build writes `.secure-keys/inventory.json`, which is git-ignored and readable by you only. It holds the environment, configuration, app version and build, and each secret's name, change date, age and limit, never a value or a hash of one. Keep it as a CI artifact to tell which releases carry a key you have since rotated. The build phase declares it as an output when rotation is configured, so install the phase again after adding `rotation:`; a sandboxed build skips the file with a warning until then.
- **The organization policy** caps every secret's age with `rotation.max_age`, which also applies to projects without `rotation:`. It refuses a project limit above the cap, and with `unknown_age: fail` it fails a secret whose source keeps no date.

To watch the whole schedule in about a minute, run `make clock` in [`fixtures/RotationClock`](fixtures/RotationClock). Its limits are 1 and 2 minutes, and it checks each state against the real Keychain as the clock passes it.

## fastlane

The [`secure_keys` plugin](https://github.com/derian-cordoba/fastlane-plugin-secure_keys) runs secure-keys from your lanes. It depends on the `secure-keys` gem, so `bundle install` installs the CLI with it.

```bash
bundle exec fastlane add_plugin secure_keys
bundle exec fastlane run secure_keys_install target:MyApp   # once, then commit the project
```

```ruby
lane :beta do
  secure_keys(target: "MyApp", environment: "production")   # stops here with every missing secret
  build_app(scheme: "MyApp")
  upload_to_testflight
end
```

- **`secure_keys`** (or `setup_secure_keys`) finds secure-keys (in your bundle, then on `PATH` or in Homebrew) and exports `SECURE_KEYS_COMMAND`, so the build phase that gym runs uses the same copy. Then it runs `doctor`. With `install: true`, it first adds the build phase when it's missing. In CI, a change to the project stops the lane, since it would be lost.
- **`secure_keys_install`** adds the build phase, with `environments`, `strict` and the other install options.
- **`secure_keys_validate`** runs `validate scan` or `lint`, and can save a JSON or SARIF report.

Builds started from Xcode (⌘B) don't go through fastlane, so they need a `secure-keys` that Xcode finds, such as Homebrew's. The [fastlane page](https://derian-cordoba.github.io/secure-keys/fastlane.html) has complete lanes (TestFlight, environments, GitHub Actions, pull request checks), every option, and recommendations.

## Secret-access analytics

> [!NOTE]
> New in 3.1.0.

Debug builds, or whichever configurations you choose, can report when client code reads a secret: which ones are actually used, how often, and in which build. An event carries an **opaque ID** for the secret, such as `sk_3f9a1c0e7b2d4a6f`, never its name or value. That keeps the guarantee that secret names don't appear in the app.

```yaml
# .secure-keys.yml
analytics:
  enabled: true
  configurations: [Debug]        # builds that include the hook (default: Debug only)
  report: first_per_launch       # each secret once per launch, or every_read
  sample_rate: 1.0               # fraction of reads reported with every_read
  event_name: secure_keys_access # what the built-in platform reporters log
```

```bash
secure-keys analytics init                                      # create the salt (Keychain)
secure-keys analytics salt | gh secret set SECURE_KEYS_ANALYTICS_SALT   # same IDs in CI
secure-keys analytics names sk_3f9a1c0e7b2d4a6f                 # which secret is that?
```

- **How the IDs work:** each ID is an HMAC-SHA256 of the secret name, keyed with a salt that never goes into the app. CI reads the salt from `SECURE_KEYS_ANALYTICS_SALT`, and your machine reads it from the Keychain. IDs stay stable while the salt stays the same. A new salt (`analytics init --force`) changes every ID, so dashboards start over.
- **Reading IDs back:** generation writes the map from IDs to names to `.secure-keys/access-ids.json`. It's git-ignored, owner-readable only and never compiled into the app. `analytics names` reads it.
- **Checking the setup:** `secure-keys doctor` reports whether analytics is on and where the salt comes from, and tells you what to run when it's missing.

**In the app:** configure analytics once, at launch. With `enabled: true`, every build gets the API below, so the same code compiles in Debug and Release. Only builds of a configuration listed under `configurations` report anything. In other builds `SecureKeys.Analytics.isActive` is `false`, and the file has no reporting calls and no secret IDs. With analytics off, the generated file has no analytics code at all.

```swift
// Built in: logs each read with os_log (ID only) and counts events in memory
let local = SecureKeys.Analytics.LocalReporter()
SecureKeys.Analytics.configure(reporter: local)
print(local.eventCounts())   // ["sk_3f9a1c0e7b2d4a6f": 1, …]

// Any platform: conform to the Reporter protocol
struct MixpanelReporter: SecureKeys.Analytics.Reporter {
    func report(_ event: SecureKeys.Analytics.Event) {
        Mixpanel.mainInstance().track(event: SecureKeys.Analytics.eventName,
                                      properties: ["secret_id": event.secretID, "configuration": event.configuration])
    }
}
SecureKeys.Analytics.configure(reporters: [local, MixpanelReporter()])

// Your own rule for which reads become events (the default comes from .secure-keys.yml)
struct PaymentsOnly: SecureKeys.Analytics.Policy {
    func shouldReport(_ event: SecureKeys.Analytics.Event) -> Bool { event.secretID == "sk_3f9a1c0e7b2d4a6f" }
}
SecureKeys.Analytics.configure(reporter: MixpanelReporter(), policy: PaymentsOnly())

SecureKeys.Analytics.reset()   // stop reporting
```

Each read passes through three roles, each behind a protocol: a tracker records the read, a **policy** decides whether it becomes an event, and a **reporter** delivers it.

| Built in | Role | What it does |
|---|---|---|
| `FirstReadPolicy` | Policy | Each secret's first read, until analytics is configured again (the `first_per_launch` default) |
| `EveryReadPolicy(sampleRate:)` | Policy | Every read, or a random sample (`every_read`) |
| `LocalReporter` | Reporter | `os_log` at debug level (ID only) plus in-memory counts (`eventCounts()`) |
| `CompositeReporter` | Reporter | Several reporters at once; this is what `configure(reporters:)` uses |
| `FirebaseReporter` | Reporter | Logs `eventName` to Firebase Analytics with `secret_id` and `configuration`. Generated only when the app links `FirebaseAnalytics` (`#if canImport`) |

[`fixtures/AccessAnalytics`](fixtures/AccessAnalytics) builds a small app for Debug and Release with `swiftc` and runs it. `make analytics-check` shows which secrets it reads, by ID, and checks that the stripped binary holds no name, value or salt.

### Platform reporters

Firebase is built in: if your app links `FirebaseAnalytics` (Swift Package Manager or CocoaPods), the generated file includes `FirebaseReporter`.

```swift
SecureKeys.Analytics.configure(reporter: SecureKeys.Analytics.FirebaseReporter())
```

For any other platform, conform to `SecureKeys.Analytics.Reporter`. Each reporter is a few lines:

```swift
import Mixpanel
struct MixpanelReporter: SecureKeys.Analytics.Reporter {
    func report(_ event: SecureKeys.Analytics.Event) {
        Mixpanel.mainInstance().track(event: SecureKeys.Analytics.eventName,
                                      properties: ["secret_id": event.secretID, "configuration": event.configuration])
    }
}

import AmplitudeSwift
struct AmplitudeReporter: SecureKeys.Analytics.Reporter, @unchecked Sendable {
    let amplitude: Amplitude
    func report(_ event: SecureKeys.Analytics.Event) {
        amplitude.track(eventType: SecureKeys.Analytics.eventName,
                        eventProperties: ["secret_id": event.secretID, "configuration": event.configuration])
    }
}

import DatadogRUM
struct DatadogReporter: SecureKeys.Analytics.Reporter {
    func report(_ event: SecureKeys.Analytics.Event) {
        RUMMonitor.shared().addAction(type: .custom, name: SecureKeys.Analytics.eventName,
                                      attributes: ["secret_id": event.secretID, "configuration": event.configuration])
    }
}

// Your own backend: hand the event off, since reporters run on the reading thread
struct BackendReporter: SecureKeys.Analytics.Reporter {
    func report(_ event: SecureKeys.Analytics.Event) {
        Task.detached(priority: .background) { await Telemetry.shared.send(id: event.secretID, at: event.date) }
    }
}
```

Check a platform's limits before you rename the event: `event_name` must already pass Firebase's rule (a letter, then letters, digits or `_`, at most 40 characters), and `secure-keys` rejects any other name.

- **When a read counts:** a read is reported when generated code decrypts a secret. In redacted mode that's each `reveal()` or `withValue`, not merely touching `SecureKeys.apiKey`. Reads before a reporter is set aren't reported.
- **How often:** `.secure-keys.yml` picks the default policy: `first_per_launch` uses `FirstReadPolicy()`, and `every_read` uses `EveryReadPolicy(sampleRate:)`. Pass `policy:` to `configure` to override it.
- **Threads:** the reporter runs on the thread that read the secret, so keep it cheap and hand work off. The registration is thread-safe and compiles under Swift 6 strict concurrency.
- **Configuration:** the build phase takes the configuration from Xcode (`$CONFIGURATION`). When you run `secure-keys source` by hand, pass `--configuration Debug`.
- **Missing salt:** a build that should include the hook but has no salt stops with the command to run, instead of silently leaving the hook out.

## Secret scanning and linting

```mermaid
flowchart LR
    subgraph validate["secure-keys validate"]
        SC["scan<br/>any text file<br/>25+ credential patterns"]
        LI["lint<br/>.swift .m .mm<br/>secrets in print/log calls<br/>+ the same patterns"]
    end
    G["git diff --staged"] --> SC
    G --> LI
    DIR["a folder"] --> SC
    DIR --> LI
    SC --> O["report, optional JSON<br/>exit 1 on findings"]
    LI --> O
```

To see each check at work, run `make scan-check` in [`fixtures/ScanningApp`](fixtures/ScanningApp). It plants each kind of leak in a throwaway git copy and checks that the scan, the lint, the baseline, the SARIF report and the pre-commit hook catch it, with the value masked. It runs on Linux too.

### Scan for hard-coded credentials

```bash
secure-keys validate scan                          # current folder
secure-keys validate scan ./src --output report.json
secure-keys validate scan --staged                 # only staged changes
secure-keys validate scan --extensions .rb,.swift,.go --excludes vendor,tmp,build
```

By default it reads `.swift`, `.m`, `.mm`, `.h`, `.plist`, `.xcconfig`, `.json`, `.yaml`, `.yml`, `.env` files, and common script sources (`.rb`, `.py`, `.js`, `.ts`, `.java`, `.kt`). `--extensions` replaces that list.

**`.xcconfig` files** are read the way Xcode reads them. Their values aren't quoted, so besides the known credential formats, a build setting is reported when its name says it holds a secret (`API_KEY`, `*_SECRET`, `*_TOKEN`, `PASSWORD`, `AUTH`, `CREDENTIAL`, `PRIVATE_KEY`) and its value is a literal: at least 8 characters, no spaces, not `YES`/`NO`. Conditions (`API_KEY[config=Release]`) and `//` comments are understood, and a value that refers to another setting, like `$(inherited)` or `$(SECURE_API_KEY)`, is not reported. Settings end up in `Info.plist` and in the app, so a secret belongs in secure-keys instead:

```xcconfig
API_KEY = 4f9c2b7e1d8a6035e2        // reported: xcconfig_secret, medium
API_KEY = $(API_KEY_FROM_CI)        // not reported: a reference
PRODUCT_BUNDLE_IDENTIFIER = com.example.app
```

### Lint Swift sources

`secure-keys validate lint` flags generated secrets that end up in `print`, `debugPrint`, `dump`, `NSLog`, `os_log`, assertions or `Logger` calls (`.info(`, `.error(`…). That includes `.reveal()` results and the legacy `secretKey` / `decryptedValue` API. It also runs the credential patterns from `scan`.

```swift
// Sources/Client.swift
print("API key: \(key(for: \.apiKey))")                                   // flagged
logger.info("token \(SecureKeys.githubToken)")                           // flagged
request.setValue(key(for: \.apiKey), forHTTPHeaderField: "X-Api-Key")   // fine
```

```text
$ secure-keys validate lint Sources
Linting: Sources
----------------------------------------------------------------------
	Files scanned:  1
	Findings:       2
----------------------------------------------------------------------
	🟠 High:      2
----------------------------------------------------------------------
	HIGH (2):
		🟠 Sources/Client.swift:1:0 [secret_logged] Secret passed to a print or logging call — print(… key(for: \.apiKey) …)
		└ print("API key: \(key(for: \.apiKey))")
		🟠 Sources/Client.swift:2:6 [secret_logged] Secret passed to a print or logging call — .info(… SecureKeys.githubToken …)
		└ logger.info("token \(SecureKeys.githubToken)")
```

Lint checks one line at a time, so a call split across several lines is missed. Redacted mode catches those at compile time. Pass `--type-name` if you generate with a custom `--type-name`.

### False positives and CI reports

**Ignore one line** with a `secure-keys:ignore` comment. It works in any language and for both `scan` and `lint`:

```swift
let sample = "sk_test_51Hxxxxxxxxxxxxxxxxxxxx" // secure-keys:ignore
```

**Accept existing findings with a baseline,** so only new ones fail:

```bash
secure-keys validate scan --update-baseline    # writes .secure-keys-baseline.json; review and commit it
secure-keys validate scan                      # uses it automatically, and reports "Accepted: N"
secure-keys validate lint --baseline config/lint-baseline.json
```

Each entry records the file, line and type, and a fingerprint of the file, the type and the *masked* line. The fingerprint leaves out the line number, so moving code keeps a finding accepted, while editing the flagged line makes it new again. The raw value never goes into the file, which also means a different value of the same length in the same spot stays accepted. Review baseline changes like code.

**Upload findings to GitHub code scanning** as SARIF. Locations use 1-based columns, and messages carry only masked text:

```yaml
- name: Scan for secrets
  run: bundle exec secure-keys validate scan --output secure-keys.sarif   # .sarif implies --format sarif
  continue-on-error: true
- uses: github/codeql-action/upload-sarif@v3
  with:
    sarif_file: secure-keys.sarif
```

### Verify the shipped binary

`scan` and `lint` read your sources. `validate binary` reads what you're about to ship (an `.app`, `.ipa`, `.xcarchive`, `.xcframework`, `.framework` or `.appex`, or a single file) and looks for what secure-keys keeps out of it. It catches a value pasted into an `.xcconfig` that ends up in `Info.plist`, a `.env` dragged into *Copy Bundle Resources*, or a dependency with a hard-coded key.

```bash
xcodebuild -scheme MyApp -configuration Release -archivePath build/MyApp.xcarchive archive
secure-keys validate binary build/MyApp.xcarchive --env production
secure-keys validate binary build/MyApp.ipa --env production    # after -exportArchive
```

| Check | Looks for | Needs |
|---|---|---|
| B1 | Each secret's value, as UTF-8, UTF-16LE and Base64 | The values, read as the build reads them (`--env`, `--ci`, `--identifier`) |
| B2 | Each whole AES key, in one piece | The generated file that built the app (`--generated`, default `.secure-keys/Generated/SecureKeys.swift`) |
| B3 | The analytics salt, as text and hex | The salt, when `.secure-keys.yml` turns analytics on |
| B4 | `.env*`, `.secure-keys.yml`, `.secure-keys-policy.yml`, `.secure-keys/` and `.xcconfig` files in the bundle | Nothing |

```text
$ secure-keys validate binary MyApp.app --env production
secure-keys validate binary: MyApp.app (42 files)

  ✗ the value of apiKey (UTF-8): MyApp.app/Config.plist+0x2c
  ✗ a configuration file that must not ship: MyApp.app/.env

Too short to look for (under 8 bytes, they match by chance): pin

2 findings: the app holds what secure-keys keeps out of it.
```

- **It exits 1 on a finding** (B1–B3 are critical, B4 high), so it can gate a release in CI right after the build.
- **It never prints a value.** A finding names the secret, the encoding, the file inside the bundle and the byte offset. Values are read into memory for the audit, as the build reads them, and nothing else.
- **What didn't run is reported, never passed.** Without the generated file, B2 is listed under "Not checked"; a value the source doesn't have is listed by name. `--no-values` reads no secret value or salt, for a fork's pull request, which has none: B2 and B4 still run.
- **Values shorter than 8 bytes aren't looked for,** because a few bytes match by chance in any large binary. Base64 is checked for values of 12 bytes or more.
- **What it reads.** A folder is read whole, without following symbolic links. An `.xcarchive` is read without its `dSYMs/`, which never ship (`--include-dsyms` adds them). An `.ipa` is unzipped into a private temporary folder that is always removed; it's refused, before anything is unzipped, when an entry would land outside that folder (`../`, an absolute path) or be written through a symbolic link, or when it unzips to more than 4 GiB. Its own symbolic links aren't unzipped. Files are named from what you passed: `MyApp.ipa/Payload/MyApp.app/Info.plist`.
- **Limitations.** A short string hard-coded in Swift (15 bytes or less) may be compiled into instructions rather than stored as bytes, so it can escape B1; secure-keys' own values never exist in plaintext. Compressed resources (`Assets.car`) aren't decoded.

[`fixtures/ShippedApp`](fixtures/ShippedApp) builds a small app with `swiftc`, checks that the audit passes it, then plants each leak in a copy and checks that it's found (`make binary-check`, on a Mac). `make ios-check` builds SwiftUIApp's device and simulator `.app`, its `.xcarchive`, an `.ipa` and an `.xcframework` with full Xcode, audits each, then plants a leak in each.

### Run both before every commit

```bash
secure-keys hooks install                                     # writes the pre-commit hook
secure-keys hooks install --command "bundle exec secure-keys" # with Bundler
secure-keys hooks uninstall
```

The hook runs `validate scan --staged` and `validate lint --staged`, so a commit that adds a credential, or prints a secret, is stopped before it exists. Skip it once with `git commit --no-verify`.

- **Where it goes:** the folder `git rev-parse --git-path hooks` reports, so `core.hooksPath` and worktrees work.
- **Choosing the command:** set `SECURE_KEYS_COMMAND` to run another secure-keys without reinstalling.
- **An existing hook:** `install` refuses to overwrite a `pre-commit` hook it didn't write. `--force` replaces it after saving a backup (`pre-commit.secure-keys-backup`).
- **Removing it:** `uninstall` removes the hook only if secure-keys wrote it.

If you already have a hook, add this line to it instead:

```sh
secure-keys validate scan --staged && secure-keys validate lint --staged
```

| Exit code | Meaning |
|---|---|
| `0` | No findings |
| `1` | At least one finding |

<details>
<summary>Detected credential patterns</summary>

| Pattern | Severity |
|---|---|
| GitHub personal / OAuth / App / refresh token | high |
| AWS access key ID | critical |
| AWS secret access key | critical |
| Google Cloud API key | high |
| Google OAuth token | high |
| Stripe secret key (live / test) | critical |
| Stripe publishable / restricted key | medium / high |
| Slack bot / app / webhook token | high / medium |
| JWT token | medium |
| PEM / RSA / EC / OpenSSH private key | critical |
| Generic API key assignment | medium |
| Generic secret / password assignment | medium |
| Firebase API key | medium |
| Twilio API key / Account SID | high / low |
| SendGrid API key | high |
| Mailchimp API key | medium |
| Square access token | high |
| PayPal Braintree access token | critical |
| Heroku API key | high |
| Base64-encoded secret | low |
| Secret in an `.xcconfig` build setting (unquoted literal) | medium |
| Suspicious assignment (catch-all) | low |
| Secret passed to a print or logging call (`lint` only) | high |

</details>

<details>
<summary>Scanner configuration (environment variables)</summary>

Both the bare name and the `SECURE_KEYS_` prefix work.

| Environment variable | Default | Description |
|---|---|---|
| `SECURE_KEYS_API_KEY_LENGTH` | `20` | Minimum API key length |
| `SECURE_KEYS_TOKEN_LENGTH` | `20` | Minimum token length |
| `SECURE_KEYS_SECRET_LENGTH` | `16` | Minimum secret length |
| `SECURE_KEYS_PASSWORD_LENGTH` | `12` | Minimum password length |
| `SECURE_KEYS_KEY_LENGTH` | `16` | Minimum generic key length |
| `SECURE_KEYS_SCAN_EXTENSIONS` | `.swift,.m,...,.plist,.xcconfig` | File extensions to scan |
| `SECURE_KEYS_SCAN_EXCLUDES` | `.git,node_modules,Pods,...` | Names to exclude |
| `SECURE_KEYS_MAX_SCAN_DEPTH` | `10` | Maximum folder depth |
| `SECURE_KEYS_MIN_ENTROPY_THRESHOLD` | `3.0` | Shannon entropy threshold for `check_entropy` |

</details>

## Swift macros (optional package)

`swift/SecureKeysMacros` is a separate Swift package with helpers for **your own** types and literals. It holds no secrets, and the generated file doesn't depend on it. Add it with **File → Add Package Dependencies → Add Local…**, or as a SwiftPM path dependency.

```swift
import SecureKeysMacros

@Redacted
struct Session {
    let userID: String
    @Sensitive let accessToken: String
}

print(Session(userID: "42", accessToken: "…"))
// Session(userID: "42", accessToken: <redacted>)

let host = #obfuscated("internal-api.example.com")   // not visible to `strings`
```

<details>
<summary>What <code>@Redacted</code> expands to</summary>

```swift
extension Session: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var description: String {
        "Session(userID: \(String(reflecting: self.userID)), accessToken: <redacted>)"
    }

    var debugDescription: String {
        description
    }

    var customMirror: Mirror {
        Mirror(self, children: ["userID": self.userID as Any, "accessToken": "<redacted>"], displayStyle: .struct)
    }
}
```

</details>

| Macro | What it does |
|---|---|
| `@Redacted` / `@Sensitive` | Generates `description`, `debugDescription` and `customMirror` for a struct, class or actor, with `<redacted>` in place of each `@Sensitive` stored property. Use it for tokens the app **receives at runtime** |
| `#obfuscated("…")` | Encrypts a string literal at compile time with a new AES-256-GCM key each time, so it doesn't show up in `strings` output. **Not for secrets:** the literal stays in your source code |

- The first build compiles swift-syntax, and Xcode asks you to **Trust & Enable** the macro. On CI, pass `-skipMacroValidation` to `xcodebuild`.
- Macros run sandboxed, with no Keychain, environment or network access, so they can't fetch secrets. Secrets still come from the build phase.
- In a struct, `@Redacted` shows a `lazy var` as `<lazy>`, because reading it would mutate the struct.
- In an actor, `@Redacted` shows each `var` as `<isolated>`, because reading it needs `await`. A `let` must have a `Sendable` type or be `@Sensitive`; otherwise the expansion doesn't compile in the Swift 6 language mode.
- `@Redacted` doesn't change `Codable`. Leave sensitive properties out of encoding yourself.

[`fixtures/RedactedModels`](fixtures/RedactedModels) is a Swift package that uses these macros on a struct, a class and an actor. `make redaction-check` prints each one every way an app might log it, and checks that no `@Sensitive` value appears.

## Security model

Anything an app can decrypt, someone with the app can decrypt too. `secure-keys` keeps secrets out of your **repository** and makes them **expensive to extract** from the binary. It can't make an embedded secret impossible to extract.

The full [threat model](docs/threat-model.md) lists each adversary, the controls and the specs that enforce them. To report a vulnerability, see [`SECURITY.md`](SECURITY.md).

```mermaid
flowchart LR
    subgraph build["At build time (secure-keys source)"]
        V["plaintext value"] --> AES["AES-256-GCM seal"]
        K["random 256-bit key K"] --> AES
        K --> SPLIT["random share A<br/>B = K XOR A"]
    end
    subgraph binary["In the binary"]
        CT["ciphertext + nonce + tag"]
        A["share A<br/>(top of file)"]
        B["share B<br/>(bottom of file)"]
    end
    subgraph run["At runtime (on each read)"]
        X["K = A XOR B"] --> OPEN["AES.GCM.open"] --> OUT["String / Secret"]
    end
    AES --> CT
    SPLIT --> A
    SPLIT --> B
    A --> X
    B --> X
    CT --> OPEN
```

| Who | What they can get |
|---|---|
| Someone reading the repository, PRs or CI logs | Nothing. Generated files are git-ignored and values are never printed |
| Someone with the app binary (static analysis) | The ciphertext, plus the key shares if they reverse-engineer the decoder. Names, plaintext and whole keys are not in the binary, which raises the cost |
| Someone running the app on a jailbroken device or with Frida | The plaintext, by hooking decryption. Nothing on the client prevents this |

- **Keep high-value secrets on a server.** That covers live payment keys, admin tokens and signing keys. Call your backend and verify the app with [App Attest](https://developer.apple.com/documentation/devicecheck/establishing-your-app-s-integrity) or [Firebase App Check](https://firebase.google.com/docs/app-check/ios/custom-resource), and list those keys under `server_only`.
- **Commit nothing generated.** Don't commit `.secure-keys/`, `.env` files or raw values.
- **Separate and rotate keys.** Use different keys per environment, rotate them regularly, and revoke a leaked key right away.

## Migrating from the XCFramework

```bash
secure-keys source install --target YourApp   # add --environments … to map build configurations to environments
```

| Before (XCFramework) | After (build phase) |
|---|---|
| `import SecureKeys` | *(remove the import)* |
| `key(for: .apiKey)` | `key(for: \.apiKey)` |
| `key(.apiKey)` | `key(\.apiKey)` |
| `SecureKey.apiKey.decryptedValue` | `SecureKeys.apiKey` |
| `"apiKey".secretKey` | *no replacement*: string lookup would keep the names in the binary |
| `.secure-keys/SecureKeys.xcframework` | *delete it*; the installer already unlinked it |

The XCFramework commands (bare `secure-keys`, `--xcframework`, `env generate`) and the `output` field in `.secure-keys.yml` were removed in 3.0; an `output` field left in the file is ignored. To keep using them until you migrate, pin `gem 'secure-keys', '~> 2.1'`.

## CLI reference

```text
secure-keys source [install|uninstall|phase]  Generate the Swift source, or install / remove / print the build phase
secure-keys keys add|list|remove        Manage secrets in the Keychain
secure-keys doctor                      Check secrets, the Xcode integration and the toolchain without building
secure-keys validate scan [path]        Scan a folder or staged changes for exposed credentials
secure-keys validate lint [path]        Find secrets passed to print/logging calls in Swift and Objective-C
secure-keys hooks install|uninstall     Add or remove a pre-commit hook that runs scan and lint
secure-keys env init|list|diff          Manage .secure-keys.yml environments
secure-keys analytics init|salt|names   Set up secret-access analytics IDs
secure-keys policy pull|show            Pull the central organization policy, or print the policy in effect
secure-keys --version
```

<details>
<summary><code>secure-keys source --help</code></summary>

```text
Usage: secure-keys source [install|uninstall|phase] [--options]

    -h, --help                       Show help for the source command
Generate the encrypted Swift source (run by the Xcode build phase):
    -o, --output PATH                Generated file (default: .secure-keys/Generated/SecureKeys.swift)
    -e, --env NAME                   Environment from .secure-keys.yml (default: $SECURE_KEYS_ENV)
        --access-level LEVEL         Swift access level: internal or public (default: internal)
        --type-name NAME             Name of the generated Swift namespace (default: SecureKeys)
        --redacted                   Expose secrets as SecureKeys.Secret, which prints as <redacted> (read with reveal())
        --allow-production           Embed values that look like live production credentials
        --ci                         Read secrets from environment variables (default: auto-detected)
    -i, --identifier IDENTIFIER      Key list identifier (default: "secure-keys")
    -d, --delimiter DELIMITER        Key list delimiter (default: ",")
        --configuration NAME         Build configuration, for analytics (default: $CONFIGURATION, set by Xcode)
        --policy PATH                Organization policy (default: $SECURE_KEYS_POLICY, else .secure-keys-policy.yml)
        --env-file PATH              Load variables from a dotenv file (default: $SECURE_KEYS_ENV_FILE)
        --no-env-file                Load no dotenv file, even if SECURE_KEYS_ENV_FILE is set

Install the build phase (secure-keys source install):
    -t, --target NAME                Xcode target that compiles the secrets
        --xcodeproj PATH             Xcode project (default: first *.xcodeproj in the current directory)
        --command COMMAND            Command run by the phase (default: secure-keys; e.g. "bundle exec secure-keys")
        --environments MAP           Environment per build configuration, e.g. Debug=development,Release=production
        --disable-script-sandboxing  Set ENABLE_USER_SCRIPT_SANDBOXING=NO on the target
        --strict                     Install with --redacted and fail the build when a secret is printed or logged (Swift 6.1+)
        --verbose                    Enable verbose output

Print the build phase for Tuist or XcodeGen (secure-keys source phase); takes the install options above:
        --format FORMAT              script, json, tuist, xcodegen (default: script)
        --placeholder                Write a placeholder generated file, so the generator adds it to the target

Remove the build phase (secure-keys source uninstall --target NAME):
        --clean                      Also delete the generated file
```

</details>

<details>
<summary><code>secure-keys keys --help</code></summary>

```text
Usage: secure-keys keys <add|list|rotate|remove> [name] [--options]

    -h, --help                       Show help for the keys command
    -e, --env NAME                   Environment from .secure-keys.yml (default: $SECURE_KEYS_ENV)
    -i, --identifier IDENTIFIER      Keychain identifier (default: "secure-keys")
    -d, --delimiter DELIMITER        Name list delimiter (default: ",")
        --update                     Replace the value of an existing secret (add)

Subcommands:
	add <name>        Store a secret; the value is read from a hidden prompt or stdin
	list              List secret names, and when each value last changed
	rotate <name>     Replace a value with a new one; for a secret manager, show where to change it
	remove <name>     Delete a secret and drop it from the name list

Examples:
	secure-keys keys add apiKey
	pbpaste | secure-keys keys add apiKey --update
	secure-keys keys list --env development
	secure-keys keys rotate apiKey --env development
	secure-keys keys remove apiKey
```

</details>

<details>
<summary><code>secure-keys doctor --help</code></summary>

```text
Usage: secure-keys doctor [--options]

Check that every secret resolves and that the Xcode integration and toolchain are
set up, without printing any value. Exits 1 when a check fails.

    -h, --help                       Show help for the doctor command
    -e, --env NAME                   Environment from .secure-keys.yml (default: $SECURE_KEYS_ENV)
    -t, --target NAME                Xcode target to check (default: every target with the secure-keys phase)
        --xcodeproj PATH             Xcode project (default: first *.xcodeproj in the current directory)
        --allow-production           Report live production credentials as a warning instead of a failure
        --ci                         Check environment variables instead of the Keychain (default: auto-detected)
        --policy PATH                Organization policy (default: $SECURE_KEYS_POLICY, else .secure-keys-policy.yml)
        --format FORMAT              text, json (dashboards and other tools) or sarif (GitHub code scanning) (default: text)
    -i, --identifier IDENTIFIER      Key list identifier (default: "secure-keys")
    -d, --delimiter DELIMITER        Key list delimiter (default: ",")
        --env-file PATH              Load variables from a dotenv file (default: $SECURE_KEYS_ENV_FILE)
        --no-env-file                Load no dotenv file, even if SECURE_KEYS_ENV_FILE is set
```

</details>

<details>
<summary><code>secure-keys validate scan|lint --help</code></summary>

```text
Usage: secure-keys validate scan [path] [--options]

    -h, --help                       Show help for the scan subcommand
        --staged                     Scan staged git changes instead of a directory (default: false)
    -o, --output FILE                Save the scan report to FILE (JSON, or SARIF with --format sarif)
        --extensions EXTENSIONS      Comma-separated file extensions to scan (e.g. .rb,.swift)
        --excludes EXCLUDES          Comma-separated directory names to exclude from the scan
        --format FORMAT              Report format for --output: json or sarif (default: json, or sarif for a .sarif file)
        --baseline FILE              Accepted findings to leave out (default: .secure-keys-baseline.json when it exists)
        --update-baseline            Accept every current finding into the baseline and exit 0
        --verbose                    Enable verbose output (default: false)

Usage: secure-keys validate lint [path] [--options]

    -h, --help                       Show help for the lint subcommand
        --staged                     Lint staged git changes instead of a directory (default: false)
    -o, --output FILE                Save the lint report to FILE (JSON, or SARIF with --format sarif)
        --extensions EXTENSIONS      Comma-separated file extensions to lint (default: .swift,.m,.mm)
        --excludes EXCLUDES          Comma-separated directory names to exclude
        --type-name NAME             Name of the generated Swift namespace (default: SecureKeys)
        --format FORMAT              Report format for --output: json or sarif (default: json, or sarif for a .sarif file)
        --baseline FILE              Accepted findings to leave out (default: .secure-keys-baseline.json when it exists)
        --update-baseline            Accept every current finding into the baseline and exit 0
        --verbose                    Enable verbose output (default: false)
```

</details>

<details>
<summary><code>secure-keys hooks --help</code></summary>

```text
Usage: secure-keys hooks <install|uninstall> [--options]

    -h, --help                       Show help for the hooks command
        --command COMMAND            Command the hook runs (default: secure-keys; e.g. "bundle exec secure-keys")
        --force                      Replace a pre-commit hook secure-keys did not write (it is backed up first)

Subcommands:
	install           Add a pre-commit hook that runs validate scan and validate lint on staged changes
	uninstall         Remove that hook (only if secure-keys wrote it)

Examples:
	secure-keys hooks install
	secure-keys hooks install --command "bundle exec secure-keys"
	secure-keys hooks uninstall
```

</details>

<details>
<summary><code>secure-keys analytics --help</code></summary>

```text
Usage: secure-keys analytics <init|salt|names> [ID] [--options]

    -h, --help                       Show help for the analytics command
        --force                      Replace an existing salt (init); every analytics ID changes
        --env-file PATH              Load variables from a dotenv file (default: $SECURE_KEYS_ENV_FILE)
        --no-env-file                Load no dotenv file, even if SECURE_KEYS_ENV_FILE is set

Subcommands:
	init              Create the salt that turns secret names into opaque IDs (Keychain)
	salt              Print the salt, to store it as SECURE_KEYS_ANALYTICS_SALT in CI
	names [ID]        Show the secret name behind an ID, or every ID and name

Examples:
	secure-keys analytics init
	secure-keys analytics salt | gh secret set SECURE_KEYS_ANALYTICS_SALT
	secure-keys analytics names sk_3f9a1c0e7b2d4a6f
```

</details>

<details>
<summary><code>secure-keys policy --help</code></summary>

```text
Usage: secure-keys policy <pull|show> [--options]

pull: download the central policy .secure-keys-policy.yml extends (extends: url:) into
      .secure-keys/policy/base.yml, which builds read. Run it in CI before the build,
      and locally when doctor says the copy is old.
show: print the policy in effect, where it comes from, and each exception with its state.

    -h, --help                       Show help for the policy command
        --policy PATH                Organization policy (default: $SECURE_KEYS_POLICY, else .secure-keys-policy.yml)
        --format FORMAT              show: text or json (default: text)

Examples:
	secure-keys policy pull
	secure-keys policy show --format json
```

</details>

<details>
<summary><code>secure-keys env --help</code></summary>

```text
Usage: secure-keys env [subcommand] [--options]

    -h, --help                       Show help for the env command

Subcommands:
	init              Create a default .secure-keys.yml configuration file
	list              List all configured environments
	diff <a> <b>      Compare two configured environments

Examples:
	secure-keys env init
	secure-keys env list
	secure-keys env diff development production
```

</details>

## Ruby API

The validator and the scanner are also available from Ruby.

```ruby
require 'secure_keys'

validator = SecureKeys::Validation::Validator.new
result = validator.validate(key: :stripe_key, value: ENV['STRIPE_KEY'],
                            options: { check_entropy: true, warn_on_pattern: true })

result.valid?           # true / false
result.severity_level   # :ok | :warning | :error | :critical
result.summary          # "❌ stripe_key — 2 issue(s)"

validator.detect_type(value: 'ghp_abc...')       # => { type: :github_token, severity: :high, ... }
validator.recommendations(key: :githubToken)     # => ["Use GitHub Personal Access Tokens with minimal required scopes", ...]
```

```ruby
require 'secure_keys'

scanner = SecureKeys::Validation::Scanner.new(
  options: { extensions: ['.rb', '.swift'], excludes: ['vendor', '.git'], max_depth: 5 }
)

result = scanner.scan_directory(path: '.')        # or scanner.scan_git_diff(staged_only: true)
result.clean?
result.by_severity(severity: :critical).each { |finding| puts finding }
```

| Validator option | Default | Description |
|---|---|---|
| `check_entropy` | `false` | Flag low-entropy (repetitive) values |
| `allow_production` | `false` | Skip the production-key warning |
| `warn_on_pattern` | `false` | Add an informational notice when a pattern matches |

## Troubleshooting

Start with `secure-keys doctor`. It runs the checks below without building and without printing any value, and exits 1 when one fails, so it also works as a CI step before `xcodebuild`.

```text
$ secure-keys doctor --env development
secure-keys doctor (environment 'development', Keychain, identifier: my-app-dev)

Secrets
  ✓ apiKey   Keychain (service apiKey, account my-app-dev)
  ✗ mapsKey  missing from the Keychain
      → secure-keys keys add mapsKey --env development

Policy
  ✓ No live production credentials

Project (MyApp.xcodeproj, target MyApp)
  ✓ Build phase runs first
  ✓ .secure-keys/Generated/SecureKeys.swift is in Compile Sources
  ✓ .secure-keys/Generated/SecureKeys.swift is git-ignored
  ! User script sandboxing is on (Debug, Release)  it can stop the phase from reading the Keychain
      → If the build fails to read secrets: secure-keys source install --target MyApp --disable-script-sandboxing
  ✓ SECURE_KEYS_ENV: Debug=development, Release=production

Toolchain
  ✓ secure-keys is on the build phase's PATH  /opt/homebrew/bin/secure-keys
  ✓ Swift 6.1.2: key-path helpers and --strict are available

1 problem, 1 warning
```

| Group | What it checks |
|---|---|
| Secrets | The name list resolves, names are valid Swift identifiers, and each value exists: which Keychain entry, or which environment variable (`apiKey`, `APIKEY`, `SECURE_KEYS_APIKEY`) |
| Policy | No `server_only` name is listed, and no value looks like a live production credential (a warning with `--allow-production`) |
| Project | For each target with the phase (or `--target`): the phase runs first, the generated file is compiled and git-ignored, script sandboxing (Keychain only), and every `SECURE_KEYS_ENV` exists in `.secure-keys.yml` |
| Toolchain | The phase command is on the build phase's `PATH`, which doesn't include your shell profile, and runs on Ruby 3.3+ there (macOS's own `/usr/bin/bundle` runs Ruby 2.6); and Swift is 6.1+ for the key-path helpers and `--strict` |

The environment and source are chosen exactly as `secure-keys source` chooses them: `--env` or `SECURE_KEYS_ENV`, else `--identifier` and CI auto-detection.

**JSON for dashboards, audits and other tools.** `--format json` prints the same report as a JSON document on stdout, with nothing else, and exits with the same status (1 when a check fails). Like the text report, it never holds a secret value.

```bash
secure-keys doctor --format json > doctor.json
jq -r '.checks[] | select(.status == "fail") | "\(.label): \(.fix.text)"' doctor.json
```

```json
{
  "schema_version": 1,
  "tool": { "name": "secure-keys", "version": "3.4.0" },
  "context": { "environment": null, "source": "environment", "identifier": "apiKey,mapsKey", "label": null, "ci": true },
  "ok": false,
  "summary": { "passed": 4, "warnings": 0, "failures": 1, "skipped": 1 },
  "checks": [
    { "group": "Secrets", "status": "pass", "label": "apiKey", "detail": "environment variable APIKEY", "fix": null, "id": null, "subject": null },
    {
      "group": "Secrets", "status": "fail", "label": "mapsKey", "detail": "missing (tried mapsKey, MAPSKEY, SECURE_KEYS_MAPSKEY)",
      "fix": { "kind": "export_variable", "details": { "variable": "MAPSKEY" }, "text": "Export MAPSKEY in the CI job" },
      "id": "secrets.missing", "subject": "mapsKey"
    }
  ]
}
```

| Field | |
|---|---|
| `schema_version` | The layout's version. Within a version, fields may be added but never renamed or removed |
| `tool` | `secure-keys` and its version |
| `context` | What was checked: the `environment` from `.secure-keys.yml` (or `null`), the `source` (`keychain`, `environment`, `command`, `1password`, `aws`, `vault`), the Keychain `identifier` or CI name list, a secret manager's `label`, and whether it read environment variables (`ci`) |
| `ok` | `false` when a check failed. Warnings don't change it, as they don't change the exit status |
| `summary` | How many checks `passed`, gave `warnings`, are `failures` and were `skipped` |
| `checks` | Every check, in the text report's order: `group`, `status` (`pass`, `warn`, `fail`, `skip`), `label`, `detail`, `fix`, `id` and `subject`. `fix` is `null` for a pass; otherwise it has a `kind` and `details` for tools, and the `text` that the text report prints |
| `checks[].id` | For a warning or a failure, what kind of problem it is, such as `secrets.missing`. Ids never change between releases, while labels may be reworded: match on the id. `null` for a pass or a skip |
| `checks[].subject` | What the problem is about, when the id alone doesn't say: a secret's name, a target, a ticket. `id` and `subject` together name one problem across runs |

Every id `doctor` reports:

| Id | Status | Subject |
|---|---|---|
| `secrets.name_list` | fail: no name list, or it can't be read | the identifier |
| `secrets.invalid_names` | fail: names that aren't valid Swift identifiers | |
| `secrets.identifier_listed` | fail: the identifier is listed as a secret | the identifier |
| `secrets.missing` | fail: a secret the source doesn't have | the secret's name |
| `secrets.server_only` | fail: `server_only` names would be embedded | |
| `secrets.live_credential` | fail: values look like live production credentials (warn with `--allow-production`) | |
| `configuration.env_file_skipped` | warn: a `.env` found but not loaded | the file |
| `configuration.analytics_salt` | fail: analytics is on and there's no salt | |
| `project.unreadable` | fail: the Xcode project can't be read | |
| `project.phase_missing` | fail: no target has the build phase, or a target lacks it | the project, or the target |
| `project.phase_order` | fail: the phase doesn't run first | the target |
| `project.phase_outdated` | warn: a phase from 3.4 or earlier | the target |
| `project.output_not_compiled` | fail: the generated file isn't in Compile Sources | the target |
| `project.output_not_ignored` | fail: the generated file isn't git-ignored | the target |
| `project.sandbox_input_missing` | fail: the phase doesn't list the policy files as inputs | the target |
| `project.sandboxing` | warn: the script sandbox can block the Keychain or a secret manager | the target |
| `project.environments_undefined` | fail: `SECURE_KEYS_ENV` names environments missing from `.secure-keys.yml` | the target |
| `toolchain.command_not_on_phase_path` | fail: the command is on your shell's `PATH`, not the phase's | the command |
| `toolchain.command_not_found` | fail: the command isn't installed | the command |
| `toolchain.ruby_version` | fail: the command runs on a Ruby older than 3.3 | the command |
| `toolchain.swift_version` | warn: Swift older than 6.1 | |
| `rotation.overdue` | fail: a value older than its maximum age | the secret's name |
| `rotation.due_soon` | warn: a value close to its maximum age | the secret's name |
| `rotation.unknown_age` | fail: the policy requires a change date the source doesn't keep | the secret's name |
| `policy.file_invalid` | fail: the organization policy can't be read | |
| `policy.<rule id>` | fail: a broken rule, such as `policy.secrets.forbidden` (see [rule ids](#exceptions)); warn when an exception waives it | the target, for a target's build settings |
| `policy.central_stale` | warn: the pulled copy of the central policy is more than 7 days old | the central policy |
| `policy.exception_expiring` | warn: an exception ends within 14 days | the ticket |
| `policy.exception_expired` | warn: an expired exception is still in the file | the ticket |

**SARIF for GitHub code scanning.** `--format sarif` prints the same problems as a SARIF 2.1.0 log, so they stay on the repository's *Security* tab after the job's log is gone, as `validate scan`'s leaks do. It prints nothing else on stdout and exits with the same status.

```yaml
- run: secure-keys doctor --ci --env production --format sarif > doctor.sarif
  continue-on-error: true   # upload the alerts even when doctor fails; a later step can fail the job
- uses: github/codeql-action/upload-sarif@v3
  if: always()
  with:
    sarif_file: doctor.sarif
```

- **One alert per warning or failure.** Its rule is `secure-keys/doctor/<id>` from the table above; a failure is an `error`, a warning a `warning`. Passes and skips are left out, so an alert closes by itself once its check passes.
- **Alerts follow the problem, not the wording or the line.** Each result carries the fingerprint GitHub reads (`primaryLocationLineHash`), a hash of its id and subject, never the detail: "30 days old" becoming "31 days old", or an edit to that line, is the same alert, and two secrets missing at the same line are two alerts.
- **Each points at the file to change:** the policy's section (or the exception) for the *Organization policy* group, the secret's name in `.secure-keys.yml` for secrets and rotation, the Xcode project for the project and the toolchain, the skipped `.env` file. Paths start at the repository's root, also when `doctor` runs in a subfolder of a monorepo.
- **A waived rule is a note, never hidden.** Its message carries the exception's ticket, owner, end date and reason. It is also a SARIF suppression, which GitHub ignores and other tools honour. When the exception ends, the note becomes an error on the same alert.
- **One category per environment** (`secure-keys/doctor/<environment>/`, or `default`), so a passing `staging` run never closes `production`'s alerts.
- **Never a value.** Like the other formats, it carries labels, details and fixes only. Secret *names* appear, and anyone who can read the repository's security alerts sees them; they are in `.secure-keys.yml` already.

| Symptom | Fix |
|---|---|
| `Error fetching the key from Keychain` | Check the identifier with `secure-keys keys list --identifier NAME`, which flags names with no stored value. Re-add missing ones with `secure-keys keys add` |
| `No secret names found under '…'` | Nothing lists the names: add them with `secure-keys keys add`, set `SECURE_KEYS_IDENTIFIER` in CI, or list `keys:` in `.secure-keys.yml`. `secure-keys doctor` shows where it looked |
| `Missing secret: apiKey` in CI | Export `apiKey`, `APIKEY` or `SECURE_KEYS_APIKEY`. camelCase names are uppercased, not snake_cased |
| Build phase: `secure-keys: command not found` | Xcode doesn't load your shell profile. Install secure-keys with Homebrew, or set the `SECURE_KEYS_COMMAND` build setting to an absolute path. `secure-keys doctor` checks the command and suggests one |
| Build phase with Bundler: `Could not find 'bundler' (…) required by your Gemfile.lock`, or another Ruby 2.6 error | A phase installed by secure-keys 3.4 or earlier put the Ruby managers after `/usr/bin`, so a build started from Xcode ran macOS's own `bundle`, on Ruby 2.6. Run `secure-keys source install --target <target>` again: the phase now puts them first in that case (`doctor` warns about an old phase). Without a Ruby manager, run a `bundle` that uses Ruby 3.3+ by absolute path, in `--command` or the `SECURE_KEYS_COMMAND` build setting. Builds from fastlane or CI pass their own `PATH` through and aren't affected |
| Build phase can't read the Keychain | Reinstall with `--disable-script-sandboxing` |
| `key(for: \.apiKey)` doesn't compile on an older Xcode | Key paths to static properties need Swift 6.1 (Xcode 16.3+). Use `SecureKeys.apiKey` on older toolchains |
| `Secret 'x' looks like a … Keep it on a server` / `Server-only secrets cannot be embedded` | Move that key to your server and list it under `server_only`, or pass `--allow-production` if embedding it is intended |
| Unrelated deprecations fail the build after `--strict` | `-Werror DeprecatedDeclaration` covers the whole target. Fix those deprecations or use `--redacted` |
| `linked to incompatible … libruby` when reading the Keychain | Versions up to 2.1.0 compiled a Keychain extension with RubyInline, and another Ruby with the same ABI had built it. Since 3.0 secure-keys calls Security.framework directly and compiles nothing; upgrade, then delete `~/.ruby_inline` |
| Errors are missing from a log that captures stdout | Since 3.0, errors, warnings and deprecations go to stderr. Capture both, for example `2>&1` |
| Options change when an unrelated variable such as `OUTPUT` or `VERBOSE` is set | Fixed in 3.0: options read only `SECURE_KEYS_<NAME>` variables |
| `xcodebuild` fails with a Command Line Tools error | `sudo xcode-select -s /Applications/Xcode.app` |

## Contributing

### Architecture

The gem entry point is `require 'secure_keys'`, and the code lives in `lib/secure_keys/`. Each folder is one layer with its own namespace, and dependencies point inward:

```mermaid
flowchart TB
    CLI["interfaces/cli — SecureKeys::CLI<br/>App, one Command per command, presenters"] --> A["application/ — SecureKeys::Application<br/>use cases: generate source, manage Keychain, diagnose, scan"]
    API["interfaces/ruby_api — SecureKeys::Validation<br/>public Scanner and Validator"] --> A
    B["bootstrap/ — SecureKeys::Bootstrap<br/>Container: the composition root"] --> A
    B --> INF
    CLI --> B
    A --> D["domain/ — SecureKeys::Domain<br/>secrets, environments, scanning, secret policy, diagnostics"]
    INF["infrastructure/ — SecureKeys::Infrastructure<br/>Keychain (Fiddle), ENV, YAML, AES-GCM, Swift generation,<br/>Xcode project, git, scanning sources"] --> D
```

| Directory | Namespace | Responsibility |
|---|---|---|
| `domain/` | `Domain::Secrets…`, `Domain::Environments`, `Domain::Scanning`, `Domain::SecretPolicy`, `Domain::Diagnostics` | Value objects (`EncryptedSecret`, `SecretLocation`, `Check`, `Fix`), detection rules, patterns, errors. No I/O |
| `application/` | `Application` | Use cases (`GenerateSource`, `ManageKeychainSecrets`, `Diagnose` and its check classes, `ScanSource`, `EnvironmentCatalog`). No I/O; ports are passed in |
| `infrastructure/` | `Infrastructure::…` | Adapters: `Secrets` (Keychain through Security.framework, environment variables), `Generation` (Swift renderer, source file, build-phase installer), `Environments` (YAML), `Scanning`, `Diagnostics`, `Encryption`, `Configuration`, `Git` |
| `interfaces/cli/` | `CLI` | `App` dispatches to a `Command` per command; commands parse into `Options`, return an exit status and never call `exit`; presenters render reports and fixes |
| `interfaces/ruby_api/` | `Validation` | The public `Validation::Scanner` and `Validation::Validator` |
| `bootstrap/` | `Bootstrap` | `Container`, which builds every use case and adapter; specs pass one that returns fakes |
| `support/` | `Support` | The logger and string helpers, usable from every layer |

Errors the tool raises on purpose inherit from `SecureKeys::Error` and carry an exit status; `CLI::App` turns them into a one-line message. `spec/` mirrors this layout.

### Tests

```bash
bundle install
bundle exec rspec                                     # Ruby specs; the :swift ones compile real Swift
bundle exec rubocop
swift test --package-path swift/SecureKeysMacros      # macro expansion tests
script/test-xcode                                     # full Xcode only: builds the SwiftUI fixture
script/test-docker                                    # RuboCop + RSpec on Linux, offline container
bundle exec ./bin/secure-keys --help                  # run the local CLI
```

`script/test-xcode` copies the SwiftUI fixture to a temporary folder and builds it for device and simulator in two setups, using synthetic secrets:

1. Build-phase mode.
2. `--strict` mode, which must **fail** when a secret is interpolated.

Design notes: [`docs/ios-artifact-alternatives.md`](docs/ios-artifact-alternatives.md), [`docs/swift-safety-utilities.md`](docs/swift-safety-utilities.md), [`docs/architecture-proposal.md`](docs/architecture-proposal.md).

## License

This project is licensed under the MIT [License](LICENSE).
