// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A type that can describe its JSON as a JSON Schema 2020-12.
///
/// `@JSONSchema` generates conformances. Write one by hand for a type with its own coding:
///
/// ```swift
/// extension Color: JSONSchemaDescribable {
///     static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
///         ["type": "string", "pattern": "^#[0-9a-f]{6}$"]
///     }
/// }
/// ```
public protocol JSONSchemaDescribable {
    /// The schema of this type, for use inside a larger schema.
    ///
    /// - Parameter definitions: Describes other types and collects the entries of `$defs`.
    /// - Returns: A schema, or a reference to an entry in `definitions`.
    static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON
}

extension JSONSchemaDescribable {
    /// The schema of this type as a document, ready for `JSONSchemaCompiler`.
    ///
    /// The schema follows the coding options, because they change what is written: a
    /// `Date` is a number by default and a `date-time` string with `.iso8601`, and with
    /// `unknownMembers = .reject` every object has `additionalProperties: false`. Member
    /// names are those of the type; a key strategy is not applied to them.
    ///
    /// The document is built anew by each call. Keep it if you need it often.
    ///
    /// - Parameter options: The options that the JSON is coded with.
    /// - Returns: A document that names its dialect in `$schema`.
    /// - Throws: A failure when the schema exceeds the limits in `options`.
    public static func jsonSchemaDocument(options: JSONCodingOptions = .init()) throws -> JSONSchemaDocument {
        var definitions = JSONSchemaDefinitions(root: Self.self, options: options)
        let body = Self.jsonSchema(in: &definitions)
        return try JSONSchemaDocument(definitions.document(body), limits: options.limits)
    }
}

/// Collects the schemas of the types that a schema uses.
public struct JSONSchemaDefinitions {
    /// The options that the described JSON is coded with.
    public let options: JSONCodingOptions
    private let root: ObjectIdentifier
    private var references: [ObjectIdentifier: String] = [:]
    private var names: Set<String> = []
    private var entries: [(name: String, schema: JSON)] = []

    init(root: Any.Type, options: JSONCodingOptions) { self.root = ObjectIdentifier(root); self.options = options }

    /// The schema of another type.
    ///
    /// - Parameter type: The type to describe.
    /// - Returns: A schema, or a reference to an entry of these definitions.
    public mutating func schema<Value: JSONSchemaDescribable>(for type: Value.Type) -> JSON { type.jsonSchema(in: &self) }

    /// Describes a type once, under its name, and refers to that description everywhere.
    ///
    /// Use it in ``JSONSchemaDescribable/jsonSchema(in:)`` for types that are used in
    /// several places or that contain themselves.
    ///
    /// - Parameters:
    ///   - type: The type that `body` describes.
    ///   - body: Makes the schema. It runs at most once for each document.
    /// - Returns: A reference to the description. For the type that the whole document
    ///   describes, the first call returns the description itself.
    public mutating func define(_ type: Any.Type, _ body: (inout JSONSchemaDefinitions) -> JSON) -> JSON {
        let id = ObjectIdentifier(type)
        if let reference = references[id] { return ["$ref": .string(reference)] }
        if id == root {
            references[id] = "#"
            return body(&self)
        }
        let name = unusedName(for: type)
        let reference = "#/$defs/" + Self.fragment(name)
        references[id] = reference
        // The place is taken first, so entries stand in the order of their first use.
        let index = entries.count
        entries.append((name, .null))
        entries[index].schema = body(&self)
        return ["$ref": .string(reference)]
    }

    private mutating func unusedName(for type: Any.Type) -> String {
        // `Page<Array<User>>` becomes `Page_Array_User`.
        let base = String(describing: type).split { !($0.isLetter || $0.isNumber || $0 == "_") }.joined(separator: "_")
        var name = base, number = 2
        while !names.insert(name).inserted { name = base + String(number); number += 1 }
        return name
    }
    private static func fragment(_ name: String) -> String {
        name.utf8.map { byte in
            switch byte {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "_"):
                String(UnicodeScalar(byte))
            default: "%" + (byte < 16 ? "0" : "") + String(byte, radix: 16, uppercase: true)
            }
        }.joined()
    }
    func document(_ body: JSON) -> JSON {
        var keywords: [(String, JSON)] = [("$schema", "https://json-schema.org/draft/2020-12/schema")]
        // A root that itself is a reference stays one; siblings of `$ref` are allowed.
        keywords += body.objectValue?.map { ($0.key.string, $0.value) } ?? (body == false ? [("not", [:])] : [])
        if !entries.isEmpty {
            let own = keywords.firstIndex { $0.0 == "$defs" }
            let existing = own.map { keywords.remove(at: $0).1.objectValue?.map { ($0.key.string, $0.value) } ?? [] } ?? []
            keywords.append(("$defs", _JSONSchemaMacroSupport.object(existing + entries.map { ($0.name, $0.schema) })))
        }
        return _JSONSchemaMacroSupport.object(keywords)
    }
}

// MARK: Library conformances

