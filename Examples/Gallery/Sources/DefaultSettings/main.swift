// SPDX-License-Identifier: Apache-2.0
import JSONMacros

let settings = #json("""
    {"theme": "dark", "retries": 3, "ratio": 0.250, "tags": ["a", "b"]}
    """)
let commented = #json(#"{"theme": "dark", /* JSONC */ }"#, syntax: .jsonc)

print(try JSONWriter().writeString(settings))
print(try JSONWriter(options: .init(numberStyle: .preserved)).writeString(settings))
print("same theme: \(settings["theme"] == commented["theme"])")
