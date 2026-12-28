# Changelog

## Unreleased

## 2.1.0 (2026-12-28)

Describes your types as JSON Schema. Existing code needs no changes.

- New product `JSONSchemaMacros` with `@JSONSchema`: describes a struct or an enum as a JSON Schema 2020-12 with the member names of `@JSONCodable`, doc comments as `description` and references for types used more than once. `@JSONConstraint` adds rules such as `.minimum(0)` to a property. The schema follows the coding options, so a `Date` is described as it is written (#9).
- Documentation website with a quick start, checked examples and guides, in the design of the Swift JSON site. It documents the latest release and moves to a new one by itself.
- DocC guides for models, enums and classes, moving from `Codable`, JSON literals and queries.
- Doc comments no longer say that `#json` and `#jsonPath` errors point at the column inside the literal: the compiler marks the literal.
- Contributing, security, support, release and conduct documents, and issue forms.

## 2.0.1 (2026-12-21)

- `#json`: removes the compiler warning "'as' test is always true" in `JSONLiteralMacro.swift`. Swift-JSON 2.0's parser throws only `JSONFailure` (typed throws), so the extra catch clause was dead. No behavior change.

## 2.0.0 (2026-12-21)

Final release, alongside Swift-JSON 2.0.0. Same API as 2.0.0-beta.1.

- Depends on the final Swift-JSON 2.0.0 (`from: "2.0.0"`, was `from: "2.0.0-beta.1"`).

## 2.0.0-beta.1 (2026-12-20)

First release, alongside Swift-JSON 2.0.0-beta.1.

- `@JSONCodable` and `@JSONName`: `JSONDecodable`/`JSONEncodable` conformances for
  structs, classes (including subclasses) and enums, following synthesized
  `Codable`'s shapes and `CodingKeys` rules.
- `#json`: compile-time checked JSON literals.
- `#jsonPath`: compile-time checked RFC 9535 JSONPath queries.
- Requires Swift 6.2 or later; depends on Swift-JSON `from: "2.0.0-beta.1"` and
  swift-syntax 602 to 604.
