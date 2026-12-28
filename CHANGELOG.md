# Changelog

## Unreleased

### Features

- **`secure-keys validate binary <app>` audits the app you ship.** It looks through a built `.app`, `.ipa`, `.xcarchive` or `.xcframework` for each secret's value (UTF-8, UTF-16LE and Base64), each whole AES key of the generated file that built it, the analytics salt, and configuration files copied into the bundle (`.env`, `.secure-keys.yml`, `.secure-keys/`, `.xcconfig`). Values are read as the build reads them and never printed: a finding names the secret, the encoding, the file and the byte offset. It exits 1 on a finding, reports what it couldn't check instead of passing it, and `--no-values` reads no secret for a fork's pull request. An `.ipa` is unzipped into a private folder and refused when an entry would escape it, be written through a symbolic link, or unzip past 4 GiB; an `.xcarchive` leaves out its dSYMs unless `--include-dsyms`. The new `fixtures/ShippedApp` builds an app with `swiftc`, and SwiftUIApp's `.app`, `.xcarchive`, `.ipa` and an `.xcframework` with Xcode, audits each clean, and plants a leak in each.
- **Every problem `doctor` reports has a stable id.** `doctor --format json` gives each warning and failure an `id`, such as `secrets.missing`, `project.phase_order` or `policy.secrets.forbidden`, and a `subject`, such as the secret's name or the target. Ids never change between releases, while labels may be reworded, so tools can match on them. The README lists every id. The JSON layout keeps `schema_version` 1: the fields are added, none is renamed.
- **`doctor --format sarif` for GitHub code scanning.** Every warning and failure becomes an alert on the repository's *Security* tab, as leaked credentials from `validate scan` already do. Alerts are keyed by the check's id and subject (as the `primaryLocationLineHash` GitHub reads), so a reworded detail or an edited line keeps the same alert, two problems at one line stay two alerts, and a check that passes closes it. Each points at the line to change (the policy's section or exception, the secret in `.secure-keys.yml`, the Xcode project), named from the repository's root, also from a monorepo's subfolder. A rule an exception waives is a note carrying the exception (and a SARIF suppression, which GitHub ignores), and each environment is its own category, so `staging` never closes `production`'s alerts.
- **The GitHub Action writes `doctor`'s SARIF: `doctor-sarif:`.** Set it to a path, and the action writes the file before `doctor` fails the step, and returns its path as the `doctor-sarif` output for `github/codeql-action/upload-sarif`. The text report stays in the log.

### Changes

- **Releases are no longer mirrored to GitHub Packages.** The mirror had failed to authenticate since 3.2.1, so its last version there is 3.1.0. Install from RubyGems, or take the `.gem` from the GitHub Release, where its provenance and SBOM attestations are checked with `gh attestation verify`.

## 3.7.1

### Bug fixes

- **`doctor` checks the `SECURE_KEYS_COMMAND` the build phase runs, outside a project too.** Without an `.xcodeproj` to read it from, `doctor` checked the default `secure-keys` command, even when `SECURE_KEYS_COMMAND` named another one. Off CI, where it checks the command against the build phase's `PATH`, it then failed with "secure-keys is on your shell's PATH but not the build phase's".

## 3.7.0

**Upgrade if your policy sets `sources.ci`.** In 3.6.0, a CI build whose environment read from `command`, `keychain` or `1password` passed `sources.ci` without a word (see Bug fixes). A central policy can require this release with `secure_keys.minimum_version: 3.7.0`.

The Bitrise Step doesn't run `policy pull` yet: on Bitrise, run `secure-keys policy pull` in a Script step before the build when the policy has `extends:`.

### Features

- **A central organization policy: `extends:`.** A repository's `.secure-keys-policy.yml` can extend one policy that the security team owns, by `url:` or `path:`, so a rule changes in one place instead of in every app. The central policy is a floor: the repository's file can only tighten it (shared sources only, forbidden names add up, the shorter `max_age`, the later `minimum_version`…), and two files that contradict each other are an error.
  - **Builds never touch the network.** `secure-keys policy pull` downloads the central policy into the git-ignored `.secure-keys/policy/` folder, and every command reads that copy. It checks the download against an optional `sha256:` pin, the rules and the repository's file before keeping it. It sends a bearer token from the variable `token_env:` names, accepts only HTTPS (plain HTTP only to this machine), follows no redirect and reads at most 64 KiB. A copy that is missing, from another URL, or edited after it was pulled fails, as an unreadable policy already did.
  - The build phase lists the copy (or the `path:`) as an input for Xcode's user script sandbox, and `doctor` fails a sandboxed phase that doesn't, and warns when the copy is more than 7 days old and not pinned.
  - The GitHub Action (new input `policy-pull`, on by default) and the GitLab template (`SECURE_KEYS_SETUP_POLICY_PULL`) run `policy pull` before `doctor` when the policy has `extends:`.
- **Policy exceptions.** `exceptions:` lists audited exceptions to a rule, each with a `reason`, a `ticket`, an `owner` and an `expires` date, scoped to `names`, `configurations` or `targets`. A waived rule is never hidden: the build prints it as an Xcode warning, and `doctor` shows it as a warning, warns 14 days before an exception expires, and reports expired ones. Once it expires, the rule fails again. The central policy's `exceptions_policy:` decides whether repositories may list exceptions (`local`), how long one may last (`max_days`) and which rules take none (`not_waivable`).
- **Stable rule ids.** Every policy rule has an id, such as `secrets.forbidden` or `generation.script_sandboxing`, which exceptions name. `doctor --format json` is unchanged.
- **`secure-keys policy show`** prints the policy in effect: where it comes from, every rule, and each exception with its state. `--format json` prints it for audits.
- `fixtures/EnterpriseApp`'s `make policy-check` now also extends a central policy, tries to loosen it, and checks an active exception, an expired one, one that lasts too long and one for a rule that takes none.

### Bug fixes

- **`sources.ci` applies to every CI build, whatever the source.** The policy decided whether a build ran on CI from the environment's source: an environment in `.secure-keys.yml` counted as CI only with `source: environment`. A CI job whose environment read from `command`, `keychain` or `1password` passed `sources.ci: [aws, vault]` without a word. It now uses the same CI detection as the rest of secure-keys (the CI variables, or `--ci`), in the build and in `doctor`. Off CI, `sources.ci` doesn't apply, even with `source: environment`; `sources.allowed` still does. Found by `fixtures/PolicyExceptions`.
- **A policy that isn't valid YAML names its file once:** `.secure-keys-policy.yml: invalid YAML (did not find expected node content, line 3 column 1)`, instead of repeating the file name inside the parentheses.
- **`@Redacted` compiles on an actor** (#102). The generated `description` and `customMirror` read the actor's state from a nonisolated context. They're now `nonisolated`, and each `var` shows as `<isolated>`, because reading it needs `await`. A `let` must have a `Sendable` type or be `@Sensitive`. Contributed by @santelizvargas.
- **`@Redacted` compiles on a type in a `public` or `package` extension** (#104). The type takes its access level from the extension, but the macro looked only at the type's own modifiers, so `description` wasn't public enough: `property 'description' must be declared public`. A modifier on the type still wins. Contributed by @santelizvargas.
- **No warning for an optional property in a `@Redacted` type** (#105). The generated `customMirror` raised `expression implicitly coerced from 'String?' to 'Any'` for each optional property that isn't `@Sensitive`, which broke builds that treat warnings as errors. The output doesn't change. Contributed by @santelizvargas.
- **`validate scan --staged` and `validate lint --staged` count files, not lines.** Their "Files scanned" line showed the number of lines in the staged diff. It now shows how many files have added lines.

### Documentation

- **Three fixtures for the central policy and exceptions**, run by the fixture smoke tests:
  - `CentralPolicy` (`make central-check`, Linux too) pulls a central policy from a local stand-in host. It checks the token, every way a host fails (401, 403, 404, 500, a redirect, an oversized body, a host that is down), pins, tampered and stale copies, `extends: path:` inside and beside the project, `--policy`, the phase's inputs, `doctor`, `policy show`, and the merge, setting by setting, tightening and trying to loosen.
  - `PolicyExceptions` (`make exceptions-check`, Linux too) waives each kind of rule. It covers every scope (whole rule, names, configurations, targets, rotation), expiry dates on their boundaries and in time zones a day apart, `max_days`, `not_waivable` and `local: forbidden`, every malformed entry, and the build, `doctor` and `policy show` reports.
  - `CentralPolicyApp` (`make sandbox-check`, full Xcode) builds an app with real `xcodebuild` and the script sandbox on. It reads a pulled central policy and one beside the project, catches a phase installed before `extends:` was added, and lets Debug build without the sandbox under an exception while Release is refused.

- **Four new example projects in `fixtures/`, one per feature.** Each runs the feature from start to finish with one `make` target and checks every state it prints, with no Xcode project, account or network:
  - `ScanningApp` (`make scan-check`) plants a live key, an `.xcconfig` secret and a logged secret in a throwaway git copy. It checks that `validate scan`, `validate lint`, `secure-keys:ignore`, the baseline, the JSON and SARIF reports and the pre-commit hook catch each one, with the value masked.
  - `SecretManagers` (`make managers-check`) reads the same secrets with `source: command`, `1password`, `aws` and `vault`, against local stand-ins for each. It checks that each store gets one call per build, that ages come from the store's own date, and that broken setups fail without showing a value.
  - `AccessAnalytics` (`make analytics-check`) builds an app for Debug and Release with `swiftc`. It shows which secrets the app reads, by opaque ID, and checks that the stripped binary holds no name, value or salt and that Release reports nothing.
  - `RedactedModels` (`make redaction-check`) uses `@Redacted`, `@Sensitive` and `#obfuscated` on a struct, a class and an actor. It checks that no sensitive value appears in `print`, `dump` or interpolation, however `@Sensitive` is written. It builds with warnings as errors, and covers the recent fixes: a type in a `public extension` (#104), an optional property (#105) and an actor (#102).

  `ScanningApp` and `SecretManagers` also run on Linux, and the fixture smoke tests run them there. The Examples page lists every feature check, including `RotationClock`.
- **The mode picker on How it works switches modes again.** Its buttons stayed on `--strict`: the widget and the section's heading shared the `modes` ID, so the script looked for the buttons inside the heading. The widget has its own ID now, and the heading keeps `#modes`, so links to it still work.

## 3.6.0

### Features

- **AWS Secrets Manager, natively: `source: aws`.** An environment can read every secret from one Secrets Manager secret holding a JSON object of names and values (the console's key/value secret), with one call per build. secure-keys calls AWS itself, signing the request with Signature Version 4, so neither the AWS CLI nor an SDK is needed, and no gem was added. Credentials come from the first source available:
  - in CI, `role:` (or `AWS_ROLE_ARN`) is assumed with the job's OIDC token through STS `AssumeRoleWithWebIdentity`, so no AWS keys are stored. The token comes from GitHub Actions (`permissions: id-token: write`), `SECURE_KEYS_AWS_WEB_IDENTITY_TOKEN` (GitLab CI's `id_tokens:`) or `AWS_WEB_IDENTITY_TOKEN_FILE`;
  - `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`, as `aws-actions/configure-aws-credentials` sets them;
  - on a Mac, the AWS CLI's profile through `aws configure export-credentials`, which covers IAM Identity Center (SSO).

  The region comes from `region:`, the secret's ARN or `AWS_REGION`. `doctor` checks every name with the same single call and suggests how to check the secret. Errors name AWS's error code and where the credentials came from, never a value. `AWS_ENDPOINT_URL_SECRETS_MANAGER`, `AWS_ENDPOINT_URL_STS` and `AWS_ENDPOINT_URL` replace the endpoints, as in the AWS SDKs.

- **HashiCorp Vault, natively: `source: vault`.** An environment can read every secret from one Vault KV secret (version 2 by default, or `kv_version: 1`), one key per name, with one call per build, over Vault's HTTP API: the `vault` CLI isn't needed. The token comes from the first source available:
  - in CI, a JWT login to `role:` with the job's OIDC token, so no Vault token is stored. The token comes from GitHub Actions (`permissions: id-token: write`, for `audience:`, default `vault`) or `SECURE_KEYS_VAULT_ID_TOKEN` (GitLab CI's `id_tokens:`);
  - `VAULT_TOKEN`, as `hashicorp/vault-action` sets it;
  - on a Mac, `~/.vault-token`, written by `vault login`.

  `address:` defaults to `VAULT_ADDR`, `namespace:` to `VAULT_NAMESPACE` (Vault Enterprise, HCP Vault), and `VAULT_CACERT` trusts a private certificate authority. `doctor` checks every name with one read. Errors carry Vault's own message (`permission denied`, a claim that doesn't match the role), never a value or a token.

- **Organization policy: `.secure-keys-policy.yml`.** A security team sets rules once and every app follows them:
  - `sources.allowed` and `sources.ci`: which `source:` environments may read from, and which CI builds must use, such as `[aws, vault]` to replace plain CI variables with a secret manager and OIDC;
  - `secrets.forbidden`: case-insensitive globs of names no app embeds, an organization-wide `server_only` that `--allow-production` doesn't lift;
  - `generation`: `allow_production: false` refuses `--allow-production`, `script_sandboxing: required` refuses a disabled user script sandbox, and `redaction: redacted` or `strict` sets the least redaction;
  - `analytics`: `allowed`, `forbidden` or `required`;
  - `secure_keys.minimum_version`.

  The build fails before writing anything, reading the target's sandbox and `--strict` flags from the build settings Xcode gives the phase; `source install` and `source phase` refuse before touching the project; `doctor` adds an *Organization policy* group with each broken rule, per target, and its fix. The file is `--policy PATH` or `SECURE_KEYS_POLICY`, else `.secure-keys-policy.yml` in the project folder. Unknown versions, sections and keys are errors, so a typo never turns a rule off, and there is no option to skip the policy. A new documentation page, Organization policy, shows how to protect the file with CODEOWNERS or provide it from CI.
  - The build phase lists `.secure-keys-policy.yml` as an input when it exists, because Xcode's user script sandbox denies the phase any file it doesn't declare. `doctor` fails a sandboxed phase installed before the policy, and no longer suggests turning the sandbox off when the policy requires it. A policy the build can't read fails the build with what to do.
  - A new fixture, `fixtures/EnterpriseApp`, builds Debug from the Keychain, Staging from Vault and Release from AWS under a strict policy. `make policy-check` breaks each rule and checks the refusal, and the fixture smoke tests build Staging against a local OpenBao server.

- **Key rotation: `rotation:` in `.secure-keys.yml`.** Each environment can set a maximum age for its secrets, `max_age: 90d`, with per-key overrides (`d`, `w` or `y`, and `h` or `min` for trying it out). secure-keys learns when each value last changed from its store, without reading the value:
  - the Keychain item's modification date, read with no access prompt;
  - AWS's version `CreatedDate`, Vault KV v2's `created_time` and 1Password's `updated_at`, each from the call that already reads the values.

  Environment variables and commands keep no date. Each surface reports the age differently:
  - `doctor` has a *Rotation* group: it warns 14 days before the limit and fails an overdue secret with the way to rotate it. `doctor --format json` adds a `rotation` list.
  - The build warns, as an Xcode build warning in the phase, and still builds.
  - `keys list` shows when each value changed and whether it is due.
  - `keys rotate <name>` replaces a Keychain value with a different one. For a secret manager, it prints where to change the value, without putting it in shell history.
  - Each build writes `.secure-keys/inventory.json`: names, change dates and limits, plus the configuration and app version, never a value or a hash. Keep it as a CI artifact to tell which releases carry a rotated key. The build phase declares it as an output when rotation is configured.
  - The organization policy gains a `rotation:` section. `max_age` caps every secret, even in projects without `rotation:`, and refuses a project limit above it. `unknown_age: fail` fails a secret with no date, and `enforce: build` fails builds, not only `doctor`.
  - `fixtures/EnterpriseApp` now rotates its secrets under a 180-day cap and keeps the inventory in its release workflow.
  - A new fixture, `fixtures/RotationClock`, plays the schedule out with 1- and 2-minute limits: `make clock` checks each state against the real Keychain in about a minute.

### Fixes

- **`@Redacted` hides a property however `@Sensitive` is written** ([GHSA-g72j-j7p9-62g8](https://github.com/derian-cordoba/secure-keys/security/advisories/GHSA-g72j-j7p9-62g8)). The macro compared the attribute's text with `Sensitive`, so `@SecureKeysMacros.Sensitive`, `@SecureKeysMacros::Sensitive`, `` @`Sensitive` `` and an `@Sensitive` inside `#if` compiled, but the value appeared in `description`, `debugDescription` and `customMirror`, and so in `print`, `dump` and logs. It now compares the last part of the name and looks inside every `#if` branch. This affects only the optional `swift/SecureKeysMacros` package, from 2.0.0 through 3.5.0, not the gem. Reported and fixed by @santelizvargas.
- **`@Redacted` compiles on a struct with a `lazy var`** (#95). The generated `description` and `customMirror` can't initialize a lazy property, so they show `<lazy>` for one that isn't `@Sensitive`. Contributed by @santelizvargas.

## 3.5.0

### Features

- **Projects generated by Tuist or XcodeGen.** They rewrite the `.xcodeproj` from a manifest, so a phase added by `source install` was lost the next time the project was generated. `secure-keys source phase` prints the phase to declare in the manifest instead, as `--format xcodegen` (a `project.yml` snippet), `tuist` (a `Project.swift` snippet), `json` or `script`. The output covers what `install` adds:
  - the script, and its input and output files, which Xcode's script sandbox needs;
  - the generated file, for the target's sources;
  - the build settings for `--environments`, `--strict` and `--disable-script-sandboxing`.

  It takes the same options as `install` and touches no project. Tuist adds only files that exist when it generates the project, so `--placeholder` writes one to run before every `tuist generate`. A new documentation page, Tuist and XcodeGen, covers both, and CI. Two new fixtures, `TuistApp` and `XcodeGenApp`, show it working: each needs its generator installed, and the fixture smoke tests build them twice a week.
- **`doctor --format json`** prints the report as a JSON document, for dashboards, audits and other tools. It holds the tool's version, what was checked (environment, source, identifier), `ok`, a summary of the counts, and every check with its status, label, detail and fix. A fix is data (`kind`, `details`) plus the text the report prints. The exit status is the same as the text report's, stdout holds only the document, and it never contains a secret value. `schema_version` versions the layout: fields may be added, never renamed or removed.

- **`validate scan` reads `.xcconfig` files by default.** Build settings end up in `Info.plist` and in the app, so a key left in an `.xcconfig` ships with it, and `.xcconfig` was not in the default extensions. It is now, and the scan reads it the way Xcode does: values aren't quoted, so a new `xcconfig_secret` finding (medium) reports a setting whose name says it holds a secret (`API_KEY`, `*_SECRET`, `*_TOKEN`, `PASSWORD`…) and whose value is a literal of at least 8 characters. Conditions like `[config=Release]` and `//` comments are understood, and a reference like `$(inherited)` is not reported. The reported line masks the value. Known credential formats (`sk_live_…`, `AIza…`, `ghp_…`) were already found anywhere in a scanned file, and still are. The fastlane plugin's `secure_keys_validate` gets this too, since it runs `validate scan`. A project with an `.xcconfig` may see new findings: move the secret to secure-keys, or accept it with `// secure-keys:ignore` or `--update-baseline`.

- **GitLab CI and Bitrise.** They get what the GitHub Action does: install secure-keys (through Bundler when your `Gemfile.lock` lists it), export `SECURE_KEYS_COMMAND` for the build phase, and run `doctor` before the build.
  - GitLab CI: a template, `ci/gitlab/secure-keys.gitlab-ci.yml`, to include at a release tag. It defines hidden jobs only: `.secure-keys`, to extend in the job that builds, and `.secure-keys-scan`, which runs `validate scan` in a Linux container and keeps the JSON report. Its settings are `SECURE_KEYS_SETUP_*` job variables, which no secure-keys option reads.
  - Bitrise: a Step in its own repository, [derian-cordoba/bitrise-step-secure-keys](https://github.com/derian-cordoba/bitrise-step-secure-keys), used as `git::…@1.0.0`.

  A new documentation page, GitLab CI and Bitrise, covers both, and how to do the same in any other CI.

### Fixes

- **`bundle exec secure-keys` works in builds started from Xcode.** Xcode starts the build phase with `/usr/bin` first on `PATH`, and the phase added the Ruby managers' shims (rbenv, asdf, mise) and Homebrew after it. So `bundle` was macOS's `/usr/bin/bundle`, on Ruby 2.6, which fails with `Could not find 'bundler' (…) required by your Gemfile.lock`. The phase now puts those folders first when the only Ruby it would find is macOS's own (or none). When the caller already chose a Ruby (fastlane, CI, `xcodebuild` from a shell), they still go last, so that Ruby wins. **Run `secure-keys source install --target <target>` again** to update an existing phase. `doctor` warns about a phase that still has the old line, and models the new order in its Toolchain check.

### Documentation

- **A fastlane page** on the documentation site, for the `secure_keys` plugin (`fastlane-plugin-secure_keys`). It covers installing it, complete lanes (TestFlight, several environments, GitHub Actions, pull request checks, a project in a subfolder), what each action does, every option, recommendations and troubleshooting. The README has a short fastlane section, and Recipes links to the page. Ruby samples on the site are now highlighted.

## 3.4.0

### Features

- **A GitHub Action.** `uses: derian-cordoba/secure-keys@v3` sets up Ruby, installs secure-keys (through Bundler when your `Gemfile.lock` lists it), sets `SECURE_KEYS_COMMAND` so the build phase runs that copy, and runs `secure-keys doctor`, which fails before the build with every missing secret. `@v3` follows the newest 3.x release, and `@v3.4.0` installs exactly that version. The README lists its inputs.

### Fixes

- **`doctor` no longer passes a phase command that can't run from Xcode.** It checked only that the program is on the build phase's `PATH`. A build started from Xcode puts `/usr/bin` first, so with `--command "bundle exec secure-keys"` the phase runs macOS's own `/usr/bin/bundle`, on Ruby 2.6, which fails with `Could not find 'bundler' (…) required by your Gemfile.lock`. doctor now finds the Ruby a command runs on in the phase, from its shebang. It fails below Ruby 3.3, and suggests a copy that runs on a supported one, such as `~/.rbenv/shims/bundle`. Commands whose Ruby only running them would tell, such as rbenv shims and Homebrew's wrapper, still pass. Under `bundle exec secure-keys doctor`, Bundler's variables no longer hide the problem: the version check runs without them, as a build from Xcode would. Builds from fastlane and CI pass their own `PATH` through and weren't affected.
- **`doctor` expands `$HOME` in the phase command**, as the phase's shell does, so `--command "$HOME/.rbenv/shims/bundle exec secure-keys"` is found instead of reported missing.

### Documentation

- **The troubleshooting tables and the guide no longer suggest `--command "bundle exec secure-keys"` for builds from Xcode**, for the reason above. They suggest Homebrew, or your Ruby manager's `bundle` by absolute path.

## 3.3.0

### Features

- **Xcode 27 projects.** `source install`, `source uninstall` and `doctor` now work with projects saved in Xcode 27's project format, a JSON `project.xcproj`, which the xcodeproj gem can't read. secure-keys edits only its own phase, file entry and build settings, keeps the rest of the file as it was, and asks Xcode 27.2 or later to format it, so `git diff` shows only those lines. Before, these commands stopped with a message asking you to add the build phase by hand.

### Fixes

- **Builds with Xcode's script sandbox no longer fail.** With `ENABLE_USER_SCRIPT_SANDBOXING = YES`, Xcode's default, the phase may only create the files it declares as outputs. Generation wrote a temporary file next to `SecureKeys.swift` and created `.secure-keys/.gitignore`, and the sandbox denied both (`Sandbox: ruby deny(1) file-write-create`). The temporary file now goes to the system's temporary folder, and `source install` declares `.secure-keys/.gitignore` (and the analytics ID map, when analytics is on) as outputs of the phase. **Run `secure-keys source install --target <target>` again** to update an existing phase. Until then, a sandboxed build skips the `.gitignore` with a warning instead of failing.
- **`.secure-keys/.gitignore` is written when the project path goes through a symbolic link** (such as `/tmp`). It was looked up from the working folder, so it was skipped.
- **`source install` writes a placeholder `SecureKeys.swift`**, so Xcode doesn't show the file as missing before the first build.
- **Migrating from the XCFramework also removes it from Embed Frameworks.** `source install` unlinked a legacy `SecureKeys.xcframework` from **Link Binary With Libraries** only. When the app also embedded it (**Embed & Sign**, Xcode's default for an XCFramework), the **Embed Frameworks** entry and the file reference stayed, and the next build failed on a framework that no longer exists. Both are now removed.

### Documentation

- **A new documentation site,** with a new design. The single page is now a site with a sidebar, an "On this page" list and previous/next links, in light and dark themes:
  - a step-by-step guide, now part of the site instead of a separate Markdown page;
  - how it works;
  - where values come from;
  - a page for each example project;
  - recipes (GitHub Actions, 1Password and AWS with OIDC, pre-commit hooks, code scanning, key rotation, analytics);
  - best practices;
  - security;
  - a CLI and configuration reference.

  Links to the old page's sections redirect to their new pages.
- **The example projects** (`fixtures/`) use build-phase mode and safe setup scripts, and each one's README walks through it.

## 3.2.1

### Fixes

- **Projects in the Xcode 27 format get a clear message instead of a stack trace.** The xcodeproj gem only reads `project.pbxproj`, so `source install` and `source uninstall` crashed on a project that only has Xcode 27's `project.xcproj`. They now stop with a one-line error that links to the new README section, [Adding the build phase by hand](README.md#adding-the-build-phase-by-hand), and `doctor` skips the project checks with a warning. Generating the secrets never touched the project, so a phase added by hand works as before.
- **Errors from the xcodeproj gem are one-line messages**, without its color codes or `[!]` prefix, like every other error. A missing or broken `project.pbxproj` used to print a stack trace.

## 3.2.0

### Features

- **External secret managers (`source: command`).** An environment in `.secure-keys.yml` can read each value by running a command, such as `op read "op://Mobile/iOS/{name}"`, `aws secretsmanager get-secret-value …`, `vault kv get -field={name} …` or `doppler secrets get {name} --plain`. The README lists commands for 1Password, AWS Secrets Manager and Parameter Store, Vault, Doppler, Infisical, Google Secret Manager and Azure Key Vault, and [`docs/secret-managers.md`](docs/secret-managers.md) has a recipe for each: how to organize the secrets, signing in on a Mac, a wrapper script for teams, and a GitHub Actions job that signs in with OIDC or a scoped token.
  - `{name}` is replaced in each argument, and the program runs without a shell, so a name can't inject anything.
  - Its standard input is closed, and it is stopped (with anything it started) after 30 seconds.
  - `keys:` is required, so only the secrets you list are embedded, never whatever the manager holds.
  - Errors show the program's name, exit status and first line of its error output, never the command or a value.
  - `doctor` runs the command for each secret and reports the ones that fail with a fix; `env list` shows the command; `keys` refuses a command environment, as it does for one that reads environment variables.

- **1Password (`source: 1password`).** Set `vault:` and `item:` under `1password:`, and each secret in `keys:` is the item's field with that label. Every secret is read with **one** `op item get` call per build (and per `doctor` run), instead of one process per secret.
  - `section:` narrows the fields to one section, `account:` picks an account, and `cli:` sets the path to `op`. A bare `op` is looked up on `PATH`, then in `/opt/homebrew/bin` and `/usr/local/bin`, so builds started from Xcode find it without a wrapper.
  - Errors name the item and the field (missing, or a label used in several sections), or show `op`'s first error line. Output that isn't JSON is reported without quoting it, since it would hold the values.
  - `doctor`, `env list` and `keys` handle it like the other sources.

### Fixes

- **An unknown `source:` in `.secure-keys.yml` is an error.** A typo such as `source: enviroment` used to read the Keychain without a word. The value is now case-insensitive, and anything other than `keychain`, `environment`, `command` or `1password` stops with the list of valid sources.

### Security

- **Verifiable releases.** This is the first release published by GitHub Actions with RubyGems trusted publishing (OIDC, no stored API key), from a protected `release` environment. Each release comes with:
  - a Sigstore attestation on RubyGems.org;
  - SLSA build provenance and an SBOM attestation on GitHub;
  - a CycloneDX SBOM of the gems a user installs, `SHA256SUMS` and the Sigstore bundle, attached to the GitHub Release.

  The gem is built reproducibly from the commit date. See [Verifying a release](README.md#verifying-a-release).
- **Security policy and threat model.** [`SECURITY.md`](SECURITY.md) explains how to report a vulnerability, and [`docs/threat-model.md`](docs/threat-model.md) lists what secure-keys protects, from whom, and its limits.

## 3.1.0

### Features

- **Secret-access analytics.** Debug builds, or whichever configurations you choose, can report when client code reads a secret. Events carry an opaque ID per secret (`sk_` + HMAC-SHA256 of the name with a salt that never goes into the app), never its name or value.
  - **Setup:** an `analytics:` block in `.secure-keys.yml` sets `enabled`, `configurations` (default Debug), `report` (`first_per_launch` or `every_read`), `sample_rate` and `event_name`. It's validated, and `env init` writes it commented out.
  - **Salt and IDs:** `secure-keys analytics init` creates the salt, `analytics salt` prints it for CI (`SECURE_KEYS_ANALYTICS_SALT`), and `analytics names` maps IDs back to names from the git-ignored `.secure-keys/access-ids.json`.
  - **In the app:** `SecureKeys.Analytics` has:
    - `configure(reporter:policy:)`, `configure(reporters:policy:)` and `reset()`;
    - an `Event` with the opaque `secretID`, the build `configuration` and the `date`;
    - the `Reporter` and `Policy` protocols, for any platform or rule.
  - **Built in:** `FirstReadPolicy`, `EveryReadPolicy(sampleRate:)`, `LocalReporter` (os_log and counts), `CompositeReporter`, and `FirebaseReporter` when the app links `FirebaseAnalytics`. The README has Mixpanel, Amplitude, Datadog and backend examples.
  - **What counts as a read:** a read is reported when generated code decrypts a secret; in redacted mode, on `reveal()` and `withValue`.
  - **Which builds report:** the configuration comes from Xcode's `CONFIGURATION`, or the new `source --configuration`.
    - Configurations not listed get the same API with `isActive == false`, so app code compiles everywhere. Those builds have no reporting calls, no IDs and need no salt.
    - A build that should report but has no salt fails with the fix.
    - With analytics off, the generated file is byte-for-byte what 3.0 produced.
  - **Checks:** `doctor` reports whether analytics is on and where the salt comes from.

## 3.0.0

This release also includes the fixes planned for 2.1.1, which was not released on its own.

### Breaking changes

- **A `.env` in the current folder is no longer loaded implicitly** (deprecated in 2.1.0). Pass `--env-file .env` or set `SECURE_KEYS_ENV_FILE` to load it. `secure-keys doctor` warns when it finds a `.env` it didn't load.
- **XCFramework mode is removed.** Bare `secure-keys`, `--xcframework`, `env generate` and their options are gone. Running `secure-keys` without a command now prints the list of commands. `source install` still unlinks an old `SecureKeys.xcframework` when you migrate. To keep the old mode, pin `gem 'secure-keys', '~> 2.1'`.
- **The `output` field in `.secure-keys.yml` is ignored.** It only applied to XCFramework mode. Old files with it still load.
- **The compatibility `require` paths are removed:** `lib/core`, `lib/environment`, `lib/validation`, `lib/services` and `lib/keys.rb`. Use `require 'secure_keys'`, which also loads the public Ruby API (`SecureKeys::Validation::Scanner`, `SecureKeys::Validation::Validator`).
- **Internal Ruby constants have new names,** following their layer: `Domain::…`, `Application::…`, `Infrastructure::…`, `CLI::…`. The public API keeps `SecureKeys::Validation::Scanner`, `Validator`, `ScanResult`, `Finding` and `ValidationResult`.
- **Errors are one-line messages with an exit status.** Unknown options and missing arguments no longer print a Ruby stack trace. An unknown subcommand prints the error without repeating the help.
- **Report output stays on stdout.** `env diff` and the `validate scan` severity summary no longer send part of the report to stderr.

### Internal

- **CLI:** `CLI::App` dispatches to one `Command` class per command. Commands parse into an `Options` value, return their exit status, and never call `exit`. A single place turns `SecureKeys::Error` (and option-parsing errors) into a message and status. The per-command parser, handler and action classes, `Globals` and `CLI::Invocation` are gone.
- **Dependencies:** `Bootstrap::Container` builds every use case and adapter. The secret backends are one store each (`fetch` and `locate`), and infrastructure no longer depends on the CLI.
- **Doctor:** `Diagnose` is split into `SecretChecks`, `ProjectChecks`, `ToolchainChecks` and `ConfigurationChecks`. A failed check carries a `Fix` (`kind`, `details`), and `CLI::Presenters::Fixes` turns it into the suggested command.
- **Value objects:** `Domain::EncryptedSecret` and `SourceFile::Entry` replace hashes in generation.
- **Specs** mirror `lib/secure_keys/`.

### Fixes

- **CI detection works on Jenkins, TeamCity, GoCD, Bamboo, App Center and CodeBuild.** Their variables hold URLs, paths, versions or IDs rather than `true`, and were read as booleans, so secure-keys read the Keychain on those agents unless `CI=true` was also set. Any non-empty value now counts, unless it is explicitly false (`CI=false`, `0`).
- **Unrelated environment variables no longer change commands.**
  - Options fell back to bare variable names. For example, `OUTPUT=…` made `validate scan` write a report, `STAGED=true` switched it to staged changes, and `VERBOSE=1` turned on verbose output.
  - Options now read only `SECURE_KEYS_<NAME>`.
  - The deprecated XCFramework options still accept the documented `XCFRAMEWORK_*` names until 3.0.
- **Errors, warnings and deprecations go to stderr,** so they no longer mix with output meant for scripts. Colors are only used on a terminal, and `NO_COLOR` turns them off.

### Changes

- **The Keychain is reached through Security.framework directly (with Fiddle),** replacing the `osx_keychain` gem.
  - Nothing is compiled at runtime anymore, so no compiler is needed and no deprecation warnings are printed on first use.
  - The `libruby` clash between Ruby installs can no longer happen, and the `RubyInline` and `ZenTest` dependencies are gone.
  - The old cache in `~/.ruby_inline` can be deleted.
- **Dependencies:** the unused `base64` dependency is gone, and `digest`, `open3` and `optparse` are no longer pinned (they ship with Ruby). `fiddle` is declared because it stops shipping with Ruby in 3.5.

## 2.1.0

### Deprecations

- **Implicit `.env` loading.** A `.env` in the current folder is still loaded when neither `--env-file` nor `--no-env-file` is given, but it now prints a deprecation warning, and it will be removed in 3.0. The build phase runs from `$SRCROOT`, so a stray `.env` there could supply secret values without anyone noticing. Pass `--env-file .env` to keep the 2.0 behavior.

### Fixes

- **`validate lint` reports no longer expose hard-coded credentials.** A "secret passed to a print or logging call" finding carried its source line unmasked, so a line like `print("sk_live_… \(SecureKeys.apiKey)")` put the plaintext value in the console report and the JSON file. That line is now masked like every other finding.
- **`secure-keys source` fails when no secret names resolve.** It used to print "Generated 0 secret(s)", write an empty `SecureKeys` namespace and exit 0, for example in CI without `SECURE_KEYS_IDENTIFIER`. The app then failed to compile with "missing property" errors far from the cause. It now exits 1 with `No secret names found under '<identifier>'` and leaves the existing file alone.
- **Keychain access no longer breaks when two Ruby installs share an ABI version** (for example rbenv 3.3.6 and Homebrew's `ruby@3.3`). `osx_keychain` compiles its extension with RubyInline into `~/.ruby_inline/ruby-3.3.0`, which every Ruby 3.3 shared. A bundle built by one failed to load in the other with `linked to incompatible libruby`. Each Ruby install now gets its own cache under `~/.ruby_inline/secure-keys/` unless `INLINEDIR` is set, and a load failure is reported as an error instead of a stack trace.

### Features

- **`secure-keys hooks install | uninstall`** writes the pre-commit hook that runs `validate scan --staged` and `validate lint --staged`, replacing the script the README used to tell you to copy.
  - It respects `core.hooksPath` and worktrees.
  - `--command "bundle exec secure-keys"` or `SECURE_KEYS_COMMAND` chooses the command.
  - It refuses to overwrite a hook it didn't write unless `--force` is passed, and then backs it up first.
  - `uninstall` removes only its own hook.

- **`validate scan` and `validate lint` fit into CI.**
  - `--output report.sarif` (or `--format sarif`) writes SARIF 2.1.0 for GitHub code scanning.
  - A `secure-keys:ignore` comment skips a line.
  - `--update-baseline` accepts the current findings into `.secure-keys-baseline.json`, which later runs read automatically (or pass `--baseline FILE`), so only new findings fail.
  - Baseline fingerprints cover the file, the type and the masked line, never the raw value.

- **Explicit `.env` loading.** `--env-file PATH` (or `SECURE_KEYS_ENV_FILE`) loads a dotenv file, and fails when it is missing. `--no-env-file` loads none. Both work with every command. Variables already set in the environment still win over the file. `secure-keys doctor` reports which file a run loaded.

- **`secure-keys source uninstall --target App`** reverses `install`. It removes the build phase, the generated file from Compile Sources (keeping the file reference while another target compiles it), `SECURE_KEYS_ENV` and the `--strict` flags, leaving your other Swift flags in place. A project that was installed and then uninstalled is byte-for-byte what it was before. `--clean` also deletes the generated file, and `.secure-keys/` once only its own `.gitignore` is left. `ENABLE_USER_SCRIPT_SANDBOXING` is reported rather than changed, and the Keychain and `.secure-keys.yml` are never touched.

- **Unchanged builds leave `SecureKeys.swift` untouched.** `secure-keys source` used to write new random keys on every build, so Xcode recompiled the file and relinked the app even when no secret changed. It now renders the current values with the existing file's keys, nonces and key shares, and skips the write when the result is identical. It reports `… is up to date (N secret(s) unchanged)`. Any change to a value, a name, their order, an option or the secure-keys version still writes a fresh file with new random keys and nonces.

- **`secure-keys keys add | list | remove`** manages Keychain secrets in the layout that `secure-keys source` reads, replacing hand-written `security add-generic-password` commands.
  - Values come from a hidden prompt, or from stdin when piped. They are never taken as an argument, so they stay out of shell history and `ps` output.
  - `add` keeps the name list up to date. It refuses an existing secret unless `--update` is passed, and refuses names that aren't valid Swift identifiers, that collide with a listed name, or that equal the identifier (whose entry holds the name list).
  - `list` shows names only and flags names with no stored value.
  - `--identifier`, `--delimiter` and `--env` work as in `secure-keys source`.
- **`secure-keys doctor`** checks a setup without building and without printing any value, and exits 1 when a check fails.
  - Secrets: where each one resolves (the Keychain entry, or the environment variable that matched), names, `server_only` keys and live production credentials.
  - Project: the build phase runs first, the generated file is compiled and git-ignored, script sandboxing, and `SECURE_KEYS_ENV` values that are missing from `.secure-keys.yml`.
  - Toolchain: the phase command is on the build phase's `PATH`, and Swift is 6.1 or later.
  - It selects the environment and source exactly as `secure-keys source` does, and flags a name list that lists its own identifier.
- **Docs:** the README, the guide and the site use `secure-keys keys` instead of `security add-generic-password`.

## 2.0.1

### Fixes

- **The installed `secure-keys` no longer loads the current folder's `Gemfile`.** The executable required `bundler/setup` unconditionally, so a RubyGems or Homebrew install failed inside any project with a `Gemfile` that doesn't list secure-keys (fastlane, CocoaPods). Build-phase mode runs from `$SRCROOT`, so it hit this by default. `bundle exec secure-keys` keeps working as before.
- **Release workflow:** a failed GitHub Packages push no longer skips the tag, the GitHub Release and the Homebrew formula update.

## 2.0.0

This release brings a new default integration, build-phase mode. It replaces the prebuilt XCFramework, which is now deprecated. The XCFramework commands still work in 2.0 but print a warning, and they will be removed in **3.0**.

### Highlights

- **Build-phase mode.**
  - `secure-keys source install --target YourApp` adds a Run Script phase. On every build it regenerates an encrypted, git-ignored `SecureKeys.swift`, which is compiled straight into the app.
  - Each secret has its own AES-256-GCM key, split into two XOR shares.
  - Secret names, plaintext values and whole keys don't appear in a stripped binary, and `spec/generation/binary_leak_spec.rb` checks this.
- **Key-path helpers.** `key(for: \.apiKey)` and `key(\.apiKey)` are checked by the compiler and autocompleted (Swift 6.1 / Xcode 16.3+). `SecureKeys.apiKey` works on any Swift version.
- **Redacted mode.**
  - `--redacted` turns secrets into `SecureKeys.Secret`, which prints as `<redacted>`. Read the value with `reveal()` or `withValue(_:)`.
  - `install --strict` adds `-Werror DeprecatedDeclaration`, so printing, interpolating or logging a secret fails the build.
- **Environments per build configuration.** `--environments Debug=development,Release=production` sets `SECURE_KEYS_ENV` for each configuration.
- **Safer generation.**
  - Keys listed under `server_only` in `.secure-keys.yml` are refused.
  - Values that look like live production credentials are refused unless you pass `--allow-production`.
- **`secure-keys validate lint`.** Finds generated secrets passed to `print`, `NSLog`, `os_log`, assertions and `Logger` calls in `.swift`, `.m` and `.mm` files.
- **`swift/SecureKeysMacros` (optional package).**
  - `@Redacted` / `@Sensitive` hide runtime tokens in your own types.
  - `#obfuscated("…")` keeps non-secret literals out of `strings` output.
- **Multiple environments.** `secure-keys env init | list | diff`, plus `env generate` for the deprecated XCFramework mode.
- **Docs.** The README and the GitHub Pages guide have been rewritten, with diagrams and examples.

### Upgrade notes

- **Moving to build-phase mode (recommended):**
  1. Run `secure-keys source install --target YourApp`. It also unlinks the old `SecureKeys.xcframework`.
  2. Remove `import SecureKeys`.
  3. Change `key(for: .name)` to `key(for: \.name)`, and `SecureKey.name.decryptedValue` to `SecureKeys.name`.
  4. `"name".secretKey` has no replacement.
- **Staying on the XCFramework for now:**
  - Bare `secure-keys` and `--xcframework` still build and link it, with a deprecation warning.
  - The XCFramework now contains static frameworks (with Swift module interfaces) instead of bare static libraries. It is still linked statically, so choose **Do Not Embed** in Xcode.
  - To keep the 1.x behavior, use `gem 'secure-keys', '~> 1.2'` or `brew install derian-cordoba/secure-keys/secure-keys@1`.
- **Behavior changes:**
  - `validate scan` now fails when the given path doesn't exist.
  - The scanner now reads `.env` dotfiles, reports every match on a line, and keeps going past invalid UTF-8.
- **Dependencies:** the `json` requirement is relaxed from `~> 2.10.2` to `~> 2.10`, so installs can resolve a `json` release with the heap buffer overflow fix (2.19.9 or later).
- **Ruby code layout:** the implementation moved to `lib/secure_keys/` (domain, application, infrastructure, interfaces). The old `lib/core`, `lib/environment`, `lib/validation` and `lib/services` require paths still work as compatibility shims.

### Requirements

- Ruby 3.3 or later
- Full Xcode
- iOS 13, macOS 10.15, tvOS 13 or watchOS 6 deployment targets
- Swift 6.1 / Xcode 16.3+ for the key-path helpers and `--strict`

Older releases: see [GitHub Releases](https://github.com/derian-cordoba/secure-keys/releases).
