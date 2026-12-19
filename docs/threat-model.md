# Threat model

This document describes what `secure-keys` protects, from whom, how, and what it deliberately doesn't protect against. It applies to build-phase mode (3.0 and later). To report a vulnerability, see [`SECURITY.md`](../SECURITY.md).

**The one-sentence version:** `secure-keys` keeps secrets out of your repository and logs, and makes them expensive to extract from a shipped binary, but anything an app can decrypt, someone running the app can decrypt too.

## 1. What we protect (assets)

| Asset | Where it lives |
|---|---|
| **Secret values** | Developer: macOS Keychain. CI: environment variables (or a dotenv file passed with `--env-file`). Or, for an environment with `source: command` or `source: 1password`, a secret manager read through its CLI at build time. App: AES-256-GCM ciphertext in the compiled binary |
| **Secret names** (`apiKey`, `stripeKey`…) | Developer: the Keychain entry for the identifier. CI: `SECURE_KEYS_IDENTIFIER`. Never in a stripped release binary |
| **Per-secret AES keys** | Generated randomly at build time. In the binary only as two XOR shares at opposite ends of the generated file |
| **Analytics salt** | Developer: Keychain. CI: `SECURE_KEYS_ANALYTICS_SALT`. Never in the app or a committed file |
| **Secret ID → name map** | `.secure-keys/access-ids.json`, git-ignored, 0600 |
| **The generated file** | `.secure-keys/Generated/SecureKeys.swift`, git-ignored, written atomically with 0600 permissions |

## 2. Trust boundaries

```mermaid
flowchart LR
    subgraph trusted["Trusted: you control it"]
        DEV["Developer Mac<br/>Keychain"]
        CI["CI runner<br/>env vars / secrets"]
        BUILD["Xcode build phase<br/>secure-keys source"]
    end
    subgraph shared["Shared, possibly public"]
        REPO["Git repository<br/>PRs, forks"]
        LOGS["CI and build logs"]
        REPORTS["Scan/lint reports<br/>baseline file"]
        ANALYTICS["Analytics provider"]
    end
    subgraph hostile["Hostile: assume an attacker has it"]
        BIN["App binary<br/>(App Store download)"]
        DEVICE["A device running the app<br/>(jailbroken, Frida)"]
    end
    DEV --> BUILD
    CI --> BUILD
    BUILD -->|"never values"| LOGS
    BUILD -->|"git-ignored output"| REPO
    BUILD --> BIN
    BIN --> DEVICE
    BIN -->|"opaque sk_ IDs only"| ANALYTICS
```

## 3. Adversaries and what they get

| # | Adversary | What they can get | Status |
|---|---|---|---|
| A1 | Reads the **repository**, PRs, forks or history | Nothing: no values, no generated file, no salt, no ID map | **Protected** |
| A2 | Reads **CI or build logs** | Nothing: values are never printed, including in errors | **Protected** |
| A3 | Reads **scan/lint reports or the baseline** | Masked matches only. Fingerprints hash the file, type and masked line, never the raw value | **Protected** |
| A4 | Operates the **analytics provider** | Opaque `sk_` + HMAC-SHA256(salt, name) IDs, the build configuration and a date. No names, no values | **Protected** |
| A5 | Has the **app binary** and uses `strings`, class dumps or reflection metadata | Ciphertext only. No plaintext, no names, no whole key | **Protected** |
| A6 | Has the binary and **reverse-engineers the decoder** | The key shares and ciphertext, so eventually the plaintext | **Raises cost only** |
| A7 | **Runs the app** with a debugger, Frida or on a jailbroken device | The plaintext, by hooking decryption | **Not protected** |
| A8 | Controls the **developer's macOS session** or the **CI runner** | Everything: the Keychain, env vars or the secret manager's signed-in CLI hold the values | **Out of scope** |
| A9 | Can **modify the Xcode project** or `.secure-keys.yml` | Can change what the build phase runs | **Out of scope** (same as any build script) |
| A10 | Compromises the **gem supply chain** | Code execution at build time | **Mitigated**, see section 6 |

A6 and A7 are inherent to embedding a secret in a client. The answer is to not embed high-value secrets (section 5).

## 4. Controls, and the specs that enforce them

These invariants are listed in [`AGENTS.md`](../AGENTS.md). Breaking one is a security bug.

