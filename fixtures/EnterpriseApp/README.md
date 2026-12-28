# EnterpriseApp

A SwiftUI app at a company with a mobile security team. The team's rules live in `.secure-keys-policy.yml`, and secure-keys enforces them on every build, `source install` and `doctor`. Each build configuration reads its secrets from a different place:

| Configuration | Environment | Where the values come from |
|---|---|---|
| Debug | `development` | Each developer's login Keychain |
| Staging | `staging` | HashiCorp Vault (KV v2), with a JWT login in CI |
| Release | `production` | AWS Secrets Manager, with a role assumed through OIDC in CI |

CI holds no secret values and no long-lived credentials. The policy makes sure it stays that way.

## Contents

1. [Requirements](#requirements)
2. [The policy](#the-policy)
3. [See each rule refuse](#see-each-rule-refuse)
4. [Build it](#build-it)
5. [How the project follows the policy](#how-the-project-follows-the-policy)
6. [Protecting the policy](#protecting-the-policy)
7. [In CI](#in-ci)
8. [Rotating a key](#rotating-a-key)
9. [Files](#files)

## Requirements

- secure-keys 3.6.0 or later (`brew install derian-cordoba/secure-keys/secure-keys`).
- Xcode 16.3 or later (Swift 6.1), for `--strict`.
- For Staging, Vault or OpenBao: `brew install openbao`. `make staging` starts a throwaway dev server, so you don't need a real Vault.

## The policy

```yaml
version: 1

sources:
  allowed: [keychain, vault, aws]   # a Mac reads the Keychain; nothing reads plain variables or runs a command
  ci: [vault, aws]                  # CI reads only from a secret manager, through OIDC

secrets:
  forbidden: ["*SecretKey", "*AdminToken", "*PrivateKey", "{db,database}*"]

generation:
  allow_production: false       # a value that looks like a live credential stops the build
  script_sandboxing: required   # the build phase runs in Xcode's user script sandbox
  redaction: strict             # SecureKeys.Secret values, and printing one fails the build

analytics: forbidden            # until the privacy review approves it

rotation:
  max_age: 180d                 # no secret older than six months
  unknown_age: fail             # every source must say when a value changed
  enforce: doctor               # doctor blocks the release; builds only warn

secure_keys:
  minimum_version: 3.6.0
```

The [Organization policy guide](https://derian-cordoba.github.io/secure-keys/policy.html) explains each rule.

## See each rule refuse

`make policy-check` breaks one rule at a time in a throwaway copy of this folder, and checks that secure-keys refuses with the message a developer would see. Next it moves the policy to a central file that the app's policy extends, and asks for exceptions: one in force, one expired, one too long and one for a rule that takes none. After that it reads `doctor --format json` twice and checks each problem's stable id and subject, then the same problems as SARIF alerts. Then it checks that the committed setup follows every rule. It needs no Xcode, Keychain or Vault:

```text
$ make policy-check
Breaking each rule of .secure-keys-policy.yml
  ✓ sources: CI may not read plain environment variables
      The organization policy (.secure-keys-policy.yml) forbids this: source 'environment' is not allowed (allowed: keychain, vault, aws); CI builds must read secrets from vault or aws, not 'environment'
  ✓ secrets.forbidden: a server credential is refused before any value is read
      The organization policy (.secure-keys-policy.yml) forbids this: forbidden secret names: stripeSecretKey (*SecretKey)
  ✓ generation.allow_production: --allow-production is refused
  ✓ generation.script_sandboxing: the sandbox can't be turned off
  ✓ generation.redaction: the phase must be installed with --strict
  ✓ generation.redaction: a project generator gets the same rule
  ✓ analytics: analytics can't be turned on
  ✓ rotation.max_age: a project can't allow older secrets than the organization
  ✓ secure_keys.minimum_version: an old secure-keys is refused
  ✓ a typo in the policy is an error, never a rule turned off
  ✓ SECURE_KEYS_POLICY must name a file that exists

A central policy, and the exceptions an app team may ask for
  ✓ extends: the app's file can tighten the central policy, never loosen it
  ✓ exceptions: a waived name is reported with its ticket, never hidden
  ✓ exceptions: once it expires, the rule applies again
  ✓ exceptions_policy.max_days: an exception can't last longer than the central policy allows
  ✓ exceptions_policy.not_waivable: some rules take no exception
  ✓ extends.url: builds read only the pulled copy, never the network

Every problem doctor reports has a stable id
  ✓ a broken rule is policy.<rule id>, a missing secret names the secret
      fail policy.secrets.forbidden; fail policy.analytics.mode; fail secrets.missing stripeSecretKey
  ✓ a waived rule keeps its id, as a warning, and an exception about to expire names its ticket
      warn policy.secrets.forbidden; warn policy.exception_expiring SEC-1234
  ✓ doctor --format sarif: an alert per problem, at the line to change
      error policy.secrets.forbidden .secure-keys-policy.yml:13
      error policy.analytics.mode .secure-keys-policy.yml:27
      error secrets.missing .secure-keys.yml:13
  ✓ doctor --format sarif: a waived rule is a suppressed alert, never hidden
      error policy.secrets.forbidden .secure-keys-policy.yml:5 suppressed
      warning policy.exception_expiring .secure-keys-policy.yml:8

The committed setup follows every rule
  ✓ source install --strict, as committed
  ✓ doctor: the project and the Organization policy groups pass
```

The build enforces the same rules. You can try them in Xcode:

- Set `ENABLE_USER_SCRIPT_SANDBOXING` to `NO`, or remove `-Werror DeprecatedDeclaration` from `OTHER_SWIFT_FLAGS`. The `[secure-keys] Generate secrets` phase then fails before it writes anything.
- Add `print(SecureKeys.apiKey)` to `APIClient.swift`. The compiler then stops with `'print(_:separator:terminator:)' is deprecated: Secrets must not be printed`.

## Build it

**Debug** reads your Keychain:

```bash
secure-keys keys add apiKey --env development
secure-keys keys add mapsKey --env development
secure-keys keys add sentryDsn --env development
make doctor                  # secrets, project and policy, without building
make build                   # or open EnterpriseApp.xcodeproj and press ⌘B
```

**Staging** reads Vault. `make staging` starts a local dev server with fake values (`scripts/vault-dev`), builds the Staging configuration against it, and runs `doctor`:

```bash
make staging
make vault-stop
```

**Release** reads AWS Secrets Manager: the `mobile/enterprise-app/production` secret, a JSON object with one entry per name. On a Mac, secure-keys uses your AWS CLI credentials (`aws sso login`). In CI, it assumes `enterprise-app-ci` with the job's OIDC token. The account in `.secure-keys.yml` is a placeholder, so put yours there to build Release.

## How the project follows the policy

The build phase was installed with:

```bash
secure-keys source install --target EnterpriseApp --strict \
  --environments Debug=development,Staging=staging,Release=production
```

| Rule | What in the project satisfies it |
|---|---|
| `sources` | `.secure-keys.yml` reads the Keychain, Vault and AWS. No environment uses `environment` or `command` |
| `secrets.forbidden` | Only client keys are listed: `apiKey`, `mapsKey`, `sentryDsn` |
| `generation.script_sandboxing` | `ENABLE_USER_SCRIPT_SANDBOXING = YES` in every configuration. The phase lists `.secure-keys-policy.yml` as an input, since the sandbox denies the phase any file it doesn't declare |
| `generation.redaction` | The phase runs `source --redacted`, and every configuration has `-Werror DeprecatedDeclaration`. `APIClient` calls `reveal()` only where the key goes into a header |
| `analytics` | `.secure-keys.yml` has no `analytics:` section |
| `rotation` | Staging and Release set `max_age: 90d`, and the Sentry DSN `180d`. The Keychain, Vault KV v2 and AWS all record when a value changed. The phase declares `.secure-keys/inventory.json` as an output |

> [!IMPORTANT]
> Commit `.secure-keys-policy.yml` before running `source install`. The phase lists the policy as an input only when the file exists. If you add the policy to a project that already has the phase, run `install` again. `doctor` reports a phase that is missing the input.

## Protecting the policy

A policy is only as strong as the review of changes to it. Choose one of these:

- **In the repository.** `CODEOWNERS` gives the policy to `@acme/security`. Copy it into `.github/CODEOWNERS`, and require code-owner review on the default branch.
- **From a central repository.** The workflow in `ci/release.yml` checks out `acme/mobile-security-policy` and copies its policy over `.secure-keys-policy.yml` before building, so a change to the app's copy has no effect in CI. Copy the file rather than pointing `SECURE_KEYS_POLICY` at it: Xcode's user script sandbox only lets the phase read the files it lists as inputs.

## In CI

`ci/release.yml` builds Staging and Release on GitHub Actions with `id-token: write`. secure-keys gets the job's OIDC token, logs in to Vault with the `enterprise-app-ci` JWT role, and assumes the AWS role. `doctor` runs first, so a broken rule or an overdue key fails in seconds, with its fix, instead of halfway through the build.

Each build writes `.secure-keys/inventory.json`: the configuration, the app's version and build, and each secret's name, change date and limit, never a value. The workflow keeps it as an artifact, so when a key is rotated you can tell which releases still carry the old one.

## Rotating a key

`make doctor ENV=staging` shows each secret's age in its *Rotation* group. To rotate one, get a new value from the provider, then:

- **Debug (Keychain):** run `secure-keys keys rotate apiKey --env development`.
- **Staging (Vault):** run `vault kv patch -mount=secret mobile/enterprise-app/staging apiKey=-`, which reads the value from stdin. `secure-keys keys rotate apiKey --env staging` prints this command.
- **Release (AWS):** edit the secret in the console, or put a new version from a file. `secure-keys keys rotate apiKey --env production` shows how.

Revoke the old value at the provider once builds with the new one have shipped.

## Files

```text
EnterpriseApp/
├── .secure-keys.yml             secret names and where each configuration reads them
├── .secure-keys-policy.yml      the security team's rules
├── CODEOWNERS                   who may change them (copy into .github/)
├── EnterpriseApp.xcodeproj      Debug, Staging and Release, with the phase installed --strict
├── EnterpriseApp/               SwiftUI sources (APIClient reveals the key only in its header)
├── Makefile
├── ci/release.yml               GitHub Actions: Vault and AWS through OIDC, with the central policy
└── scripts/
    ├── policy-check             each rule, broken and refused
    └── vault-dev                a local Vault dev server with fake staging secrets
```
