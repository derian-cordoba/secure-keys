case <#name#>

    case unknown

    // MARK: - Properties

    /// The decrypted value of the key
    public var decryptedValue: String {
        switch self {
            case .<#name#>: <#value#>.decrypt(key: <#buildKey#>, iv: <#iv#>, tag: <#tag#>)

            case .unknown: fatalError("Unknown key \(rawValue)")
        }
    }
