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
- An existing `CodingKeys` enum works as for synthesized `Codable`: its raw values
  name the members, its order is the written member order, and properties it does
  not list are not coded (they need a default value).
- Classes work too: the macro adds `init(_jsonReader:)` to the class body
  (`required` unless the class is `final`). A `@JSONCodable` subclass of a
  `@JSONCodable` class is coded as one flat object, superclass members first;
  decoding and encoding through the superclass type use the dynamic type's members.
  Synthesized `Codable` has no subclass synthesis, so this follows the common
  hand-written pattern. A member name used on two class levels traps when the
  subclass is first coded.
- Enums with a `String`, integer, floating-point or `Bool` raw value are coded as
  their raw value, with the same error as `Codable` for an unknown value. Other
  enums, also with associated values, use synthesized Codable's shape:
  `{"circle":{"radius":2}}`, `{"rect":{"_0":1,"height":2}}`, `{"empty":{}}`.
  As with synthesized `Codable`, an enum's `CodingKeys` renames and selects cases
  (encoding an unlisted case throws `EncodingError.invalidValue`), and
  `<Case>CodingKeys` (for example `MoveCodingKeys`) renames and selects a case's
  associated values; an unlisted value needs a default and keeps it when decoding.
- A `let` with an initial value is written like any other property; when decoding,
  its member is accepted and its value checked and skipped, since the constant
  keeps its value (synthesized `Codable` does the same).
- Optional properties may be absent or null and are left out when nil; all other
  properties are required, as with synthesized `Codable`.
- Unknown members are skipped, or rejected with `JSONCodingOptions.unknownMembers = .reject`.
- Accepted inputs, limits, errors and written bytes match Swift-JSON's Codable path.
- A property type that is only `Codable` is read and written through Swift-JSON's
  Codable coders for that value.
- It works where synthesized `Codable` works: in types nested in other types,
  generic types and extensions (property types may name sibling nested types),
  in global-actor-isolated types and in modules with default `MainActor`
  isolation. Structs and enums get nonisolated members, so they decode and encode
  from any isolation; a class isolated to a global actor gets an isolated
  conformance. A type that already lists `JSONDecodable` or `JSONEncodable` gets
  the members for them.
- Differences from synthesized `Codable`, all diagnosed or documented: a property
  needs an explicit type unless its initial value is a plain literal; a typealias
  for an optional type counts as required, since a macro only sees the spelling;
  a property wrapper is coded through its wrapped value; tuple patterns such as
  `var (a, b): (Int, Int)` must be split.

## Installation

```swift
dependencies: [
    .package(url: "https://github.com/ThorFuchs/Swift-JSON-Macros.git", from: "2.0.0-beta.1"),
],
targets: [
    .target(name: "App", dependencies: [
        .product(name: "JSONMacros", package: "Swift-JSON-Macros"),
        .product(name: "JSONPathMacros", package: "Swift-JSON-Macros"),
    ]),
]
```

The version follows Swift-JSON: 2.0.0-beta.1 works with Swift-JSON 2.0.0-beta.1
and later 2.x releases. `JSONMacros` re-exports `JSON` and `JSONPathMacros`
re-exports `JSONPath`, so one import is enough.

## `#json`

`#json` turns JSON text into a `JSON` value while compiling. A syntax error, a
duplicate key or a limit is a compile error at its column in the literal, and the
program builds the value directly instead of parsing it at run time:

```swift
let defaults = #json("""
    {"theme": "dark", "retries": 3, "ratio": 0.25, "tags": ["a", "b"]}
    """)
let settings = #json(#"{"theme": "dark", /* JSONC */ }"#, syntax: .jsonc)
```

Numbers keep their exact spelling and members their order, so the value equals
what `JSONParser().parse` returns for the same text.

## `#jsonPath`

`#jsonPath` (product `JSONPathMacros`) checks an RFC 9535 query while compiling and
reports a refusal at its column. At run time the plan is compiled once per query
text and shared:

```swift
import JSONPathMacros

let cheapTitles = #jsonPath("$.store.book[?@.price < 10].title")
let matches = try cheapTitles.evaluate(document)
```

The macros live in their own package because they depend on swift-syntax; the
Swift-JSON package itself has no dependencies.

## Development

`Package.swift` depends on Swift-JSON `from: "2.0.0-beta.1"`. CI runs `swift test`
on Linux x86_64 and arm64 with Swift 6.4, and on Swift 6.2.3.

Requires Swift 6.2 or later. License: Apache-2.0.
