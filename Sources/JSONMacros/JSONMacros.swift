// SPDX-License-Identifier: Apache-2.0
@_exported import JSON

/// Generates `JSONDecodable` and `JSONEncodable` conformances for a struct, a class
/// or an enum.
///
/// Every stored instance property becomes a JSON member named like the property
/// (or as `@JSONName` says). Optional properties may be absent or null and are left
/// out when nil; other properties are required. Members the struct does not know are
/// skipped (or rejected with `JSONCodingOptions.unknownMembers = .reject`). A constant
/// with an initial value is encoded, and its member is accepted but not read when
/// decoding, as with synthesized Codable. Properties need an explicit type unless
/// their initial value is a plain string, integer, floating-point or Boolean literal.
/// A `CodingKeys` enum names, orders and selects the members as for synthesized
/// Codable. Enums with a raw value type are coded as their raw value; other enums
/// as synthesized Codable codes them: `{"case":{"label":value,"_1":value}}`.
/// For such enums, `CodingKeys` renames and selects cases, and `<Case>CodingKeys`
/// renames and selects a case's associated values, as for synthesized Codable.
///
/// ```swift
/// @JSONCodable
/// struct User {
///     var id: Int
///     @JSONName("display_name") var name: String
///     var email: String?
/// }
/// let user = try JSONParser().decode(User.self, from: data)
/// ```
@attached(member, conformances: JSONDecodable, JSONEncodable, names: named(init(_jsonReader:)), named(init(_jsonSlots:reader:)), named(_JSONSlots), named(_jsonEncodeMembers), named(_JSONTypes))
@attached(extension, conformances: JSONDecodable, JSONEncodable, names: named(decode), named(encode), named(_jsonFields), named(_jsonCaseFields), named(init(_jsonReader:)))
public macro JSONCodable() = #externalMacro(module: "JSONMacrosPlugin", type: "JSONCodableMacro")

/// Sets the JSON member name of a property in a `@JSONCodable` struct.
///
/// - Parameter name: The exact member name.
@attached(peer)
public macro JSONName(_ name: String) = #externalMacro(module: "JSONMacrosPlugin", type: "JSONNameMacro")

/// A JSON value written as JSON text and checked while compiling.
///
/// The literal is parsed with Swift-JSON's parser and `.balanced` limits when the
/// program is built; a syntax error, duplicate key or limit is a compile error at its
/// column in the literal. The expansion builds the value directly, so nothing is
/// parsed at run time; numbers keep their exact spelling and members their order.
///
/// ```swift
/// let config = #json("""
///     {"name": "demo", "retries": 3, "ratio": 0.25, "tags": ["a", "b"]}
///     """)
/// let settings = #json(#"{"theme": "dark", /* JSONC */ }"#, syntax: .jsonc)
/// ```
///
/// - Parameters:
///   - text: A string literal without interpolation holding one JSON value.
///   - syntax: `.strict` (RFC 8259, the default) or `.jsonc` for comments and
///     trailing commas.
/// - Returns: The value the text describes.
@freestanding(expression)
public macro json(_ text: String, syntax: JSONSyntax = .strict) -> JSON =
    #externalMacro(module: "JSONMacrosPlugin", type: "JSONLiteralMacro")
