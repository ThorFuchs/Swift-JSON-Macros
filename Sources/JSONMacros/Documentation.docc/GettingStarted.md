# Getting started

Add the package, annotate a type, and decode and encode it.

## Overview

### Add the dependency

In `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/ThorFuchs/Swift-JSON-Macros.git", from: "2.0.1"),
],
targets: [
    .target(name: "App", dependencies: [
        .product(name: "JSONMacros", package: "Swift-JSON-Macros"),
    ]),
]
```

The package needs Swift 6.2 or later. Xcode asks once whether you trust the macros of a
package; the command line does not ask.

### Annotate a type

```swift
import Foundation
import JSONMacros

@JSONCodable
struct User {
    var id: Int
    @JSONName("display_name") var name: String
    var email: String?
}
```

### Decode and encode it

```swift
let data = Data(#"{"id": 7, "display_name": "Ada"}"#.utf8)
let user = try JSONParser().decode(User.self, from: data)

let bytes = try JSONWriter().encode(user)
// {"id":7,"display_name":"Ada"}
```

The parser is as strict as everywhere in Swift JSON: a repeated key, invalid UTF-8 or text
after the value is an error, and limits on size, depth and work are finite by default.

### Keep numbers exact

A `Double` property gets the nearest binary value. Use `JSONNumber` where every digit counts:

```swift
@JSONCodable
struct Invoice {
    var number: Int64
    var amount: JSONNumber
}
```

`amount` then holds `0.10000000000000000001` exactly.

### Next

- <doc:MembersAndDefaults> explains names, optional members and unknown members.
- <doc:EnumsAndClasses> shows the JSON of enums and subclasses.
- <doc:ComingFromCodable> lists the differences from synthesized `Codable`.
