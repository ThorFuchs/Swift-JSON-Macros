// SPDX-License-Identifier: Apache-2.0
import SwiftCompilerPlugin
import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxMacros

@main
struct JSONMacrosPlugin: CompilerPlugin {
    let providingMacros: [any Macro.Type] = [JSONCodableMacro.self, JSONNameMacro.self]
}

struct JSONMacroMessage: DiagnosticMessage {
    let message: String
    let id: String
    var severity: DiagnosticSeverity { .error }
    var diagnosticID: MessageID { MessageID(domain: "JSONMacros", id: id) }
}

/// One coded stored property.
struct JSONMacroField {
    var property: String
    var key: String
    var type: String
    /// The wrapped type of an optional property; nil for a required one.
    var wrapped: String?
}

/// `@JSONName("...")`: validated here, read by `@JSONCodable`.
public struct JSONNameMacro: PeerMacro {
    public static func expansion(of node: AttributeSyntax, providingPeersOf declaration: some DeclSyntaxProtocol,
                                 in context: some MacroExpansionContext) throws -> [DeclSyntax] {
        if declaration.as(VariableDeclSyntax.self) == nil {
            context.diagnose(Diagnostic(node: node, message: JSONMacroMessage(message: "@JSONName applies to stored properties", id: "name-target")))
        } else if JSONCodableMacro.name(in: node) == nil {
            context.diagnose(Diagnostic(node: node, message: JSONMacroMessage(message: "@JSONName needs a string literal without interpolation", id: "name-literal")))
        }
        return []
    }
}

public struct JSONCodableMacro: ExtensionMacro {
    public static func expansion(of node: AttributeSyntax, attachedTo declaration: some DeclGroupSyntax,
                                 providingExtensionsOf type: some TypeSyntaxProtocol, conformingTo protocols: [TypeSyntax],
                                 in context: some MacroExpansionContext) throws -> [ExtensionDeclSyntax] {
        guard let structure = declaration.as(StructDeclSyntax.self) else {
            context.diagnose(Diagnostic(node: node, message: JSONMacroMessage(message: "@JSONCodable applies to structs", id: "struct-only")))
            return []
        }
        guard let fields = self.fields(of: structure, in: context) else { return [] }
        var seen = Set<String>()
        for field in fields where !seen.insert(field.key).inserted {
            context.diagnose(Diagnostic(node: node, message: JSONMacroMessage(message: "Two properties use the JSON name \"\(field.key)\"", id: "duplicate-name")))
            return []
        }
        let names = protocols.map { $0.trimmedDescription }
        let decodes = names.contains { $0.hasSuffix("JSONDecodable") }
        let encodes = names.contains { $0.hasSuffix("JSONEncodable") }
        guard decodes || encodes else { return [] }

        let access = structure.modifiers.contains { $0.name.tokenKind == .keyword(.public) || $0.name.tokenKind == .keyword(.open) } ? "public "
            : structure.modifiers.contains { $0.name.tokenKind == .keyword(.package) } ? "package " : ""
        let table = "JSONFieldTable([\(fields.map { literal($0.key) }.joined(separator: ", "))])"
        // Generic types cannot have static stored properties.
        var members = structure.genericParameterClause == nil
            ? ["static let _jsonFields = \(table)"]
            : ["static var _jsonFields: JSONFieldTable { \(table) }"]
        if decodes {
            var body = fields.enumerated().map { "var _\($0.offset): \($0.element.wrapped ?? $0.element.type)? = nil" }
            body.append("var object = try reader.beginObject()")
            body.append("while let field = try reader.nextField(in: Self._jsonFields, &object) {")
            body.append("switch field {")
            for (index, field) in fields.enumerated() {
                if let wrapped = field.wrapped {
                    body.append("case \(index): _\(index) = try reader.decodeNil() ? nil : reader.decode((\(wrapped)).self)")
                } else {
                    body.append("case \(index): _\(index) = try reader.decode((\(field.type)).self)")
                }
            }
            body.append("default: try reader.skipValue()")
            body.append("}")
            body.append("}")
            for (index, field) in fields.enumerated() where field.wrapped == nil {
                body.append("guard let _\(index) else { throw reader.missingField(\(index), in: Self._jsonFields) }")
            }
            for (index, field) in fields.enumerated() { body.append("self.\(field.property) = _\(index)") }
            members.append("init(_jsonReader reader: inout JSONReader) throws {\n\(body.joined(separator: "\n"))\n}")
            members.append("\(access)static func decode(from reader: inout JSONReader) throws -> Self { try Self(_jsonReader: &reader) }")
        }
        if encodes {
            var body = ["try emitter.beginObject()"]
            for (index, field) in fields.enumerated() {
                if field.wrapped != nil {
                    body.append("if let value = self.\(field.property) { try emitter.writeKey(\(index), in: Self._jsonFields); try emitter.encode(value) }")
                } else {
                    body.append("try emitter.writeKey(\(index), in: Self._jsonFields); try emitter.encode(self.\(field.property))")
                }
            }
            body.append("try emitter.endObject()")
            members.append("\(access)func encode(to emitter: inout JSONEmitter) throws {\n\(body.joined(separator: "\n"))\n}")
        }
        let conformances = names.filter { $0.hasSuffix("JSONDecodable") || $0.hasSuffix("JSONEncodable") }.joined(separator: ", ")
        let source: DeclSyntax = "extension \(type.trimmed): \(raw: conformances) {\n\(raw: members.joined(separator: "\n"))\n}"
        guard let result = source.as(ExtensionDeclSyntax.self) else { return [] }
        return [result]
    }

