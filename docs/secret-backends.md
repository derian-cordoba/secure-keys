# External secret backends

Status: **`source: command` and `source: 1password` implemented** · Date: 2026-12-18

## Problem

Values come from the macOS Keychain (developers) or environment variables (CI). Teams that already keep secrets in 1Password, AWS Secrets Manager, Vault, Doppler, Google Secret Manager or Azure Key Vault have to copy each value into every developer's Keychain and every CI job's variables. Each copy is one more place to rotate, and one more place a value can leak from.

## Decision

Add backends as **stores** behind the existing port (`#fetch(key:)`, `#locate(name:)`), chosen per environment by `source:` in `.secure-keys.yml`. `SecretSelection#backend` is the only place that maps the configuration to a store, so `source`, `doctor` and `keys` can't disagree.

Phase 1 adds one generic backend, **`source: command`**: run a command that prints one secret's value, with `{name}` where the name goes.

### Why a command first, rather than SDK adapters

| | Command (official CLIs) | SDK gems (`aws-sdk-secretsmanager`, …) |
|---|---|---|
| Managers covered | All of them, from day one | One per adapter |
| Authentication | The CLI's own: SSO, Touch ID, profiles, OIDC roles, service accounts. Nothing to configure in secure-keys | Has to be reimplemented or configured per SDK |
| Dependencies | None | Large gems, some with native extensions. Since 3.0 the gem has avoided compiling anything at install time |
| Upgrades | Maintained by each vendor | Each SDK has to be kept current |
| Cost | One process per secret per build | One connection, so it can batch |

The cost row is the trade-off. Phase 2 addresses it for the most common managers.

### Safety properties

- **No shell.** The command is split into arguments with `Shellwords`, `{name}` is replaced inside each argument, and the program runs directly, so a name can't inject anything.
- **Nothing waits for input.** Standard input is closed. A 30-second timeout stops the program's whole process group (`TERM`, then `KILL`).
- **An explicit allowlist.** `keys:` is required. Listing everything a vault holds would embed whatever happens to be in it.
- **Errors show the program's name, exit status and first line of its error output.** They never show the full command, which may carry a token or session flag, and never a value.
- **Unknown sources are errors.** Before this change, any `source:` other than `environment` silently read the Keychain.
- **Every value is read in memory only.** `doctor` runs the command to locate a secret, because a CLI can't say whether a field exists without printing it. The value is kept for that run so it isn't fetched twice, and it is never reported.

## Roadmap

1. **Native, batched adapters for the two most common managers.** Each reads every secret in a single call:
   - ~~**`source: 1password`**~~: done. It reads `vault` and `item` (and optionally `section`, `account`, `cli`), with one field per secret, in one `op item get --format json --reveal` call per process. It finds `op` on `PATH` or in Homebrew's folders, which a build started from Xcode lacks. It reports a missing or ambiguous field by name, and never quotes `op`'s output, because Ruby's JSON errors include the text being parsed.
   - **`source: aws`**: one secret per environment holding a JSON object, read with one `GetSecretValue` call through the `aws` CLI, with `region` and `profile`.
2. **Parallel reads for `command`**: an optional `fetch_all(keys:)` on the store port, which `GenerateSource` and `doctor` use when a store has it.
3. **`secure-keys keys pull --env production`**: copy the values from a manager into the local Keychain, so daily builds are fast and work offline, and run `pull` again after a rotation.
4. **More managers**: Vault, Doppler, Google and Azure as native adapters, only where `command` turns out to be too slow or too awkward in practice.
5. ~~**CI guides**~~: done in [`secret-managers.md`](secret-managers.md), with per-manager recipes and GitHub Actions jobs using OIDC (AWS, Google, Azure, Vault JWT) or scoped tokens (1Password service accounts, Doppler, Infisical).

## Rejected

- **Caching values on disk between builds.** A cache would be a second copy of every secret outside any manager. The generated file is already the only artifact. `keys pull` (roadmap item 3) puts values in the Keychain, which is built to hold them.
- **Deriving the name list from the manager.** See "an explicit allowlist" above.
- **Running the command through `sh -c`.** It would allow pipes and `$VARIABLES`, but a name, or anything else that reaches the string, could inject commands. A wrapper script gives the same flexibility, under the user's control.
