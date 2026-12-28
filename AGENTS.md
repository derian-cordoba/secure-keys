# AGENTS.md

Instructions for coding agents working in this repository. For user-facing documentation see `README.md` (full reference), and `docs/*.html` (the GitHub Pages site, including the step-by-step `guide.html`).

## What this project is

`secure-keys` is a Ruby CLI (gem `secure-keys`, Homebrew tap `derian-cordoba/secure-keys`) that embeds secrets in Apple apps without keeping them in git.

- **Build-phase mode (default since 2.0).** `secure-keys source install --target App` adds an Xcode Run Script phase. On every build, `secure-keys source` reads secret names and values from macOS Keychain (local) or environment variables (CI), encrypts each value with its own AES-256-GCM key, and writes a git-ignored `.secure-keys/Generated/SecureKeys.swift` that is compiled into the app. When nothing changed, the file is left untouched so Xcode doesn't recompile it. `source uninstall --target App [--clean]` reverses `install`.
- **Setup helpers.** `secure-keys keys add|list|remove` manages Keychain secrets in the layout `source` reads (values only from a hidden prompt or stdin). `secure-keys doctor` checks secrets, the Xcode integration and the toolchain without building, and exits 1 on a failed check.
- **XCFramework mode was removed in 3.0.** Only `source install` still unlinks an old `SecureKeys.xcframework`, to help people migrate.
- **Validation.** `secure-keys validate scan` (credential patterns), `validate lint` (secrets passed to print/logging calls in Swift and Objective-C) and `validate binary` (a built app audited for values, whole keys, the salt and configuration files), plus a Ruby API.
- **`swift/SecureKeysMacros`.** An optional, separate SwiftPM package (`@Redacted`, `@Sensitive`, `#obfuscated`). It is not shipped in the gem.

## Repository layout

