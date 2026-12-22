# Checked queries

Find values with a query that the compiler has already checked.

## Overview

### Add the product

```swift
.product(name: "JSONPathMacros", package: "Swift-JSON-Macros"),
```

### Write a query

```swift
import JSONPathMacros

let cheap = #jsonPath("$.items[?@.price < 5].sku")
for match in try cheap.evaluate(order) {
    print(match.value)
}
```

Every match has its value and its exact location, in document order.

### Mistakes are compile errors

```swift
let cheap = #jsonPath("$.items[?@.price < ].sku")
// error: Invalid JSONPath: invalid syntax
```

### At run time

The query is compiled once for each query text and then shared, so using `#jsonPath` inside a
loop or a request handler does not compile it again.

The query must be a string literal without interpolation. For a query that you only know at
run time, use `JSONPathCompiler`; see
[Bounded queries](https://thorfuchs.github.io/Swift-JSON/JSONPath/documentation/documentation/boundedqueries/).
