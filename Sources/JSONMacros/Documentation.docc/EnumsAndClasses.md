# Enums and classes

See which JSON the macro reads and writes for enums, classes and subclasses.

## Overview

### Enums with raw values

An enum with a `String`, integer, floating-point or `Bool` raw value is coded as that value.
An unknown value is an error, as with `Codable`.

```swift
@JSONCodable
enum Status: String {
    case open, shipped = "in_transit"
}
```

### Other enums

Enums with associated values have the shape of synthesized `Codable`:

```swift
@JSONCodable
enum OrderEvent {
    case created(id: Int, status: Status)
    case discounted(Double)
    case cancelled
}
```

| Value | JSON |
|---|---|
| `.created(id: 7, status: .shipped)` | `{"created":{"id":7,"status":"in_transit"}}` |
| `.discounted(2.5)` | `{"discounted":{"_0":2.5}}` |
| `.cancelled` | `{"cancelled":{}}` |

`CodingKeys` renames and selects cases. Encoding a case that it does not list throws
`EncodingError.invalidValue`. An enum named after a case, such as `CreatedCodingKeys`,
renames and selects the associated values of that case. A value that it does not list needs a
default and keeps it when decoding.

### Classes

The macro adds an initializer to the class body; it is `required` unless the class is
`final`.

A `@JSONCodable` subclass of a `@JSONCodable` class is coded as one flat object, with the
members of the superclass first. Encoding through the superclass type writes the members of
the actual object. Synthesized `Codable` has no subclass synthesis; this follows the pattern
that is usually written by hand.

> Important: A member name that two levels of a class hierarchy use traps when the subclass is
> first coded. The macro sees one class at a time and cannot report it while compiling.

### Actors and isolation

Structs and enums decode and encode from any isolation, also in a module with default
`MainActor` isolation. A class that is isolated to a global actor gets an isolated
conformance.
