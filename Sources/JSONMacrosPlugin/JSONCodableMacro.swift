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
    /// A `let` with an initial value: part of the JSON representation, so it is
    /// encoded and its member is known when decoding, but its value is skipped
    /// because the constant cannot be reassigned (as synthesized Codable does).
    var initializedConstant = false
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

public struct JSONCodableMacro: ExtensionMacro, MemberMacro {
    /// Classes get `init(_jsonReader:)` in their body: a designated initializer cannot
    /// live in an extension. Structs keep it in the extension so the memberwise
    /// initializer stays.
    public static func expansion(of node: AttributeSyntax, providingMembersOf declaration: some DeclGroupSyntax,
                                 conformingTo protocols: [TypeSyntax],
                                 in context: some MacroExpansionContext) throws -> [DeclSyntax] {
        guard let type = declaration.as(ClassDeclSyntax.self) else { return [] }
        // Diagnostics come from the extension role; stay silent here.
        guard let fields = self.fields(of: type, in: SilentContext(base: context)), unique(fields) else { return [] }
        let final = type.modifiers.contains { $0.name.tokenKind == .keyword(.final) }
        let access = accessLevel(type.modifiers)
        let header = "\(access)\(final ? "" : "required ")init(_jsonReader reader: inout JSONReader) throws"
        return ["\(raw: header) {\n\(raw: decodeBody(fields).joined(separator: "\n"))\n}"]
    }

    static func unique(_ fields: [JSONMacroField]) -> Bool { Set(fields.map(\.key)).count == fields.count }

    static func decodeBody(_ fields: [JSONMacroField]) -> [String] {
        var body = fields.enumerated().filter { !$0.element.initializedConstant }
            .map { "var _\($0.offset): \($0.element.wrapped ?? $0.element.type)? = nil" }
        body.append("var object = try reader.beginObject()")
        body.append("while let field = try reader.nextField(in: Self._jsonFields, &object) {")
        body.append("switch field {")
        for (index, field) in fields.enumerated() {
            if field.initializedConstant {
                // A known member whose value the constant cannot take: checked and skipped.
                body.append("case \(index): try reader.skipValue()")
            } else if let wrapped = field.wrapped {
                body.append("case \(index): _\(index) = try reader.decodeNil() ? nil : reader.decode((\(wrapped)).self)")
            } else {
                body.append("case \(index): _\(index) = try reader.decode((\(field.type)).self)")
            }
        }
        body.append("default: try reader.skipValue()")
        body.append("}")
        body.append("}")
        for (index, field) in fields.enumerated() where field.wrapped == nil && !field.initializedConstant {
            body.append("guard let _\(index) else { throw reader.missingField(\(index), in: Self._jsonFields) }")
        }
        for (index, field) in fields.enumerated() where !field.initializedConstant {
            body.append("self.\(field.property) = _\(index)")
        }
        return body
    }

