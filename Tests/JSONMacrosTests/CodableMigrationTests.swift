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
            public nonisolated static func decode(from reader: inout JSONReader) throws -> Self {
                let raw = try reader.decode(String.self)
                guard let value = Self(rawValue: raw) else {
                    throw reader.dataCorrupted("Cannot initialize \(Self.self) from invalid String value \(raw)")
                }
                return value
            }
            public nonisolated func encode(to emitter: inout JSONEmitter) throws {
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

@JSONCodable
final class Profile: Codable, Equatable {
    let id: Int
    var nick: String?
    var orders: [Order]
    init(id: Int, nick: String?, orders: [Order]) { self.id = id; self.nick = nick; self.orders = orders }
    static func == (a: Profile, b: Profile) -> Bool { a.id == b.id && a.nick == b.nick && a.orders == b.orders }
}

/// A non-final, recursive class: the generated initializer is `required`.
@JSONCodable
class TreeNode: Codable, Equatable {
    var name: String
    var children: [TreeNode]
    init(name: String, children: [TreeNode]) { self.name = name; self.children = children }
    static func == (a: TreeNode, b: TreeNode) -> Bool { a.name == b.name && a.children == b.children }
}

@Test func classesMatchCodable() throws {
    let profile = Data(#"{"id":1,"nick":null,"orders":[{"sum":2,"order_id":3,"status":"active","levels":[1]}]}"#.utf8)
    let direct = try JSONParser().decode(Profile.self, from: profile)
    #expect(direct == (try codableDecode(Profile.self, profile)))
    #expect(try JSONWriter().encode(direct) == (try codableEncode(direct)))
    let tree = Data(#"{"name":"root","children":[{"name":"a","children":[]},{"name":"b","children":[{"name":"c","children":[]}]}]}"#.utf8)
    let node = try JSONParser().decode(TreeNode.self, from: tree)
    #expect(node == (try codableDecode(TreeNode.self, tree)))
    #expect(try JSONWriter().encode(node) == tree)
    for input in [#"{"nick":"x","orders":[]}"#, #"{"id":1,"orders":[{"sum":1}]}"#, #"{"id":"1","orders":[]}"#] {
        let data = Data(input.utf8)
        #expect(outcome { try JSONParser().decode(Profile.self, from: data) } == outcome { try codableDecode(Profile.self, data) }, "\(input)")
    }
}

@Test func expansionOfAClass() {
    assertMacroExpansion(
        """
        @JSONCodable
        public class Item {
            public var id: Int
        }
        """,
        expandedSource: """
        public class Item {
            public var id: Int

            public struct _JSONSlots {
                public static let names: [String] = ["id"]
                public static let offset: Int = 0
                public static let fields: JSONFieldTable = JSONFieldTable(names)
                public var _0: Int? = nil
                public init() {
                }
                public mutating func read(_ field: Int, from reader: inout JSONReader) throws {
                    switch field &- Self.offset {
                    case 0:
                        _0 = try reader.decode((Int).self)
                    default:
                        try reader.skipValue()
                    }
                }
            }

            public required convenience init(_jsonReader reader: inout JSONReader) throws {
                var slots = _JSONSlots()
                var object = try reader.beginObject()
                while let field = try reader.nextField(in: _JSONSlots.fields, &object) {
                    try slots.read(field, from: &reader)
                }
                try self.init(_jsonSlots: slots, reader: &reader)
            }

            public init(_jsonSlots slots: _JSONSlots, reader: inout JSONReader) throws {
                guard let _0 = slots._0 else {
                    throw reader.missingField(_JSONSlots.offset &+ 0, in: _JSONSlots.fields)
                }
                self.id = _0
            }

            public func _jsonEncodeMembers(to emitter: inout JSONEmitter) throws {
                try emitter.writeKey(_JSONSlots.offset &+ 0, in: _JSONSlots.fields);
                try emitter.encode(self.id)
            }
        }

        extension Item: JSONDecodable, JSONEncodable {
            public static func decode(from reader: inout JSONReader) throws -> Self {
                try Self(_jsonReader: &reader)
            }
            public func encode(to emitter: inout JSONEmitter) throws {
                try emitter.beginObject()
                try _jsonEncodeMembers(to: &emitter)
                try emitter.endObject()
            }
        }
        """,
        macroSpecs: specs, indentationWidth: .spaces(4),
        failureHandler: { Issue.record(Comment(rawValue: $0.message + "\n" + "\($0)")) }
    )
}

@JSONCodable
indirect enum Shape: Codable, Equatable {
    case empty
    case circle(radius: Double)
    case rect(Double, height: Double, label: String?)
    case group([Shape], name: String)
}

@JSONCodable
struct Drawing: Codable, Equatable {
    var shapes: [Shape]
    var focus: Shape?
}

@Test func enumsWithAssociatedValuesMatchCodable() throws {
    let drawing = Drawing(shapes: [.empty, .circle(radius: 2.5), .rect(1, height: 2, label: nil),
                                   .rect(3, height: 4, label: "door"), .group([.empty, .circle(radius: 1)], name: "g")],
                          focus: .circle(radius: 9))
    let bytes = try JSONWriter().encode(drawing)
    #expect(bytes == (try codableEncode(drawing)))
    var sorted = JSONWritingOptions(); sorted.keyOrder = .scalar
    #expect(try JSONWriter(options: sorted).encode(drawing) == (try codableEncode(drawing, JSONWriter(options: sorted))))
    #expect(try JSONParser().decode(Drawing.self, from: bytes) == drawing)
    #expect(try codableDecode(Drawing.self, bytes) == drawing)
}

@Test func enumsWithAssociatedValuesFailLikeCodable() {
    let inputs = [
        #"{"shapes":[{}]}"#,
        #"{"shapes":[{"empty":{},"circle":{"radius":1}}]}"#,
        #"{"shapes":[{"unknown":{},"empty":{}}]}"#,
        #"{"shapes":[{"unknown":1}]}"#,
        #"{"shapes":[{"circle":{}}]}"#,
        #"{"shapes":[{"circle":{"radius":"x"}}]}"#,
        #"{"shapes":[{"rect":{"_0":1,"height":2,"extra":true}}]}"#,
        #"{"shapes":[{"rect":{"height":2}}]}"#,
        #"{"shapes":[{"empty":[]}]}"#,
        #"{"shapes":[{"empty":null}]}"#,
        #"{"shapes":[1]}"#,
        #"{"shapes":[{"group":{"_0":[{"circle":{"radius":true}}],"name":"g"}}]}"#,
    ]
    for input in inputs {
        let data = Data(input.utf8)
        #expect(outcome { try JSONParser().decode(Drawing.self, from: data) } == outcome { try codableDecode(Drawing.self, data) }, "\(input)")
    }
}

/// Initialized constants and literal-typed properties in a class, against synthesized Codable.
@JSONCodable
final class Tagged: Codable, Equatable {
    let version = 2
    let scale = -1.5
    var count = 0
    var label: String
    init(label: String) { self.label = label }
    static func == (a: Tagged, b: Tagged) -> Bool { a.count == b.count && a.label == b.label }
}

@Test func classConstantsAndInferredLiteralsMatchCodable() throws {
    let value = Tagged(label: "x")
    value.count = 4
    #expect(try JSONWriter().encode(value) == (try codableEncode(value)))
    #expect(String(decoding: try JSONWriter().encode(value), as: UTF8.self) == #"{"version":2,"scale":-1.5,"count":4,"label":"x"}"#)
    for input in [#"{"version":9,"scale":"no","count":4,"label":"x"}"#, #"{"count":4,"label":"x"}"#, #"{"label":"x"}"#] {
        let data = Data(input.utf8)
        #expect(outcome { try JSONParser().decode(Tagged.self, from: data).count } == outcome { try codableDecode(Tagged.self, data).count }, "\(input)")
    }
}

/// Enum CodingKeys as synthesized Codable reads them: a renamed case, a case left
/// out (not writable, not readable), renamed associated values and one left out
/// that keeps its default.
@JSONCodable
enum Command: Codable, Equatable {
    case move(x: Int, y: Int = 5)
    case stop
    case say(String, loud: Bool)
    case reset
    enum CodingKeys: String, CodingKey { case move = "MOVE", say, reset }
    enum MoveCodingKeys: String, CodingKey { case x = "X" }
    enum SayCodingKeys: String, CodingKey { case _0 = "text", loud }
}

private func encodeOutcome(_ body: () throws -> Data) -> String {
    do { return String(decoding: try body(), as: UTF8.self) } catch let error as EncodingError {
        if case .invalidValue(_, let context) = error {
            return "invalidValue \(context.codingPath.map(\.stringValue)) \(context.debugDescription)"
        }
        return "\(error)"
    } catch { return "\(error)" }
}

@Test func enumCodingKeysMatchCodable() throws {
    let commands: [Command] = [.move(x: 1, y: 2), .say("hi", loud: true), .reset]
    for writer in [JSONWriter(), JSONWriter(options: { var o = JSONWritingOptions(); o.keyOrder = .scalar; return o }())] {
        #expect(try writer.encode(commands) == (try codableEncode(commands, writer)))
    }
    #expect(String(decoding: try JSONWriter().encode(commands), as: UTF8.self)
            == #"[{"MOVE":{"X":1}},{"say":{"text":"hi","loud":true}},{"reset":{}}]"#)
    #expect(encodeOutcome { try JSONWriter().encode([Command.reset, .stop]) }
            == encodeOutcome { try codableEncode([Command.reset, .stop]) })
    let inputs = [
        #"{"MOVE":{"X":4}}"#, #"{"MOVE":{"X":4,"y":9}}"#, #"{"MOVE":{"x":4}}"#, #"{"move":{"X":4}}"#,
        #"{"stop":{}}"#, #"{"say":{"text":"a","loud":false}}"#, #"{"say":{"_0":"a","loud":false}}"#,
        #"{"reset":{},"stop":{}}"#, #"{"reset":{},"MOVE":{"X":1}}"#,
    ]
    for input in inputs {
        let data = Data(input.utf8)
        #expect(outcome { try JSONParser().decode(Command.self, from: data) } == outcome { try codableDecode(Command.self, data) }, "\(input)")
    }
}

@Test func diagnosticsForEnumCodingKeys() {
    assertMacroExpansion(
        """
        @JSONCodable
        enum E {
            case a(x: Int, y: Int)
            enum CodingKeys: String, CodingKey {
                case a, b
            }
            enum ACodingKeys: String, CodingKey {
                case x, z
            }
        }
        """,
        expandedSource: """
        enum E {
            case a(x: Int, y: Int)
            enum CodingKeys: String, CodingKey {
                case a, b
            }
            enum ACodingKeys: String, CodingKey {
                case x, z
            }

            enum _JSONTypes {
                typealias _0_0 = Int
                typealias _0_1 = Int
            }
        }
        """,
        diagnostics: [
            DiagnosticSpec(message: "'y' of case 'a' is not in ACodingKeys, so it needs a default value", line: 3, column: 10),
            DiagnosticSpec(message: "ACodingKeys case 'z' does not match an associated value", line: 8, column: 17),
            DiagnosticSpec(message: "CodingKeys case 'b' does not match an enum case", line: 5, column: 17),
        ],
        macroSpecs: specs,
        failureHandler: { Issue.record(Comment(rawValue: $0.message + "\n" + "\($0)")) }
    )
}