| Control | Stops | Enforced by |
|---|---|---|
| Secrets are **static properties of a caseless enum**, never enum cases. Case names survive in stripped binaries' reflection metadata | A5 (names) | `spec/infrastructure/generation/binary_leak_spec.rb` |
| **One random AES-256-GCM key per secret**, stored as **two XOR shares** at opposite ends of the file. A whole key is never contiguous bytes | A5 (keys) | `binary_leak_spec.rb` |
| **No lookup by string name**. Only key paths (`key(for: \.name)`) and properties, so names don't need to be in the binary | A5 (names) | `source_renderer_spec.rb`, `binary_leak_spec.rb` |
| **Redacted mode:** `SecureKeys.Secret` isn't `Codable`, `Equatable` or `Hashable`; `description`, `debugDescription` and `customMirror` are redacted; print, interpolation and `os_log` overloads are `deprecated` (or errors with `--strict`) | Accidental leaks into logs and crash reports | `redaction_spec.rb`, `script/test-xcode` |
| **Unchanged builds reuse the file, never its nonces for new content.** A re-render with the old keys and nonces is only compared; any difference writes a fresh file with new keys and nonces | GCM nonce reuse | `spec/application/generate_source_spec.rb`, `source_file_spec.rb` |
| Generated file and ID map are **git-ignored and written atomically with 0600** | A1, other local users | `source_file_spec.rb` |
| **Values are never logged**; scan/lint mask matches and the whole reported line | A2, A3 | `spec/domain/scanning/`, `spec/infrastructure/scanning/` |
| **Baseline fingerprints never include a raw value** | A3 (offline cracking of weak secrets) | `spec/domain/scanning/baseline_spec.rb` |
| **Analytics IDs are salted HMACs**; the salt never goes into the app; a configuration not listed gets no IDs and no reporting calls | A4 | `analytics_runtime_spec.rb` |
| **`server_only` keys and critical live-credential patterns are refused** unless `--allow-production` is passed | Shipping a secret that must stay on a server | `spec/application/generate_source_spec.rb`, `spec/domain/secret_policy/` |
| **No implicit `.env` loading** (since 3.0); real environment variables win over the file | A stray `.env` silently supplying values | `spec/interfaces/cli/` |
| **Options only read `SECURE_KEYS_<NAME>`**, never bare names like `OUTPUT` | Unrelated variables changing behavior | `spec/interfaces/cli/` |
| **Secret manager sources run their CLI without a shell**, with stdin closed and a timeout that stops the process group; `{name}` is substituted inside arguments | Command injection through a name; a build hanging on a prompt | `spec/infrastructure/secrets/command_source_spec.rb` |
| **Secret manager sources need an explicit `keys:`**, and errors name the program, item or field, never the full command, `op`'s output or a value | Embedding everything a vault holds; tokens or values in build logs (A2) | `command_source_spec.rb`, `one_password_source_spec.rb` |
| **An unknown `source:` is an error** | A typo silently reading the developer's Keychain | `spec/domain/environments/environment_config_spec.rb` |

## 5. What you still have to do

`secure-keys` can't decide which secrets are safe to ship. That is the most important decision, and it's yours.

- **Classify every secret.** A key that only identifies the app (a maps key restricted to your bundle ID, a public analytics key) can go in the app. A key that grants access to money, user data or admin actions (live payment keys, admin tokens, signing keys, database credentials) must stay on a server. List those under `server_only`.
- **Put a backend in front of high-value APIs** and verify the caller with [App Attest](https://developer.apple.com/documentation/devicecheck/establishing-your-app-s-integrity) or [Firebase App Check](https://firebase.google.com/docs/app-check).
- **Restrict what each key can do** on the provider's side: bundle ID, referrer and IP restrictions, scopes, quotas.
- **Use separate keys per environment** and rotate them. Assume any key shipped in an app will leak eventually, and know how you'd revoke it.
- **Treat the build as trusted code.** The build phase runs `secure-keys` with access to the Keychain or CI secrets. `source install` can turn off `ENABLE_USER_SCRIPT_SANDBOXING` for the target so that the script can read them. Review changes to the Xcode project's build phases like any other code.
- **Protect CI secrets** with your provider's controls: masked secrets, environment protection rules, and no secrets for builds of pull requests from forks.
- **Run `validate scan` and `validate lint`** in a pre-commit hook (`secure-keys hooks install`) and in CI.

## 6. Supply chain

- The gem is built and published only by `publish-gem.yml` in GitHub Actions, when a release PR is merged, in a `release` environment that only `main` can deploy to. It uses **RubyGems trusted publishing** (OIDC), so no long-lived RubyGems API key exists. RubyGems MFA is required for the gem.
- **Each release is attested** (from the release after 3.1.0): a Sigstore attestation on RubyGems.org, SLSA build provenance and an SBOM attestation on GitHub, and a CycloneDX SBOM of the gems a user installs. The build is reproducible from the commit date. See [Verifying a release](../README.md#verifying-a-release).
- Workflow actions are pinned to commit SHAs and updated by Dependabot after a 7-day cooldown.
- `main` is protected by a ruleset: changes go through a pull request with one approval and a passing `tests` check (RSpec, the Swift leak and redaction specs, `script/test-xcode`, the macro package tests), and are squash-merged.
- Runtime dependencies are pinned to compatible ranges in `secure-keys.gemspec`. The Keychain is reached through Fiddle and Security.framework, with no native code compiled at install or run time.
- `swift/SecureKeysMacros` is a separate, optional package and is not part of the gem.

## 7. Known limitations

- **Client-side secrets can always be extracted** by someone who runs the app (A7). No obfuscation changes that.
- **The decoder is the same in every app.** An attacker who writes a tool for one app built with `secure-keys` can reuse it on others. The per-build random keys only stop them from reusing extracted *keys*.
- **The Keychain items use default access settings.** They are created in the login Keychain, and the Ruby interpreter that created them can read them without a prompt, so any script run with that Ruby can too. Other apps get the macOS access prompt.
- **Debug builds** keep more symbols, so they are easier to analyze than stripped release builds. Don't distribute debug builds.
- **2.x XCFramework mode** is insecure by design and unsupported.

## 8. Changing this model

A change to the generated Swift, encryption, logging, scanning or analytics must keep the controls in section 4, or update this document and the specs in the same pull request.
