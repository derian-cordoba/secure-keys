import SwiftUI

/// Lists the secrets compiled into this build, with their length only: a screen, a log or a crash
/// report never carries a secret's value.
struct ContentView: View {

    // SecureKeys comes from .secure-keys/Generated/SecureKeys.swift, which the
    // "[secure-keys] Generate secrets" build phase writes before anything compiles. Each build
    // configuration reads its own environment: Debug the Keychain, Staging Vault, Release AWS.
    private let secrets = [
        CompiledSecret(name: "apiKey", length: SecureKeys.apiKey.withValue(\.count)),
        CompiledSecret(name: "mapsKey", length: SecureKeys.mapsKey.withValue(\.count)),
        CompiledSecret(name: "sentryDsn", length: SecureKeys.sentryDsn.withValue(\.count)),
    ]

    var body: some View {
        NavigationStack {
            List(secrets) { secret in
                LabeledContent(secret.name, value: "\(secret.length) characters")
            }
            .navigationTitle("Compiled secrets")
        }
    }
}

private struct CompiledSecret: Identifiable {
    let name: String
    let length: Int

    var id: String { name }
}

#Preview {
    ContentView()
}
