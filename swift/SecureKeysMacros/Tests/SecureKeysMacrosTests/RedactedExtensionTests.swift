import SecureKeysMacros
import SecureKeysMacrosPlugin
import SwiftSyntaxMacroExpansion
import Testing

public enum PublicNamespace {}

public extension PublicNamespace {
    @Redacted
    struct Session {
        @Sensitive let token = "not-a-real-password"
    }
}

package enum PackageNamespace {}

package extension PackageNamespace {
    @Redacted
    struct Session {
        @Sensitive let token = "not-a-real-password"
    }
}

@Suite struct RedactedExtensionTests {
    @Test func redactsTypesInPublicAndPackageExtensions() {
        #expect(String(describing: PublicNamespace.Session()) == "PublicNamespace.Session(token: <redacted>)")
        #expect(String(describing: PackageNamespace.Session()) == "PackageNamespace.Session(token: <redacted>)")
    }

    @Test(arguments: [
        ("public extension Outer", "struct", "public "),
        ("package extension Outer", "struct", "package "),
        ("extension Outer", "struct", ""),
        ("public extension Outer", "internal struct", ""),
        ("public extension Outer", "package struct", "package "),
        ("package extension Outer", "public struct", "public "),
        ("public struct Outer", "struct", ""),
    ])
    func matchesTheEffectiveAccess(container: String, type: String, access: String) {
        assertExpansion(
            """
            \(container) {
                @Redacted
                \(type) Session {
                    @Sensitive let token: String
                }
            }
            """,
            expandedSource: """
            \(container) {
                \(type) Session {
                    let token: String
                }
            }

            extension Outer.Session: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
                \(access)var description: String {
                    "Outer.Session(token: <redacted>)"
                }

                \(access)var debugDescription: String {
                    description
                }

                \(access)var customMirror: Mirror {
                    Mirror(self, children: ["token": "<redacted>"], displayStyle: .struct)
                }
            }
            """,
            macros: [
                "Redacted": MacroSpec(type: RedactedMacro.self, conformances: ["CustomStringConvertible", "CustomDebugStringConvertible", "CustomReflectable"]),
                "Sensitive": MacroSpec(type: SensitiveMacro.self),
            ]
        )
    }
}