```text
bin/secure-keys                 CLI entry point (sets up Bundler only in a source checkout)
lib/secure_keys/                The implementation, in layers; each folder has its own namespace and
                                dependencies point inward (domain <- application <- infrastructure/interfaces):
  domain/                       SecureKeys::Domain — value objects and rules, no I/O: secrets (EncryptedSecret,
                                SecretLocation), environments, policy (the organization policy and its rules),
                                rotation (Duration, Settings, Schedule, Status), binary_audit (Needle, Finding, BundledFileRule),
                                scanning (rules, findings, baseline),
                                secret_policy (patterns, entropy, ValidateSecret), diagnostics (Check, Fix), errors
  application/                  SecureKeys::Application — use cases, no I/O: GenerateSource, ManageKeychainSecrets,
                                Diagnose (+ diagnostics/*_checks.rb), ScanSource, EnvironmentCatalog
  infrastructure/               SecureKeys::Infrastructure — adapters: secrets (Keychain via Fiddle, ENV, a command, 1Password, AWS, Vault, OIDC tokens), http,
                                generation (renderer, source file, the build phase's PhaseDefinition and its installer/uninstaller),
                                environments (YAML), policy (PolicyFile), rotation (InventoryFile), scanning, diagnostics inspectors,
                                encryption (AesGcm, Sha256), configuration, git (hooks, RepositoryPrefix),
                                reports (Sarif: the SARIF skeleton validate and doctor share)
    generation/projects/        the .xcodeproj adapters behind XcodeProject.open: PbxprojProject (xcodeproj gem) and
                                JSONProject (Xcode 27 project.xcproj; json_project/ holds Document, FileTree,
                                BuildPhases, BuildSettings), ScriptPhase, XcodebuildFormatter
    generation/templates/build_phase/*.swift   Swift templates for build-phase mode
    analytics/                  salt store (Keychain / SECURE_KEYS_ANALYTICS_SALT), HMAC secret IDs, ID map
  interfaces/cli/               SecureKeys::CLI — App (dispatch, error handling), Command base, commands/*,
                                Options, Settings, SecretSelection, EnvFile, presenters/*
  interfaces/ruby_api/          SecureKeys::Validation — the public Scanner and Validator (stable names)
  bootstrap/container.rb        SecureKeys::Bootstrap::Container — the composition root
  support/                      SecureKeys::Support — logger and string helpers, usable from every layer
  errors.rb                     SecureKeys::Error (exit_code) and UsageError
lib/version.rb                  SecureKeys::VERSION, the single version source
spec/                           RSpec; mirrors lib/
swift/SecureKeysMacros/         optional Swift macro package with its own tests
fixtures/EnterpriseApp          a committed .xcodeproj (Debug/Staging/Release: Keychain, Vault, AWS) under a strict
                                .secure-keys-policy.yml; scripts/policy-check breaks each rule (no Xcode needed),
                                scripts/vault-dev starts a local Vault/OpenBao for Staging; smoke-tested
fixtures/RotationClock          Keychain secrets with 1- and 2-minute rotation limits; scripts/rotation-clock (make clock)
                                checks each state as the clock passes it (about a minute, real Keychain, no Xcode)
fixtures/CentralPolicy          scripts/central-check (make central-check): an app whose policy extends org/base.yml, pulled from a
                                stand-in host (scripts/policy-server: token, 401/403/404/500, redirect, oversize); tampering, merging
fixtures/PolicyExceptions       scripts/exceptions-check (make exceptions-check): every exception scope, date boundary (UTC, TZ),
                                exceptions_policy rule, malformed entry and report; Xcode builds played by its variables
fixtures/CentralPolicyApp       scripts/sandbox-check (make sandbox-check): real xcodebuild, sandbox on, with a pulled central
                                policy, a policy beside the project and a Debug exception; needs full Xcode. These three run in
                                fixture-smoke-tests.yml (the first two on Linux)
fixtures/ScanningApp            scripts/scan-check (make scan-check) plants leaks in a git copy and checks scan, lint, ignore,
                                baseline, SARIF and the pre-commit hook; fake credentials are built at runtime, never committed
fixtures/SecretManagers         command, 1password, aws and vault against local stand-ins (scripts/fake-cloud, fake-bin/op);
                                make managers-check. These two run on Linux in fixture-smoke-tests.yml
fixtures/ShippedApp             scripts/binary-check (make binary-check): builds an app with swiftc, checks that validate binary
                                passes it, then plants each leak (values, a whole key, the salt, config files); a Mac, no Xcode.
                                scripts/ios-check (make ios-check, full Xcode): SwiftUIApp's .app, .xcarchive, .ipa and an
                                .xcframework, each audited clean, then with a leak; both smoke-tested
fixtures/AccessAnalytics        analytics: generates for Debug and Release, compiles App/main.swift with swiftc, checks the events
                                and the stripped binary (make analytics-check; a Mac, no Xcode project)
fixtures/RedactedModels         a SwiftPM package using swift/SecureKeysMacros; make redaction-check (a Mac with Swift 6)
fixtures/TuistApp, XcodeGenApp  apps whose project is generated from a manifest (Project.swift, project.yml) that declares
                                the phase `source phase` prints; they need Tuist 4 / XcodeGen 2, and fixture-smoke-tests.yml
                                builds them. Regenerate the manifests' secure-keys parts when the phase changes
script/test-xcode               builds fixtures/SwiftUIApp with real xcodebuild (needs full Xcode; the
                                project.xcproj variant needs Xcode 27.2+ and is skipped before)
script/test-docker              RuboCop + RSpec on Linux in an offline container
script/check-promotion          which branch may merge into staging and main (promotion-guard); spec/ci/branch_flow_spec.rb
script/sync-branches            brings main and staging back into the earlier branches (sync-branches.yml)
ci/gitlab/secure-keys.gitlab-ci.yml  the GitLab CI template: hidden jobs .secure-keys (install, SECURE_KEYS_COMMAND, doctor)
                                and .secure-keys-scan; settings are SECURE_KEYS_SETUP_* variables; spec/ci runs its scripts
                                with bash against fake ruby/gem/bundle. The Bitrise Step is its own repo
                                (derian-cordoba/bitrise-step-secure-keys); keep the three (and action.yml) in step
action.yml                      the GitHub Action (derian-cordoba/secure-keys@v3): sets up Ruby, installs the gem or
                                uses Bundler, exports SECURE_KEYS_COMMAND, runs doctor; tested by workflows/action.yml
docs/                           the GitHub Pages site (*.html, assets/, examples/), design notes
```

