# ShippedApp

An app built the way it ships, and audited with `secure-keys validate binary`. The build reads
three secrets from environment variables, as CI does, and turns on access analytics for Release,
so the audit also looks for the salt. Nothing secret is committed: `scripts/binary-check` makes
random values for each run.

`make binary-check` compiles `App/main.swift` with the file secure-keys generates (`-O`,
stripped) into `ShippedApp.app`, checks that the audit passes it, then plants each leak in a copy
of the app and checks that it's found, naming the secret, never the value. It needs a Mac with
`swiftc` (the Command Line Tools are enough); no Xcode project, Keychain or network:

```text
$ make binary-check
Building ShippedApp.app for Release
  ✓ built with the generated file, -O and stripped
      read 3 secrets

The app secure-keys built
  ✓ holds no value, whole AES key or salt, and passes
      Too short to look for (under 8 bytes, they match by chance): pin

Each leak, planted in a copy of the app
  ✓ B1: a value pasted into a plist (an .xcconfig setting)
      ✗ the value of apiKey (UTF-8): Planted.app/Config.plist+0x
  ✓ B1: a value in a UTF-16 .strings file
      ✗ the value of mapsKey (UTF-16LE): Planted.app/en.lproj/Localizable.strings+0x
  ✓ B1: a value Base64-encoded in a resource
      ✗ the value of apiKey (Base64): Planted.app/config.json+0x
  ✓ B2: a whole AES key, in one piece
      ✗ the whole AES key of apiKey: Planted.app/ShippedApp+0x
  ✓ B3: the analytics salt
      ✗ the analytics salt (UTF-8): Planted.app/settings.txt+0x
  ✓ B4: .env copied into the bundle
      ✗ a configuration file that must not ship: Planted.app/.env
  ✓ B4: .secure-keys.yml copied into the bundle
      ✗ a configuration file that must not ship: Planted.app/.secure-keys.yml
  ✓ B4: Release.xcconfig copied into the bundle
      ✗ a configuration file that must not ship: Planted.app/Release.xcconfig

Options
  ✓ --no-values reads no secret, and says which checks didn't run
      B1 (values): --no-values
  ✓ without the generated file, the key check is reported as not run, never as passed

The shipped app holds nothing secure-keys keeps out of it, and every planted leak was found.
```

| Check | Planted leak |
|---|---|
| B1 | A value in a plist (as an `.xcconfig` setting would put it), UTF-16 in a `.strings` file, and Base64 in a JSON resource |
| B2 | A whole AES key of the generated file, appended to the executable |
| B3 | The analytics salt, in a text resource |
| B4 | `.env`, `.secure-keys.yml` and `Release.xcconfig` copied into the bundle |

`pin` is 4 digits: too short to look for, since a few bytes match by chance in any binary, so the
report lists it instead.

## Every iOS artifact

`make ios-check` builds `fixtures/SwiftUIApp+Backend` for Release with full Xcode, unsigned, the way CI does: the device and simulator `.app`, the `.xcarchive`, the `.ipa` made from it (its app in `Payload/`, zipped, as `-exportArchive` would), and an `.xcframework` built from the generated file, as an SDK that embeds secrets would ship. Each passes the audit; then a leak is planted in the `.ipa`, the `.xcarchive` and the `.xcframework`, and found inside them:

```text
$ make ios-check
Building SwiftUIApp for Release, unsigned
  ✓ built the .app (device and simulator), .xcarchive, .ipa and .xcframework
      SwiftUIApp.app SwiftUIApp-Simulator.app SwiftUIApp.xcarchive SwiftUIApp.ipa SecureKeysKit.xcframework

Each artifact, as built
  ✓ the device .app
      SwiftUIApp.app (3 files)
  ✓ the simulator .app
      SwiftUIApp-Simulator.app (3 files)
  ✓ the .xcarchive (dSYMs left out: they never ship)
      SwiftUIApp.xcarchive (4 files)
  ✓ the .xcarchive with --include-dsyms reads its dSYMs too
      SwiftUIApp.xcarchive (7 files)
  ✓ the .ipa, unzipped into a private folder
      SwiftUIApp.ipa (3 files)
  ✓ the .xcframework
      SecureKeysKit.xcframework (3 files)

A leak planted in each
  ✓ the .ipa: a .env copied into the app
      ✗ a configuration file that must not ship: Leaky.ipa/Payload/SwiftUIApp.app/.env
  ✓ the .ipa: the value inside that .env
      ✗ the value of stripeApiKey (UTF-8): Leaky.ipa/Payload/SwiftUIApp.app/.env+0x7
  ✓ the .xcarchive: a value in the app's Info.plist (from an .xcconfig)
      ✗ the value of firebaseApiKey (UTF-8): Leaky.xcarchive/Products/Applications/SwiftUIApp.app/Info.plist+0x
  ✓ the .xcframework: a value in the device library
      ✗ the value of superSecret (UTF-8): Leaky.xcframework/ios-arm64/libSecureKeysKit.a+0x

Every artifact secure-keys built passes, and a leak in each is found.
```

```text
ShippedApp/
├── .secure-keys.yml      the secrets (no values) and analytics for Release
├── App/main.swift        reads each secret
├── Makefile              make binary-check, make ios-check
└── scripts/
    ├── binary-check      build with swiftc, audit clean, plant each leak
    └── ios-check         build SwiftUIApp's iOS artifacts, audit each, plant a leak in each
```
