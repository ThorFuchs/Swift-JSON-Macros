// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSONMacros
import JSONSchemaMacros

/// One line of an order.
@JSONSchema @JSONCodable
struct OrderLine {
    var sku: String
    /// How many to send.
    @JSONConstraint(.minimum(1)) var quantity: Int
    var note: String?
}

let document = try OrderLine.jsonSchemaDocument()
let pretty = JSONWriter(options: .init(indentation: 2))
print(try pretty.writeString(document.raw))

let schema = try JSONSchemaCompiler().compile(document)
for text in [#"{"sku": "A-1", "quantity": 2}"#, #"{"sku": "A-1", "quantity": 0}"#] {
    let result = try JSONSchemaValidator().validate(JSONParser().parse(text), against: schema)
    print(text, result.isValid ? "is valid" : "is not valid: \(result.issues[0].instanceLocation.string)")
}
