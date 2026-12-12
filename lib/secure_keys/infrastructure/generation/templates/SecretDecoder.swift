// swiftlint:disable all
import CryptoKit
import Foundation

/// Open an AES-GCM sealed value with its per-build key.
@available(iOS 13.0, *)
enum SecretDecoder {

    static func decode(_ bytes: [UInt8], iv: [UInt8], tag: [UInt8], key: [UInt8]) -> String {
        do {
            let box: AES.GCM.SealedBox = try AES.GCM.SealedBox(
                nonce: AES.GCM.Nonce(data: Data(iv)),
                ciphertext: Data(bytes),
                tag: Data(tag)
            )

            let plaintext: Data = try AES.GCM.open(
                box,
                using: SymmetricKey(data: Data(key))
            )
            
            guard let value: String = String(data: plaintext, encoding: .utf8) else {
                fatalError("Invalid secret encoding")
            }
            return value
        } catch {
            fatalError("Secret authentication failed")
        }
    }
}

// swiftlint:enable all
