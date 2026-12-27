import Foundation
import os

/// Calls the API with a key that secure-keys compiles into the app. Nothing here leaks:
/// the key goes only into a request header, and the log line names the endpoint.
struct APIClient {
    private let logger = Logger(subsystem: "com.example.ScanningApp", category: "api")

    func request(_ path: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://\(Bundle.main.apiHost)/\(path)")!)
        request.setValue(SecureKeys.apiKey, forHTTPHeaderField: "X-API-Key")
        logger.info("GET \(path, privacy: .public)")
        return request
    }
}

extension Bundle {
    /// API_HOST from App.xcconfig, through Info.plist
    var apiHost: String {
        object(forInfoDictionaryKey: "APIHost") as? String ?? "api.example.com"
    }
}
