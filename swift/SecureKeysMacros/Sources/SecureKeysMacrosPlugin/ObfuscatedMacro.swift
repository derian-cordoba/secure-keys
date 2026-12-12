#if canImport(CryptoKit)
import CryptoKit
#endif
import Foundation
import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

/// `#obfuscated("literal")`: encrypts the literal with a fresh AES-256-GCM key and
/// expands to a call that decrypts it at runtime. The key is emitted as two XOR shares.
public struct ObfuscatedMacro: ExpressionMacro {
    public static func expansion(
        of node: some FreestandingMacroExpansionSyntax,
        in context: some MacroExpansionContext
    ) throws -> ExprSyntax {
        guard
            let argument = node.arguments.first?.expression.as(StringLiteralExprSyntax.self),
            let literal = argument.representedLiteralValue
        else {
            throw DiagnosticsError(diagnostics: [
                Diagnostic(node: Syntax(node), message: ObfuscatedDiagnostic.notALiteral),
            ])
        }

        #if canImport(CryptoKit)
        let key = SymmetricKey(size: .bits256)
        let sealed = try AES.GCM.seal(Data(literal.utf8), using: key)
        let keyBytes = key.withUnsafeBytes { Array($0) }
        var generator = SystemRandomNumberGenerator()
        let mask = keyBytes.map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        let share = zip(keyBytes, mask).map { $0 ^ $1 }

        return """
        SecureKeysMacros._secureKeysMacrosOpen(\(raw: bytes(sealed.ciphertext)), \(raw: bytes(sealed.nonce)), \(raw: bytes(sealed.tag)), \(raw: bytes(mask)), \(raw: bytes(share)))
        """
        #else
        throw DiagnosticsError(diagnostics: [
            Diagnostic(node: Syntax(node), message: ObfuscatedDiagnostic.unsupportedHost),
        ])
        #endif
    }

    private static func bytes(_ values: some Sequence<UInt8>) -> String {
        "[" + values.map { String(format: "0x%02x", $0) }.joined(separator: ", ") + "]"
    }
}

enum ObfuscatedDiagnostic: String, DiagnosticMessage {
    case notALiteral
    case unsupportedHost

    var message: String {
        switch self {
        case .notALiteral: "#obfuscated needs a string literal without interpolation"
        case .unsupportedHost: "#obfuscated needs CryptoKit on the build machine (macOS)"
        }
    }

    var severity: DiagnosticSeverity { .error }

    var diagnosticID: MessageID {
        MessageID(domain: "SecureKeysMacros", id: rawValue)
    }
}
