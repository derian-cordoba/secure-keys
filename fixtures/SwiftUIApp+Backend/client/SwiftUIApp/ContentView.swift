//
//  ContentView.swift
//  SwiftUIApp
//
//  Created by Derian Córdoba on 26/2/25.
//

import SwiftUI

/// Lists the secrets compiled into the app, with their length only: a screen, a log or a crash
/// report should never carry a secret's value.
struct ContentView: View {

    // `key(for:)` comes from .secure-keys/Generated/SecureKeys.swift, which the
    // "[secure-keys] Generate secrets" build phase writes before anything compiles.
    // There is nothing to import, and a misspelled name doesn't compile.
    private let secrets = [
        CompiledSecret(name: "superSecret", summary: "\(key(for: \.superSecret).count) characters"),
        CompiledSecret(name: "firebaseApiKey", summary: "\(key(for: \.firebaseApiKey).count) characters"),
        CompiledSecret(name: "stripeApiKey", summary: "\(key(for: \.stripeApiKey).count) characters"),
    ]

    var body: some View {
        NavigationStack {
            List(secrets) { secret in
                LabeledContent(secret.name, value: secret.summary)
            }
            .navigationTitle("Compiled secrets")
        }
    }
}

private struct CompiledSecret: Identifiable {
    let name: String
    let summary: String

    var id: String { name }
}

#Preview {
    ContentView()
}