    /// The coded stored properties in declaration order; nil after a diagnosed error.
    static func fields(of structure: StructDeclSyntax, in context: some MacroExpansionContext) -> [JSONMacroField]? {
        var fields: [JSONMacroField] = []
        var failed = false
        for member in structure.memberBlock.members {
            guard let variable = member.decl.as(VariableDeclSyntax.self) else { continue }
            if variable.modifiers.contains(where: { [.keyword(.static), .keyword(.class), .keyword(.lazy)].contains($0.name.tokenKind) }) { continue }
            let constant = variable.bindingSpecifier.tokenKind == .keyword(.let)
            let renamed = variable.attributes.compactMap { $0.as(AttributeSyntax.self) }
                .first { $0.attributeName.trimmedDescription == "JSONName" }
            for binding in variable.bindings {
                guard let pattern = binding.pattern.as(IdentifierPatternSyntax.self) else { continue }
                if let accessors = binding.accessorBlock {
                    // Observers keep a property stored; any other accessor makes it computed.
                    if case .accessors(let list) = accessors.accessors,
                       list.allSatisfy({ [.keyword(.willSet), .keyword(.didSet)].contains($0.accessorSpecifier.tokenKind) }) {} else { continue }
                }
                if constant && binding.initializer != nil { continue }
                guard let annotation = binding.typeAnnotation?.type else {
                    context.diagnose(Diagnostic(node: binding, message: JSONMacroMessage(
                        message: "@JSONCodable needs an explicit type for '\(pattern.identifier.text)'", id: "type-annotation")))
                    failed = true; continue
                }
                let property = pattern.identifier.text
                var key = property.hasPrefix("`") ? String(property.dropFirst().dropLast()) : property
                if let renamed {
                    guard variable.bindings.count == 1, let name = name(in: renamed) else { failed = true; continue }
                    key = name
                }
                fields.append(JSONMacroField(property: property, key: key, type: annotation.trimmedDescription, wrapped: optionalWrapped(annotation)))
            }
        }
        return failed ? nil : fields
    }

    static func optionalWrapped(_ type: TypeSyntax) -> String? {
        if let optional = type.as(OptionalTypeSyntax.self) { return optional.wrappedType.trimmedDescription }
        if let optional = type.as(ImplicitlyUnwrappedOptionalTypeSyntax.self) { return optional.wrappedType.trimmedDescription }
        if let identifier = type.as(IdentifierTypeSyntax.self), identifier.name.text == "Optional",
           let argument = identifier.genericArgumentClause?.arguments.first, identifier.genericArgumentClause?.arguments.count == 1 {
            return argument.argument.trimmedDescription
        }
        return nil
    }

    /// The string literal of `@JSONName("...")`.
    static func name(in attribute: AttributeSyntax) -> String? {
        guard case .argumentList(let arguments) = attribute.arguments, arguments.count == 1,
              let literal = arguments.first?.expression.as(StringLiteralExprSyntax.self) else { return nil }
        return literal.representedLiteralValue
    }

    /// A Swift string literal for `text`.
    static func literal(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default:
                if scalar.value < 32 || scalar.value == 127 { result += "\\u{\(String(scalar.value, radix: 16))}" }
                else { result.unicodeScalars.append(scalar) }
            }
        }
        return result + "\""
    }
}
