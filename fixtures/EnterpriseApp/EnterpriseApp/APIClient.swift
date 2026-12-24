import Foundation

/// Calls the company API. The key is revealed only where it is consumed, in the request header:
/// the organization policy requires strict redaction, so `SecureKeys.apiKey` is a
/// `SecureKeys.Secret`, and printing, logging or interpolating it fails the build.
struct APIClient {
    let baseURL: URL

    func request(path: String) -> URLRequest {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.setValue(SecureKeys.apiKey.reveal(), forHTTPHeaderField: "X-Api-Key")

        // Each of these is a build error with --strict (-Werror DeprecatedDeclaration):
        //   print(SecureKeys.apiKey)
        //   logger.info("key: \(SecureKeys.apiKey)")
        return request
    }
}
