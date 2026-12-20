# MultiEnvironmentApp

One app, three environments: **development** reads the Keychain, while **staging** and **production** read environment variables in CI. Each environment embeds only the secrets it needs, and Xcode build configurations choose the environment.

> [!NOTE]
> This fixture has the configuration, scripts, workflow and Swift sources, not an `.xcodeproj`. Copy `MultiEnvironmentApp/*.swift` into a new SwiftUI app target named `MultiEnvironmentApp` (or adapt the target name below), then follow the steps.

## Contents

1. [The configuration](#the-configuration)
2. [Project structure](#project-structure)
3. [Local setup](#local-setup)
4. [CI](#ci)
5. [Reading the secrets in Swift](#reading-the-secrets-in-swift)
6. [Commands](#commands)
7. [Recommendations](#recommendations)

## The configuration

`.secure-keys.yml` holds secret **names** only, so it's safe to commit:

```yaml
environments:
  development:
    identifier: multi-env-app-dev
    delimiter: ","
    source: keychain       # each developer's login Keychain
    keys:
      - apiKey
      - debugToken         # development only
      - analyticsKey
      - featureFlagKey     # development and staging

  staging:
    identifier: multi-env-app-staging
    delimiter: ","
    source: environment    # CI variables
    keys:
      - apiKey
      - analyticsKey
      - featureFlagKey

  production:
    identifier: multi-env-app-prod
    delimiter: ","
    source: environment
    keys:
      - apiKey
      - analyticsKey       # the smallest set
```

| Field | Purpose |
|---|---|
| `identifier` | The Keychain account that holds this environment's values, so environments never share an entry |
| `source` | `keychain`, `environment`, `command` or `1password` |
| `keys` | The names to embed. Only these are read, and a name missing a value stops the build |

`secure-keys env list` shows the three environments, and `secure-keys env diff` compares two:

```text
$ secure-keys env diff staging production

Comparing: staging → production
----------------------------------------------------------------------
	Configuration differences:
	  identifier:
	    staging: multi-env-app-staging
	    production: multi-env-app-prod

	Keys (staging: 3, production: 2):
		✓ apiKey
		✓ analyticsKey
		− featureFlagKey (only in staging)
----------------------------------------------------------------------
```

## Project structure

```text
MultiEnvironmentApp/
├── .secure-keys.yml               Environments and secret names (no values)
├── Makefile                       Shortcuts for the commands below
├── scripts/
│   ├── setup-development.sh       Stores development values in your Keychain (hidden prompts)
│   ├── setup-staging.sh           Exports staging variables (source it)
│   └── setup-production.sh        Exports production variables from PROD_* (source it, CI only)
├── .github/workflows/
│   └── generate-keys.yml          Checks staging and production secrets in GitHub Actions
└── MultiEnvironmentApp/
    ├── MultiEnvironmentApp.swift  @main entry point
    ├── ContentView.swift          Shows which secrets loaded, never their values
    └── AppConstants.swift         The one place that reads secrets
```

## Local setup

Requires macOS, Ruby 3.3+ and secure-keys (`brew install derian-cordoba/secure-keys/secure-keys` or `gem install secure-keys`).

1. **Store the development values** in your Keychain. The script asks for each one with a hidden prompt:

   ```bash
   ./scripts/setup-development.sh
   ```

   It runs `secure-keys keys add NAME --env development --update` for each name, so you can also add or replace one value at a time.

2. **Install the build phase** and map each build configuration to an environment:

   ```bash
   secure-keys source install --target MultiEnvironmentApp --environments Debug=development,Release=production
   ```

   Every build now generates `.secure-keys/Generated/SecureKeys.swift` for its configuration's environment. The file is git-ignored.

3. **Check the setup** without building:

   ```bash
   secure-keys doctor --env development
   ```

To try staging locally, `source ./scripts/setup-staging.sh` exports placeholder values (or your `STAGING_*` variables), and `secure-keys doctor --env staging --ci` checks them.

## CI

`.github/workflows/generate-keys.yml` checks an environment's secrets on every push to its branch: `staging` for staging, `main` for production. Create the secrets in **Settings → Environments**:

| GitHub environment | Secret | Exported as |
|---|---|---|
| `staging` | `STAGING_API_KEY` | `apiKey` |
| `staging` | `STAGING_ANALYTICS_KEY` | `analyticsKey` |
| `staging` | `STAGING_FEATURE_FLAG_KEY` | `featureFlagKey` |
| `production` | `PROD_API_KEY` | `apiKey` |
| `production` | `PROD_ANALYTICS_KEY` | `analyticsKey` |

With `source: environment`, secure-keys reads each name in `keys:` from a variable named like it, then the uppercased name, then the name with a `SECURE_KEYS_` prefix: `apiKey`, `APIKEY`, `SECURE_KEYS_APIKEY`.

The job runs `secure-keys doctor --env staging --ci`, which names every missing secret without printing a value, then generates the file the way the build phase would. In your app's pipeline, `xcodebuild` follows in the same job. **Never upload the generated file as an artifact:** anyone who can download it can decrypt the values.

## Reading the secrets in Swift

`key(for:)` comes from the generated file, so there is nothing to import, and a misspelled name doesn't compile:

```swift
enum AppConstants {
    static var apiKey: String {
        key(for: \.apiKey)
    }

    #if DEBUG
    /// Development only
    static var debugToken: String {
        key(for: \.debugToken)
    }
    #endif
}
```

- **`AppConstants` is the one place that reads secrets.** The rest of the app uses `AppConstants.apiKey`, so a secret's name appears once in your code.
- **A secret an environment doesn't have is a compile error, not a crash.** `debugToken` exists only in development. A Release build uses production, which has no `debugToken`, so code reading it must stay inside `#if DEBUG`. If it doesn't, the build fails with `type 'SecureKeys' has no member 'debugToken'`.
- **`ContentView` prints whether each secret loaded**, never its value.

## Commands

Run them from this folder, next to `.secure-keys.yml`:

```bash
secure-keys env list                                  # every environment
secure-keys env diff development production           # names and settings that differ
secure-keys keys list --env development               # which development values are stored
secure-keys doctor --env development                  # check without building
secure-keys source --env staging --output .secure-keys/staging/SecureKeys.swift   # generate by hand
```

The `Makefile` wraps them: `make list`, `make diff ENV_A=staging ENV_B=production`, `make setup-dev`, `make generate-dev`, `make generate-staging`, `make generate-production`, `make generate-all` and `make clean`.

## Recommendations

- **Give each environment only what it needs.** Production here embeds two secrets. A debug token in a release build is one more thing to extract.
- **Use one identifier per environment.** Development values never mix with another environment's in the Keychain.
- **Keep production values off developer machines.** Production reads CI variables, and `setup-production.sh` refuses to run without them rather than fall back to placeholders.
- **Diff before a release.** `secure-keys env diff staging production` shows the names only one of them has.
- **Check in CI before building.** `secure-keys doctor --env production --ci` fails with every missing name at once, instead of one at a time during the build.
