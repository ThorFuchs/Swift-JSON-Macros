// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSONMacros
import Testing

// Keeps the statements in README.md and the DocC guides true. The programs in
// Examples/Gallery are checked by Scripts/build_site.py.

@JSONCodable
private struct ListedAccount {
    var id: Int
    var name: String
    var cache: [String] = []

    enum CodingKeys: String, CodingKey {
        case name = "display_name", id
    }
}

@JSONCodable
private struct DefaultedMembers {
    var retries: Int = 3
    var email: String?
    let version = 2
}

@JSONCodable
private struct ExactInvoice {
    var amount: JSONNumber
}

private struct CodableOnly: Codable, Equatable {
    var text: String
}

@JSONCodable
private struct HasCodableOnly {
    var plain: CodableOnly
}

@Suite("Documentation examples")
struct DocumentationExampleTests {
    private func decode<T: JSONDecodable>(_ type: T.Type, _ text: String) throws -> T {
        try JSONParser().decode(type, from: Data(text.utf8))
    }

    private func encode(_ value: some JSONEncodable) throws -> String {
        String(decoding: try JSONWriter().encode(value), as: UTF8.self)
    }

    @Test func codingKeysNameOrderAndSelectMembers() throws {
        let account = try decode(ListedAccount.self, #"{"id":1,"display_name":"Ada","cache":["x"]}"#)
        #expect(account.cache.isEmpty)
        #expect(try encode(account) == #"{"display_name":"Ada","id":1}"#)
    }

    @Test func defaultValuesDoNotMakeMembersOptional() throws {
        #expect(throws: DecodingError.self) { try decode(DefaultedMembers.self, "{}") }
        #expect(throws: DecodingError.self) { try decode(DefaultedMembers.self, #"{"retries":null}"#) }
        let value = try decode(DefaultedMembers.self, #"{"retries":1,"email":null,"version":9}"#)
        #expect(value.email == nil && value.version == 2)
        #expect(try encode(value) == #"{"retries":1,"version":2}"#)
    }

    @Test func jsonNumberKeepsEveryDigit() throws {
        let text = #"{"amount":0.10000000000000000001}"#
        #expect(try encode(decode(ExactInvoice.self, text)) == text)
    }

    @Test func codableOnlyPropertyTypesWork() throws {
        #expect(try decode(HasCodableOnly.self, #"{"plain":{"text":"a"}}"#).plain == CodableOnly(text: "a"))
    }
}
