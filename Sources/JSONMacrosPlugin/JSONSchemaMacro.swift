// SPDX-License-Identifier: Apache-2.0
import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxMacros

/// `@JSONConstraint(...)`: checked for its place here, read by `@JSONSchema`.
public struct JSONConstraintMacro: PeerMacro {
    public static func expansion(of node: AttributeSyntax, providingPeersOf declaration: some DeclSyntaxProtocol,
                                 in context: some MacroExpansionContext) throws -> [DeclSyntax] {
        if declaration.as(VariableDeclSyntax.self) == nil {
            context.diagnose(Diagnostic(node: node, message: JSONMacroMessage(message: "@JSONConstraint applies to stored properties", id: "constraint-target")))
        }
        return []
    }
}

/// `@JSONSchema`: reads names and types as `@JSONCodable` does and describes them.
///
/// The schema is a member of the type's body, so property types are spelled as written.
public struct JSONSchemaMacro: MemberMacro, ExtensionMacro {
    public static func expansion(of node: AttributeSyntax, attachedTo declaration: some DeclGroupSyntax,
                                 providingExtensionsOf type: some TypeSyntaxProtocol, conformingTo protocols: [TypeSyntax],
                                 in context: some MacroExpansionContext) throws -> [ExtensionDeclSyntax] {
        // The member role reports the problems; without its member there is no conformance.
        guard !protocols.isEmpty, body(of: declaration, node: node, in: SilentContext(base: context)) != nil else { return [] }
        return JSONCodableMacro.extensionDecl(of: type, conformances: protocols.map(\.trimmedDescription), isolation: nil, members: [])
    }

    public static func expansion(of node: AttributeSyntax, providingMembersOf declaration: some DeclGroupSyntax,
                                 conformingTo protocols: [TypeSyntax],
                                 in context: some MacroExpansionContext) throws -> [DeclSyntax] {
        guard let body = body(of: declaration, node: node, in: SchemaContext(base: context)) else { return [] }
        let access = JSONCodableMacro.accessLevel(declaration.modifiers)
        return ["""
            \(raw: access)nonisolated static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
            definitions.define(Self.self) { definitions in
            \(raw: body)
            }
            }
            """]
    }

    /// The expression that makes the schema; nil after a diagnosed error.
    private static func body(of declaration: some DeclGroupSyntax, node: AttributeSyntax, in context: some MacroExpansionContext) -> String? {
        let description = documentation(of: declaration, before: declaration.introducer).map { ", description: \(JSONCodableMacro.literal($0))" } ?? ""
        if let enumeration = declaration.as(EnumDeclSyntax.self) {
            if let type = JSONCodableMacro.rawValueType(of: enumeration) {
                guard let values = rawValues(of: enumeration, node: node, isString: type == "String", in: context) else { return nil }
                return "_JSONSchemaMacroSupport.values([\(values.joined(separator: ", "))] as [Swift.\(type)]\(description))"
            }
            guard let cases = JSONCodableMacro.cases(of: enumeration, node: node, in: context) else { return nil }
            var comments: [String: String] = [:]
            for item in enumeration.memberBlock.members.compactMap({ $0.decl.as(EnumCaseDeclSyntax.self) }) {
                guard let text = documentation(of: item, before: item.caseKeyword) else { continue }
                for element in item.elements { comments[element.name.text] = text }
            }
            let entries = cases.filter(\.coded).map { item in
                let members = item.codedValues.map { member($0.value.key, type: $0.value.type, wrapped: $0.value.wrapped) }
                let comment = comments[item.name].map { ", description: \(JSONCodableMacro.literal($0))" } ?? ""
                return "(\(JSONCodableMacro.literal(item.key)), \(structure(members, comment)))"
            }
            return "_JSONSchemaMacroSupport.cases([\(entries.joined(separator: ", "))]\(description))"
        }
        guard declaration.is(StructDeclSyntax.self) else {
            context.diagnose(Diagnostic(node: node, message: JSONMacroMessage(message: "@JSONSchema applies to structs and enums", id: "schema-target")))
            return nil
        }
        guard let fields = JSONCodableMacro.fields(of: declaration, in: context) else { return nil }
        var seen = Set<String>()
        for field in fields where !seen.insert(field.key).inserted {
            context.diagnose(Diagnostic(node: node, message: JSONMacroMessage(message: "Two properties use the JSON name \"\(field.key)\"", id: "duplicate-name")))
            return nil
        }
        var variables: [String: VariableDeclSyntax] = [:]
        for variable in declaration.memberBlock.members.compactMap({ $0.decl.as(VariableDeclSyntax.self) }) {
            for binding in variable.bindings {
                if let name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text { variables[name] = variable }
            }
        }
        let members = fields.map { field in
            let variable = variables[field.property]
            var extra = variable.flatMap { documentation(of: $0, before: $0.bindingSpecifier) }.map { ", description: \(JSONCodableMacro.literal($0))" } ?? ""
            let constraints = variable.map { constraints(of: $0) } ?? []
            if !constraints.isEmpty { extra += ", constraints: [\(constraints.joined(separator: ", "))]" }
            // A constant with an initial value is written, but decoding does not need it.
            return member(field.key, type: field.type, wrapped: field.wrapped, isRequired: !field.initializedConstant, extra)
        }
        return structure(members, description)
    }

