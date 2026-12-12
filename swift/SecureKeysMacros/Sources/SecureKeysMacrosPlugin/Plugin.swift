import SwiftCompilerPlugin
import SwiftSyntaxMacros

@main
struct SecureKeysMacrosPlugin: CompilerPlugin {
    let providingMacros: [Macro.Type] = [
        RedactedMacro.self,
        SensitiveMacro.self,
        ObfuscatedMacro.self,
    ]
}
