// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSONMacros

@JSONCodable
enum Status: String {
    case open, shipped = "in_transit"
}

@JSONCodable
enum OrderEvent {
    case created(id: Int, status: Status)
    case discounted(Double)
    case cancelled
}

let events: [OrderEvent] = [.created(id: 7, status: .shipped), .discounted(2.5), .cancelled]
for event in events {
    print(String(decoding: try JSONWriter().encode(event), as: UTF8.self))
}

let data = Data(#"{"created":{"id":8,"status":"open"}}"#.utf8)
print(try JSONParser().decode(OrderEvent.self, from: data))
