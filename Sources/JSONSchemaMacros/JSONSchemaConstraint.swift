// SPDX-License-Identifier: Apache-2.0

/// One rule of a JSON Schema, for `@JSONConstraint`.
public struct JSONSchemaConstraint: Sendable, Hashable {
    /// The schema keyword.
    public let keyword: String
    /// The value of the keyword.
    public let value: JSON

    /// A number in a rule, written as a literal such as `0` or `0.5`, or made from an exact `JSONNumber`.
    public struct Bound: Sendable, Hashable, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral {
        /// The exact number.
        public let number: JSONNumber
        /// Uses an exact number.
        /// - Parameter number: The number.
        public init(_ number: JSONNumber) { self.number = number }
        /// Uses an integer literal.
        /// - Parameter value: The literal.
        public init(integerLiteral value: Int64) { number = JSONNumber(integer: value) }
        /// Uses the shortest decimal spelling of a floating-point literal: `0.1` stays `0.1`.
        /// - Parameter value: The literal, which must be finite.
        public init(floatLiteral value: Double) {
            guard let number = try? JSONNumber(parsing: String(value)) else { preconditionFailure("A bound must be finite") }
            self.number = number
        }
    }

    /// Any other keyword, such as `readOnly`.
    ///
    /// - Parameters:
    ///   - keyword: The schema keyword.
    ///   - value: Its value.
    /// - Returns: The rule.
    public static func keyword(_ keyword: String, _ value: JSON) -> Self { Self(keyword: keyword, value: value) }

    /// The smallest allowed number.
    /// - Parameter value: The bound, itself allowed.
    /// - Returns: The rule.
    public static func minimum(_ value: Bound) -> Self { Self(keyword: "minimum", value: .number(value.number)) }
    /// The largest allowed number.
    /// - Parameter value: The bound, itself allowed.
    /// - Returns: The rule.
    public static func maximum(_ value: Bound) -> Self { Self(keyword: "maximum", value: .number(value.number)) }
    /// A lower bound that is itself not allowed.
    /// - Parameter value: The bound.
    /// - Returns: The rule.
    public static func exclusiveMinimum(_ value: Bound) -> Self { Self(keyword: "exclusiveMinimum", value: .number(value.number)) }
    /// An upper bound that is itself not allowed.
    /// - Parameter value: The bound.
    /// - Returns: The rule.
    public static func exclusiveMaximum(_ value: Bound) -> Self { Self(keyword: "exclusiveMaximum", value: .number(value.number)) }
    /// Numbers must be a multiple of this one.
    /// - Parameter value: A number greater than zero.
    /// - Returns: The rule.
    public static func multipleOf(_ value: Bound) -> Self { Self(keyword: "multipleOf", value: .number(value.number)) }

    /// The fewest Unicode scalars in a string.
    /// - Parameter count: The number of scalars.
    /// - Returns: The rule.
    public static func minLength(_ count: UInt) -> Self { Self(keyword: "minLength", count) }
    /// The most Unicode scalars in a string.
    /// - Parameter count: The number of scalars.
    /// - Returns: The rule.
    public static func maxLength(_ count: UInt) -> Self { Self(keyword: "maxLength", count) }
    /// A regular expression that must match somewhere in the string.
    /// - Parameter expression: An ECMA-262 expression. Add `^` and `$` to match the whole string.
    /// - Returns: The rule.
    public static func pattern(_ expression: String) -> Self { Self(keyword: "pattern", value: .string(expression)) }
    /// The format of a string, such as `email`.
    /// - Parameter name: A format name.
    /// - Returns: The rule.
    public static func format(_ name: String) -> Self { Self(keyword: "format", value: .string(name)) }

    /// The fewest elements in an array.
    /// - Parameter count: The number of elements.
    /// - Returns: The rule.
    public static func minItems(_ count: UInt) -> Self { Self(keyword: "minItems", count) }
    /// The most elements in an array.
    /// - Parameter count: The number of elements.
    /// - Returns: The rule.
    public static func maxItems(_ count: UInt) -> Self { Self(keyword: "maxItems", count) }
    /// All elements of an array must differ.
    public static var uniqueItems: Self { Self(keyword: "uniqueItems", value: .boolean(true)) }

    /// Values that show what is meant.
    /// - Parameter values: The examples. They are not checked against the schema.
    /// - Returns: The rule.
    public static func examples(_ values: JSON...) -> Self { Self(keyword: "examples", value: .array(values)) }

    private init(keyword: String, value: JSON) { self.keyword = keyword; self.value = value }
    private init(keyword: String, _ count: UInt) { self.init(keyword: keyword, value: .number(JSONNumber(integer: count))) }
}
