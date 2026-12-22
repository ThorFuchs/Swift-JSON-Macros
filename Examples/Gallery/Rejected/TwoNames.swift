import JSONMacros

@JSONCodable
struct Account {
    @JSONName("id") var number: Int
    @JSONName("id") var owner: String
}
