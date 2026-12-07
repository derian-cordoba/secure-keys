// swiftlint:disable all

private let _buildKey: [UInt8] = <#buildKey#>

/// Encrypted keys available to this application.
@available(iOS 13.0, *)
public enum SecureKey: String {
    case `<#name#>`
    case unknown

    /// The UTF-8 value decrypted with this build’s key.
    public var decryptedValue: String {
        switch self {
        case .`<#name#>`: return SecretDecoder.decode(<#value#>, iv: <#iv#>, tag: <#tag#>, key: _buildKey)
        case .unknown: fatalError("Unknown secret key")
        }
    }
}
// swiftlint:enable all
