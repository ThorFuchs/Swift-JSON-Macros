# Swift-JSON-Macros

`@JSONCodable` generates `JSONDecodable` and `JSONEncodable` conformances for
[Swift-JSON](https://github.com/ThorFuchs/Swift-JSON) 2.0, so models decode and
encode in one pass, without `Decoder`/`Encoder` containers or an intermediate tree.

```swift
import JSONMacros

@JSONCodable
struct User {
    var id: Int
    @JSONName("display_name") var name: String
    var email: String?
}

let user = try JSONParser().decode(User.self, from: data)
let bytes = try JSONWriter().encode(user)
```

- Stored properties become members named like the property, or as `@JSONName` says.
- Optional properties may be absent or null and are left out when nil; all other
  properties are required, as with synthesized `Codable`.
- Unknown members are skipped, or rejected with `JSONCodingOptions.unknownMembers = .reject`.
- Accepted inputs, limits, errors and written bytes match Swift-JSON's Codable path.
- A property type that is only `Codable` is read and written through Swift-JSON's
  Codable coders for that value.

The macros live in their own package because they depend on swift-syntax; the
Swift-JSON package itself has no dependencies.

Requires Swift 6.4. License: Apache-2.0.
