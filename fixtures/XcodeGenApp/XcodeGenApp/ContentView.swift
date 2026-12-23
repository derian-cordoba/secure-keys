import SwiftUI

/// Lists the secrets compiled into the app, with their length only: a screen, a log or a crash
/// report should never carry a secret's value.
struct ContentView: View {

    // `key(for:)` comes from .secure-keys/Generated/SecureKeys.swift, which the
    // "[secure-keys] Generate secrets" build phase writes before anything compiles. The phase is
    // declared in the project manifest, so regenerating the project keeps it.
    private let secrets = [
        CompiledSecret(name: "apiKey", summary: "\(key(for: \.apiKey).count) characters"),
        CompiledSecret(name: "mapsKey", summary: "\(key(for: \.mapsKey).count) characters"),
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
