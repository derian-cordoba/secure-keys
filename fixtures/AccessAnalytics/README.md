# AccessAnalytics

Secret-access analytics tells you which secrets an app actually reads, and how often, without the app ever sending a secret's name or value. Each event carries an opaque ID, such as `sk_0607629e103c480b`: an HMAC-SHA256 of the name, keyed with a salt that never goes into the app.

This app has three secrets. It reads `apiKey` twice and `mapsKey` once, and nothing reads `legacyKey` any more. Analytics shows that, so `legacyKey` can be removed.

```yaml
analytics:
  enabled: true
  configurations: [Debug]     # Release builds get the same API, but report nothing
  report: first_per_launch    # each secret once per launch
```

## Run it

You need a Mac with `swiftc` (the Command Line Tools are enough) and secure-keys. No Xcode project and no Keychain are used.

```bash
make analytics-check
# or, from a source checkout:
make analytics-check SECURE_KEYS="$PWD/../../bin/secure-keys"
```

The script generates the secrets for Debug and then Release, the way the build phase does. Each time, it compiles `App/main.swift` next to them with `-O`, strips the app and runs it. The values and the salt are random environment variables, as in CI:

```text
Debug: the app reports which secrets it reads
  ✓ analytics is active in Debug
  ✓ apiKey, read twice, is reported once per launch
      event secure_keys_access secret_id=sk_0607629e103c480b configuration=Debug
  ✓ mapsKey is reported, and LocalReporter counts it
      count sk_6db26ca48dcd0fb5 1
  ✓ legacyKey is never reported: nothing reads it, so it can be removed

Telling an ID's secret
  ✓ analytics names turns an ID back into its name
      secure-keys analytics names sk_0607629e103c480b → apiKey
  ✓ the map is owner-only (0600) and git-ignored, never compiled in

What the stripped app holds
  ✓ only the sk_ IDs: no secret name, value or salt

Release: the same code, and nothing reported
  ✓ the app compiles unchanged, and reports nothing
      analytics active: false (Release)
  ✓ the generated file and the app have no secret IDs

Analytics saw which secrets the app reads, and nothing that could identify one.
```

The IDs change on every run because the salt is random. With a salt kept in the Keychain (`secure-keys analytics init`), or in CI as `SECURE_KEYS_ANALYTICS_SALT`, they stay the same from build to build.

## In the app

`App/main.swift` configures analytics once, at launch, with two reporters:

- `LocalReporter`, which is built in, logs each event with `os_log` and counts events.
- `ConsoleReporter` stands in for Mixpanel, Amplitude or your backend.

```swift
struct ConsoleReporter: SecureKeys.Analytics.Reporter {
    func report(_ event: SecureKeys.Analytics.Event) {
        print("event \(SecureKeys.Analytics.eventName) secret_id=\(event.secretID) configuration=\(event.configuration)")
    }
}

let local = SecureKeys.Analytics.LocalReporter()
SecureKeys.Analytics.configure(reporters: [local, ConsoleReporter()])
```

The rest of the app reads its secrets as usual (`SecureKeys.apiKey`). An app that links Firebase Analytics gets `SecureKeys.Analytics.FirebaseReporter` too. See [Secret-access analytics](https://github.com/derian-cordoba/secure-keys#secret-access-analytics) for the policies and the platform reporters.

## Files

```text
AccessAnalytics/
├── .secure-keys.yml       three secrets, analytics on for Debug
├── App/main.swift         configures analytics and reads two of the secrets
├── Makefile
└── scripts/analytics-check
```
