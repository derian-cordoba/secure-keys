# UIKitFirebaseApp

A UIKit app that configures Firebase from secrets compiled into the app, instead of the `GoogleService-Info.plist` that would otherwise ship in plain text inside the bundle and often ends up committed.

```text
GoogleService-Info.plist (downloaded, never committed)
        │  ./scripts/import-google-service-info
        ▼
Keychain  ──"[secure-keys] Generate secrets" build phase──▶  SecureKeys.swift  ──▶  FirebaseOptions
```

## Run it

Requires Xcode and secure-keys (`brew install derian-cordoba/secure-keys/secure-keys`). Xcode resolves the Firebase package on the first build.

1. **Download `GoogleService-Info.plist`** for an iOS app in the [Firebase console](https://console.firebase.google.com/) (Project settings → Your apps). Save it outside this folder, for example in `~/Downloads`.

2. **Store its values in your Keychain:**

   ```bash
   ./scripts/import-google-service-info ~/Downloads/GoogleService-Info.plist
   ```

   | Plist key | Secret | Read in Swift as |
   |---|---|---|
   | `API_KEY` | `firebaseApiKey` | `key(for: \.firebaseApiKey)` |
   | `GCM_SENDER_ID` | `firebaseGcmSenderId` | `key(for: \.firebaseGcmSenderId)` |
   | `PROJECT_ID` | `firebaseProjectId` | `key(for: \.firebaseProjectId)` |
   | `STORAGE_BUCKET` | `firebaseStorageBucket` | `key(for: \.firebaseStorageBucket)` |
   | `GOOGLE_APP_ID` | `firebaseGoogleAppId` | `key(for: \.firebaseGoogleAppId)` |

   The script runs `secure-keys keys add` for each one, passing the value through stdin. Delete the downloaded plist afterwards.

3. **Build and run** `UIKitApp.xcodeproj` (`xed .` opens it). The first build phase, `[secure-keys] Generate secrets`, writes the git-ignored `.secure-keys/Generated/SecureKeys.swift` before anything compiles.

To check everything without building:

```bash
secure-keys doctor
```

## How the app reads them

The project already has the build phase. It was added with `secure-keys source install --target UIKitApp`, which also unlinked and un-embedded the `SecureKeys.xcframework` this fixture used before 3.0.

`AppDelegate` builds the Firebase options from the secrets, with nothing to import:

```swift
let options = FirebaseOptions(
    googleAppID: key(for: \.firebaseGoogleAppId),
    gcmSenderID: key(for: \.firebaseGcmSenderId)
)
options.apiKey = key(for: \.firebaseApiKey)
options.projectID = key(for: \.firebaseProjectId)
options.storageBucket = key(for: \.firebaseStorageBucket)

FirebaseApp.configure(options: options)
```

The bundle ID isn't a secret: Firebase reads it from the app. The `GoogleService-Info.plist` in this folder only holds feature flags (`IS_ANALYTICS_ENABLED`…) and no values.

## Names

secure-keys turns each name into a Swift property in camelCase, and treats an acronym as a word: `firebaseGoogleAppID` would become `firebaseGoogleAppId`. Use the camelCase name from the start, as here, so the stored name and the one you type are the same.

## In CI

Export the values from your CI's secret store, with their names in `SECURE_KEYS_IDENTIFIER`:

```yaml
env:
  SECURE_KEYS_IDENTIFIER: firebaseApiKey,firebaseGcmSenderId,firebaseProjectId,firebaseStorageBucket,firebaseGoogleAppId
  firebaseApiKey: ${{ secrets.FIREBASE_API_KEY }}
  firebaseGcmSenderId: ${{ secrets.FIREBASE_GCM_SENDER_ID }}
  firebaseProjectId: ${{ secrets.FIREBASE_PROJECT_ID }}
  firebaseStorageBucket: ${{ secrets.FIREBASE_STORAGE_BUCKET }}
  firebaseGoogleAppId: ${{ secrets.FIREBASE_GOOGLE_APP_ID }}
```

## What this protects, and what it doesn't

A Firebase API key identifies your project; it isn't a password, and anyone with the app can recover it at runtime. Keeping it out of git and out of a plain plist stops it from leaking through the repository and from simple scraping of the `.ipa`. To limit what someone can do with it:

- **Restrict the key** in Google Cloud (APIs & Services → Credentials) to your iOS bundle ID and the APIs you use.
- **Turn on [App Check](https://firebase.google.com/docs/app-check)**, so Firebase only serves requests from your genuine app.
- **Write Firebase Security Rules** that don't rely on the key staying secret.
