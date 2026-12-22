# ``JSONMacros``

Generate JSON coding for Swift types, and check JSON literals while compiling.

## Overview

`@JSONCodable` writes the code that reads and writes a type with
[Swift JSON](https://thorfuchs.github.io/Swift-JSON/). Models decode in one pass over the
bytes and encode straight to them, without `Decoder` and `Encoder` containers and without
an intermediate tree. Names, shapes and errors follow synthesized `Codable`.

`#json` turns JSON text into a `JSON` value while compiling. A typo in the text is a
compile error, not a crash at launch.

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
let bytes = try JSONWriter().encode(user)
```

`JSONMacros` re-exports `JSON`, so one import is enough. For checked JSONPath queries, see
[JSONPathMacros](https://thorfuchs.github.io/Swift-JSON-Macros/JSONPathMacros/documentation/jsonpathmacros/).

## Topics

### Essentials

- <doc:GettingStarted>
- <doc:MembersAndDefaults>
- <doc:EnumsAndClasses>
- <doc:ComingFromCodable>

### Models

- ``JSONCodable()``
- ``JSONName(_:)``

### Literals

- <doc:CheckedLiterals>
- ``json(_:syntax:)``
