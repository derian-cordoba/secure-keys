//
//  AppDelegate.swift
//  UIKitApp
//
//  Created by Derian Córdoba on 23/2/25.
//

import UIKit
import FirebaseCore

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        configureFirebase()
        return true
    }

    /// Configures Firebase from the secrets compiled into the app, instead of the values
    /// GoogleService-Info.plist would otherwise carry in plain text inside the bundle.
    ///
    /// `key(for:)` comes from .secure-keys/Generated/SecureKeys.swift, which the
    /// "[secure-keys] Generate secrets" build phase writes before anything compiles.
    private func configureFirebase() {
        let options = FirebaseOptions(
            googleAppID: key(for: \.firebaseGoogleAppId),
            gcmSenderID: key(for: \.firebaseGcmSenderId)
        )
        options.apiKey = key(for: \.firebaseApiKey)
        options.projectID = key(for: \.firebaseProjectId)
        options.storageBucket = key(for: \.firebaseStorageBucket)
        // The bundle ID isn't a secret: Firebase reads it from the app.

        FirebaseApp.configure(options: options)
    }
}