    public static func expansion(of node: AttributeSyntax, attachedTo declaration: some DeclGroupSyntax,
                                 providingExtensionsOf type: some TypeSyntaxProtocol, conformingTo protocols: [TypeSyntax],
                                 in context: some MacroExpansionContext) throws -> [ExtensionDeclSyntax] {
        if let enumeration = declaration.as(EnumDeclSyntax.self) {
            if rawValueType(of: enumeration) != nil {
                return rawValueExtension(of: enumeration, type: type, protocols: protocols)
            }
            return caseExtension(of: enumeration, node: node, type: type, protocols: protocols, in: context)
        }
        let isClass = declaration.is(ClassDeclSyntax.self)
        guard declaration.is(StructDeclSyntax.self) || isClass else {
            context.diagnose(Diagnostic(node: node, message: JSONMacroMessage(
                message: "@JSONCodable applies to structs, classes and enums", id: "struct-only")))
            return []
        }
        let structure = declaration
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

        let access = accessLevel(structure.modifiers)
        let table = "JSONFieldTable([\(fields.map { literal($0.key) }.joined(separator: ", "))])"
        // Generic types cannot have static stored properties.
        let generic = declaration.as(StructDeclSyntax.self)?.genericParameterClause != nil
            || declaration.as(ClassDeclSyntax.self)?.genericParameterClause != nil
        var members = !generic
            ? ["static let _jsonFields = \(table)"]
            : ["static var _jsonFields: JSONFieldTable { \(table) }"]
        if decodes {
            if !isClass {
                members.append("init(_jsonReader reader: inout JSONReader) throws {\n\(decodeBody(fields).joined(separator: "\n"))\n}")
            }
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
    static func fields(of structure: some DeclGroupSyntax, in context: some MacroExpansionContext) -> [JSONMacroField]? {
        var fields: [JSONMacroField] = []
        var failed = false
        // A CodingKeys enum decides names and which properties are coded, as for synthesized Codable.
        let codingKeys = self.codingKeys(of: structure, in: context, failed: &failed)
        var unlisted: [(String, Syntax)] = []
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
                let initializedConstant = constant && binding.initializer != nil
                let annotation: TypeSyntax
                if let explicit = binding.typeAnnotation?.type {
                    annotation = explicit
                } else if let inferred = binding.initializer.flatMap({ literalType(of: $0.value) }) {
                    annotation = inferred
                } else {
                    context.diagnose(Diagnostic(node: binding, message: JSONMacroMessage(
                        message: "@JSONCodable needs an explicit type for '\(pattern.identifier.text)'", id: "type-annotation")))
                    failed = true; continue
                }
                let property = pattern.identifier.text
                let bare = property.hasPrefix("`") ? String(property.dropFirst().dropLast()) : property
                var key = bare
                if let renamed {
                    guard variable.bindings.count == 1, let name = name(in: renamed) else { failed = true; continue }
                    key = name
                }
                if let codingKeys {
                    guard let listed = codingKeys.keys[bare] else {
                        if binding.initializer == nil { unlisted.append((bare, Syntax(binding))) }
                        continue
                    }
                    if renamed != nil && listed != key {
                        context.diagnose(Diagnostic(node: renamed!, message: JSONMacroMessage(
                            message: "@JSONName(\"\(key)\") disagrees with CodingKeys, which names '\(bare)' \"\(listed)\"", id: "name-conflict")))
                        failed = true
                    }
                    key = listed
                }
                fields.append(JSONMacroField(property: property, key: key, type: annotation.trimmedDescription,
                                             wrapped: optionalWrapped(annotation), initializedConstant: initializedConstant))
            }
        }
        if let codingKeys {
            for (name, node) in unlisted {
                context.diagnose(Diagnostic(node: node, message: JSONMacroMessage(
                    message: "'\(name)' is not in CodingKeys, so it needs a default value", id: "unlisted-without-default")))
                failed = true
            }
            let coded = Set(fields.map { $0.property.hasPrefix("`") ? String($0.property.dropFirst().dropLast()) : $0.property })
            for (name, node) in codingKeys.cases where !coded.contains(name) {
                context.diagnose(Diagnostic(node: node, message: JSONMacroMessage(
                    message: "CodingKeys case '\(name)' does not match a stored property", id: "unmatched-coding-key")))
                failed = true
            }
            // Synthesized Codable writes members in CodingKeys order.
            let order = Dictionary(uniqueKeysWithValues: codingKeys.cases.enumerated().map { ($0.element.0, $0.offset) })
            fields.sort { (order[bare($0.property)] ?? 0) < (order[bare($1.property)] ?? 0) }
        }
        return failed ? nil : fields
    }

    static func bare(_ property: String) -> String {
        property.hasPrefix("`") ? String(property.dropFirst().dropLast()) : property
    }

