// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSONMacros
import JSONMacrosPlugin
import SwiftSyntaxMacroExpansion
import SwiftSyntaxMacrosGenericTestSupport
import Testing

@JSONCodable
public struct Address: Codable, Equatable {
    public var street: String
    public var zip: Int?
}

@JSONCodable
public struct Account: Codable, Equatable {
    public var id: UInt64
    @JSONName("display_name") public var name: String
    public var email: String?
    public var tags: [String]
    public var address: Address
    public var history: [Address]?
    public var balance: Decimal
    public var created: Date
    public var settings: [String: Bool]
    let kind = "account"
    var computed: Int { tags.count }
    static let shared = 0
    enum CodingKeys: String, CodingKey {
        case id, name = "display_name", email, tags, address, history, balance, created, settings
    }
}

@JSONCodable
struct Box<Value: Codable & Equatable & JSONDecodable & JSONEncodable>: Codable, Equatable {
    var value: Value
    var values: [Value]?
}

/// The Codable paths, chosen by Codable-only generic contexts.
private func codableDecode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T { try JSONParser().decode(type, from: data) }
private func codableEncode<T: Encodable>(_ value: T, _ writer: JSONWriter = JSONWriter()) throws -> Data { try writer.encode(value) }

@Test func generatedConformancesMatchCodable() throws {
    let text = #"""
    {"id":7,"display_name":"Ada","tags":["a","b"],"address":{"street":"Main","zip":null},
     "history":[{"street":"Old","zip":12345}],"balance":12.50,"created":1000.5,"settings":{"dark":true},"ignored":[1,{"x":2}]}
    """#
    let data = Data(text.utf8)
    let direct = try JSONParser().decode(Account.self, from: data)
    #expect(direct == (try codableDecode(Account.self, data)))
    #expect(direct.name == "Ada" && direct.email == nil && direct.address.zip == nil)
    var sorted = JSONWritingOptions(); sorted.keyOrder = .scalar; sorted.indentation = 2
    for writer in [JSONWriter(), JSONWriter(options: sorted)] {
        #expect(try writer.encode(direct) == (try codableEncode(direct, writer)))
    }
    let box = Box(value: direct.address, values: [direct.address])
    #expect(try JSONWriter().encode(box) == (try codableEncode(box)))
    #expect(try JSONParser().decode(Box<Address>.self, from: try JSONWriter().encode(box)) == box)
}

@Test func generatedConformancesFailLikeCodable() throws {
    let inputs = [
        #"{"id":7,"tags":[],"address":{"street":"x"},"balance":1,"created":0,"settings":{}}"#,
        #"{"id":-1,"display_name":"a","tags":[],"address":{"street":"x"},"balance":1,"created":0,"settings":{}}"#,
        #"{"id":1,"display_name":"a","tags":[1],"address":{"street":"x"},"balance":1,"created":0,"settings":{}}"#,
        #"{"id":1,"display_name":"a","tags":[],"address":{"zip":1},"balance":1,"created":0,"settings":{}}"#,
        #"{"id":1,"display_name":"a","display_name":"b","tags":[],"address":{"street":"x"},"balance":1,"created":0,"settings":{}}"#,
        #"{"id":1,"display_name":"a","tags":[],"address":{"street":"x"},"balance":1,"created":0,"settings":{}"#,
    ]
    func outcome(_ body: () throws -> Account) -> String {
        do { return "ok \(try body())" } catch let error as DecodingError {
            switch error {
            case .keyNotFound(let key, let context): return "keyNotFound \(key.stringValue) \(context.codingPath.map(\.stringValue))"
            case .typeMismatch(_, let context): return "typeMismatch \(context.codingPath.map(\.stringValue))"
            case .dataCorrupted(let context): return "dataCorrupted \(context.codingPath.map(\.stringValue))"
            default: return "\(error)"
            }
        } catch { return "\(error)" }
    }
    for input in inputs {
        let data = Data(input.utf8)
        #expect(outcome { try JSONParser().decode(Account.self, from: data) } == outcome { try codableDecode(Account.self, data) }, "\(input)")
    }
}

@Test func expansionOfASmallStruct() {
    assertMacroExpansion(
        """
        @JSONCodable
        struct Point {
            var x: Double
            @JSONName("why") var y: Double?
        }
        """,
        expandedSource: """
        struct Point {
            var x: Double
            var y: Double?

            enum _JSONTypes {
                typealias _0 = Double
                typealias _1 = Double
            }
        }

        extension Point: JSONDecodable, JSONEncodable {
            nonisolated static let _jsonFields: JSONFieldTable = JSONFieldTable(["x", "why"])
            nonisolated init(_jsonReader reader: inout JSONReader) throws {
                var _0: Self._JSONTypes._0? = nil
                var _1: Self._JSONTypes._1? = nil
                var object = try reader.beginObject()
                while let field = try reader.nextField(in: Self._jsonFields, &object) {
                    switch field {
                    case 0:
                        _0 = try reader.decode((Self._JSONTypes._0).self)
                    case 1:
                        _1 = try reader.decodeNil() ? nil : reader.decode((Self._JSONTypes._1).self)
                    default:
                        try reader.skipValue()
                    }
                }
                guard let _0 else {
                    throw reader.missingField(0, in: Self._jsonFields)
                }
                self.x = _0
                self.y = _1
            }
            nonisolated static func decode(from reader: inout JSONReader) throws -> Self {
                try Self(_jsonReader: &reader)
            }
            nonisolated func encode(to emitter: inout JSONEmitter) throws {
                try emitter.beginObject()
                try emitter.writeKey(0, in: Self._jsonFields);
                try emitter.encode(self.x)
                if let value = self.y {
                    try emitter.writeKey(1, in: Self._jsonFields);
                    try emitter.encode(value)
                }
                try emitter.endObject()
            }
        }
        """,
        macroSpecs: ["JSONCodable": MacroSpec(type: JSONCodableMacro.self, conformances: ["JSONDecodable", "JSONEncodable"]),
                     "JSONName": MacroSpec(type: JSONNameMacro.self)],
        indentationWidth: .spaces(4),
        failureHandler: { Issue.record(Comment(rawValue: $0.message + "\n" + "\($0)")) }
    )
}

@Test func diagnosticsForUnsupportedDeclarations() {
    assertMacroExpansion(
        """
        @JSONCodable
        actor Counter {
            var count: Int
        }
        """,
        expandedSource: """
        actor Counter {
            var count: Int
        }
        """,
        diagnostics: [DiagnosticSpec(message: "@JSONCodable applies to structs, classes and enums", line: 1, column: 1)],
        macroSpecs: ["JSONCodable": MacroSpec(type: JSONCodableMacro.self, conformances: ["JSONDecodable", "JSONEncodable"])],
        failureHandler: { Issue.record(Comment(rawValue: $0.message + "\n" + "\($0)")) }
    )
    assertMacroExpansion(
        """
        @JSONCodable
        struct Inferred {
            var count = 0
            var created = Date()
        }
        """,
        expandedSource: """
        struct Inferred {
            var count = 0
            var created = Date()
        }
        """,
        // A scalar literal implies its type; any other initializer needs an annotation.
        diagnostics: [DiagnosticSpec(message: "@JSONCodable needs an explicit type for 'created'", line: 4, column: 9)],
        macroSpecs: ["JSONCodable": MacroSpec(type: JSONCodableMacro.self, conformances: ["JSONDecodable", "JSONEncodable"])],
        failureHandler: { Issue.record(Comment(rawValue: $0.message + "\n" + "\($0)")) }
    )
}
