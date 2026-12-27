# PolicyExceptions

An app that can't follow every rule of the central policy yet: it still carries two server keys, `paymentsSecretKey` and `legacySecretKey`, which `org/base.yml` forbids (`*SecretKey`). An exception in the app's policy lets the build through until a date, with a ticket and an owner, and every report shows it:

```yaml
# app/.secure-keys-policy.yml
version: 1
extends:
  path: ../org/base.yml
exceptions:
  - rule: secrets.forbidden
    names: [legacySecretKey]
    reason: Moving the charge call to the backend
    ticket: SEC-1
    owner: payments
    expires: 2027-01-16
```

| Path | What it is |
|---|---|
| `org/base.yml` | The central policy: forbidden names, and the rules for exceptions (`max_days: 30`, `secure_keys.minimum_version` can't be waived) |
| `org/base-no-local-exceptions.yml` | The same, for a security team that keeps exceptions out of app repositories (`local: forbidden`) |
| `app/` | The app: `team` reads `apiKey` and `mapsKey`, `legacy` also the two server keys, with a wrapper script (`source: command`), so no Keychain is needed |
| `scripts/exceptions-check` | Every scenario below, each in a throwaway copy of `app/` |

## Run it

You need secure-keys and Ruby. Xcode, the Keychain, a network and a Mac aren't needed: it runs on Linux too.

```bash
make exceptions-check
# or, from a source checkout:
make exceptions-check SECURE_KEYS="$PWD/../../bin/secure-keys"
```

Expiry dates are computed when it runs, so they never go stale. Builds inside Xcode are played by setting the variables Xcode gives the build phase (`SRCROOT`, `CONFIGURATION`, `TARGET_NAME`, `ENABLE_USER_SCRIPT_SANDBOXING`, `OTHER_SWIFT_FLAGS`). The secret values are random, and no output may contain them. It covers:

- **Scopes.**
  - An exception without a scope waives a whole rule (`sources.ci`), with a `warning:` line inside Xcode and a logger warning outside it.
  - `names:` waives only the names it lists: the build fails naming only the others, and `doctor` names only the waived ones. Two exceptions can cover every name.
  - An exception for a name the app doesn't embed changes nothing.
  - `configurations: [Debug]` lets Debug run without the script sandbox and still refuses Release.
  - `targets: [Widget]` applies to that target only, and not where the target isn't known.
  - `rotation.max_age` and `rotation.unknown_age` exceptions waive the names they list.
- **Dates.**
  - An exception applies on its last day, and the rule fails again the day after.
  - `doctor` warns 14 days before, not 15.
  - The UTC date decides, in every time zone (`TZ=Pacific/Kiritimati` and `Pacific/Pago_Pago` are a day apart).
  - With `max_days: 30`, 30 days is accepted and 31 refused.
- **The central policy's rules for exceptions.**
  - A rule in `not_waivable` takes no exception, and `local: forbidden` keeps exceptions out of the app.
  - `exceptions_policy` belongs in the central policy; a policy that extends none may set its own.
- **Malformed entries.**
  - Missing fields, an unknown rule, a date that isn't one or doesn't exist, an unknown key, a scope the rule can't be narrowed by, and lists that aren't lists are each an error that says where (`exceptions[1] (SEC-2).expires: …`).
  - An empty list and a quoted date are fine.
- **Reports.**
  - `doctor --format json` shows waived checks as warnings with their fix, and exits 0 when exceptions waive every violation.
  - `policy show` gives each exception's state.
  - A reason with quotes, a colon and accents comes through intact.

For the central policy itself, see [`CentralPolicy`](../CentralPolicy). Inside Xcode's script sandbox, see [`CentralPolicyApp`](../CentralPolicyApp).
