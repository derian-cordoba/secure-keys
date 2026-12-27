# SecretManagers

Two secrets, `apiKey` and `mapsKey`, read from each kind of secret manager secure-keys supports. Each environment in `.secure-keys.yml` uses a different one:

| Environment | `source:` | How the values are read | Change date, for rotation |
|---|---|---|---|
| `team` | `command` | A team's wrapper script, run once per name | None |
| `onepassword` | `1password` | One `op item get` for every secret in the item | The item's `updated_at` |
| `aws` | `aws` | One signed `GetSecretValue` call to Secrets Manager | The version's `CreatedDate` |
| `vault` | `vault` | One read of a KV v2 secret | `metadata.created_time` |

`make managers-check` runs each one against a local stand-in, so you need no account, no network and no CLI from the vendors:

- `scripts/fake-cloud` answers as AWS Secrets Manager and Vault do, on `127.0.0.1`. It refuses a request that isn't signed with the expected keys, or that carries the wrong Vault token.
- `scripts/fake-bin/op` answers `op item get` with an item shaped like the 1Password CLI prints it.
- `scripts/team-secrets` is the kind of wrapper a team writes for `source: command`.

secure-keys finds them the way it finds the real services: `AWS_ENDPOINT_URL`, `VAULT_ADDR`, and `op` on `PATH`.

## Run it

You need secure-keys and Ruby. Xcode, the Keychain and a Mac aren't needed: it runs on Linux too.

```bash
make managers-check
# or, from a source checkout:
make managers-check SECURE_KEYS="$PWD/../../bin/secure-keys"
```

The values are random, and live only in a temporary folder that the script deletes. For each store, it checks that `doctor` finds both secrets, that the build embeds them encrypted with one call to the store, that ages come from the store's own date, and that a broken setup fails with a message that names the problem and no value:

```text
source: command (team), a team's wrapper script
  ✓ doctor finds both secrets
      apiKey=pass mapsKey=pass | command team-secrets
  ✓ the build embeds both, encrypted, and prints no value
  ✓ a missing secret names the program, not the command line
      Reading 'mapsKey' with team-secrets failed (exit 1: team-secrets: no secret named mapsKey)
  ✓ a server_only key is never embedded
      Server-only secrets cannot be embedded in the app: stripeSecretKey

source: 1password (onepassword), changed 100 days ago
  ✓ doctor finds both secrets
      apiKey=pass mapsKey=pass | 1Password item 'iOS Staging' (vault Mobile) | apiKey=overdue(100d) mapsKey=overdue(100d)
  ✓ the build embeds both, encrypted, and prints no value
  ✓ one call to the store for both secrets
  ✓ the build warns that they're overdue, from the item's updated_at
      apiKey is 100 days old, past its limit of 90 days: rotate it (secure-keys doctor shows how)
  ✓ an item that doesn't exist
      Reading 1Password item 'iOS Staging (old)' (vault Mobile) failed (exit 1: [ERROR] "iOS Staging (old)" isn't an item in any vault.)

source: aws (aws), changed 10 days ago
  ✓ doctor finds both secrets
      apiKey=pass mapsKey=pass | AWS secret 'mobile/secret-managers/production' (us-east-1) | apiKey=ok(10d) mapsKey=ok(10d)
  ✓ the build embeds both, encrypted, and prints no value
  ✓ one call to the store for both secrets
  ✓ revoked keys: AWS's error, never the keys
      AWS Secrets Manager refused mobile/secret-managers/production with AWS_ACCESS_KEY_ID (UnrecognizedClientException: The security token included in the request is invalid.)

source: vault (vault), changed 10 days ago
  ✓ doctor finds both secrets
      apiKey=pass mapsKey=pass | Vault secret secret/mobile/secret-managers/staging | apiKey=ok(10d) mapsKey=ok(10d)
  ✓ the build embeds both, encrypted, and prints no value
  ✓ one call to the store for both secrets
  ✓ a wrong token: Vault's error, without the token
      Vault refused secret/mobile/secret-managers/staging with VAULT_TOKEN (HTTP 403: permission denied)

Every store gave both secrets, with one call, and no message showed a value.
```

## Use your own

Edit `.secure-keys.yml` to point at your store, then run `secure-keys doctor --env <name>`.

- **command:** any CLI that prints one value, such as `op read "op://Mobile/iOS/{name}"` or `doppler secrets get {name} --plain`. secure-keys runs it without a shell, with stdin closed and a 30-second limit. Messages name only the program, since the rest of the command may hold a token.
- **1password:** set `vault:` and `item:`. On a Mac, turn on *Integrate with 1Password CLI* in the 1Password app, so `op` unlocks with Touch ID during the build. In CI, set `OP_SERVICE_ACCOUNT_TOKEN`.
- **aws:** set `secret:` and `region:`. A Mac uses your AWS CLI sign-in (`aws sso login`). In CI, set `role:` and give the job `id-token: write`, and secure-keys assumes the role with the job's OIDC token.
- **vault:** set `path:`, and `VAULT_ADDR`. A Mac uses `VAULT_TOKEN` or `vault login`. In CI, set `role:` for a JWT login with the job's OIDC token.

[EnterpriseApp](../EnterpriseApp) builds an Xcode project against a real Vault dev server and AWS. The [Secret managers guide](https://derian-cordoba.github.io/secure-keys/sources.html) covers each store in full.

## Files

```text
SecretManagers/
├── .secure-keys.yml          the four environments
├── Makefile
└── scripts/
    ├── managers-check        each store, read and broken
    ├── team-secrets          a team's wrapper, for source: command
    ├── fake-cloud            AWS Secrets Manager and Vault on 127.0.0.1
    └── fake-bin/op           the 1Password CLI's item get
```
