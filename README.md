<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Documentation/Identity/dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="Documentation/Identity/light.svg">
    <img alt="Swift JSON Macros" src="Documentation/Identity/light.png" width="100%">
  </picture>
</h1>

[![CI](https://github.com/ThorFuchs/Swift-JSON-Macros/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ThorFuchs/Swift-JSON-Macros/actions/workflows/ci.yml)
[![Documentation](https://github.com/ThorFuchs/Swift-JSON-Macros/actions/workflows/docs.yml/badge.svg?branch=main)](https://thorfuchs.github.io/Swift-JSON-Macros/)
[![Release](https://img.shields.io/github/v/release/ThorFuchs/Swift-JSON-Macros?sort=semver)](https://github.com/ThorFuchs/Swift-JSON-Macros/releases/latest)
[![Swift 6.2+](https://img.shields.io/badge/Swift-6.2%2B-F05138?logo=swift&logoColor=white)](#requirements)
[![Apple platforms | Linux](https://img.shields.io/badge/platforms-Apple%20%7C%20Linux-555)](#requirements)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue)](LICENSE)

**JSON coding for Swift types, written and checked by the compiler. Built on [Swift-JSON](https://github.com/ThorFuchs/Swift-JSON).**

`@JSONCodable` generates the code that reads and writes a type in one pass, without `Decoder` and `Encoder` containers and without an intermediate tree. `#json` and `#jsonPath` check JSON text and JSONPath queries while your program is compiled, so a typo stops the build.

[Website](https://thorfuchs.github.io/Swift-JSON-Macros/) · [Quick start](#quick-start) · [API reference](https://thorfuchs.github.io/Swift-JSON-Macros/JSONMacros/documentation/jsonmacros/) · [Checked examples](Examples/Gallery) · [Changelog](CHANGELOG.md)

## Quick start

```swift
// Package.swift
.package(url: "https://github.com/ThorFuchs/Swift-JSON-Macros.git", from: "2.0.1"),

// target dependencies
.product(name: "JSONMacros", package: "Swift-JSON-Macros"),
.product(name: "JSONPathMacros", package: "Swift-JSON-Macros"),   // only for #jsonPath
.product(name: "JSONSchemaMacros", package: "Swift-JSON-Macros"), // only for @JSONSchema
```

```swift
import Foundation
import JSONMacros

@JSONCodable
struct User {
    var id: Int
    @JSONName("display_name") var name: String
    var email: String?
}

let data = Data(#"{"id": 7, "display_name": "Ada"}"#.utf8)
let user = try JSONParser().decode(User.self, from: data)
let bytes = try JSONWriter().encode(user)      // {"id":7,"display_name":"Ada"}
```

`JSONMacros` re-exports `JSON`, `JSONPathMacros` re-exports `JSONPath` and `JSONSchemaMacros` re-exports `JSONSchema`, so one import is enough.

## Features

### `@JSONCodable` models

Names, shapes, errors and coding paths follow synthesized `Codable`, and so do the accepted input and the written bytes of Swift-JSON's `Codable` coders.

- **Names.** Members are named like their properties, as `@JSONName` says, or by an existing `CodingKeys` enum, which also sets the order and leaves out what it does not list.
- **Optional members** may be absent or `null` and are left out when `nil`. Everything else is required.
- **Unknown members** are skipped, or rejected with `JSONCodingOptions.unknownMembers = .reject`.
- **Enums** with raw values are coded as that value; others as `{"circle":{"radius":2}}`, `{"rect":{"_0":1,"height":2}}` or `{"empty":{}}`.
- **Classes** work too. A `@JSONCodable` subclass is coded as one flat object, superclass members first.
- **Everywhere.** Nested and generic types, extensions, types isolated to a global actor, and modules with default `MainActor` isolation.

Differences from synthesized `Codable`:

- A property needs an explicit type unless its initial value is a plain literal.
- A typealias for an optional type counts as required, because a macro only sees the spelling.
- A property wrapper is coded through its wrapped value.
- Tuple patterns such as `var (a, b): (Int, Int)` must be split.
- A member name used on two class levels traps when the subclass is first coded.

Read more: [Members, names and defaults](https://thorfuchs.github.io/Swift-JSON-Macros/JSONMacros/documentation/jsonmacros/membersanddefaults/), [Enums and classes](https://thorfuchs.github.io/Swift-JSON-Macros/JSONMacros/documentation/jsonmacros/enumsandclasses/), [Coming from Codable](https://thorfuchs.github.io/Swift-JSON-Macros/JSONMacros/documentation/jsonmacros/comingfromcodable/).

### `#json` literals

```swift
let defaults = #json("""
    {"theme": "dark", "retries": 3, "ratio": 0.25, "tags": ["a", "b"]}
    """)
let settings = #json(#"{"theme": "dark", /* JSONC */ }"#, syntax: .jsonc)
```

A syntax error, a repeated key or an exceeded limit is a compile error at the literal:

```text
error: Invalid JSON: duplicate key (from macro 'json')
```

The program builds the value directly instead of parsing it at run time. Numbers keep their exact spelling and members their order, so the value equals what `JSONParser().parse` returns for the same text.

### `#jsonPath` queries

```swift
import JSONPathMacros

let cheapTitles = #jsonPath("$.store.book[?@.price < 10].title")
let matches = try cheapTitles.evaluate(document)
```

An RFC 9535 query with a mistake does not compile. At run time the plan is compiled once for each query text and shared.

### `@JSONSchema` descriptions

```swift
import JSONMacros
import JSONSchemaMacros

/// A registered person.
@JSONSchema @JSONCodable
struct User {
    var id: Int
    /// The name shown to others.
    @JSONConstraint(.minLength(1)) var name: String
    var email: String?
}

let schema = try User.jsonSchemaDocument()   // ready for JSONSchemaCompiler
```

The schema describes the JSON that `@JSONCodable` and synthesized `Codable` write: the same member names, optional members outside `required`, enums by their raw values or cases. Doc comments become `description`. Types that are used twice or contain themselves become `$defs` entries.

Pass the `JSONCodingOptions` you code with, since they change the JSON: with `dateStrategy = .iso8601` a `Date` is a `date-time` string, and with `unknownMembers = .reject` objects are closed.

## Documentation

The [website](https://thorfuchs.github.io/Swift-JSON-Macros/) has a quick start, complete programs with their real output, guides and the API reference. It documents the latest release. Build it locally with `Scripts/build_site.py`; see [Documentation/Site](Documentation/Site/README.md).

## Requirements

| | |
|---|---|
| Swift | 6.2 or later, Swift 6 language mode |
| Linux | x86_64 and arm64, tested in CI on Swift 6.4; Swift 6.2.3 on x86_64 |
| Apple platforms | macOS 15, iOS 18, tvOS 18, watchOS 11, visionOS 2 or later |
| Swift-JSON | 2.0.0 or later 2.x |
| swift-syntax | 602 to 604 |

The macros live in their own package because they need swift-syntax. Swift-JSON itself has no dependencies.

## The Swift JSON family

| Package | What it does | Links |
|---|---|---|
| **Swift JSON** | The engine: exact values, strict parsing, JSON Schema, JSON Patch, JSONPath, streaming and a command-line tool | [Site](https://thorfuchs.github.io/Swift-JSON/) · [Source](https://github.com/ThorFuchs/Swift-JSON) |
| **Swift JSON Macros** | `@JSONCodable` models without containers, and JSON and JSONPath literals checked while compiling | [Site](https://thorfuchs.github.io/Swift-JSON-Macros/) · [Source](https://github.com/ThorFuchs/Swift-JSON-Macros) |
| **Swift JSON Vapor** | Exact JSON requests, responses and schema validation for Vapor 5 and Vapor 4 | [Site](https://thorfuchs.github.io/Swift-JSON-Vapor/) · [Source](https://github.com/ThorFuchs/Swift-JSON-Vapor) |
| **Swift JSON Hummingbird** | Exact JSON requests, responses and schema validation for Hummingbird 2 | [Site](https://thorfuchs.github.io/Swift-JSON-Hummingbird/) · [Source](https://github.com/ThorFuchs/Swift-JSON-Hummingbird) |

## Contributing

```sh
swift test
Scripts/build_site.py      # website, examples and DocC; warnings are errors
```

See [CONTRIBUTING.md](CONTRIBUTING.md) and [RELEASING.md](RELEASING.md). Questions and help: [SUPPORT.md](SUPPORT.md). Report vulnerabilities privately as described in [SECURITY.md](SECURITY.md). Everyone taking part follows the [code of conduct](CODE_OF_CONDUCT.md).

## License

Apache-2.0. See [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
