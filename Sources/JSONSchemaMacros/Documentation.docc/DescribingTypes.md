# Describing types

Get a JSON Schema from the types you already have.

## Overview

### Add the product

```swift
.product(name: "JSONSchemaMacros", package: "Swift-JSON-Macros"),
```

### Describe a type

```swift
import JSONMacros
import JSONSchemaMacros

/// One line of an order.
@JSONSchema @JSONCodable
struct OrderLine {
    var sku: String
    /// How many to send.
    @JSONConstraint(.minimum(1)) var quantity: Int
    var note: String?
}

let document = try OrderLine.jsonSchemaDocument()
let schema = try JSONSchemaCompiler().compile(document)
let result = try JSONSchemaValidator().validate(value, against: schema)
```

`@JSONSchema` works with `@JSONCodable`, with `Codable` and on its own. It reads names in the
same way: `@JSONName` and `CodingKeys` count.

| Swift | Schema |
|---|---|
| Property | A member; in `required` unless it is optional or a `let` with an initial value |
| Doc comment | `description` |
| `Int`, `UInt8`, … | `integer`, with the bounds of unsigned and small types |
| `Double`, `Decimal`, `JSONNumber` | `number` |
| `URL`, `UUID` | `string` with `format` |
| `[Element]`, `Set`, `[String: Value]` | `array`, `array` with `uniqueItems`, `object` |
| Enum with raw values | `enum` |
| Enum with associated values | `anyOf` with one object per case |
| Another described type | A reference to its entry in `$defs` |

An optional member may be absent. The schema does not allow `null` for it, because the coders
leave out `nil`, although decoding accepts `null` as well.

### Add rules

``JSONConstraint(_:)`` adds rules to a property. They describe the property and are checked
only by validation against the schema: decoding does not know them.

```swift
@JSONConstraint(.minLength(1), .pattern("^[A-Z]")) var code: String
@JSONConstraint(.maxItems(10), .uniqueItems) var tags: [String]
@JSONConstraint(.keyword("readOnly", true)) var created: Date
```

### Use the options you code with

Coding options change the JSON, so the schema takes them too:

```swift
var options = JSONCodingOptions()
options.dateStrategy = .iso8601      // Date is a date-time string, by default a number
options.unknownMembers = .reject     // additionalProperties: false
let strict = try OrderLine.jsonSchemaDocument(options: options)
```

A key strategy is not applied. `@JSONCodable` does not use one either.

### Types that are not yours

Every property type must conform to ``JSONSchemaDescribable``. Conform a type with its own
coding by hand:

```swift
extension Color: JSONSchemaDescribable {
    static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON {
        ["type": "string", "pattern": "^#[0-9a-f]{6}$"]
    }
}
```

Classes are not supported.
