// swiftlint:disable all

import Foundation
import CryptoKit

// MARK: - Global methods

/// Fetch the decrypted value of the key
///
/// - Parameter:
///    - key: The key to fetch the decrypted value for
///
/// - Returns: The decrypted value of the key
@available(iOS 13.0, *)
public func key(for key: SecureKey) -> String { key.decryptedValue }

/// Fetch the decrypted value of the key
///
/// - Parameter:
///    - key: The key to fetch the decrypted value for
///
/// - Returns: The decrypted value of the key
@available(iOS 13.0, *)
public func key(_ key: SecureKey) -> String { key.decryptedValue }


// MARK: - SecureKey enum

/// Keys is a class that contains all the keys that are used in the application.
@available(iOS 13.0, *)
public enum SecureKey: String {

    // MARK: - Cases

    <#content#>
}

// MARK: - Decrypt keys from array extension

@available(iOS 13.0, *)
extension Array where Element == UInt8 {

    // MARK: - Methods

    func decrypt(key: [UInt8], iv: [UInt8], tag: [UInt8]) -> String {
        guard let sealedBox = try? AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: Data(iv)),
                                                    ciphertext: Data(self),
                                                    tag: Data(tag)),
              let decryptedData = try? AES.GCM.open(sealedBox, using: SymmetricKey(data: Data(key))),
              let decryptedKey = String(data: decryptedData, encoding: .utf8) else {
            fatalError("Failed to decrypt the key")
        }
        return decryptedKey
    }
}


// MARK: - String extension for secure keys

@available(iOS 13.0, *)
extension String {

    // MARK: - Methods

    /// Fetch the key from the secure keys enum
    public var secretKey: SecureKey { SecureKey(rawValue: self) ?? .unknown }

    /// Fetch the decrypted value of the key
    ///
    /// - Parameters:
    ///    - key: The key to fetch the decrypted value for
    ///
    /// - Returns: The decrypted value of the key
    public static func key(for key: SecureKey) -> String { key.decryptedValue }
}


// swiftlint:enable all
