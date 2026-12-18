---
title: secure-keys
description: Encrypt API keys into Apple apps at build time, without committing them.
---

# secure-keys guide

`secure-keys` gets API keys into an iOS, macOS, tvOS or watchOS app **without them ever being in git**.

- Each developer keeps the values in their **Keychain**, and CI keeps them in **environment variables**.
- On every build, an Xcode phase encrypts them into a git-ignored Swift file that is compiled into the app.

This guide walks you through setup, day-to-day work and the safety features. For every flag and option, see the [README](https://github.com/derian-cordoba/secure-keys#readme).

| | |
|---|---|
| **Use it for** | Client-side keys an app must hold: analytics, maps, public API keys, feature-flag SDKs |
| **Don't use it for** | Live payment keys, admin tokens, signing keys. Keep those on a server |
| **What you write** | `key(for: \.apiKey)` |
| **What's in git** | A Run Script phase in the `.xcodeproj`, and optionally `.secure-keys.yml` with key **names** only |

---

## 1. The big picture

```mermaid
flowchart LR
    subgraph dev["Developer Mac"]
        KC["Keychain"]
    end
    subgraph ci["CI runner"]
        ENV["Environment variables<br/>from CI secrets"]
    end
    subgraph repo["Git repository"]
        PROJ[".xcodeproj<br/>with build phase"]
        YML[".secure-keys.yml<br/>names only"]
        CODE["Swift code<br/>key(for: \.apiKey)"]
    end
    subgraph build["Every Xcode build"]
        PH["[secure-keys] Generate secrets"] --> GEN["SecureKeys.swift<br/>encrypted, git-ignored"]
        GEN --> APP["App binary"]
        CODE --> APP
    end
    KC --> PH
    ENV --> PH
    PROJ --> PH
    YML -.-> PH
```

There are three ideas behind it:

1. **Values never reach the repository.** They live in the Keychain or in CI secrets. The repository only knows the names.
2. **The Swift file is generated, not committed.** The phase checks it on every build. When a secret, a name or an option changes, the file is rewritten with **new random keys**. When nothing changed, it's left untouched, so incremental builds stay fast.
3. **Nothing has to be imported.** The generated `SecureKeys` enum is part of your app target, like any other source file.

---

## 2. Set up a project (5 minutes)

### Step 1: install the CLI

```bash
brew tap derian-cordoba/secure-keys
brew install derian-cordoba/secure-keys/secure-keys
# or: gem install secure-keys   /   bundle add secure-keys
```

### Step 2: add your secrets to the Keychain

Each command asks for the value without showing it. Values are never passed as arguments, so they stay out of your shell history.

```bash
secure-keys keys add apiKey
secure-keys keys add mapsKey
secure-keys keys list        # apiKey, mapsKey
```

Behind the scenes, the entry named after the identifier (default `secure-keys`) holds the **list of names**, and `keys add` keeps it up to date. Every other entry holds **one value**. For that reason the identifier itself can't be used as a secret name.

```mermaid
flowchart LR
    L["service: secure-keys<br/>value: apiKey,mapsKey"] --> A["service: apiKey<br/>value: your-api-key"]
    L --> M["service: mapsKey<br/>value: your-maps-key"]
```

### Step 3: install the build phase

Run this from the folder that contains your `.xcodeproj`:

```bash
secure-keys source install --target MyApp
```

Open the target's **Build Phases** tab. You'll find a new phase at the top:

```text
▾ [secure-keys] Generate secrets            ← new, runs before compiling
▸ Compile Sources (n + 1 items)             ← includes .secure-keys/Generated/SecureKeys.swift
▸ Link Binary With Libraries
▸ Copy Bundle Resources
```

### Step 4: use the secrets

```swift
import SwiftUI

struct WeatherClient {
    func request(city: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.example.com/weather?q=\(city)")!)
        request.setValue(key(for: \.apiKey), forHTTPHeaderField: "X-Api-Key")
        return request
    }
}
```

`\.apiKey` is checked by the compiler. A typo is a build error, and Xcode autocompletes the names after `\.`. You need Xcode 16.3 / Swift 6.1 for key paths. On older versions, use `SecureKeys.apiKey`.

### Step 5: commit

```bash
git add MyApp.xcodeproj
git commit -m "Add secure-keys build phase"
git status --ignored .secure-keys   # the generated file is ignored
```

---

## 3. What happens when you press ⌘B

```mermaid
sequenceDiagram
    autonumber
    actor Dev as Developer
    participant X as Xcode
    participant SK as secure-keys source
    participant KC as Keychain / ENV
    participant F as SecureKeys.swift

    Dev->>X: ⌘B
    X->>SK: run the build phase (always)
    SK->>KC: names, then each value
    alt a key is server_only, or looks like a live credential
        SK-->>X: error, the build stops
    else everything is allowed
        SK->>SK: new AES-256-GCM key per secret,<br/>split into 2 XOR shares
        SK->>F: atomic write, permissions 0600
        X->>X: compile app + SecureKeys.swift
    end
```

<details markdown="1">
<summary>Peek inside the generated file (fake values)</summary>

```swift
// Generated by secure-keys v2.0.0. Do not edit and do not commit this file.
import CryptoKit
import Foundation

internal enum SecureKeys {
    internal static var `apiKey`: String {
        _secureKeysOpen(
            [0x8c, 0x39, 0xdf, 0x51, /* … */],   // ciphertext
            [0x18, 0xc5, 0xc2, 0xeb, /* … */],   // nonce
            [0x3e, 0x00, 0x51, 0x6e, /* … */],   // authentication tag
            _sk0a, _sk0b                         // the two halves of this secret's key
        )
    }
}

private let _sk0a: [UInt8] = [/* random share */]
@inline(never) private func _secureKeysOpen(/* … */) -> String { /* _sk0a XOR _sk0b → AES.GCM.open */ }
private let _sk0b: [UInt8] = [/* key XOR share */]
```

- **No `case` declarations.** Enum case names stay readable in a stripped binary, but static property names don't.
- **No whole key anywhere.** Each key exists only as two shares at opposite ends of the file.
- **No plaintext stored.** Values are decrypted each time they're read.

</details>

---

## 4. Daily workflow

### Add a new secret

```bash
secure-keys keys add searchKey
```

Build, and `key(for: \.searchKey)` is available.

If you use `.secure-keys.yml` with a `keys:` list, add the name there too and commit that change; `secure-keys keys add searchKey --env development` then stores only the value.

### Onboard a teammate

New developers don't need any file from you. They need the **values**, shared through a password manager, plus:

```bash
brew install derian-cordoba/secure-keys/secure-keys
secure-keys keys add apiKey
secure-keys keys add mapsKey
```

If a value is missing, the build stops with `Missing secret: <name>` instead of producing an app with an empty key. If no names are found at all, it stops with `No secret names found under '<identifier>'`.

### Rotate a key

1. Create the new key with the provider.
2. Update it in the Keychain (`secure-keys keys add apiKey --update`) and in your CI secrets.
3. Build and release.
4. Revoke the old key once the previous app versions no longer need it.

---

## 5. Several environments

Use different keys for Debug and Release by mapping each **build configuration** to an **environment**:

```bash
secure-keys env init     # creates .secure-keys.yml
secure-keys source install --target MyApp --environments Debug=development,Release=production
```

```yaml
# .secure-keys.yml: names only, safe to commit
environments:
  development:
    identifier: my-app-dev       # Keychain service holding the dev values
    source: keychain
    keys: [apiKey, mapsKey, debugMenuToken]

  production:
    identifier: my-app-prod
    source: environment          # filled in by CI
    keys: [apiKey, mapsKey]
    server_only: [paymentsSecretKey]
```

Store the development values under that environment's identifier:

```bash
secure-keys keys add apiKey --env development
secure-keys keys list --env development     # flags names with no stored value
```

```mermaid
flowchart LR
    subgraph xcode["Xcode build configurations"]
        D["Debug"]
        R["Release"]
    end
    subgraph yml[".secure-keys.yml"]
        DEV["development<br/>Keychain: my-app-dev"]
        PROD["production<br/>ENV: MY_APP_PROD, APIKEY…"]
    end
    D -- "SECURE_KEYS_ENV" --> DEV
    R -- "SECURE_KEYS_ENV" --> PROD
```

Before a release, check that nothing is missing between environments:

```bash
secure-keys env diff development production
```

```text
Comparing: development → production
──────────────────────────────────────────────────────────────────────
    Configuration: identical

    Keys (development: 3, production: 2):
        ✓ apiKey
        ✓ mapsKey
        − debugMenuToken (only in development)
──────────────────────────────────────────────────────────────────────
```

---

## 6. CI

On CI there's no Keychain. `secure-keys` detects CI (`CI=true`, `GITHUB_ACTIONS=true`…) and reads the **environment** instead:

| Secret name | Variables tried, in order |
|---|---|
| `apiKey` | `apiKey` → `APIKEY` → `SECURE_KEYS_APIKEY` |
| `maps-key` | `maps-key` → `MAPS_KEY` → `SECURE_KEYS_MAPS_KEY` |

{% raw %}
```yaml
# .github/workflows/ios.yml
jobs:
  build:
    runs-on: macos-latest
    steps:
      - uses: actions/checkout@v4
      - uses: ruby/setup-ruby@v1
        with:
          bundler-cache: true

      - name: Build
        env:
          SECURE_KEYS_IDENTIFIER: apiKey,mapsKey       # list of names (not needed with .secure-keys.yml)
          SECURE_KEYS_COMMAND: bundle exec secure-keys
          APIKEY: ${{ secrets.APP_API_KEY }}
          MAPSKEY: ${{ secrets.APP_MAPS_KEY }}
        run: |
          bundle exec secure-keys doctor   # fails fast if a variable is missing
          xcodebuild -project MyApp.xcodeproj -scheme MyApp \
            -destination 'generic/platform=iOS Simulator' build

      - name: No secrets in code or logs
        run: |
          bundle exec secure-keys validate scan
          bundle exec secure-keys validate lint
```

To see findings in the pull request's **Security** tab, write SARIF with `--output secure-keys.sarif` and upload it with `github/codeql-action/upload-sarif`. A false positive is silenced with a `// secure-keys:ignore` comment on its line. Findings you accept as they are go into a baseline (`secure-keys validate scan --update-baseline`), so only new ones fail the job.
{% endraw %}

---

### Values from a .env file

To keep values in a dotenv file instead, pass `--env-file` or set `SECURE_KEYS_ENV_FILE`. Real environment variables still win over the file.

```bash
secure-keys source --env-file .env.development
```

A `.env` in the project folder isn't loaded unless you ask for it with `--env-file .env` (since 3.0). `secure-keys doctor` warns when it finds one it didn't load.

---

## 7. Keep secrets out of logs

Secrets usually leak through `print`, `Logger` and crash reports rather than the binary. `secure-keys` has three safety nets, and you can use any of them on its own:

```mermaid
flowchart TB
    subgraph write["While you write code"]
        M["@Redacted / @Sensitive macros<br/>for tokens the app receives at runtime"]
    end
    subgraph compile["When you compile"]
        R["--redacted: secrets print as #lt;redacted#gt;<br/>and printing them gives a warning"]
        S["--strict: the same, but the build fails"]
    end
    subgraph review["Before you commit or merge"]
        L["validate lint: secrets in print/log calls"]
        SC["validate scan: hard-coded credentials"]
    end
    write --> compile --> review
```

### Redacted secrets

```bash
secure-keys source install --target MyApp --strict     # or --redacted for warnings only
```

Every secret becomes a `SecureKeys.Secret`, which **refuses to print itself**:

```swift
let apiKey = key(for: \.apiKey)

request.setValue(apiKey.reveal(), forHTTPHeaderField: "X-Api-Key")   // ✅ explicit and easy to find in review
apiKey.withValue { MapsSDK.configure(key: $0) }                      // ✅ scoped

print(apiKey)                    // ❌ error: Secrets must not be printed
logger.debug("key \(apiKey)")    // ❌ error: Secrets must not be logged
let url = "…?key=\(apiKey)"      // ❌ error: Secrets must not be interpolated
```

Even when the compiler doesn't catch a call (`print("a", apiKey)`, `dump(apiKey)`), the output is `<redacted>`.

| | `--redacted` | `--strict` |
|---|---|---|
| Runtime output | `<redacted>` | `<redacted>` |
| `print(secret)`, `"\(secret)"`, `Logger` | warning | build error |
| Build settings changed | none | `-Werror DeprecatedDeclaration` (all deprecations in the target become errors) |

### Lint

```bash
secure-keys validate lint Sources
```

```text
HIGH (2):
	🟠 Sources/Client.swift:1:0 [secret_logged] Secret passed to a print or logging call — print(… key(for: \.apiKey) …)
	└ print("API key: \(key(for: \.apiKey))")
	🟠 Sources/Client.swift:2:6 [secret_logged] Secret passed to a print or logging call — .info(… SecureKeys.githubToken …)
	└ logger.info("token \(SecureKeys.githubToken)")
```

To run both on every commit, install the pre-commit hook:

```bash
secure-keys hooks install    # add --command "bundle exec secure-keys" with Bundler
```

It refuses to replace a hook it didn't write (`--force` replaces it after a backup). `secure-keys hooks uninstall` removes it, and `git commit --no-verify` skips it once.

### Macros for your own types

The optional `swift/SecureKeysMacros` package covers values that `secure-keys` doesn't generate, such as a session token returned by your backend:

```swift
import SecureKeysMacros

@Redacted
struct Session {
    let userID: String
    @Sensitive let accessToken: String
}

print(session)   // Session(userID: "42", accessToken: <redacted>)
```

`#obfuscated("internal-host.example.com")` keeps a **non-secret** string out of `strings` output. The literal is still in your code, so never use it for secrets.

---

## 8. See which secrets the app reads

Analytics tells you which secrets your Debug builds actually read, and how often. It's handy for finding keys nobody uses any more before you rotate or remove them. Events carry an opaque ID such as `sk_3f9a1c0e7b2d4a6f`, never the secret's name or value.

**1. Turn it on** in `.secure-keys.yml` and create the salt that turns names into IDs:

```yaml
analytics:
  enabled: true
  configurations: [Debug]
```

```bash
secure-keys analytics init
secure-keys analytics salt | gh secret set SECURE_KEYS_ANALYTICS_SALT   # CI gets the same IDs
```

**2. Configure a reporter** at launch. The same code compiles in every configuration, but only Debug builds report:

```swift
@main
struct MyApp: App {
    init() {
        SecureKeys.Analytics.configure(reporter: SecureKeys.Analytics.FirebaseReporter())   // needs FirebaseAnalytics
        // or: SecureKeys.Analytics.configure(reporter: SecureKeys.Analytics.LocalReporter())
    }
    var body: some Scene { WindowGroup { ContentView() } }
}
```

**3. Read the IDs back** when events arrive:

```bash
secure-keys analytics names sk_3f9a1c0e7b2d4a6f
```

```mermaid
flowchart LR
    R["SecureKeys.apiKey<br/>(decrypted)"] --> T["Tracker"]
    T --> P{"Policy<br/>first read? sampled?"}
    P -->|yes| REP["Reporter<br/>Local · Firebase · yours"]
    P -->|no| X["dropped"]
```

Each secret is reported once per launch by default. Set `report: every_read` and `sample_rate` for more. Any platform works through a small `Reporter` protocol. The README has Mixpanel, Amplitude and Datadog examples.

---

## 9. How safe is it?

```mermaid
flowchart LR
    A["Repository, PRs, CI logs"] -->|"protected: nothing to find"| OK1["✅"]
    B["Static analysis of the .ipa"] -->|"harder: no names, no plaintext,<br/>no whole key"| OK2["⚠️ slower, not impossible"]
    C["Jailbreak / Frida at runtime"] -->|"not protected: decryption can be hooked"| NO["❌"]
```

An app can always decrypt its own secrets, so a determined attacker with the app can too. `secure-keys` makes that **expensive**, not impossible.

- **High-value keys** (payments, admin, signing): keep them on your backend, list them under `server_only`, and verify the app with [App Attest](https://developer.apple.com/documentation/devicecheck/establishing-your-app-s-integrity) or [Firebase App Check](https://firebase.google.com/docs/app-check/ios/custom-resource).
- **Every key:** limit it at the provider (bundle ID, referrer, quotas), keep separate keys per environment, and rotate them regularly.
- **Live credentials are refused by default.** Values that look like a live credential (`sk_live_…`, AWS keys) are rejected unless you pass `--allow-production`.

---

## 10. Migrating from the XCFramework

3.0 removed the XCFramework mode (bare `secure-keys`, `--xcframework`, `env generate`). Moving off it takes one command and a search-and-replace; to keep it a little longer, pin `gem 'secure-keys', '~> 2.1'`.

```bash
secure-keys source install --target MyApp    # also unlinks the old SecureKeys.xcframework
rm -rf .secure-keys/*.xcframework
```

```diff
- import SecureKeys
-
- let apiKey = key(for: .apiKey)
- let token = SecureKey.githubToken.decryptedValue
+ let apiKey = key(for: \.apiKey)
+ let token = SecureKeys.githubToken
```

`"name".secretKey` (lookup by string) has no replacement: it would require keeping every name in the binary.

---

## 11. FAQ

<details markdown="1">
<summary>Something's wrong. Where do I start?</summary>

Run `secure-keys doctor` (add `--env development` if you use environments). Without building and without printing any value, it shows where each secret was found or what's missing, whether the build phase is installed correctly, and whether the phase can find `secure-keys`. Each problem comes with the command that fixes it.

</details>

<details markdown="1">
<summary>The build phase says <code>secure-keys: command not found</code></summary>

Xcode doesn't load your shell profile. The phase already adds the rbenv, asdf, mise and Homebrew paths. If you use Bundler, reinstall with `--command "bundle exec secure-keys"`. You can also set the `SECURE_KEYS_COMMAND` build setting to an absolute path.

</details>

<details markdown="1">
<summary>The phase can't read my Keychain</summary>

User script sandboxing can block it. Reinstall with `--disable-script-sandboxing`.

</details>

<details markdown="1">
<summary>Why does the phase run on every build?</summary>

Xcode can't see changes in the Keychain or the environment. Generation is quick (around half a second in a small project), and running every time means a rotated key is never left stale. When nothing changed, the generated file isn't touched, so Xcode doesn't recompile it or relink the app.

</details>

<details markdown="1">
<summary>How do I remove secure-keys from a target?</summary>

Run `secure-keys source uninstall --target MyApp`, adding `--clean` to also delete the generated file. It removes the build phase, the file from Compile Sources, `SECURE_KEYS_ENV` and the `--strict` flags, and leaves your Keychain and `.secure-keys.yml` alone. Then remove the code that reads `SecureKeys`.

</details>

<details markdown="1">
<summary>Can I use it from a framework or a Swift package?</summary>

Generate a `public` type in a framework target with `secure-keys source --access-level public --type-name AppSecrets`. For a Swift package, run `secure-keys source --output …` in a script before the build, because SwiftPM packages have no Run Script phase.

</details>

<details markdown="1">
<summary>Does it work on macOS, tvOS and watchOS?</summary>

Yes. The generated file only needs CryptoKit (macOS 10.15, iOS 13, tvOS 13, watchOS 6).

</details>

---

## Further reading

- [README: full CLI and Ruby API reference](https://github.com/derian-cordoba/secure-keys#readme)
- [Why the XCFramework was removed](ios-artifact-alternatives.md)
- [Design of the Swift safety utilities](swift-safety-utilities.md)
- [Architecture of the Ruby code](architecture-proposal.md)

<!-- Render ```mermaid blocks on GitHub Pages (github.com renders them natively) -->
<script type="module">
  import mermaid from "https://cdn.jsdelivr.net/npm/mermaid@11.4.1/dist/mermaid.esm.min.mjs";
  const dark = window.matchMedia("(prefers-color-scheme: dark)").matches;
  document.querySelectorAll("code.language-mermaid, .language-mermaid code").forEach((code) => {
    const host = code.closest("div.language-mermaid") || code.closest("pre");
    const diagram = document.createElement("pre");
    diagram.className = "mermaid";
    diagram.textContent = code.textContent;
    host.replaceWith(diagram);
  });
  mermaid.initialize({ startOnLoad: false, theme: dark ? "dark" : "default" });
  await mermaid.run({ querySelector: "pre.mermaid" });
</script>
