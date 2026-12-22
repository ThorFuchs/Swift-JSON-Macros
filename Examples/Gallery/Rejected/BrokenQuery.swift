import JSONPathMacros

let cheap = #jsonPath("$.items[?@.price < ].sku")
