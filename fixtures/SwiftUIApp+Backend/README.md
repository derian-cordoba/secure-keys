# SwiftUIApp + Backend

A SwiftUI app whose secrets come from a team backend, the way many teams hand out keys from a secret manager or an internal service. A setup script signs in, fetches the secrets, and stores them in each developer's Keychain; the build phase encrypts them into the app on every build.

```text
backend (Express)  ──login + fetch──▶  ./setup  ──secure-keys keys add──▶  Keychain
                                                                              │
Xcode build  ──"[secure-keys] Generate secrets" phase──▶  SecureKeys.swift ◀──┘  ──▶  app
```

The app shows which secrets it was built with and their length, never their values.

## Run it

Requires Node.js, `jq`, Xcode and secure-keys (`brew install derian-cordoba/secure-keys/secure-keys`).

1. **Start the backend:**

   ```bash
   cd backend && npm install && npm start    # http://localhost:8080
   ```

2. **Fetch the secrets into your Keychain**, from this folder in another terminal:

   ```bash
   ./setup
   ```

   It signs in as the fixture user, fetches `superSecret`, `firebaseApiKey` and `stripeApiKey`, and stores each one with `secure-keys keys add` under the `secure-keys` identifier. The values reach secure-keys through stdin, so they never show in the terminal, a log or the process list. `./setup USER PASSWORD IDENTIFIER` overrides the defaults.

3. **Build and run** `client/SwiftUIApp.xcodeproj`. Its first build phase, `[secure-keys] Generate secrets`, writes the git-ignored `client/.secure-keys/Generated/SecureKeys.swift` before anything compiles.

To check everything without building:

```bash
cd client && secure-keys doctor
```

## What's in the project

The project already has the build phase. It was added with:

```bash
cd client && secure-keys source install --target SwiftUIApp
```

That command is safe to run again. The app reads each secret through the generated key-path helper, with nothing to import:

```swift
private let secrets = [
    CompiledSecret(name: "superSecret", summary: "\(key(for: \.superSecret).count) characters"),
    CompiledSecret(name: "firebaseApiKey", summary: "\(key(for: \.firebaseApiKey).count) characters"),
    CompiledSecret(name: "stripeApiKey", summary: "\(key(for: \.stripeApiKey).count) characters"),
]
```

A misspelled name, or a secret that isn't in the Keychain's name list, is a compile error.

## Redacted and strict modes

Reinstall the phase with `--strict` and each secret becomes a `SecureKeys.Secret`, which prints as `<redacted>`. Code reads the plain value with `reveal()` where it is used:

```bash
cd client && secure-keys source install --target SwiftUIApp --strict
```

```swift
CompiledSecret(name: "superSecret", summary: "\(key(for: \.superSecret).reveal().count) characters")
```

With `--strict`, interpolating the secret itself is a build error: `'appendInterpolation' is deprecated: Secrets must not be interpolated; call reveal() where the value is consumed`. This repository's CI builds this fixture in both modes (`script/test-xcode`).

## In CI

`./setup` refuses to run in CI. Export the values from your CI's secret store instead, with their names in `SECURE_KEYS_IDENTIFIER`:

```yaml
env:
  SECURE_KEYS_IDENTIFIER: superSecret,firebaseApiKey,stripeApiKey
  superSecret: ${{ secrets.SUPER_SECRET }}
  firebaseApiKey: ${{ secrets.FIREBASE_API_KEY }}
  stripeApiKey: ${{ secrets.STRIPE_PUBLISHABLE_KEY }}
```

## Notes

- **Only client-side keys belong in an app.** `stripeApiKey` should be Stripe's *publishable* key (`pk_…`). A secret key (`sk_live_…`) can't be protected on a device, and secure-keys refuses to embed one unless you pass `--allow-production`.
- **The backend is a mock.** It keeps one user and its secrets in memory, and accepts the token it last issued. See [`backend/README.md`](backend/README.md).
