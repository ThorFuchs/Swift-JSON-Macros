// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSONMacros

@JSONCodable
struct User {
    var id: Int
    @JSONName("display_name") var name: String
    var email: String?
}

let data = Data(#"{"id": 7, "display_name": "Ada", "team": "core"}"#.utf8)

let user = try JSONParser().decode(User.self, from: data)
print("name:  \(user.name)")
print("email: \(user.email ?? "none")")

let written = try JSONWriter().encode(user)
print(String(decoding: written, as: UTF8.self))
