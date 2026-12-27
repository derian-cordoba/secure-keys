import Foundation

// What an app does at launch: configure analytics once, then use its secrets as usual.
// The generated SecureKeys.swift is compiled next to this file.

/// Prints each event, as a reporter for Mixpanel, Amplitude or your backend would send it
struct ConsoleReporter: SecureKeys.Analytics.Reporter {
    func report(_ event: SecureKeys.Analytics.Event) {
        print("event \(SecureKeys.Analytics.eventName) secret_id=\(event.secretID) configuration=\(event.configuration)")
    }
}

let local = SecureKeys.Analytics.LocalReporter()
SecureKeys.Analytics.configure(reporters: [local, ConsoleReporter()])
print("analytics active: \(SecureKeys.Analytics.isActive) (\(SecureKeys.Analytics.buildConfiguration))")

// Two requests with the API key, one map with the maps key; nothing reads legacyKey
func request(_ path: String) -> URLRequest {
    var request = URLRequest(url: URL(string: "https://api.example.com/\(path)")!)
    request.setValue(SecureKeys.apiKey, forHTTPHeaderField: "X-API-Key")
    return request
}
_ = request("profile")
_ = request("feed")
_ = SecureKeys.mapsKey.count

for (id, count) in local.eventCounts().sorted(by: { $0.key < $1.key }) {
    print("count \(id) \(count)")
}
