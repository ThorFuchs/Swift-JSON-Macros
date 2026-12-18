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
    ///
    /// A final class without a coded superclass reads its members directly. Any other
    /// class can be subclassed, or is a subclass, so its members are coded flat with
    /// those of its superclasses, superclass members first: a nested `_JSONSlots`
    /// struct holds the members read so far (its `_super` holds the superclass's),
    /// `init(_jsonSlots:reader:)` sets the properties and passes `_super` up the chain,
    /// and `_jsonEncodeMembers(to:)` writes the members, overridden in each subclass.
    public static func expansion(of node: AttributeSyntax, providingMembersOf declaration: some DeclGroupSyntax,
                                 conformingTo protocols: [TypeSyntax],
                                 in context: some MacroExpansionContext) throws -> [DeclSyntax] {
        guard let type = declaration.as(ClassDeclSyntax.self) else { return [] }
        // Diagnostics come from the extension role; stay silent here.
        guard let fields = self.fields(of: type, in: SilentContext(base: context)), unique(fields) else { return [] }
        let final = type.modifiers.contains { $0.name.tokenKind == .keyword(.final) }
        let access = accessLevel(type.modifiers)
        let superclass = self.superclass(of: type, conformingTo: protocols)
        if final && superclass == nil {
            let header = "\(access)init(_jsonReader reader: inout JSONReader) throws"
            return ["\(raw: header) {\n\(raw: decodeBody(fields).joined(separator: "\n"))\n}"]
        }
        let generic = type.genericParameterClause != nil
        let open = type.modifiers.contains { $0.name.tokenKind == .keyword(.open) }

        // The slots: this class's members after its superclasses' in one field table.
        let own = "[\(fields.map { literal($0.key) }.joined(separator: ", "))]"
        let names = superclass.map { "\($0)._JSONSlots.names + \(own)" } ?? own
        let offset = superclass.map { "\($0)._JSONSlots.names.count" } ?? "0"
        var slots = generic
            ? ["\(access)static var names: [String] { \(names) }",
               "\(access)static var offset: Int { \(offset) }",
               "\(access)static var fields: JSONFieldTable { JSONFieldTable(names) }"]
            : ["\(access)static let names: [String] = \(names)",
               "\(access)static let offset = \(offset)",
               "\(access)static let fields = JSONFieldTable(names)"]
        if let superclass { slots.append("\(access)var _super = \(superclass)._JSONSlots()") }
        for (index, field) in fields.enumerated() where !field.initializedConstant {
            slots.append("\(access)var _\(index): \(field.wrapped ?? field.type)? = nil")
        }
        slots.append("\(access)init() {}")
        var read = ["\(access)mutating func read(_ field: Int, from reader: inout JSONReader) throws {"]
        if superclass != nil {
            read.append("if field < Self.offset { try _super.read(field, from: &reader); return }")
        }
        read.append("switch field &- Self.offset {")
        for (index, field) in fields.enumerated() {
            if field.initializedConstant {
                read.append("case \(index): try reader.skipValue()")
            } else if let wrapped = field.wrapped {
                read.append("case \(index): _\(index) = try reader.decodeNil() ? nil : reader.decode((\(wrapped)).self)")
            } else {
                read.append("case \(index): _\(index) = try reader.decode((\(field.type)).self)")
            }
        }
        read += ["default: try reader.skipValue()", "}", "}"]
        slots.append(read.joined(separator: "\n"))
        var members: [DeclSyntax] = ["\(raw: access)struct _JSONSlots {\n\(raw: slots.joined(separator: "\n"))\n}"]

        let required = !final || superclass != nil ? "required " : ""
        members.append("""
            \(raw: access)\(raw: required)convenience init(_jsonReader reader: inout JSONReader) throws {
            var slots = _JSONSlots()
            var object = try reader.beginObject()
            while let field = try reader.nextField(in: _JSONSlots.fields, &object) { try slots.read(field, from: &reader) }
            try self.init(_jsonSlots: slots, reader: &reader)
            }
            """)
        var assign: [String] = []
        for (index, field) in fields.enumerated() where !field.initializedConstant {
            if field.wrapped == nil {
                assign.append("guard let _\(index) = slots._\(index) else { throw reader.missingField(_JSONSlots.offset &+ \(index), in: _JSONSlots.fields) }")
                assign.append("self.\(field.property) = _\(index)")
            } else {
                assign.append("self.\(field.property) = slots._\(index)")
            }
        }
        if superclass != nil { assign.append("try super.init(_jsonSlots: slots._super, reader: &reader)") }
        members.append("\(raw: access)init(_jsonSlots slots: _JSONSlots, reader: inout JSONReader) throws {\n\(raw: assign.joined(separator: "\n"))\n}")

        var encode = superclass != nil ? ["try super._jsonEncodeMembers(to: &emitter)"] : []
        for (index, field) in fields.enumerated() {
            let key = "try emitter.writeKey(_JSONSlots.offset &+ \(index), in: _JSONSlots.fields)"
            if field.wrapped != nil {
                encode.append("if let value = self.\(field.property) { \(key); try emitter.encode(value) }")
            } else {
                encode.append("\(key); try emitter.encode(self.\(field.property))")
            }
        }
        let modifiers = (open ? "open " : access) + (superclass != nil ? "override " : "")
        members.append("\(raw: modifiers)func _jsonEncodeMembers(to emitter: inout JSONEmitter) throws {\n\(raw: encode.joined(separator: "\n"))\n}")
        return members
    }

    /// The superclass whose members a class codes first: its first inherited type when
    /// the class already conforms to the coding protocols, which only a superclass can
    /// give it. Classes with another superclass are coded on their own.
    static func superclass(of type: ClassDeclSyntax, conformingTo protocols: [TypeSyntax]) -> String? {
        guard protocols.isEmpty, let first = type.inheritanceClause?.inheritedTypes.first else { return nil }
        return first.type.trimmedDescription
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
        // Classes that can be subclassed code their members through `_JSONSlots`.
        let slotted = declaration.as(ClassDeclSyntax.self).map {
            !$0.modifiers.contains { $0.name.tokenKind == .keyword(.final) }
        } ?? false
        let decodes = names.contains { $0.hasSuffix("JSONDecodable") }
        let encodes = names.contains { $0.hasSuffix("JSONEncodable") }
        guard decodes || encodes else { return [] }

        let access = accessLevel(structure.modifiers)
        let table = "JSONFieldTable([\(fields.map { literal($0.key) }.joined(separator: ", "))])"
        // Generic types cannot have static stored properties.
        let generic = declaration.as(StructDeclSyntax.self)?.genericParameterClause != nil
            || declaration.as(ClassDeclSyntax.self)?.genericParameterClause != nil
        var members = slotted ? []
            : !generic ? ["static let _jsonFields = \(table)"]
            : ["static var _jsonFields: JSONFieldTable { \(table) }"]
        if decodes {
            if !isClass {
                members.append("init(_jsonReader reader: inout JSONReader) throws {\n\(decodeBody(fields).joined(separator: "\n"))\n}")
            }
            members.append("\(access)static func decode(from reader: inout JSONReader) throws -> Self { try Self(_jsonReader: &reader) }")
        }
        if encodes && slotted {
            members.append("\(access)func encode(to emitter: inout JSONEmitter) throws {\ntry emitter.beginObject()\ntry _jsonEncodeMembers(to: &emitter)\ntry emitter.endObject()\n}")
        } else if encodes {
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

    struct EnumValue {
        /// The argument label, nil when unlabeled.
        var label: String?
        /// The JSON name: the label or `_N`, renamed by `<Case>CodingKeys`.
        var key: String
        var type: String
        var wrapped: String?
        /// False when `<Case>CodingKeys` leaves the value out: it keeps its default.
        var coded = true
    }

    struct EnumCase {
        var name: String
        var key: String
        var values: [EnumValue]
        /// False when `CodingKeys` leaves the case out: it is neither read nor writable.
        var coded = true
        var codedValues: [(position: Int, value: EnumValue)] {
            values.enumerated().filter { $0.element.coded }.map { ($0.offset, $0.element) }
        }
    }

    /// The `(case name, raw value)` pairs of a nested key enum, nil without one.
    static func keyEnum(named name: String, in enumeration: EnumDeclSyntax, in context: some MacroExpansionContext,
                        failed: inout Bool) -> [(String, String, Syntax)]? {
        guard let keys = enumeration.memberBlock.members.lazy.compactMap({ $0.decl.as(EnumDeclSyntax.self) })
            .first(where: { $0.name.text == name }) else { return nil }
        var result: [(String, String, Syntax)] = []
        for member in keys.memberBlock.members {
            guard let declaration = member.decl.as(EnumCaseDeclSyntax.self) else { continue }
            for element in declaration.elements {
                var key = bare(element.name.text)
                if let raw = element.rawValue {
                    guard let literal = raw.value.as(StringLiteralExprSyntax.self), let text = literal.representedLiteralValue else {
                        context.diagnose(Diagnostic(node: raw, message: JSONMacroMessage(
                            message: "@JSONCodable reads CodingKeys raw values only as string literals", id: "coding-key-literal")))
                        failed = true; continue
                    }
                    key = text
                }
                result.append((bare(element.name.text), key, Syntax(element)))
            }
        }
        return result
    }

    /// Conformances for an enum without raw values, in synthesized Codable's shape
    /// (SE-0295): `{"case":{"label":value,"_1":value}}`, `{"case":{}}` without values.
    /// `CodingKeys` renames or leaves out cases, `<Case>CodingKeys` renames or leaves
    /// out associated values (which then need a default), as for synthesized Codable.
    static func caseExtension(of enumeration: EnumDeclSyntax, node: AttributeSyntax, type: some TypeSyntaxProtocol,
                              protocols: [TypeSyntax], in context: some MacroExpansionContext) -> [ExtensionDeclSyntax] {
        let names = protocols.map { $0.trimmedDescription }
        let decodes = names.contains { $0.hasSuffix("JSONDecodable") }
        let encodes = names.contains { $0.hasSuffix("JSONEncodable") }
        guard decodes || encodes else { return [] }
        var failed = false
        var cases: [EnumCase] = []
        for member in enumeration.memberBlock.members {
            guard let declaration = member.decl.as(EnumCaseDeclSyntax.self) else { continue }
            for element in declaration.elements {
                let name = element.name.text
                var values: [EnumValue] = []
                var defaults: [Bool] = []
                for (index, parameter) in (element.parameterClause?.parameters ?? []).enumerated() {
                    let first = parameter.firstName.map { bare($0.text) }
                    let label = first == "_" ? nil : first
                    values.append(EnumValue(label: label, key: label ?? "_\(index)", type: parameter.type.trimmedDescription,
                                            wrapped: optionalWrapped(parameter.type)))
                    defaults.append(parameter.defaultValue != nil)
                }
                let bareName = bare(name)
                let keysName = bareName.prefix(1).uppercased() + bareName.dropFirst() + "CodingKeys"
                if let keys = keyEnum(named: keysName, in: enumeration, in: context, failed: &failed) {
                    let listed = Dictionary(keys.map { ($0.0, $0.1) }, uniquingKeysWith: { a, _ in a })
                    for index in values.indices {
                        if let key = listed[values[index].key] {
                            values[index].key = key
                        } else if defaults[index] {
                            values[index].coded = false
                        } else {
                            context.diagnose(Diagnostic(node: Syntax(element), message: JSONMacroMessage(
                                message: "'\(values[index].key)' of case '\(bareName)' is not in \(keysName), so it needs a default value",
                                id: "enum-unlisted-value")))
                            failed = true
                        }
                    }
                    let known = Set(values.map { $0.label ?? "" } + values.indices.map { "_\($0)" })
                    for (caseName, _, syntax) in keys where !known.contains(caseName) {
                        context.diagnose(Diagnostic(node: syntax, message: JSONMacroMessage(
                            message: "\(keysName) case '\(caseName)' does not match an associated value", id: "enum-unmatched-value")))
                        failed = true
                    }
                }
                cases.append(EnumCase(name: name, key: bareName, values: values))
            }
        }
        if let keys = keyEnum(named: "CodingKeys", in: enumeration, in: context, failed: &failed) {
            let listed = Dictionary(keys.map { ($0.0, $0.1) }, uniquingKeysWith: { a, _ in a })
            for index in cases.indices {
                if let key = listed[cases[index].key] { cases[index].key = key } else { cases[index].coded = false }
            }
            let known = Set(cases.map { bare($0.name) })
            for (caseName, _, syntax) in keys where !known.contains(caseName) {
                context.diagnose(Diagnostic(node: syntax, message: JSONMacroMessage(
                    message: "CodingKeys case '\(caseName)' does not match an enum case", id: "enum-unmatched-case")))
                failed = true
            }
        }
        guard !failed else { return [] }
        guard !cases.isEmpty else {
            context.diagnose(Diagnostic(node: node, message: JSONMacroMessage(
                message: "@JSONCodable needs at least one enum case", id: "enum-empty")))
            return []
        }
        let coded = cases.filter(\.coded)
        let access = accessLevel(enumeration.modifiers)
        let generic = enumeration.genericParameterClause != nil
        let caseTable = "JSONFieldTable([\(coded.map { literal($0.key) }.joined(separator: ", "))])"
        var members = [generic ? "static var _jsonFields: JSONFieldTable { \(caseTable) }" : "static let _jsonFields = \(caseTable)"]
        // Field tables of the coded cases' coded associated values, by coded case index.
        let payloads = "[" + coded.map { item in
            "JSONFieldTable([\(item.codedValues.map { literal($0.value.key) }.joined(separator: ", "))])"
        }.joined(separator: ", ") + "]"
        members.append(generic ? "static var _jsonCaseFields: [JSONFieldTable] { \(payloads) }" : "static let _jsonCaseFields = \(payloads)")
        let mismatch = "DecodingError.typeMismatch(Self.self, DecodingError.Context(codingPath: path, debugDescription: \"Invalid number of keys found, expected one.\"))"
        if decodes {
            var body = ["let path = reader.codingPath", "var result: Self? = nil", "var object = try reader.beginObject()",
                        "while let field = try reader.nextField(in: Self._jsonFields, &object) {",
                        "if field >= 0 && result != nil { throw \(mismatch) }", "switch field {"]
            for (index, item) in coded.enumerated() {
                body.append("case \(index):")
                let values = item.codedValues
                body += values.enumerated().map { "var _\($0.offset): \($0.element.value.wrapped ?? $0.element.value.type)? = nil" }
                body.append("var payload = try reader.beginObject()")
                body.append("while let value = try reader.nextField(in: Self._jsonCaseFields[\(index)], &payload) {")
                body.append("switch value {")
                for (slot, entry) in values.enumerated() {
                    if let wrapped = entry.value.wrapped {
                        body.append("case \(slot): _\(slot) = try reader.decodeNil() ? nil : reader.decode((\(wrapped)).self)")
                    } else {
                        body.append("case \(slot): _\(slot) = try reader.decode((\(entry.value.type)).self)")
                    }
                }
                body.append("default: try reader.skipValue()")
                body.append("}")
                body.append("}")
                for (slot, entry) in values.enumerated() where entry.value.wrapped == nil {
                    body.append("guard let _\(slot) else { throw reader.missingField(\(slot), in: Self._jsonCaseFields[\(index)]) }")
                }
                if item.values.isEmpty {
                    body.append("result = .\(item.name)")
                } else {
                    // Values left out of <Case>CodingKeys keep their default, so they get no argument.
                    let arguments = values.enumerated().map { ($0.element.value.label.map { "\($0): " } ?? "") + "_\($0.offset)" }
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
            var body = ["switch self {"]
            var codedIndex = 0
            for item in cases {
                let bindings = item.values.indices.map { item.values[$0].coded ? "let _\($0)" : "_" }.joined(separator: ", ")
                body.append(item.values.isEmpty ? "case .\(item.name):" : "case .\(item.name)(\(bindings)):")
                guard item.coded else {
                    body.append("throw emitter.invalidValue(self, \"Case '\(bare(item.name))' cannot be encoded because it is not defined in CodingKeys.\")")
                    continue
                }
                body.append("try emitter.beginObject()")
                body.append("try emitter.writeKey(\(codedIndex), in: Self._jsonFields)")
                body.append("try emitter.beginObject()")
                for (slot, entry) in item.codedValues.enumerated() {
                    let table = "Self._jsonCaseFields[\(codedIndex)]"
                    if entry.value.wrapped != nil {
                        body.append("if let value = _\(entry.position) { try emitter.writeKey(\(slot), in: \(table)); try emitter.encode(value) }")
                    } else {
                        body.append("try emitter.writeKey(\(slot), in: \(table)); try emitter.encode(_\(entry.position))")
                    }
                }
                body.append("try emitter.endObject()")
                body.append("try emitter.endObject()")
                codedIndex += 1
            }
            body.append("}")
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
