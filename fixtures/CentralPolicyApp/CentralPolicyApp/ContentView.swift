import SwiftUI

// Reads the secret the build phase generates in .secure-keys/Generated/SecureKeys.swift, so the
// app compiles only when the phase ran under the organization policy
struct ContentView: View {
    var body: some View {
        Text("API key: \(SecureKeys.apiKey.count) characters")
            .padding()
    }
}
