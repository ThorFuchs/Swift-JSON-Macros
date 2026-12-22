// SPDX-License-Identifier: Apache-2.0
import JSONMacros
import JSONPathMacros

let order = #json("""
    {"items": [{"sku": "A-100", "price": 4.95}, {"sku": "B-200", "price": 12}]}
    """)

let cheap = #jsonPath("$.items[?@.price < 5].sku")
for match in try cheap.evaluate(order) {
    print(try JSONWriter().writeString(match.value))
}
