# ``JSONSchemaMacros``

Describe Swift types as JSON Schema.

## Overview

`@JSONSchema` writes a JSON Schema 2020-12 for a struct or an enum. The schema describes
the JSON that `@JSONCodable` and synthesized `Codable` produce for the type.

```swift
import JSONSchemaMacros

@JSONSchema
struct User: Codable {
    var id: Int
    /// The name shown to others.
    @JSONConstraint(.minLength(1)) var name: String
    var email: String?
}

let schema = try User.jsonSchemaDocument()
```

`JSONSchemaMacros` re-exports `JSON` and `JSONSchema`. For models and JSON literals, see
[JSONMacros](https://thorfuchs.github.io/Swift-JSON-Macros/JSONMacros/documentation/jsonmacros/).

## Topics

### Describing types

- <doc:DescribingTypes>
- ``JSONSchema()``
- ``JSONConstraint(_:)``
- ``JSONSchemaConstraint``

### Schemas of other types

- ``JSONSchemaDescribable``
- ``JSONSchemaDefinitions``
