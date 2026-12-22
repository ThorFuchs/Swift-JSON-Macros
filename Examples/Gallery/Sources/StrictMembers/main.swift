// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSONMacros

@JSONCodable
struct Transfer {
    var from: String
    var to: String
    var cents: Int
}

func check(_ text: String, options: JSONCodingOptions = .init()) {
    do {
        let transfer = try JSONParser().decode(Transfer.self, from: Data(text.utf8), coding: options)
        print("accepted: \(transfer.cents) cents")
    } catch DecodingError.keyNotFound(let key, _) {
        print("missing member: \(key.stringValue)")
    } catch DecodingError.typeMismatch(_, let context) {
        print("wrong type at: \(context.codingPath.map(\.stringValue))")
    } catch DecodingError.dataCorrupted(let context) {
        print("rejected at: \(context.codingPath.map(\.stringValue)), \(context.debugDescription)")
    } catch {
        print("rejected: \(error)")
    }
}

var strict = JSONCodingOptions()
strict.unknownMembers = .reject

check(#"{"from": "A", "to": "B", "cents": 500}"#)
check(#"{"from": "A", "to": "B"}"#)
check(#"{"from": "A", "to": "B", "cents": "500"}"#)
check(#"{"from": "A", "to": "B", "cents": 500, "memo": "x"}"#)
check(#"{"from": "A", "to": "B", "cents": 500, "memo": "x"}"#, options: strict)
