# Members, names and defaults

Decide which properties are coded, what they are called and what may be missing.

## Overview

Every stored instance property becomes one JSON member. Computed and static properties are
not coded.

### Names

A member is named like its property. Use ``JSONName(_:)`` for a different name, or a
`CodingKeys` enum as with synthesized `Codable`:

```swift
@JSONCodable
struct Account {
    var id: Int
    var name: String
    var cache: [String] = []

    enum CodingKeys: String, CodingKey {
        case name = "display_name", id
    }
}
```

- The raw values of `CodingKeys` name the members, and its order is the written order.
- A property that `CodingKeys` does not list is not coded and needs a default value.

Two properties with the same JSON name are a compile error.

### Missing and null members

| Property | Member absent or `null` | When encoding `nil` |
|---|---|---|
| Optional | `nil` | The member is left out |
| Anything else | An error, also when the property has a default value | |

A `let` with an initial value is written like any other property. When decoding, its member
is checked and skipped, because the constant keeps its value.

### Unknown members

Members that the type does not declare are skipped. Reject them instead:

```swift
var options = JSONCodingOptions()
options.unknownMembers = .reject
let user = try JSONParser().decode(User.self, from: data, coding: options)
```

### Property types

A property type that is only `Codable`, not `@JSONCodable`, works too: its value goes through
Swift JSON's `Codable` coders.

A property needs an explicit type unless its initial value is a plain string, number or
Boolean literal, because a macro sees the source text and not the inferred type.