    /// The cases of a nested `CodingKeys` enum, in order, with their JSON names; nil without one.
    static func codingKeys(of structure: some DeclGroupSyntax, in context: some MacroExpansionContext,
                           failed: inout Bool) -> (cases: [(String, Syntax)], keys: [String: String])? {
        guard let enumeration = structure.memberBlock.members.lazy.compactMap({ $0.decl.as(EnumDeclSyntax.self) })
            .first(where: { $0.name.text == "CodingKeys" }) else { return nil }
        var cases: [(String, Syntax)] = []
        var keys: [String: String] = [:]
        for member in enumeration.memberBlock.members {
            guard let declaration = member.decl.as(EnumCaseDeclSyntax.self) else { continue }
            for element in declaration.elements {
                let name = bare(element.name.text)
                var key = name
                if let raw = element.rawValue {
                    guard let literal = raw.value.as(StringLiteralExprSyntax.self), let text = literal.representedLiteralValue else {
                        context.diagnose(Diagnostic(node: raw, message: JSONMacroMessage(
                            message: "@JSONCodable reads CodingKeys raw values only as string literals", id: "coding-key-literal")))
                        failed = true; continue
                    }
                    key = text
                }
                cases.append((name, Syntax(element)))
                keys[name] = key
            }
        }
        return (cases, keys)
    }

    static func accessLevel(_ modifiers: DeclModifierListSyntax) -> String {
        modifiers.contains { $0.name.tokenKind == .keyword(.public) || $0.name.tokenKind == .keyword(.open) } ? "public "
            : modifiers.contains { $0.name.tokenKind == .keyword(.package) } ? "package " : ""
    }

    static let rawValueTypes: Set<String> = ["String", "Int", "Int8", "Int16", "Int32", "Int64", "UInt", "UInt8",
                                             "UInt16", "UInt32", "UInt64", "Double", "Float", "Bool"]

    /// The raw value type of an enum, when it is one Codable codes as a single value.
    static func rawValueType(of enumeration: EnumDeclSyntax) -> String? {
        guard let first = enumeration.inheritanceClause?.inheritedTypes.first?.type.trimmedDescription else { return nil }
        let name = first.hasPrefix("Swift.") ? String(first.dropFirst(6)) : first
        return rawValueTypes.contains(name) ? name : nil
    }

    /// One enum case and its associated values.
    struct EnumCase {
        var name: String
        var key: String
        /// Label (nil when unlabeled), JSON name, type, wrapped type of an optional.
        var values: [(label: String?, key: String, type: String, wrapped: String?)]
    }

