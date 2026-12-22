# Checked JSON literals

Write JSON as JSON, and let the compiler check it.

## Overview

``json(_:syntax:)`` parses its text with Swift JSON while your program is compiled. The
expansion builds the value directly, so nothing is parsed at run time.

```swift
let settings = #json("""
    {"theme": "dark", "retries": 3, "ratio": 0.250, "tags": ["a", "b"]}
    """)
```

The value equals what `JSONParser().parse` returns for the same text: numbers keep their
exact spelling and members keep their order.

### Mistakes are compile errors

```swift
let settings = #json(#"{"theme": "dark", "retries": 3, "theme": "light"}"#)
// error: Invalid JSON: duplicate key
```

The compiler marks the literal. The message names the problem: an unexpected character, a
value that ends too early, a duplicate key, an invalid number, or a document over the
`.balanced` limits.

### Comments and trailing commas

```swift
let settings = #json(#"{"theme": "dark", /* JSONC */ }"#, syntax: .jsonc)
```

### Limits

The text must be a string literal without interpolation. To build JSON from run-time values,
use the literals of `JSON` or the
[JSONValueDSL](https://thorfuchs.github.io/Swift-JSON/JSONValueDSL/documentation/jsonvaluedsl/)
library.
