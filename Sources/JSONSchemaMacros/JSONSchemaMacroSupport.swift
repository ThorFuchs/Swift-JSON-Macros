// SPDX-License-Identifier: Apache-2.0

/// Support for code that `@JSONSchema` generates; not for direct use.
public enum _JSONSchemaMacroSupport {
    /// A member of an object schema.
    public struct Member {
        let name: String, schema: JSON, isRequired: Bool, description: String?, constraints: [JSONSchemaConstraint]
        /// Creates a member.
        ///
        /// - Parameters:
        ///   - name: The JSON member name.
        ///   - schema: The schema of the member's type.
        ///   - isRequired: Whether the member is always written.
        ///   - description: The doc comment.
        ///   - constraints: The rules of `@JSONConstraint`.
        public init(_ name: String, _ schema: JSON, isRequired: Bool, description: String? = nil, constraints: [JSONSchemaConstraint] = []) {
            self.name = name; self.schema = schema; self.isRequired = isRequired; self.description = description; self.constraints = constraints
        }
    }

    /// The schema of a struct, or of the associated values of an enum case.
    ///
    /// - Parameters:
    ///   - members: The members in the order they are written.
    ///   - description: The doc comment.
    ///   - definitions: Holds the coding options.
    /// - Returns: The schema.
    public static func structure(_ members: [Member], description: String? = nil, in definitions: JSONSchemaDefinitions) -> JSON {
        var keywords: [(String, JSON)] = [("type", "object")]
        if let description { keywords.append(("description", .string(description))) }
        keywords.append(("properties", object(members.map { member in
            var schema = member.schema.objectValue?.map { ($0.key.string, $0.value) } ?? []
            func set(_ keyword: String, _ value: JSON) {
                if let index = schema.firstIndex(where: { $0.0 == keyword }) { schema[index].1 = value } else { schema.append((keyword, value)) }
            }
            if let description = member.description { set("description", .string(description)) }
            for constraint in member.constraints { set(constraint.keyword, constraint.value) }
            return (member.name, member.schema == false ? false : object(schema))
        })))
        let required = members.filter(\.isRequired).map { JSON.string($0.name) }
        if !required.isEmpty { keywords.append(("required", .array(required))) }
        if case .reject = definitions.options.unknownMembers { keywords.append(("additionalProperties", false)) }
        return object(keywords)
    }

    /// The schema of an enum with associated values: one object with one member per case.
    ///
    /// - Parameters:
    ///   - cases: Case names and the schemas of their values.
    ///   - description: The doc comment.
    /// - Returns: The schema.
    public static func cases(_ cases: [(String, JSON)], description: String? = nil) -> JSON {
        let choices = cases.map { name, schema in
            object([("type", "object"), ("properties", object([(name, schema)])), ("required", [.string(name)]), ("additionalProperties", false)])
        }
        return object((description.map { [("description", .string($0))] } ?? []) + [("anyOf", .array(choices))])
    }

    /// The schema of an enum with string raw values.
    ///
    /// - Parameters:
    ///   - values: The raw values.
    ///   - description: The doc comment.
    /// - Returns: The schema.
    public static func values(_ values: [String], description: String? = nil) -> JSON {
        enumeration("string", values.map(JSON.string), description)
    }
    /// The schema of an enum with integer raw values.
    ///
    /// - Parameters:
    ///   - values: The raw values.
    ///   - description: The doc comment.
    /// - Returns: The schema.
    public static func values<Value: BinaryInteger>(_ values: [Value], description: String? = nil) -> JSON {
        enumeration("integer", values.map { .number(JSONNumber(integer: $0)) }, description)
    }
    /// The schema of an enum with floating-point raw values.
    ///
    /// - Parameters:
    ///   - values: The raw values, all finite.
    ///   - description: The doc comment.
    /// - Returns: The schema.
    public static func values<Value: BinaryFloatingPoint & LosslessStringConvertible>(_ values: [Value], description: String? = nil) -> JSON {
        enumeration("number", values.map { value in
            guard let number = try? JSONNumber(parsing: String(value)) else { preconditionFailure("A raw value is not finite") }
            return .number(number)
        }, description)
    }
    private static func enumeration(_ type: String, _ values: [JSON], _ description: String?) -> JSON {
        object([("type", .string(type))] + (description.map { [("description", .string($0))] } ?? []) + [("enum", .array(values))])
    }

    static func nullable(_ schema: JSON) -> JSON {
        guard let keywords = schema.objectValue else { return schema == true ? true : ["type": "null"] }
        if keywords.isEmpty { return schema }
        if let type = keywords["type"]?.stringValue, keywords["enum"] == nil, keywords["const"] == nil {
            return object(keywords.map { ($0.key.string, $0.key.string == "type" ? [.string(type), "null"] : $0.value) })
        }
        return ["anyOf": [schema, ["type": "null"]]]
    }
    static func object(_ members: [(String, JSON)]) -> JSON {
        do { return .object(try JSONObject(members: members.map { JSONMember($0.0, value: $0.1) }, limits: .offline)) } catch {
            preconditionFailure("A schema repeats a member or is too large: \(error)")
        }
    }
}