    private static func structure(_ members: [String], _ description: String) -> String {
        "_JSONSchemaMacroSupport.structure([\(members.map { "\n\($0)" }.joined(separator: ","))]\(description), in: definitions)"
    }
    private static func member(_ key: String, type: String, wrapped: String?, isRequired: Bool = true, _ extra: String = "") -> String {
        "_JSONSchemaMacroSupport.Member(\(JSONCodableMacro.literal(key)), definitions.schema(for: (\(wrapped ?? type)).self), isRequired: \(isRequired && wrapped == nil)\(extra))"
    }
    private static func constraints(of variable: VariableDeclSyntax) -> [String] {
        variable.attributes.compactMap { $0.as(AttributeSyntax.self) }.filter { $0.attributeName.trimmedDescription == "JSONConstraint" }.flatMap { attribute in
            guard case .argumentList(let arguments) = attribute.arguments else { return [String]() }
            return arguments.map { $0.expression.trimmedDescription }
        }
    }

    /// The raw values as Swift expressions, with the implicit ones spelled out.
    private static func rawValues(of enumeration: EnumDeclSyntax, node: AttributeSyntax, isString: Bool, in context: some MacroExpansionContext) -> [String]? {
        var values: [String] = [], base: String?, steps = 0
        for element in JSONCodableMacro.enumCaseElements(of: enumeration) {
            if let value = element.rawValue?.value.trimmedDescription {
                values.append(value); base = value; steps = 0
            } else if isString {
                values.append(JSONCodableMacro.literal(JSONCodableMacro.bare(element.name.text)))
            } else {
                // The first case counts from zero, every other one from the case before it.
                values.append(base.map { "\($0) + \(steps + 1)" } ?? "\(steps)"); steps += 1
            }
        }
        guard !values.isEmpty else {
            context.diagnose(Diagnostic(node: node, message: JSONMacroMessage(message: "@JSONSchema needs at least one enum case", id: "enum-empty")))
            return nil
        }
        return values
    }

    // MARK: Doc comments

    /// The doc comment of a declaration as text; nil without one.
    ///
    /// It can stand before the attributes or after them. As for the compiler, a comment
    /// next to the declaration's first line counts and ordinary comments do not.
    private static func documentation(of declaration: some SyntaxProtocol, before introducer: TokenSyntax) -> String? {
        var lines: [String] = []
        for token in declaration.tokens(viewMode: .sourceAccurate) {
            for piece in token.leadingTrivia {
                switch piece {
                case .docLineComment(let text): lines.append(String(text.dropFirst(text.hasPrefix("/// ") ? 4 : 3)))
                case .docBlockComment(let text): lines += blockLines(text)
                default: break
                }
            }
            if token == introducer { break }
        }
        let text = paragraphs(lines)
        return text.isEmpty ? nil : text
    }
    private static func blockLines(_ text: String) -> [String] {
        text.dropFirst(3).dropLast(2).split(separator: "\n", omittingEmptySubsequences: false).map { line in
            let line = line.drop { $0 == " " || $0 == "\t" }
            return String(line.hasPrefix("* ") ? line.dropFirst(2) : line == "*" ? "" : line)
        }
    }
    /// Joins the lines of a paragraph. Lists, headings, tables and code keep their lines.
    private static func paragraphs(_ lines: [String]) -> String {
        var result = "", isCode = false, joins = false
        for line in lines {
            let text = line.drop { $0 == " " || $0 == "\t" }
            let isFence = text.hasPrefix("```")
            let startsLine = isCode || isFence || text.first.map { "-*+#>|".contains($0) } ?? true || text.prefix { $0.isNumber }.count > 0 && text.drop { $0.isNumber }.hasPrefix(". ")
            if !result.isEmpty { result += joins && !startsLine ? " " : "\n" }
            result += isCode || isFence ? line : String(text)
            if isFence { isCode.toggle() }
            joins = !isCode && !isFence && !text.isEmpty && text.first != "#" && text.first != "|"
        }
        while result.last?.isWhitespace == true { result.removeLast() }
        return String(result.drop { $0.isWhitespace })
    }
}

/// Problems that the shared reading of a type finds are reported in the name of `@JSONSchema`.
private final class SchemaContext<Base: MacroExpansionContext>: MacroExpansionContext {
    private struct Renamed: DiagnosticMessage {
        let base: any DiagnosticMessage
        var message: String { base.message.split(separator: "@JSONCodable", omittingEmptySubsequences: false).joined(separator: "@JSONSchema") }
        var diagnosticID: MessageID { base.diagnosticID }
        var severity: DiagnosticSeverity { base.severity }
    }
    init(base: Base) { self.base = base }
    let base: Base
    var lexicalContext: [Syntax] { base.lexicalContext }
    func makeUniqueName(_ name: String) -> TokenSyntax { base.makeUniqueName(name) }
    func diagnose(_ diagnostic: Diagnostic) {
        base.diagnose(Diagnostic(node: diagnostic.node, position: diagnostic.position, message: Renamed(base: diagnostic.diagMessage)))
    }
    func location(of node: some SyntaxProtocol, at position: PositionInSyntaxNode,
                  filePathMode: SourceLocationFilePathMode) -> AbstractSourceLocation? {
        base.location(of: node, at: position, filePathMode: filePathMode)
    }
}