## Commands

```bash
bundle install
bundle exec rspec                                   # all specs (~560)
bundle exec rspec spec/generation/source_renderer_spec.rb
bundle exec rubocop                                 # must report no offenses
bundle exec ./bin/secure-keys --help                # run the local CLI
swift test --package-path swift/SecureKeysMacros    # macro expansion tests
script/test-xcode                                   # full Xcode only; also runs in CI
gem build secure-keys.gemspec                       # check packaging
```

CI (`.github/workflows/tests.yml`) runs RSpec, `script/test-xcode` and the macro package tests on macOS. The `tests` check is required on `develop`, `staging` and `main` (see "Branches and releases"); a PR into `staging` or a hotfix always runs it whole. To save macOS minutes, the macOS job runs only when a change touches Ruby, `lib/`, `bin/`, `spec/`, `swift/`, `fixtures/` (except Markdown), `script/test-xcode`, `script/check-promotion`, `script/sync-branches`, `ci/`, the dependencies or the workflow itself. On pull requests, a `changes` job on Linux decides and the macOS job is skipped by `if:` otherwise, which still reports `tests` as passed (a workflow skipped by `paths:` would leave the required check pending forever). Pushes use a `paths:` filter. Keep the two lists in sync, and widen them when the tests start depending on another path.

## Testing notes

- Specs tagged `:swift` (`spec/generation/binary_leak_spec.rb`, `redaction_spec.rb`) compile generated code with `swiftc` and skip themselves when it is missing. On a machine with only the Command Line Tools they run; `script/test-xcode` does not, because it needs full Xcode with the iOS SDKs.
- The macro package uses Swift Testing with `SwiftSyntaxMacrosGenericTestSupport`, so it also runs without XCTest. If an incremental build fails with "TestingMacros plugin not found", delete `swift/SecureKeysMacros/.build`.
- `spec/` mirrors `lib/secure_keys/` (`spec/domain`, `spec/application`, `spec/infrastructure`, `spec/interfaces/cli`, …). CLI help output is asserted in `spec/interfaces/cli/**`. Update those expectations when you change an option or its description.
- Most command specs run `bin/secure-keys` as a subprocess; `spec/interfaces/cli/commands/keys_spec.rb` shows the in-process style (`CLI::App.new(container:, input:, out:)`) with a fake container, which is faster and preferred for new specs.
- Add or update a spec with every behavior change. For a regression, check that the spec fails without the fix.

## Invariants of the generated Swift (do not break)

These are what `spec/generation/binary_leak_spec.rb` and `redaction_spec.rb` protect:

