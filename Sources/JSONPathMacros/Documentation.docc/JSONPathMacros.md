# ``JSONPathMacros``

Check JSONPath queries while compiling.

## Overview

`#jsonPath` compiles an RFC 9535 query with
[Swift JSON](https://thorfuchs.github.io/Swift-JSON/) while your program is built. A query
with a syntax error does not compile. At run time you get a `CompiledJSONPath`, ready to
evaluate.

```swift
import JSONPathMacros

let cheap = #jsonPath("$.items[?@.price < 5].sku")
let matches = try cheap.evaluate(order)
```

`JSONPathMacros` re-exports `JSONPath`. For models and JSON literals, see
[JSONMacros](https://thorfuchs.github.io/Swift-JSON-Macros/JSONMacros/documentation/jsonmacros/).

## Topics

### Queries

- <doc:CheckedQueries>
- ``jsonPath(_:)``
