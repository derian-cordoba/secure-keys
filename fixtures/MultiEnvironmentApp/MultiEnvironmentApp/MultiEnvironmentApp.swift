//
//  MultiEnvironmentApp.swift
//  MultiEnvironmentApp
//
//  Entry point. The secrets come from .secure-keys/Generated/SecureKeys.swift,
//  which the `secure-keys source` build phase writes for the environment that
//  SECURE_KEYS_ENV selects (see `secure-keys source install --environments`).
//
//  To switch environments, build a configuration mapped to another environment;
//  nothing needs to be re-linked.
//

import SwiftUI

@main
struct MultiEnvironmentApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