    /// Conformances for an enum without raw values, in synthesized Codable's shape
    /// (SE-0295): `{"case":{"label":value,"_1":value}}`, `{"case":{}}` without values.
    static func caseExtension(of enumeration: EnumDeclSyntax, node: AttributeSyntax, type: some TypeSyntaxProtocol,
                              protocols: [TypeSyntax], in context: some MacroExpansionContext) -> [ExtensionDeclSyntax] {
        let names = protocols.map { $0.trimmedDescription }
        let decodes = names.contains { $0.hasSuffix("JSONDecodable") }
        let encodes = names.contains { $0.hasSuffix("JSONEncodable") }
        guard decodes || encodes else { return [] }
        if enumeration.memberBlock.members.contains(where: { $0.decl.as(EnumDeclSyntax.self)?.name.text.hasSuffix("CodingKeys") == true }) {
            context.diagnose(Diagnostic(node: node, message: JSONMacroMessage(
                message: "@JSONCodable does not read CodingKeys of enums yet", id: "enum-coding-keys")))
            return []
        }
        var cases: [EnumCase] = []
        for member in enumeration.memberBlock.members {
            guard let declaration = member.decl.as(EnumCaseDeclSyntax.self) else { continue }
            for element in declaration.elements {
                var values: [(label: String?, key: String, type: String, wrapped: String?)] = []
                for (index, parameter) in (element.parameterClause?.parameters ?? []).enumerated() {
                    let first = parameter.firstName.map { bare($0.text) }
                    let label = first == "_" ? nil : first
                    values.append((label, label ?? "_\(index)", parameter.type.trimmedDescription, optionalWrapped(parameter.type)))
                }
                let name = element.name.text
                cases.append(EnumCase(name: name, key: bare(name), values: values))
            }
        }
        guard !cases.isEmpty else {
            context.diagnose(Diagnostic(node: node, message: JSONMacroMessage(
                message: "@JSONCodable needs at least one enum case", id: "enum-empty")))
            return []
        }
        let access = accessLevel(enumeration.modifiers)
        let generic = enumeration.genericParameterClause != nil
        func table(_ name: String, _ keys: [String]) -> String {
            let value = "JSONFieldTable([\(keys.map(literal).joined(separator: ", "))])"
            return generic ? "static var \(name): JSONFieldTable { \(value) }" : "static let \(name) = \(value)"
        }
        var members = [table("_jsonFields", cases.map(\.key))]
        // Field tables of the cases' associated values, by case index.
        let payloads = "[" + cases.map { "JSONFieldTable([\($0.values.map(\.key).map(literal).joined(separator: ", "))])" }.joined(separator: ", ") + "]"
        members.append(generic ? "static var _jsonCaseFields: [JSONFieldTable] { \(payloads) }" : "static let _jsonCaseFields = \(payloads)")
        let mismatch = "DecodingError.typeMismatch(Self.self, DecodingError.Context(codingPath: path, debugDescription: \"Invalid number of keys found, expected one.\"))"
        if decodes {
            var body = ["let path = reader.codingPath", "var result: Self? = nil", "var object = try reader.beginObject()",
                        "while let field = try reader.nextField(in: Self._jsonFields, &object) {",
                        "if field >= 0 && result != nil { throw \(mismatch) }", "switch field {"]
            for (index, item) in cases.enumerated() {
                body.append("case \(index):")
                body += item.values.enumerated().map { "var _\($0.offset): \($0.element.wrapped ?? $0.element.type)? = nil" }
                body.append("var payload = try reader.beginObject()")
                body.append("while let value = try reader.nextField(in: Self._jsonCaseFields[\(index)], &payload) {")
                body.append("switch value {")
                for (position, value) in item.values.enumerated() {
                    if let wrapped = value.wrapped {
                        body.append("case \(position): _\(position) = try reader.decodeNil() ? nil : reader.decode((\(wrapped)).self)")
                    } else {
                        body.append("case \(position): _\(position) = try reader.decode((\(value.type)).self)")
                    }
                }
                body.append("default: try reader.skipValue()")
                body.append("}")
                body.append("}")
                for (position, value) in item.values.enumerated() where value.wrapped == nil {
                    body.append("guard let _\(position) else { throw reader.missingField(\(position), in: Self._jsonCaseFields[\(index)]) }")
                }
                if item.values.isEmpty {
                    body.append("result = .\(item.name)")
                } else {
                    let arguments = item.values.enumerated().map { ($0.element.label.map { "\($0): " } ?? "") + "_\($0.offset)" }
                    body.append("result = .\(item.name)(\(arguments.joined(separator: ", ")))")
                }
            }
            body.append("default: try reader.skipValue()")
            body.append("}")
            body.append("}")
            body.append("guard let result else { throw \(mismatch) }")
            body.append("return result")
            members.append("\(access)static func decode(from reader: inout JSONReader) throws -> Self {\n\(body.joined(separator: "\n"))\n}")
        }
        if encodes {
            var body = ["try emitter.beginObject()", "switch self {"]
            for (index, item) in cases.enumerated() {
                let bindings = item.values.indices.map { "let _\($0)" }.joined(separator: ", ")
                body.append(item.values.isEmpty ? "case .\(item.name):" : "case .\(item.name)(\(bindings)):")
                body.append("try emitter.writeKey(\(index), in: Self._jsonFields)")
                body.append("try emitter.beginObject()")
                for (position, value) in item.values.enumerated() {
                    if value.wrapped != nil {
                        body.append("if let value = _\(position) { try emitter.writeKey(\(position), in: Self._jsonCaseFields[\(index)]); try emitter.encode(value) }")
                    } else {
                        body.append("try emitter.writeKey(\(position), in: Self._jsonCaseFields[\(index)]); try emitter.encode(_\(position))")
                    }
                }
                body.append("try emitter.endObject()")
            }
            body.append("}")
            body.append("try emitter.endObject()")
            members.append("\(access)func encode(to emitter: inout JSONEmitter) throws {\n\(body.joined(separator: "\n"))\n}")
        }
        let conformances = names.filter { $0.hasSuffix("JSONDecodable") || $0.hasSuffix("JSONEncodable") }.joined(separator: ", ")
        let source: DeclSyntax = "extension \(type.trimmed): \(raw: conformances) {\n\(raw: members.joined(separator: "\n"))\n}"
        guard let result = source.as(ExtensionDeclSyntax.self) else { return [] }
        return [result]
    }

