# ScanningApp

The code of an app that calls an API with a key from secure-keys, and the checks that keep a credential out of its repository:

- `validate scan` finds credentials in source, resources and `.xcconfig` build settings.
- `validate lint` finds generated secrets passed to `print`, `NSLog`, `os_log` or a `Logger`.
- The pre-commit hook runs both on what a commit adds.

The committed code is clean. `make scan-check` plants each kind of leak in a throwaway git copy of this folder, and checks that it's caught with the value masked.

## Run it

You need secure-keys and git. Xcode, the Keychain and a Mac aren't needed: it runs on Linux too.

```bash
make scan-check
# or, from a source checkout:
make scan-check SECURE_KEYS="$PWD/../../bin/secure-keys"
```

```text
The committed code
  ✓ validate scan finds nothing
  ✓ validate lint finds nothing

Leaks validate scan finds
  ✓ a live Stripe key in Swift
      🔴 ./ScanningApp/Payments.swift:3:28 [stripe_secret_key] Stripe Secret Key — sk_l****************************
  ✓ a key in an .xcconfig build setting, which ships in Info.plist
      🟡 ./ScanningApp/Config/App.xcconfig:5:0 [xcconfig_secret] Secret in an .xcconfig build setting — MAPS*******************************

Leaks validate lint finds
  ✓ a secret passed to print
      🟠 ./ScanningApp/Debug.swift:5:8 [secret_logged] Secret passed to a print or logging call — print(… SecureKeys.apiKey …)
  ✓ a secret passed to a Logger

Reports for CI, without the values
  ✓ JSON and SARIF reports list the findings, masked
      2 finding(s) in scan.json; SARIF 2.1.0 with stripe_secret_key, xcconfig_secret

Accepting what can't be fixed today
  ✓ secure-keys:ignore leaves out that one line
  ✓ --update-baseline accepts the findings already there
  ✓ .secure-keys-baseline.json holds fingerprints, not values
  ✓ the next scan passes, and lists them as accepted
  ✓ a new leak still fails
      🟠 ./ScanningApp/Release.swift:1:13 [github_token] GitHub Personal Access Token — ghp_************************************

Before each commit
  ✓ hooks install adds the pre-commit hook
  ✓ a commit that adds a token is refused
      🟠 ScanningApp/Release.swift:1:13 [github_token] GitHub Personal Access Token — ghp_************************************
  ✓ a clean commit goes through
  ✓ hooks uninstall removes it

Every leak was caught, and no report showed a value.
```

The script builds its fake credentials while it runs (`sk_live_` followed by 24 `a`s, for example). Nothing committed here looks like a credential to secure-keys or to GitHub's secret scanning.

## What each check stands for

| Leak | Why it matters | What to do instead |
|---|---|---|
| A live key in Swift | The server's Stripe key, pasted to try a charge from the app | Keep it on the server. If an app key, put it in secure-keys: `secure-keys keys add stripeKey` |
| A key in an `.xcconfig` | Build settings go into `Info.plist`, in plain text inside the app | Read it from `SecureKeys` instead of `Bundle.main` |
| A secret passed to `print` or a `Logger` | Console logs end up in crash reports, sysdiagnoses and support emails | Log the request, not the key. `source install --strict` makes it a build error |

`App.xcconfig` shows what the scan leaves alone: `API_HOST` isn't named like a secret, and `API_TOKEN = $(inherited)` is a reference, not a value.

## Use it on your project

```bash
secure-keys validate scan                         # the current folder
secure-keys validate lint Sources
secure-keys validate scan --output scan.sarif     # for GitHub code scanning
secure-keys validate scan --update-baseline       # accept what's there today, then commit the baseline
secure-keys hooks install                         # check every commit
```

Mark a line that must stay with `secure-keys:ignore` in a comment, and say why. See [Secret scanning and linting](https://github.com/derian-cordoba/secure-keys#secret-scanning-and-linting) in the README.

## Files

```text
ScanningApp/
├── ScanningApp/
│   ├── APIClient.swift         the key goes into a header; the log line names only the endpoint
│   └── Config/App.xcconfig     settings with no secret in them
├── Makefile
└── scripts/scan-check          each leak, planted and caught
```
