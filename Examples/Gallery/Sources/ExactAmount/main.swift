// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSONMacros

@JSONCodable
struct Invoice {
    var number: Int64
    var amount: JSONNumber
    var rate: Double
}

let data = Data(#"{"number": 9007199254740993, "amount": 0.10000000000000000001, "rate": 0.19}"#.utf8)
let invoice = try JSONParser().decode(Invoice.self, from: data)
print("number: \(invoice.number)")
print("amount: \(try invoice.amount.numericText())")
print("rate:   \(invoice.rate)")
