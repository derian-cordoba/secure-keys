import SecureKeysMacros
import SecureKeysMacrosPlugin
import SwiftParser
import SwiftSyntax
import SwiftSyntaxMacroExpansion
import SwiftSyntaxMacros
import SwiftSyntaxMacrosGenericTestSupport
import Testing

@Suite struct ObfuscatedMacroTests {
    @Test func decryptsToTheLiteral() {
        #expect(#obfuscated("https://internal.example.invalid/v2") == "https://internal.example.invalid/v2")
        #expect(#obfuscated("") == "")
        #expect(#obfuscated("clé-🔑-秘密") == "clé-🔑-秘密")
    }

    @Test func expandsToACallWithoutTheLiteral() throws {
        let expanded = try expand(#"#obfuscated("demo-endpoint")"#)

        #expect(expanded.hasPrefix("SecureKeysMacros._secureKeysMacrosOpen(["))
        #expect(!expanded.contains("demo-endpoint"))
    }

    @Test func usesAFreshKeyOnEveryExpansion() throws {
        #expect(try expand(#"#obfuscated("demo")"#) != expand(#"#obfuscated("demo")"#))
    }

    @Test func rejectsInterpolation() {
        assertExpansion(
            #"#obfuscated("a\(b)")"#,
            expandedSource: #"#obfuscated("a\(b)")"#,
            diagnostics: [DiagnosticSpec(message: "#obfuscated needs a string literal without interpolation", line: 1, column: 1)],
            macros: ["obfuscated": MacroSpec(type: ObfuscatedMacro.self)]
        )
    }

    private func expand(_ source: String) throws -> String {
        let file = Parser.parse(source: source)
        let context = BasicMacroExpansionContext()
        let expression = try #require(file.statements.first?.item.as(MacroExpansionExprSyntax.self))
        return try ObfuscatedMacro.expansion(of: expression, in: context).trimmedDescription
    }
}
