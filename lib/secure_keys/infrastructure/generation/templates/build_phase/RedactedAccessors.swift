@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
extension <#typeName#> {
    /// A secret that never prints itself: `print`, `debugPrint`, `dump`, `String(describing:)`
    /// and string interpolation all show `<redacted>`. Read the plaintext with `reveal()` or
    /// `withValue(_:)` only where the value is consumed (a request header, an SDK setup call).
    <#accessLevel#> struct Secret: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable, Sendable {
        private let open: @Sendable () -> String

        fileprivate init(_ open: @escaping @Sendable () -> String) { self.open = open }

        /// The plaintext. Decrypted on every call; do not log or store it.
        <#accessLevel#> func reveal() -> String { open() }

        /// Scoped access to the plaintext.
        <#accessLevel#> func withValue<Result>(_ body: (String) throws -> Result) rethrows -> Result {
            try body(open())
        }

        <#accessLevel#> var description: String { "<redacted>" }
        <#accessLevel#> var debugDescription: String { "<redacted>" }
        <#accessLevel#> var customMirror: Mirror { Mirror(self, children: [:]) }
    }
}

/// Reads a secret through a key path: `key(for: \.apiKey).reveal()`.
/// The key path resolves to the property getter's address, so the name is not kept in a stripped binary.
@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
<#accessLevel#> func key(for keyPath: KeyPath<<#typeName#>.Type, <#typeName#>.Secret>) -> <#typeName#>.Secret {
    <#typeName#>.self[keyPath: keyPath]
}

/// Reads a secret through a key path: `key(\.apiKey).reveal()`.
@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
<#accessLevel#> func key(_ keyPath: KeyPath<<#typeName#>.Type, <#typeName#>.Secret>) -> <#typeName#>.Secret {
    key(for: keyPath)
}

// MARK: - Compile-time guards
// Each overload is more specific than the standard one, so the compiler picks it and
// reports the deprecation. Build with `-Werror DeprecatedDeclaration` to make them errors.
// They still print `<redacted>` if the warning is ignored.

@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
extension DefaultStringInterpolation {
    @available(*, deprecated, message: "Secrets must not be interpolated; call reveal() where the value is consumed")
    <#accessLevel#> mutating func appendInterpolation(_ secret: <#typeName#>.Secret) {
        appendLiteral("<redacted>")
    }
}

@available(iOS 14.0, macOS 11.0, tvOS 14.0, watchOS 7.0, *)
extension OSLogInterpolation {
    @available(*, deprecated, message: "Secrets must not be logged")
    <#accessLevel#> mutating func appendInterpolation(_ secret: <#typeName#>.Secret) {
        appendInterpolation("<redacted>", privacy: .public)
    }
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
@available(*, deprecated, message: "Secrets must not be printed")
<#accessLevel#> func print(_ secret: <#typeName#>.Secret, separator: String = " ", terminator: String = "\n") {
    Swift.print("<redacted>", terminator: terminator)
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
@available(*, deprecated, message: "Secrets must not be printed")
<#accessLevel#> func debugPrint(_ secret: <#typeName#>.Secret, separator: String = " ", terminator: String = "\n") {
    Swift.debugPrint("<redacted>", terminator: terminator)
}