extension Bool: JSONSchemaDescribable {
    /// `boolean`.
    /// - Parameter definitions: Not used.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON { ["type": "boolean"] }
}
extension String: JSONSchemaDescribable {
    /// `string`.
    /// - Parameter definitions: Not used.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON { ["type": "string"] }
}
extension Int: JSONSchemaDescribable {
    /// `integer`.
    /// - Parameter definitions: Not used.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
        ["type": "integer"]
    }
}
extension Int8: JSONSchemaDescribable {
    /// `integer` with the bounds of the type.
    /// - Parameter definitions: Not used.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
        ["type": "integer", "minimum": .number(JSONNumber(integer: min)), "maximum": .number(JSONNumber(integer: max))]
    }
}
extension Int16: JSONSchemaDescribable {
    /// `integer` with the bounds of the type.
    /// - Parameter definitions: Not used.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
        ["type": "integer", "minimum": .number(JSONNumber(integer: min)), "maximum": .number(JSONNumber(integer: max))]
    }
}
extension Int32: JSONSchemaDescribable {
    /// `integer` with the bounds of the type.
    /// - Parameter definitions: Not used.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
        ["type": "integer", "minimum": .number(JSONNumber(integer: min)), "maximum": .number(JSONNumber(integer: max))]
    }
}
extension Int64: JSONSchemaDescribable {
    /// `integer`.
    /// - Parameter definitions: Not used.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
        ["type": "integer"]
    }
}
extension UInt: JSONSchemaDescribable {
    /// `integer`, at least 0.
    /// - Parameter definitions: Not used.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
        ["type": "integer", "minimum": 0]
    }
}
extension UInt8: JSONSchemaDescribable {
    /// `integer` with the bounds of the type.
    /// - Parameter definitions: Not used.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
        ["type": "integer", "minimum": .number(JSONNumber(integer: min)), "maximum": .number(JSONNumber(integer: max))]
    }
}
extension UInt16: JSONSchemaDescribable {
    /// `integer` with the bounds of the type.
    /// - Parameter definitions: Not used.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
        ["type": "integer", "minimum": .number(JSONNumber(integer: min)), "maximum": .number(JSONNumber(integer: max))]
    }
}
extension UInt32: JSONSchemaDescribable {
    /// `integer` with the bounds of the type.
    /// - Parameter definitions: Not used.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
        ["type": "integer", "minimum": .number(JSONNumber(integer: min)), "maximum": .number(JSONNumber(integer: max))]
    }
}
extension UInt64: JSONSchemaDescribable {
    /// `integer`, at least 0.
    /// - Parameter definitions: Not used.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
        ["type": "integer", "minimum": 0]
    }
}
extension Double: JSONSchemaDescribable {
    /// `number`, or one of three strings where the coding options write them for infinity and NaN.
    /// - Parameter definitions: Holds the coding options.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON { definitions.floatingPoint }
}
extension Float: JSONSchemaDescribable {
    /// `number`, or one of three strings where the coding options write them for infinity and NaN.
    /// - Parameter definitions: Holds the coding options.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON { definitions.floatingPoint }
}
extension Decimal: JSONSchemaDescribable {
    /// `number`.
    /// - Parameter definitions: Not used.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON { ["type": "number"] }
}
extension JSONNumber: JSONSchemaDescribable {
    /// `number`.
    /// - Parameter definitions: Not used.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON { ["type": "number"] }
}
extension JSON: JSONSchemaDescribable {
    /// Any value.
    /// - Parameter definitions: Not used.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON { [:] }
}
extension URL: JSONSchemaDescribable {
    /// `string` with the format `uri`.
    /// - Parameter definitions: Not used.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON { ["type": "string", "format": "uri"] }
}
extension UUID: JSONSchemaDescribable {
    /// `string` with the format `uuid`.
    /// - Parameter definitions: Not used.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON { ["type": "string", "format": "uuid"] }
}
extension Date: JSONSchemaDescribable {
    /// `number`, or a `date-time` string with `.iso8601`. A custom strategy may write any value.
    /// - Parameter definitions: Holds the coding options.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
        switch definitions.options.dateStrategy {
        case .deferredToDate, .secondsSince1970, .millisecondsSince1970: ["type": "number"]
        case .iso8601: ["type": "string", "format": "date-time"]
        case .custom: [:]
        }
    }
}
extension Data: JSONSchemaDescribable {
    /// A Base64 `string`, or an array of bytes with `.deferredToData`. A custom strategy may write any value.
    /// - Parameter definitions: Holds the coding options.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
        switch definitions.options.dataStrategy {
        case .base64: ["type": "string", "contentEncoding": "base64"]
        case .deferredToData: ["type": "array", "items": UInt8.jsonSchema(in: &definitions)]
        case .custom: [:]
        }
    }
}
extension Optional: JSONSchemaDescribable where Wrapped: JSONSchemaDescribable {
    /// The schema of the wrapped type, or `null`.
    /// - Parameter definitions: Collects the types in use.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
        _JSONSchemaMacroSupport.nullable(definitions.schema(for: Wrapped.self))
    }
}
extension Array: JSONSchemaDescribable where Element: JSONSchemaDescribable {
    /// `array` with the schema of its elements.
    /// - Parameter definitions: Collects the types in use.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
        ["type": "array", "items": definitions.schema(for: Element.self)]
    }
}
extension Set: JSONSchemaDescribable where Element: JSONSchemaDescribable {
    /// `array` of different elements.
    /// - Parameter definitions: Collects the types in use.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
        ["type": "array", "items": definitions.schema(for: Element.self), "uniqueItems": true]
    }
}
extension Dictionary: JSONSchemaDescribable where Key == String, Value: JSONSchemaDescribable {
    /// `object` with the schema of its values.
    /// - Parameter definitions: Collects the types in use.
    /// - Returns: The schema.
    public static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
        ["type": "object", "additionalProperties": definitions.schema(for: Value.self)]
    }
}
extension JSONSchemaDefinitions {
    var floatingPoint: JSON {
        guard case .convertToString(let positive, let negative, let nan) = options.nonFiniteFloats else { return ["type": "number"] }
        return ["anyOf": [["type": "number"], ["type": "string", "enum": [.string(positive), .string(negative), .string(nan)]]]]
    }
}
