# Changelog

## 2.0.0-beta.1 (2026-12-20)

First release, alongside Swift-JSON 2.0.0-beta.1.

- `@JSONCodable` and `@JSONName`: `JSONDecodable`/`JSONEncodable` conformances for
  structs, classes (including subclasses) and enums, following synthesized
  `Codable`'s shapes and `CodingKeys` rules.
- `#json`: compile-time checked JSON literals.
- `#jsonPath`: compile-time checked RFC 9535 JSONPath queries.
- Requires Swift 6.2 or later; depends on Swift-JSON `from: "2.0.0-beta.1"` and
  swift-syntax 602 to 604.
