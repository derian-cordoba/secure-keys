// swiftlint:disable all

/// Decrypt the value associated with a generated key.
@available(iOS 13.0, *)
public func key(for key: SecureKey) -> String { key.decryptedValue }

@available(iOS 13.0, *)
public func key(_ key: SecureKey) -> String { key.decryptedValue }

@available(iOS 13.0, *)
extension String {

    public var secretKey: SecureKey {
        SecureKey(rawValue: self) ?? .unknown
    }

    public static func key(for key: SecureKey) -> String {
        key.decryptedValue
    }
}

// swiftlint:enable all
