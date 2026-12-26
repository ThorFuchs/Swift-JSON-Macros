// SPDX-License-Identifier: Apache-2.0
@_exported import JSON
@_exported import JSONSchema

/// Describes a struct or an enum as a JSON Schema 2020-12.
///
/// ```swift
/// /// A registered person.
/// @JSONSchema @JSONCodable
/// struct User {
///     var id: Int
///     /// The name shown to others.
///     @JSONConstraint(.minLength(1), .maxLength(80)) var name: String
///     var email: String?
/// }
/// let schema = try User.jsonSchemaDocument()
/// ```
///
/// The schema describes the JSON that `@JSONCodable` and synthesized `Codable` write for
/// the type, with the same member names: those of `@JSONName` or `CodingKeys` where the
/// type has them. Optional properties are not in `required`. Doc comments become
/// `description`, and `@JSONConstraint` adds rules to a property.
///
/// An enum with raw values becomes an `enum`, any other enum one object schema per case.
/// Each described type is one entry in `$defs`, so types can refer to themselves.
///
/// The type of every property must conform to ``JSONSchemaDescribable``. Properties need
/// an explicit type unless their initial value is a plain literal.
@attached(member, names: named(jsonSchema(in:)))
@attached(extension, conformances: JSONSchemaDescribable)
public macro JSONSchema() = #externalMacro(module: "JSONMacrosPlugin", type: "JSONSchemaMacro")

/// Adds rules to the schema of a property in a `@JSONSchema` struct.
///
/// ```swift
/// @JSONConstraint(.minimum(0), .maximum(100)) var percent: Int
/// ```
///
/// The rules only describe the property. They are checked when you validate JSON against
/// the schema, not when a value is created or decoded.
///
/// - Parameter constraints: The rules, written into the property's schema in this order.
@attached(peer)
public macro JSONConstraint(_ constraints: JSONSchemaConstraint...) =
    #externalMacro(module: "JSONMacrosPlugin", type: "JSONConstraintMacro")
