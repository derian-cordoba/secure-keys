//
//  ContentView.swift
//  MultiEnvironmentApp
//
//  Demonstrates reading secrets from the generated SecureKeys.swift.
//  The build phase generates it for the environment the build configuration
//  selects; names stay the same across environments, only the values differ.
//
//  It shows which secrets were loaded, never their values: a log, a screen or a
//  crash report should never carry a secret.
//

import SwiftUI

struct ContentView: View {

    // MARK: - Initialization

    init() {
        // These names map to keys: in .secure-keys.yml. Consume the values in your
        // network layer or SDK setup; print only whether they were loaded.
        #if DEBUG
        print("[SecureKeys] apiKey loaded: \(!AppConstants.apiKey.isEmpty)")
        print("[SecureKeys] analyticsKey loaded: \(!AppConstants.analyticsKey.isEmpty)")
        #endif
    }

    // MARK: - Body

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.shield.fill")
                .imageScale(.large)
                .foregroundStyle(.tint)

            Text("MultiEnvironmentApp")
                .font(.title2)
                .bold()

            Text("Secrets loaded from the generated SecureKeys.swift.\nCheck the Xcode console for debug output.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}

#Preview {
    ContentView()
}
