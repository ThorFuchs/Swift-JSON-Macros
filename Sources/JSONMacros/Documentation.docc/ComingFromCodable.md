# Coming from Codable

Move a model from synthesized `Codable` to `@JSONCodable`, and know what changes.

## Overview

Replace `Codable` with ``JSONCodable()``, and decode with `JSONParser` and encode with
`JSONWriter`:

```swift
@JSONCodable
struct User {
    var id: Int
    var name: String
}
```

A type can also have both. `struct User: Codable` with `@JSONCodable` keeps working with
`JSONDecoder`, and Swift JSON uses the generated code.

### What stays the same

- `CodingKeys`, optional properties, and the shapes of enums.
- `DecodingError` and `EncodingError`, with the same coding paths.
- Input that is accepted, limits and written bytes, compared with Swift JSON's own `Codable`
  coders.

### What differs

| Synthesized `Codable` | `@JSONCodable` |
|---|---|
| Uses the inferred type of `var tags = [""]` | Needs an explicit type unless the initial value is a plain literal |
| A typealias for an optional type is optional | It counts as required, because a macro only sees the spelling |
| A property wrapper is coded through its own conformance | It is coded through its wrapped value |
| `var (a, b): (Int, Int)` is allowed | Must be split into two properties |
| Subclasses need code by hand | Subclasses are coded as one flat object |

A missing type and a tuple pattern are compile errors that name the problem.

### Speed

The generated code avoids the containers of `Decoder` and `Encoder`. The
[Swift JSON performance notes](https://github.com/ThorFuchs/Swift-JSON/blob/main/Documentation/Performance/README.md)
describe how it is measured.
