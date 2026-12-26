import SecureKeysMacros
import SecureKeysMacrosPlugin
import SwiftSyntaxMacroExpansion
import SwiftSyntaxMacros
import SwiftSyntaxMacrosGenericTestSupport
import Testing

private let macros: [String: MacroSpec] = [
    // The compiler passes the conformances the type still lacks; declare all three here
    "Redacted": MacroSpec(type: RedactedMacro.self, conformances: ["CustomStringConvertible", "CustomDebugStringConvertible", "CustomReflectable"]),
    "Sensitive": MacroSpec(type: SensitiveMacro.self),
]

@Suite struct RedactedMacroTests {
    @Test func expandsDescriptionAndMirrorHidingSensitiveProperties() {
        assertExpansion(
            """
            @Redacted
            public struct Session {
                let userID: String
                @Sensitive var accessToken: String
                static let shared = 1
                var isExpired: Bool { false }
            }
            """,
            expandedSource: """
            public struct Session {
                let userID: String
                var accessToken: String
                static let shared = 1
                var isExpired: Bool { false }
            }

            extension Session: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
                public var description: String {
                    "Session(userID: \\(String(reflecting: self.userID)), accessToken: <redacted>)"
                }

                public var debugDescription: String {
                    description
                }

                public var customMirror: Mirror {
                    Mirror(self, children: ["userID": self.userID as Any, "accessToken": "<redacted>"], displayStyle: .struct)
                }
            }
            """,
            macros: macros
        )
    }

    @Test func matchesPackageAccess() {
        assertExpansion(
            """
            @Redacted
            package struct Session {
                @Sensitive let accessToken: String
            }
            """,
            expandedSource: """
            package struct Session {
                let accessToken: String
            }

            extension Session: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
                package var description: String {
                    "Session(accessToken: <redacted>)"
                }

                package var debugDescription: String {
                    description
                }

                package var customMirror: Mirror {
                    Mirror(self, children: ["accessToken": "<redacted>"], displayStyle: .struct)
                }
            }
            """,
            macros: macros
        )
    }

    @Test func warnsWhenNothingIsSensitive() {
        assertExpansion(
            """
            @Redacted
            struct Plain {
                let id: Int
            }
            """,
            expandedSource: """
            struct Plain {
                let id: Int
            }

            extension Plain: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
                var description: String {
                    "Plain(id: \\(String(reflecting: self.id)))"
                }

                var debugDescription: String {
                    description
                }

                var customMirror: Mirror {
                    Mirror(self, children: ["id": self.id as Any], displayStyle: .struct)
                }
            }
            """,
            diagnostics: [
                DiagnosticSpec(message: "@Redacted has no @Sensitive stored property to hide", line: 1, column: 1, severity: .warning),
            ],
            macros: macros
        )
    }

    @Test func rejectsEnums() {
        assertExpansion(
            """
            @Redacted
            enum Mode {
                case a
            }
            """,
            expandedSource: """
            enum Mode {
                case a
            }
            """,
            diagnostics: [
                DiagnosticSpec(message: "@Redacted can only be applied to a struct, class or actor", line: 1, column: 1),
            ],
            macros: macros
        )
    }
}

// MARK: - Runtime

@Redacted
private struct MarkerSpellings {
    @Sensitive let plain = "not-a-real-password"
    @SecureKeysMacros.Sensitive var qualified = "not-a-real-password"
    @`Sensitive` var escaped = "not-a-real-password"
    #if true
    @Sensitive
    #endif
    var conditional = "not-a-real-password"
}

@Redacted
private struct Credentials {
    let username: String
    @Sensitive let password: String
}

@Redacted
package struct PackageCredentials {
    let username: String
    @Sensitive let password: String
}

@Suite struct RedactedRuntimeTests {
    @Test func hidesEverySpellingOfTheMarker() {
        let value = MarkerSpellings()
        var dumped = ""
        dump(value, to: &dumped)

        #expect(String(describing: value) == "MarkerSpellings(plain: <redacted>, qualified: <redacted>, escaped: <redacted>, conditional: <redacted>)")
        #expect(!dumped.contains("not-a-real-password"), "\(dumped)")
    }

    @Test func printsRedactedEverywhere() {
        let credentials = Credentials(username: "demo-user", password: "not-a-real-password")
        var dumped = ""
        dump(credentials, to: &dumped)

        for output in [String(describing: credentials), String(reflecting: credentials), "\(credentials)", dumped] {
            #expect(!output.contains("not-a-real-password"), "\(output)")
            #expect(output.contains("<redacted>"), "\(output)")
            #expect(output.contains("demo-user"), "\(output)")
        }
    }

    @Test func redactsPackageTypes() {
        let credentials = PackageCredentials(username: "demo-user", password: "not-a-real-password")

        #expect(String(describing: credentials) == "PackageCredentials(username: \"demo-user\", password: <redacted>)")
    }
}
