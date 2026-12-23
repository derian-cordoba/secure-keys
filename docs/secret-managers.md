# Reading secrets from a secret manager

`source: command` reads each secret by running your secret manager's CLI. These recipes show how to set it up for each manager: how to organize the secrets, the `.secure-keys.yml`, signing in on a Mac, and a GitHub Actions job that needs no long-lived cloud credentials.

The reference for `source: command` itself (how the command runs, timeouts, errors) is in the [README](../README.md#external-secret-managers-source-command).

- [Pick a pattern](#pick-a-pattern)
- [The wrapper script](#the-wrapper-script)
- Managers: [1Password](#1password) · [AWS Secrets Manager](#aws-secrets-manager) · [AWS Systems Manager Parameter Store](#aws-systems-manager-parameter-store) · [HashiCorp Vault](#hashicorp-vault) · [Doppler](#doppler) · [Infisical](#infisical) · [Google Secret Manager](#google-secret-manager) · [Azure Key Vault](#azure-key-vault)
- [Troubleshooting](#troubleshooting)

## Pick a pattern

| Pattern | When | `.secure-keys.yml` |
|---|---|---|
| **Direct command** | One person, or everyone has the CLI in the same place | `command: /opt/homebrew/bin/op read "op://Mobile/iOS/{name}"` |
| **Wrapper script** (recommended for teams) | Intel and Apple silicon Macs, CI, variables like `VAULT_ADDR`, or a JSON secret to unpack | `command: scripts/read-secret {name}` |
| **CI only: the vendor's action exports variables** | The manager's GitHub Action can export each secret as an environment variable | `source: environment` for the CI environment |

Why a wrapper helps:

- **`PATH`.** A build started from Xcode runs its phases with a minimal `PATH` (`/usr/bin:/bin:…`), without Homebrew. A build started by `xcodebuild` in CI inherits the job's `PATH`, where the CLI is often installed somewhere else. A single absolute path rarely works in both places.
- **Shell features.** The command runs without a shell, so pipes, `$VARIABLES` and `~` don't work in `command:` itself. They do work inside a script.

## The wrapper script

Commit a small script next to your project, and make it executable (`chmod +x scripts/read-secret`). Its path is relative to the folder `secure-keys` runs in, which is `$SRCROOT` in the build phase.

```bash
#!/bin/bash
# scripts/read-secret <name>: prints one secret's value for secure-keys.
set -euo pipefail

# Homebrew on Apple silicon and Intel, then whatever the CI job put on PATH
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

exec op read "op://Mobile/iOS Production/$1"
```

```yaml
# .secure-keys.yml
environments:
  production:
    source: command
    command: scripts/read-secret {name}
    keys: [apiKey, mapsKey]
```

The rules a wrapper must follow:

- **Print only the value.** secure-keys removes one final newline. Send everything else, such as progress or warnings, to stderr.
- **Exit non-zero when the secret is missing.** Printing nothing also counts as missing. A placeholder like `null` or `*not found*` with exit 0 would be embedded as the value.
- **Never ask for input.** Standard input is closed, and the script is stopped after 30 seconds.
- **Don't echo the value to stderr.** The first line of stderr appears in error messages.

Check it by hand from the project folder before building:

```bash
scripts/read-secret apiKey > /dev/null && echo ok
secure-keys doctor --env production
```

## 1Password

**Organize.** Create one item per environment, for example `iOS Production` in a `Mobile` vault. Give it one field per secret, labeled exactly like the names in `keys:` (`apiKey`, `mapsKey`). Use a vault that CI's service account can read; service accounts can't access personal vaults.

**Sign in on a Mac.** In the 1Password app, turn on Settings → Developer → *Integrate with 1Password CLI*. `op` then unlocks with Touch ID, including when Xcode runs the build phase.

Use the native source. It reads the whole item with one `op item get` call per build, and it finds `op` in Homebrew's folders by itself, so it needs no wrapper and no absolute path:

```yaml
environments:
  production:
    source: 1password
    1password:
      vault: Mobile
      item: iOS Production
      section: Keys          # if the fields live in a section
    keys: [apiKey, mapsKey]
```

If you'd rather use `op read`, which runs once per secret, use a command:

```yaml
environments:
  production:
    source: command
    command: /opt/homebrew/bin/op read "op://Mobile/iOS Production/{name}"
    keys: [apiKey, mapsKey]
```

A field inside a section is `op://Mobile/iOS Production/<section>/{name}`.

**CI.** Create a 1Password service account with read access to the `Mobile` vault, and store its token as the `OP_SERVICE_ACCOUNT_TOKEN` repository secret. `op` reads the token from the environment, so the same configuration works on a Mac and in CI.

```yaml
jobs:
  build:
    runs-on: macos-latest
    steps:
      - uses: actions/checkout@v4
      - uses: 1password/install-cli-action@v4
      - run: gem install secure-keys
      - run: secure-keys doctor --env production
        env:
          OP_SERVICE_ACCOUNT_TOKEN: ${{ secrets.OP_SERVICE_ACCOUNT_TOKEN }}
      - run: xcodebuild -scheme YourApp -configuration Release -destination 'generic/platform=iOS' build
        env:
          OP_SERVICE_ACCOUNT_TOKEN: ${{ secrets.OP_SERVICE_ACCOUNT_TOKEN }}
```

## AWS Secrets Manager

**Since 3.6.0, prefer [`source: aws`](../README.md#aws-secrets-manager-source-aws)** for a secret that holds a JSON object of names and values: secure-keys reads it in one call, without the AWS CLI, and assumes a role with the CI job's OIDC token. The recipes below, with `source: command`, still work, and cover one secret per value.

**Organize.** Choose one of two layouts.

**One secret per value** (`mobile/ios/production/apiKey`), read directly:

```yaml
environments:
  production:
    source: command
    command: /opt/homebrew/bin/aws secretsmanager get-secret-value --secret-id mobile/ios/production/{name} --query SecretString --output text --region us-east-1
    keys: [apiKey, mapsKey]
```

**One JSON secret per environment** (`mobile/ios/production` = `{"apiKey": "…", "mapsKey": "…"}`). This is cheaper, because AWS bills per secret, and easier to rotate as one unit. It needs a wrapper to pick the key out of the JSON; `jq` ships with macOS 15 and later.

```bash
#!/bin/bash
# scripts/read-secret <name>
set -euo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

aws secretsmanager get-secret-value --secret-id mobile/ios/production \
  --query SecretString --output text --region us-east-1 |
  jq -er --arg name "$1" '.[$name] // error("no key \($name) in mobile/ios/production")'
```

`jq -e` with `// error(…)` makes a missing key fail instead of printing `null`.

**Sign in on a Mac.** `aws sso login --profile mobile`, then add `--profile mobile` to the command, or `export AWS_PROFILE=mobile` in the wrapper. A build started from Xcode doesn't see variables from your shell.

**Permissions.** Grant read access to those secrets only:

```json
{
  "Effect": "Allow",
  "Action": "secretsmanager:GetSecretValue",
  "Resource": "arn:aws:secretsmanager:us-east-1:123456789012:secret:mobile/ios/production*"
}
```

**CI with OIDC.** No access keys: GitHub's OIDC token assumes a role that has the policy above.

```yaml
jobs:
  build:
    runs-on: macos-latest
    permissions:
      id-token: write
      contents: read
    steps:
      - uses: actions/checkout@v4
      - uses: aws-actions/configure-aws-credentials@v6
        with:
          role-to-assume: arn:aws:iam::123456789012:role/ios-ci-secrets
          aws-region: us-east-1
      - run: gem install secure-keys
      - run: secure-keys doctor --env production
      - run: xcodebuild -scheme YourApp -configuration Release -destination 'generic/platform=iOS' build
```

## AWS Systems Manager Parameter Store

Use `SecureString` parameters, one per value: `/mobile/ios/production/apiKey`.

```yaml
environments:
  production:
    source: command
    command: /opt/homebrew/bin/aws ssm get-parameter --name /mobile/ios/production/{name} --with-decryption --query Parameter.Value --output text --region us-east-1
    keys: [apiKey, mapsKey]
```

Signing in and CI work the same way as [Secrets Manager](#aws-secrets-manager). The role needs `ssm:GetParameter` on `arn:aws:ssm:us-east-1:123456789012:parameter/mobile/ios/production/*`, plus `kms:Decrypt` on the key that encrypts the parameters.

## HashiCorp Vault

**Since 3.6.0, prefer [`source: vault`](../README.md#hashicorp-vault-source-vault)**: secure-keys reads the whole KV secret in one call, without the `vault` CLI, and logs in to a JWT role with the CI job's OIDC token. The recipes below, with `source: command`, still work.

**Organize.** Use a KV v2 secret per environment, with one field per value:

```bash
vault kv put -mount=secret mobile/ios/production apiKey=… mapsKey=…
```

**Sign in on a Mac.** `vault login -method=oidc` (or your team's method). The CLI also needs `VAULT_ADDR`, and a build started from Xcode doesn't see your shell's variables, so use a wrapper:

```bash
#!/bin/bash
# scripts/read-secret <name>
set -euo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
export VAULT_ADDR="${VAULT_ADDR:-https://vault.example.com}"

exec vault kv get -mount=secret -field="$1" mobile/ios/production
```

```yaml
environments:
  production:
    source: command
    command: scripts/read-secret {name}
    keys: [apiKey, mapsKey]
```

A missing field fails with `No value found at …`.

**CI with JWT auth.** `hashicorp/vault-action` signs in with GitHub's OIDC token, and `exportToken` hands the token to the `vault` CLI. Vault must have a JWT auth role that trusts your repository.

```yaml
jobs:
  build:
    runs-on: macos-latest
    permissions:
      id-token: write
      contents: read
    env:
      VAULT_ADDR: https://vault.example.com
    steps:
      - uses: actions/checkout@v4
      - uses: hashicorp/vault-action@v4
        with:
          url: https://vault.example.com
          method: jwt
          role: ios-ci
          exportToken: true
      - run: brew install hashicorp/tap/vault && gem install secure-keys
      - run: secure-keys doctor --env production
      - run: xcodebuild -scheme YourApp -configuration Release -destination 'generic/platform=iOS' build
```

Alternatively, let `vault-action` export each secret as a variable (`secrets: secret/data/mobile/ios/production apiKey | APIKEY ;`) and use `source: environment` for CI.

## Doppler

**Organize.** Use a Doppler project (`ios`) with a config per environment (`dev`, `stg`, `prd`) and one secret per value.

**Sign in on a Mac.** Run `doppler login`.

```yaml
environments:
  production:
    source: command
    command: /opt/homebrew/bin/doppler secrets get {name} --plain --project ios --config prd
    keys: [apiKey, mapsKey]
```

`--plain` prints only the value. A missing secret fails with `Could not find requested secret`.

**CI.** Create a service token for the `prd` config and store it as `DOPPLER_TOKEN`. The token is scoped to that config, which matches the `--project` and `--config` in the command.

```yaml
jobs:
  build:
    runs-on: macos-latest
    env:
      DOPPLER_TOKEN: ${{ secrets.DOPPLER_TOKEN }}
    steps:
      - uses: actions/checkout@v4
      - uses: dopplerhq/cli-action@v4
      - run: gem install secure-keys
      - run: secure-keys doctor --env production
      - run: xcodebuild -scheme YourApp -configuration Release -destination 'generic/platform=iOS' build
```

## Infisical

**Organize.** Use a project with an environment (`prod`) and a folder for the app (`/ios`).

**Sign in on a Mac.** Run `infisical login`.

```yaml
environments:
  production:
    source: command
    command: /opt/homebrew/bin/infisical secrets get {name} --plain --env=prod --path=/ios --projectId=<project-id>
    keys: [apiKey, mapsKey]
```

> [!IMPORTANT]
> Keep `--plain`. Without it, a missing secret prints `*not found*` and exits 0, so that text would be embedded as the value. With `--plain`, a missing secret prints nothing, and secure-keys reports it as missing.

**CI.** Create a machine identity with Universal Auth and store its client ID and secret as repository secrets. Exchange them for a short-lived token, which `infisical` reads from `INFISICAL_TOKEN`:

```yaml
jobs:
  build:
    runs-on: macos-latest
    steps:
      - uses: actions/checkout@v4
      - run: brew install infisical/get-cli/infisical && gem install secure-keys
      - name: Sign in to Infisical
        env:
          CLIENT_ID: ${{ secrets.INFISICAL_CLIENT_ID }}
          CLIENT_SECRET: ${{ secrets.INFISICAL_CLIENT_SECRET }}
        run: |
          token=$(infisical login --method=universal-auth --client-id="$CLIENT_ID" --client-secret="$CLIENT_SECRET" --silent --plain)
          echo "::add-mask::$token"
          echo "INFISICAL_TOKEN=$token" >> "$GITHUB_ENV"

      - run: secure-keys doctor --env production
      - run: xcodebuild -scheme YourApp -configuration Release -destination 'generic/platform=iOS' build
```

## Google Secret Manager

**Organize.** Use one secret per value. Names may contain letters, digits, `-` and `_`, so `apiKey` works as is. To keep environments apart, use one project per environment or a prefix inside the command (`--secret=prod-{name}`).

**Sign in on a Mac.** Run `gcloud auth login`. The `gcloud secrets` commands use gcloud's own credentials.

```yaml
environments:
  production:
    source: command
    command: /opt/homebrew/bin/gcloud secrets versions access latest --secret={name} --project=my-ios-prod
    keys: [apiKey, mapsKey]
```

Pin a version number instead of `latest` if releases must be reproducible.

**CI with Workload Identity Federation.** Give a service account `roles/secretmanager.secretAccessor` on those secrets, and let GitHub's OIDC token impersonate it:

```yaml
jobs:
  build:
    runs-on: macos-latest
    permissions:
      id-token: write
      contents: read
    steps:
      - uses: actions/checkout@v4
      - uses: google-github-actions/auth@v3
        with:
          workload_identity_provider: projects/123456789/locations/global/workloadIdentityPools/github/providers/my-repo
          service_account: ios-ci-secrets@my-ios-prod.iam.gserviceaccount.com

      - uses: google-github-actions/setup-gcloud@v3
      - run: gem install secure-keys
      - run: secure-keys doctor --env production
      - run: xcodebuild -scheme YourApp -configuration Release -destination 'generic/platform=iOS' build
```

## Azure Key Vault

**Organize.** Use one vault per environment and one secret per value. Key Vault names allow only letters, digits and `-`, so `apiKey` and `maps-key` work but `api_key` doesn't.

**Sign in on a Mac.** Run `az login`.

```yaml
environments:
  production:
    source: command
    command: /opt/homebrew/bin/az keyvault secret show --vault-name my-ios-prod --name {name} --query value -o tsv
    keys: [apiKey, mapsKey]
```

**CI with OIDC.** Create an app registration with a federated credential for your repository, and give it the *Key Vault Secrets User* role on the vault:

```yaml
jobs:
  build:
    runs-on: macos-latest
    permissions:
      id-token: write
      contents: read
    steps:
      - uses: actions/checkout@v4
      - uses: azure/login@v3
        with:
          client-id: ${{ secrets.AZURE_CLIENT_ID }}
          tenant-id: ${{ secrets.AZURE_TENANT_ID }}
          subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}

      - run: gem install secure-keys
      - run: secure-keys doctor --env production
      - run: xcodebuild -scheme YourApp -configuration Release -destination 'generic/platform=iOS' build
```

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `op not found. Install it, or use its absolute path…` (only when building from Xcode) | The build phase's minimal `PATH`. Use an absolute path or the [wrapper](#the-wrapper-script) |
| `didn't finish within 30s` | The CLI is waiting for a sign-in or a prompt. Sign in first (`op signin`, `aws sso login`, `vault login`), or check the network or VPN |
| `Missing secret: apiKey` | The command printed nothing. Check the name's case in `keys:` against the manager, and the vault, project or path in the command |
| Works in Terminal, fails from Xcode | Variables from your shell (`AWS_PROFILE`, `VAULT_ADDR`) don't reach Xcode. Set them in the wrapper. If `doctor` warns that user script sandboxing is on, reinstall with `--disable-script-sandboxing` |
| A wrong value is embedded, like `null` or `*not found*` | The command printed a placeholder and exited 0. Use `jq -e` with `// error(…)`, or the CLI's plain mode (`--plain`) |
| Builds got slower | Each build runs the command once per secret. Use `source: keychain` for the configuration you build all day, and a manager for Release and CI |

When in doubt, `secure-keys doctor --env <name>` runs the command for each secret and shows the first line of each error, without printing any value.