- **Secrets are static properties of a caseless enum, never enum cases.** Case names survive in a stripped binary's reflection metadata.
- **One random AES-256-GCM key per secret, stored as two XOR shares** at opposite ends of the file. Never emit a whole key as contiguous bytes.
- **No lookup by string name.** It would require keeping names in the binary. The key-path helpers `key(for: \.name)` and `key(_:)` are the only accessors besides `SecureKeys.name`.
- **Redacted mode:** `SecureKeys.Secret` is deliberately not `Codable`, `Equatable` or `Hashable`. Its `description`, `debugDescription` and `customMirror` stay redacted. The print, interpolation and `OSLogInterpolation` guards must stay `deprecated` (not `unavailable`; the type checker skips unavailable overloads).
- **The generated file is git-ignored and written atomically with 0600 permissions** (`Infrastructure::Files::AtomicFile`, which stages in the system's temporary folder; see the sandbox note below). Never print secret values in logs, errors or reports. Scanner reports mask matched credentials, including the whole reported line (`LineRule#redacted_line`, which `SinkRule` reuses).
- **The access hook exists only in analytics builds.** With analytics off, the renderer removes the `<#analytics#>` line, and the output is byte-for-byte what 3.0 produced. With analytics on, every build gets the `SecureKeys.Analytics` API so app code compiles in all configurations, but a configuration not listed gets `isActive = false`, no `_secureKeysReport` calls, no IDs and no ID map (and needs no salt). `FirebaseReporter` stays inside `#if canImport(FirebaseAnalytics)`. Every read goes through `_secureKeysReport(id)` before `_secureKeysOpen`; in redacted mode that happens inside the `Secret` closure, so it reports `reveal()`, not property access. `spec/infrastructure/generation/analytics_runtime_spec.rb` compiles and runs it.
- **Analytics never sees a secret's value or name.** Events carry `sk_` + HMAC-SHA256(salt, name) IDs. The salt never goes into the app or a committed file, and the ID→name map lives in the git-ignored `.secure-keys/access-ids.json`. A plain hash of a name would be guessable (`apiKey`), so never drop the salt.
- **Baseline fingerprints never include a raw value.** `Validation::Baseline.fingerprint` hashes the file, the type and the masked line. Hashing the value would commit a crackable hash of weak secrets.
- **Unchanged builds reuse the previous file, never its nonces for new content.** `GenerateSource` re-renders the current values with the existing file's keys, nonces and shares, and skips the write only when the result is byte-for-byte identical. That render reuses GCM nonces, so it must only ever be compared; any difference writes a fresh file with new random keys and nonces.

Templates use `<#placeholder#>` markers filled by `infrastructure/generation/source_renderer.rb`. When you add a template or another non-Ruby file under `lib/`, check that the `spec.files` glob in `secure-keys.gemspec` packages it (`gem build` and inspect).

## Behaviors that surprise people

- **`SECURE_KEYS_IDENTIFIER` with one name** (no delimiter) is read as the name of an environment variable that holds the list, not as the list itself. With two or more names it is the list.
- **CI value lookup order** for a secret name: the exact name, then the name with `-` replaced by `_` and uppercased, then the same with a `SECURE_KEYS_` prefix. `apiKey` → `apiKey`, `APIKEY`, `SECURE_KEYS_APIKEY`.
- **`bin/secure-keys` sets up Bundler only when a `Gemfile` sits next to it** (a source checkout). An installed gem must not load the Gemfile of the folder it runs from (2.0.1 fix).
- **Dotenv files are loaded by `CLI::EnvFile` in `SecureKeys.run`, before any command.** `--env-file` / `--no-env-file` are global and removed from argv there, so subcommand parsers list them only for `--help`. Without either (or `SECURE_KEYS_ENV_FILE`) nothing is loaded: 3.0 removed the implicit `./.env` load, and `doctor` warns when a `./.env` was skipped. Real environment variables always win over the file.
- **Generation refuses** keys listed under `server_only` in `.secure-keys.yml`, and values matching a critical live-credential pattern, unless `--allow-production` is passed.
- **`source:` is validated** (`keychain`, `environment`, `command`, `1password`, `aws`, `vault`, case-insensitive); an unknown value is a `ConfigurationError`, not a silent Keychain fallback. `source: command` runs `command:` once per name in `keys:` (required) through `Infrastructure::Secrets::CommandRunner`: no shell, `{name}` replaced per argument, stdin closed, 30 s timeout that kills the process group. Messages name only the program (`CommandSource#program`), never the full command, which may carry tokens. `source: 1password` (`Infrastructure::Secrets::OnePasswordSource`) reads the whole item with one `op item get --format json --reveal` per process and memoizes its fields; never put `JSON::ParserError#message` in an error, since it quotes the output (the values). `source: aws` (`Infrastructure::Secrets::AwsSecretsManagerSource`) reads one Secrets Manager secret, a JSON object of names and values, with one signed `GetSecretValue` call per process, over `Infrastructure::Http::Client` (Net::HTTP, no AWS gem). The pieces live in `infrastructure/secrets/aws/`: `Signer` (SigV4, checked against AWS's test suite; it builds what is signed, and `Infrastructure::Encryption::Sha256` does the SHA-256 and HMAC-SHA256, as `AesGcm` does the encryption), `CredentialChain` (a role assumed with the CI job's OIDC token through `StsClient` and `WebIdentityToken`, then `AWS_ACCESS_KEY_ID`, then `CliCredentials`, i.e. `aws configure export-credentials`), `SecretsManagerClient` and `Endpoints` (`AWS_ENDPOINT_URL_*`). `Aws::Credentials#inspect` hides the keys; keep keys, tokens and response bodies out of every message. A failed read is memoized too, so `doctor` calls AWS once. `source: vault` (`Infrastructure::Secrets::VaultSource`) follows the same shape in `infrastructure/secrets/vault/`: `Client` (HTTP API, `X-Vault-Token`/`X-Vault-Namespace`, Vault's `errors` list as `Vault::Failure`), `TokenChain` (JWT login with `IdToken`, then `VAULT_TOKEN`, then `~/.vault-token`) and `KvReader` (KV v1 and v2). Both sources get GitHub's OIDC token from `Oidc::GithubActionsToken`, each with its own audience; `VAULT_CACERT` reaches `Http::Client` as `ca_file:`. `spec/interfaces/cli/commands/aws_backend_spec.rb` and `vault_backend_spec.rb` run the binary against `spec/helpers/fake_http_server.rb`. `SecretSelection#backend` is the one place that says which backend is in use; `#external?` covers every secret manager source (`EnvironmentConfig::EXTERNAL_SOURCES`).
- **The identifier can't be a secret name.** Its Keychain entry (service = account = identifier) holds the name list; `keys` refuses it and `doctor` flags it.
- **The Keychain is reached through Fiddle, not a compiled extension.** `Infrastructure::SecurityFramework` calls Security.framework's `SecKeychain*Generic*` functions directly. Up to 2.1.0 the `osx_keychain` gem compiled C at runtime with RubyInline, which needed a compiler and broke between Ruby installs sharing an ABI. Fiddle ships with Ruby (a bundled gem from 3.5, hence the gemspec dependency).
- **Options read `SECURE_KEYS_<NAME>`, never the bare `<NAME>`** (`CLI::Options`). Bare names like `OUTPUT`, `STAGED` or `VERBOSE` are set by shells, CI and Xcode for unrelated reasons.
- **Commands never call `exit`.** A command's `#call(argv)` returns the status; deliberate failures raise a `SecureKeys::Error` (or `UsageError`), and `CLI::App` prints the one-line message. Wire new dependencies through `Bootstrap::Container`, not `.new` inside a command.
- **Diagnostics return fixes as data.** A failed `Domain::Diagnostics::Check` carries a `Fix` (`kind`, `details`); `CLI::Presenters::Fixes` turns it into the command to run. Keep CLI strings out of `application/`.
- **CI detection counts any non-empty value** of the CI variables (Jenkins sets URLs, TeamCity a version), unless it is explicitly false (`CI=false`, `0`).
- **Logger:** information goes to stdout; errors, warnings and deprecations go to stderr. Colors only on a terminal, and never with `NO_COLOR`.
- **Open projects through `Infrastructure::Generation::XcodeProject.open`, never `Xcodeproj::Project.open`.** It returns a `Projects::PbxprojProject` for `project.pbxproj` (turning the gem's errors into one-line `UsageError`s), or a `Projects::JSONProject` for Xcode 27's `project.xcproj`, which the gem can't read. Both answer the same operations, by target name and with paths relative to the project folder, so `BuildPhaseInstaller`, `BuildPhaseUninstaller` and `ProjectInspector` have one code path. A new operation goes into both adapters; format details never leak into those callers.
- **`Projects::JSONProject` edits the document, never models it.** Apple publishes no schema, so it understands only the keys secure-keys touches and keeps every other key, known or not. Facts about the format: a target without `build-phases` has no phases at all; the script is one array entry per line; a setting shared by every configuration is stored once as `KEY`, others as `KEY[config=Name]`; a file is compiled through `"Target/compile-sources"` in its `target-membership`, or by sitting in a synchronized folder (`kind: folder`). `save` asks `xcodebuild -convert-project 'Xcode Project'` (Xcode 27.2+) to format the file, writes valid JSON without it, and writes nothing when nothing changed. `spec/fixtures/xcode27` holds a new Xcode 27.3 project and what Xcode itself writes after an install; regenerate them with a newer Xcode when the format changes.
- **Xcodeproj's `PBXFileReference#build_files` forgets the remaining build files after one is removed.** Check every target's build phases before deleting a file reference (see `BuildPhaseUninstaller`).
- **`validate scan` / `lint` read `.secure-keys-baseline.json` automatically when it exists**, and skip lines containing `secure-keys:ignore` (in `ScanSource`, so both rules honour it).
- **Xcode's user script sandbox** (`ENABLE_USER_SCRIPT_SANDBOXING = YES`, Xcode's default) lets the phase create only its declared outputs and files in the system's temporary folder; any other write fails the build with `Sandbox: … deny file-write-create`. So the installer declares every file the phase writes (`BuildPhaseInstaller#phase`: the generated file first, as `SCRIPT_OUTPUT_FILE_0`, then `.secure-keys/.gitignore` and the analytics ID map) and every file it reads besides secrets (`.secure-keys.yml` and `.secure-keys-policy.yml`, when they exist; a read the sandbox denies is `Errno::EPERM`), `AtomicFile` stages in `Dir.tmpdir`, and `KeysDirectory.ignore` skips an undeclared `.gitignore` with a warning. A new file written during the build needs the same treatment. `script/test-xcode` builds in a folder inside the repository because the temporary folder would hide a denied write.
- **The build phase has one definition.** `Infrastructure::Generation::PhaseDefinition` holds the phase's name, script, inputs, outputs and settings. `BuildPhaseInstaller` writes it into a project, and `source phase` prints it (`CLI::Presenters::BuildPhase`, one module per format) for Tuist and XcodeGen, which regenerate the `.xcodeproj` and would drop an installed phase. Change the phase there, and both follow. Tuist adds only files that exist at `tuist generate`, hence `source phase --placeholder`; XcodeGen takes `optional: true`.
- **The organization policy (`.secure-keys-policy.yml`) is checked wherever a command knows the facts.** `Domain::Policy::OrganizationPolicy` parses it strictly (unknown keys are `InvalidPolicy`, never ignored) into one rule object per section (`domain/policy/rules/`), and `#violations(facts)` / `#enforce!(facts)` take a `Domain::Policy::Facts`, where nil means "unknown here" and skips the rule. `CLI::PolicyFacts` builds the facts: the build reads the target's sandbox and `--strict` flags from Xcode's variables (`SRCROOT`, `ENABLE_USER_SCRIPT_SANDBOXING`, `OTHER_SWIFT_FLAGS`), `source install`/`phase` from their options, `doctor` from `ProjectInspector`'s `TargetFacts` per target. Forbidden names are checked inside `GenerateSource` (`SourceRequest#policy`), after the names are resolved and before any value is read. `Infrastructure::Policy::PolicyFile` finds the file (`--policy`, `SECURE_KEYS_POLICY`, else the current folder). There is deliberately no flag to skip it; a new rule needs a section, a rule class, facts from each command that knows them, and a fix kind in `Presenters::Fixes`. A file may `extends:` a central policy (`BaseReference`): `PolicyMerge` tightens rule by rule (each rule's `#tighten`), never loosens. Exceptions (`PolicyException`, under the base's `ExceptionPolicy`) are applied by `ExceptionMatcher`, which reruns the rule on `Facts#without` the waived items, and `#evaluate` returns an `Evaluation` (violations and `Waiver`s). In infrastructure, `PolicyFile` orchestrates `PolicyReader` (YAML, sandbox messages) and `BasePolicySource` (a path, or `PolicyCache`'s copy with its `PolicyLock`); builds never fetch. `Application::PullCentralPolicy` is `policy pull`. Each rule id is a constant on its rule class (`Rules::GenerationRule::REDACTION`).
- **Key rotation reads dates, never values.** A store may answer `#changed_at(name:)` (`Time` or nil): `KeychainSource` through `SecurityFramework#modified_at` (the item's `mdat` attribute, via `SecKeychainItemCopyContent` with no data requested, so no access prompt), AWS from `GetSecretValue`'s `CreatedDate`, Vault from KV v2's `metadata.created_time`, 1Password from the item's `updated_at`, each memoized with the values. A store without it leaves the age unknown. `Domain::Rotation::Schedule` combines the environment's `rotation:` with the policy's `rotation.max_age` cap; `Application::AssessRotation` turns names into `Rotation::Status`. `GenerateSource` assesses before reading any value and passes the ages to the policy only when it says `enforce: build`; otherwise the build only warns (`warning: ` lines inside Xcode). `doctor`'s Rotation group and its JSON `rotation` list report each age. The build writes `.secure-keys/inventory.json` (names, dates, limits, app version; never a value or a hash of one), declared as a phase output only when rotation is configured (`PhaseDefinition` `inventory:`), and skipped with a warning when a sandboxed phase doesn't declare it.
- **`uninstall` leaves `ENABLE_USER_SCRIPT_SANDBOXING` alone**, because `install` doesn't record whether it or the user set it to `NO`.

## Code style

- Ruby 3.3+. Follow `.rubocop.yml` (line length is not enforced; use keyword-argument shorthand like `name:`).
- Keep domain and application code free of I/O. Keychain, ENV, filesystem, Xcode and the terminal belong in `infrastructure/` or `interfaces/`.
- Commit messages use conventional prefixes: `feat:`, `fix:`, `docs:`, `chore(release):`, `fix(ci):`.

## Documentation

- `README.md` is the reference: update it with every CLI or behavior change.
- **The GitHub Pages site** is static HTML in `docs/`, served as-is: `index.html` (landing), `guide.html` (step by step), `how-it-works.html`, `sources.html`, `examples/*.html` (one page per fixture), `recipes.html`, `fastlane.html` (the fastlane plugin), `generators.html` (Tuist and XcodeGen), `ci.html` (GitLab CI and Bitrise), `policy.html` (the organization policy), `rotation.html` (key rotation), `best-practices.html`, `security.html` and `reference.html`. There is no build step and no dependency besides Google Fonts. The pages have no Jekyll front matter, so `${{ }}` and Liquid-like text stay literal.
  - `docs/assets/site.css` holds the shared styles, and `docs/assets/site.js` the shell. Its `NAV` list is the only place pages are listed: the sidebar and the previous and next links come from it. Its `VERSION` is the only place the site states the version. Each page sets `<html data-root>` (`.` or `..`) and `<body data-page>` (its `NAV` path).
  - `docs/assets/widgets.js` runs the interactive parts. Its lint playground mirrors the `SinkRule` patterns, so update it when that rule changes.
  - The example pages describe `fixtures/` and quote their code. Update both together.
- `CHANGELOG.md` gets a section for every release.

## Branches and releases

Three long-lived branches; `develop` is the default. Full guide with diagrams: `CONTRIBUTING.md`.

| Branch | Holds | Merges in (method) | Required checks |
|---|---|---|---|
| `develop` | integration | any branch (**squash**); `sync/*` (merge commit, automatic) | `tests` |
| `staging` | the release candidate | `release/vX.Y.Z`, `fix/*`, `sync/main-to-staging` (**merge commit**) | `tests`, `rc`, `promotion-guard` |
| `main` | what is released | `staging`, `hotfix/vX.Y.Z`, `docs/*` (**merge commit**) | `tests`, `rc`, `promotion-guard` |

Promotions use merge commits, never squash: `develop` ⊂ `staging` ⊂ `main` stays true by ancestry, and main's tree after a promotion is exactly the tree tested on staging. Feature PRs go to `develop`, never straight to `staging` or `main`.

**Release:**

1. Create `release/vX.Y.Z` from the `develop` commit to ship, with `## Unreleased` in `CHANGELOG.md`. `bump-version.yml` bumps `lib/version.rb`, `Gemfile.lock`, the README badge and `VERSION` in `docs/assets/site.js`, renames `## Unreleased` to `## X.Y.Z`, and opens the PR into `staging`.
2. `rc.yml` runs on that PR: `script/test-docker`, every fixture smoke test (macOS included), and the gem built and tested **installed** (`--version`, and the CentralPolicy, PolicyExceptions and SecretManagers fixtures against the installed binary). `tests` runs whole, without its path filter.
3. On the push to `staging`, `rc.yml` builds the gem once (reproducible, `SOURCE_DATE_EPOCH` = commit date), generates the SBOM, attests both, and keeps them in a **draft** GitHub Release `vX.Y.Z` with `build-info.json` (the tree it was built from). A bug found here is fixed with a `fix/*` branch from `staging`, which rebuilds the draft.
4. Open the PR `staging → main`. `promotion-guard` (`branch-flow.yml`, rules in `script/check-promotion`) checks the version is new, has a CHANGELOG section, and that the draft was built from this exact tree. A promotion that changes `lib/`, `bin/` or the gemspec without a new version is refused.
5. The push to `main` runs `publish-gem.yml`: `detect` publishes when `lib/version.rb` has a version without a tag. The `publish` job waits for the maintainer's approval of the `release` environment (deployments from `main` only), then:
   - downloads the draft's gem, checks `SHA256SUMS` and that main's tree equals the draft's tree;
   - pushes **those bytes** to RubyGems with **trusted publishing** (OIDC, no API key) and a Sigstore attestation;
   - publishes the draft (which creates the `vX.Y.Z` tag) with generated notes and the Sigstore bundle;
   - moves the major tag (`v3`) that the GitHub Action is used by, unless a newer release in that major exists;
   - bumps the Homebrew formula with `HOMEBREW_TAP_TOKEN` (falls back to `GH_PAT`).
6. `sync-branches.yml` (`script/sync-branches`) brings `main` back: it fast-forwards `staging` when it can, and opens a `sync/*` PR into `develop` (and into `staging` after a hotfix) that merges itself with a merge commit once approved.

**Hotfix:** create `hotfix/vX.Y.Z` (the next patch) from `main`. `bump-version.yml` opens its PR into `main`, where `rc.yml` runs everything and builds the draft; add the CHANGELOG section by hand. The sync takes it back to `staging` and `develop`. **Docs fix:** `docs/*` from `main` may change only `docs/` and Markdown; it updates the site (Pages serves `docs/` from `main`) and publishes nothing.

Bots push and open PRs with the release GitHub App (`RELEASE_APP_ID`, `RELEASE_APP_PRIVATE_KEY`) or, until it exists, `GH_PAT`; `GITHUB_TOKEN` would start no workflow and the required checks would never report.

The publish job is safe to re-run: when the version is already on RubyGems, it downloads that gem instead of pushing, and only completes the missing steps. Re-running a run uses the workflow as it was at that commit, so when the fix is in the workflow itself, merge the fix and start the workflow by hand from `main` with the version (`gh workflow run publish-gem.yml --ref main -f version=X.Y.Z`); it still needs a draft built from main's tree (`gh workflow run rc.yml --ref main -f draft=true`). Actions are pinned to commit SHAs; Dependabot updates them.

Publishing to RubyGems cannot be undone, and a version number can never be reused.