    /// Conformances for a raw-value enum: the raw value as one JSON scalar, as synthesized Codable does.
    static func rawValueExtension(of enumeration: EnumDeclSyntax, type: some TypeSyntaxProtocol,
                                  protocols: [TypeSyntax]) -> [ExtensionDeclSyntax] {
        let names = protocols.map { $0.trimmedDescription }
        let decodes = names.contains { $0.hasSuffix("JSONDecodable") }
        let encodes = names.contains { $0.hasSuffix("JSONEncodable") }
        guard decodes || encodes, let raw = rawValueType(of: enumeration) else { return [] }
        let access = accessLevel(enumeration.modifiers)
        var members: [String] = []
        if decodes {
            members.append("""
            \(access)static func decode(from reader: inout JSONReader) throws -> Self {
            let raw = try reader.decode(\(raw).self)
            guard let value = Self(rawValue: raw) else {
            throw reader.dataCorrupted("Cannot initialize \\(Self.self) from invalid \(raw) value \\(raw)")
            }
            return value
            }
            """)
        }
        if encodes {
            members.append("\(access)func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self.rawValue) }")
        }
        let conformances = names.filter { $0.hasSuffix("JSONDecodable") || $0.hasSuffix("JSONEncodable") }.joined(separator: ", ")
        let source: DeclSyntax = "extension \(type.trimmed): \(raw: conformances) {\n\(raw: members.joined(separator: "\n"))\n}"
        guard let result = source.as(ExtensionDeclSyntax.self) else { return [] }
        return [result]
    }

    /// The type Swift infers for a plain scalar literal initializer; nil for anything else.
    static func literalType(of expression: ExprSyntax) -> TypeSyntax? {
        var expression = expression
        if let prefix = expression.as(PrefixOperatorExprSyntax.self), prefix.operator.text == "-" { expression = prefix.expression }
        if expression.is(StringLiteralExprSyntax.self) { return "String" }
        if expression.is(IntegerLiteralExprSyntax.self) { return "Int" }
        if expression.is(FloatLiteralExprSyntax.self) { return "Double" }
        if expression.is(BooleanLiteralExprSyntax.self) { return "Bool" }
        return nil
    }

    static func optionalWrapped(_ type: TypeSyntax) -> String? {
        if let member = type.as(MemberTypeSyntax.self), member.baseType.trimmedDescription == "Swift",
           member.name.text == "Optional", let arguments = member.genericArgumentClause?.arguments, arguments.count == 1 {
            return arguments.first!.argument.trimmedDescription
        }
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


/// Drops diagnostics, so that two macro roles reading the same declaration report each problem once.
final class SilentContext<Base: MacroExpansionContext>: MacroExpansionContext {
    init(base: Base) { self.base = base }
    let base: Base
    var lexicalContext: [Syntax] { base.lexicalContext }
    func makeUniqueName(_ name: String) -> TokenSyntax { base.makeUniqueName(name) }
    func diagnose(_ diagnostic: Diagnostic) {}
    func location(of node: some SyntaxProtocol, at position: PositionInSyntaxNode,
                  filePathMode: SourceLocationFilePathMode) -> AbstractSourceLocation? {
        base.location(of: node, at: position, filePathMode: filePathMode)
    }
}
