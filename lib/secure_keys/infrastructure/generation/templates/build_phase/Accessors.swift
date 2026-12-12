/// Reads a secret through a key path: `key(for: \.apiKey)`.
/// The key path resolves to the property getter's address, so the name is not kept in a stripped binary.
@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
<#accessLevel#> func key(for keyPath: KeyPath<<#typeName#>.Type, String>) -> String {
    <#typeName#>.self[keyPath: keyPath]
}

/// Reads a secret through a key path: `key(\.apiKey)`.
@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
<#accessLevel#> func key(_ keyPath: KeyPath<<#typeName#>.Type, String>) -> String {
    key(for: keyPath)
}
