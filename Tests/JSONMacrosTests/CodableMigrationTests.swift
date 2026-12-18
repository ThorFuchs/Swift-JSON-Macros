// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSONMacros
import JSONMacrosPlugin
import SwiftSyntaxMacroExpansion
import SwiftSyntaxMacrosGenericTestSupport
import Testing

// Existing Codable models that adopt @JSONCodable without other changes.

@JSONCodable
enum Status: String, Codable, Equatable {
    case active, suspended = "on_hold"
}

@JSONCodable
public enum Level: Int, Codable, Equatable {
    case low = 1, high = 3
}

@JSONCodable
struct Order: Codable, Equatable {
    var total: Double
    var id: Int
    var status: Status
    var levels: [Level]
    var note: String?
    var cached: Int = 0          // not in CodingKeys: neither read nor written
    enum CodingKeys: String, CodingKey {
        case id = "order_id"     // CodingKeys order decides the written member order
        case status, levels, note
        case total = "sum"
    }
}

private func codableDecode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T { try JSONParser().decode(type, from: data) }
private func codableEncode<T: Encodable>(_ value: T, _ writer: JSONWriter = JSONWriter()) throws -> Data { try writer.encode(value) }

private func outcome<T>(_ body: () throws -> T) -> String {
    do { return "ok \(try body())" } catch let error as DecodingError {
        switch error {
        case .keyNotFound(let key, let context): return "keyNotFound \(key.stringValue) \(context.codingPath.map(\.stringValue))"
        case .typeMismatch(_, let context): return "typeMismatch \(context.codingPath.map(\.stringValue))"
        case .dataCorrupted(let context):
            return "dataCorrupted \(context.codingPath.map(\.stringValue)) \(context.debugDescription)"
        default: return "\(error)"
        }
    } catch { return "\(error)" }
}

@Test func codingKeysAndRawValueEnumsMatchCodable() throws {
    let data = Data(#"{"sum":9.5,"order_id":4,"status":"on_hold","levels":[3,1],"cached":7,"id":99}"#.utf8)
    let direct = try JSONParser().decode(Order.self, from: data)
    #expect(direct == (try codableDecode(Order.self, data)))
    #expect(direct.id == 4 && direct.total == 9.5 && direct.status == .suspended && direct.cached == 0)
    var sorted = JSONWritingOptions(); sorted.keyOrder = .scalar
    for writer in [JSONWriter(), JSONWriter(options: sorted)] {
        #expect(try writer.encode(direct) == (try codableEncode(direct, writer)))
    }
    #expect(String(decoding: try JSONWriter().encode(direct), as: UTF8.self)
            == #"{"order_id":4,"status":"on_hold","levels":[3,1],"sum":9.5}"#)
    #expect(try JSONWriter().encode(Status.active) == (try codableEncode(Status.active)))
    #expect(try JSONParser().decode([Level].self, from: Data("[1,3]".utf8)) == [.low, .high])
}

@Test func codingKeysAndRawValueEnumsFailLikeCodable() {
    let inputs = [
        #"{"sum":1,"order_id":4,"status":"paused","levels":[]}"#,
        #"{"sum":1,"order_id":4,"status":"active","levels":[1,2]}"#,
        #"{"sum":1,"order_id":4,"status":1,"levels":[]}"#,
        #"{"sum":1,"id":4,"status":"active","levels":[]}"#,
        #"{"sum":1,"order_id":4,"status":"active","levels":[true]}"#,
    ]
    for input in inputs {
        let data = Data(input.utf8)
        #expect(outcome { try JSONParser().decode(Order.self, from: data) } == outcome { try codableDecode(Order.self, data) }, "\(input)")
    }
    let level = Data("2".utf8)
    #expect(outcome { try JSONParser().decode(Level.self, from: level) } == outcome { try codableDecode(Level.self, level) })
}

private let specs: [String: MacroSpec] = [
    "JSONCodable": MacroSpec(type: JSONCodableMacro.self, conformances: ["JSONDecodable", "JSONEncodable"]),
    "JSONName": MacroSpec(type: JSONNameMacro.self),
]

@Test func expansionOfARawValueEnum() {
    assertMacroExpansion(
        """
        @JSONCodable
        public enum Mode: String {
            case on, off
        }
        """,
        expandedSource: #"""
        public enum Mode: String {
            case on, off
        }

        extension Mode: JSONDecodable, JSONEncodable {
            public static func decode(from reader: inout JSONReader) throws -> Self {
                let raw = try reader.decode(String.self)
                guard let value = Self(rawValue: raw) else {
                    throw reader.dataCorrupted("Cannot initialize \(Self.self) from invalid String value \(raw)")
                }
                return value
            }
            public func encode(to emitter: inout JSONEmitter) throws {
                try emitter.encode(self.rawValue)
            }
        }
        """#,
        macroSpecs: specs, indentationWidth: .spaces(4),
        failureHandler: { Issue.record(Comment(rawValue: $0.message + "\n" + "\($0)")) }
    )
}

@Test func diagnosticsForCodingKeys() {
    assertMacroExpansion(
        """
        @JSONCodable
        struct A {
            var a: Int
            var b: Int
            @JSONName("x") var c: Int
            enum CodingKeys: String, CodingKey {
                case a, c = "y", d
            }
        }
        """,
        expandedSource: """
        struct A {
            var a: Int
            var b: Int
            var c: Int
            enum CodingKeys: String, CodingKey {
                case a, c = "y", d
            }
        }
        """,
        diagnostics: [
            DiagnosticSpec(message: "@JSONName(\"x\") disagrees with CodingKeys, which names 'c' \"y\"", line: 5, column: 5),
            DiagnosticSpec(message: "'b' is not in CodingKeys, so it needs a default value", line: 4, column: 9),
            DiagnosticSpec(message: "CodingKeys case 'd' does not match a stored property", line: 7, column: 26),
        ],
        macroSpecs: specs,
        failureHandler: { Issue.record(Comment(rawValue: $0.message + "\n" + "\($0)")) }
    )
}
