import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

/// `@Redacted`: adds description, debugDescription and customMirror that hide `@Sensitive` properties.
public struct RedactedMacro: ExtensionMacro {
    public static func expansion(
        of node: AttributeSyntax,
        attachedTo declaration: some DeclGroupSyntax,
        providingExtensionsOf type: some TypeSyntaxProtocol,
        conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [ExtensionDeclSyntax] {
        guard declaration.is(StructDeclSyntax.self) || declaration.is(ClassDeclSyntax.self) || declaration.is(ActorDeclSyntax.self) else {
            context.diagnose(Diagnostic(node: node, message: RedactedDiagnostic.unsupportedType))
            return []
        }

        let properties = storedProperties(of: declaration)
        if !properties.contains(where: \.sensitive) {
            context.diagnose(Diagnostic(node: node, message: RedactedDiagnostic.nothingSensitive))
        }

        let typeName = type.trimmedDescription
        let isolation = declaration.is(ActorDeclSyntax.self) ? "nonisolated " : ""
        let visibility = isolation + visibility(of: declaration, in: context)
        let fields = properties.map { property in
            property.placeholder.map { "\(property.name): \($0)" }
                ?? "\(property.name): \\(String(reflecting: self.\(property.name)))"
        }
        let children = properties.map { property in
            property.placeholder.map { "\"\(property.name)\": \"\($0)\"" } ?? "\"\(property.name)\": self.\(property.name) as Any"
        }
        let style = declaration.is(StructDeclSyntax.self) ? ".struct" : ".class"
        let conformances = protocols.map(\.trimmedDescription)
        let inheritance = conformances.isEmpty ? "" : ": \(conformances.joined(separator: ", "))"

        let source: DeclSyntax = """
        extension \(raw: typeName)\(raw: inheritance) {
            \(raw: visibility)var description: String {
                "\(raw: typeName)(\(raw: fields.joined(separator: ", ")))"
            }

            \(raw: visibility)var debugDescription: String {
                description
            }

            \(raw: visibility)var customMirror: Mirror {
                Mirror(self, children: [\(raw: children.isEmpty ? ":" : children.joined(separator: ", "))], displayStyle: \(raw: style))
            }
        }
        """

        guard let extensionDecl = source.as(ExtensionDeclSyntax.self) else { return [] }
        return [extensionDecl]
    }

    private static func visibility(of declaration: some DeclGroupSyntax, in context: some MacroExpansionContext) -> String {
        let enclosingExtension = context.lexicalContext.first?.as(ExtensionDeclSyntax.self)

        switch accessLevel(in: declaration.modifiers) ?? accessLevel(in: enclosingExtension?.modifiers) {
            case "public", "open": return "public "
            case "package": return "package "
            default: return ""
        }
    }

    private static func accessLevel(in modifiers: DeclModifierListSyntax?) -> String? {
        modifiers?.map(\.name.text).first { ["open", "public", "package", "internal", "fileprivate", "private"].contains($0) }
    }

    private struct StoredProperty {
        let name: String
        let sensitive: Bool
        let lazyInStruct: Bool
        let isolatedToActor: Bool

        var placeholder: String? {
            if sensitive { return "<redacted>" }
            
            if isolatedToActor { return "<isolated>" }

            return lazyInStruct ? "<lazy>" : nil
        }
    }

    /// Instance stored properties: no `static`/`class`, and no getter (observers are allowed)
    private static func storedProperties(of declaration: some DeclGroupSyntax) -> [StoredProperty] {
        declaration.memberBlock.members.flatMap { member -> [StoredProperty] in
            guard let variable = member.decl.as(VariableDeclSyntax.self),
                  !variable.modifiers.contains(where: { ["static", "class"].contains($0.name.text) })
            else { return [] }

            let sensitive = isMarkedSensitive(variable.attributes)

            return variable.bindings.compactMap { binding in
                guard let identifier = binding.pattern.as(IdentifierPatternSyntax.self), isStored(binding) else { return nil }
                
                return StoredProperty(
                    name: identifier.identifier.trimmedDescription,
                    sensitive: sensitive,
                    lazyInStruct: declaration.is(StructDeclSyntax.self) && variable.modifiers.contains { $0.name.text == "lazy" },
                    isolatedToActor: declaration.is(ActorDeclSyntax.self) && isIsolatedVariable(variable)
                )
            }
        }
    }
    
    private static func isIsolatedVariable(_ variable: VariableDeclSyntax) -> Bool {
        variable.bindingSpecifier.tokenKind == .keyword(.var)
            && !variable.modifiers.contains { $0.name.text == "nonisolated" }
    }

    private static func isMarkedSensitive(_ attributes: AttributeListSyntax) -> Bool {
        attributes.contains { element in
            switch element {
                case let .attribute(attribute):
                    attribute.attributeName.lastToken(viewMode: .sourceAccurate)?.identifier?.name == "Sensitive"
                    
                case let .ifConfigDecl(conditional):
                    conditional.clauses.contains { clause in
                        guard case let .attributes(nested) = clause.elements else { return false }
                        return isMarkedSensitive(nested)
                    }
            }
        }
    }

    private static func isStored(_ binding: PatternBindingSyntax) -> Bool {
        switch binding.accessorBlock?.accessors {
        case nil:
            return true
        case .getter:
            return false
        case let .accessors(accessors):
            return accessors.allSatisfy { ["willSet", "didSet"].contains($0.accessorSpecifier.text) }
        }
    }
}

/// `@Sensitive`: a marker read by `@Redacted`; expands to nothing.
public struct SensitiveMacro: PeerMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard declaration.is(VariableDeclSyntax.self) else {
            context.diagnose(Diagnostic(node: node, message: RedactedDiagnostic.sensitiveNotOnProperty))
            return []
        }
        return []
    }
}

enum RedactedDiagnostic: String, DiagnosticMessage {
    case unsupportedType
    case nothingSensitive
    case sensitiveNotOnProperty

    var message: String {
        switch self {
        case .unsupportedType: "@Redacted can only be applied to a struct, class or actor"
        case .nothingSensitive: "@Redacted has no @Sensitive stored property to hide"
        case .sensitiveNotOnProperty: "@Sensitive can only be applied to a stored property"
        }
    }

    var severity: DiagnosticSeverity {
        self == .nothingSensitive ? .warning : .error
    }

    var diagnosticID: MessageID {
        MessageID(domain: "SecureKeysMacros", id: rawValue)
    }
}
