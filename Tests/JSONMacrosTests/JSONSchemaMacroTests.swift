// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSONMacros
import JSONMacrosPlugin
import JSONSchemaMacros
import SwiftSyntaxMacroExpansion
import SwiftSyntaxMacrosGenericTestSupport
import Testing

/// A registered person,
/// seen from outside.
///
/// - Has one address.
@JSONSchema @JSONCodable
struct SchemaUser: Codable, Equatable {
    var id: UInt8
    /** The name shown
      * to others. */
    @JSONConstraint(.minLength(1), .maxLength(80)) @JSONConstraint(.pattern("^\\S")) var name: String
    // Not a doc comment.
    @JSONName("e_mail") @JSONConstraint(.format("email")) var email: String?
    @JSONConstraint(.minimum(0.5), .exclusiveMaximum(10)) var score = 1.5
    var kind: Kind
    var home: SchemaAddress
    /// Where parcels go.
    var parcels: SchemaAddress?
    @JSONConstraint(.maxItems(3), .uniqueItems) var tags: Set<String>
    let version = 2
    var described: String { name }
    static let shared = 1

    // Named relative to the enclosing type.
    /// What someone may do.
    @JSONSchema @JSONCodable
    enum Kind: String, Codable { case admin, `default`, guest = "visitor" }

    enum CodingKeys: String, CodingKey { case id, name, email = "e_mail", score, kind, home, parcels, tags, version }
}
@JSONSchema @JSONCodable
struct SchemaAddress: Codable, Equatable { var city: String }

@JSONSchema @JSONCodable
struct SchemaTree: Codable, Equatable {
    var children: [SchemaTree]
    var byName: [String: SchemaTree]?
    var links: [SchemaLink?]
}
@JSONSchema @JSONCodable
struct SchemaLink: Codable, Equatable { var to: SchemaTree; var next: [SchemaLink] }

@JSONSchema @JSONCodable
struct SchemaPage<Element: JSONSchemaDescribable & JSONDecodable & JSONEncodable> { var items: [Element]; var größe: Größe }
@JSONSchema @JSONCodable
struct Größe { var w: Int }

@JSONSchema @JSONCodable
enum SchemaEvent: Codable, Equatable {
    /// Moved by a distance.
    case move(x: Double, Double?), rename(to: String)
    case stop
    case hidden
    enum CodingKeys: String, CodingKey { case move, rename = "renamed", stop }
    enum RenameCodingKeys: String, CodingKey { case to = "new" }
}
@JSONSchema enum SchemaLevel: Int { case low = 0x10, middle, high, minus = -3, next }
@JSONSchema enum SchemaCount: UInt64 { case none, one, huge = 18_446_744_073_709_551_615 }
@JSONSchema enum SchemaRatio: Double { case half = 0.5, tenth = 0.1, two = 2 }

private func text(_ type: any JSONSchemaDescribable.Type, _ options: JSONCodingOptions = .init()) throws -> String {
    let document = try type.jsonSchemaDocument(options: options)
    _ = try JSONSchemaCompiler().compile(document)
    let raw = document.raw
    #expect(raw["$schema"] == "https://json-schema.org/draft/2020-12/schema")
    return String(raw.description.dropFirst(1 + #""$schema":"https://json-schema.org/draft/2020-12/schema","#.utf8.count))
}

@Test func schemaDescribesAStruct() throws {
    #expect(try text(SchemaUser.self) == #"""
        "type":"object","description":"A registered person, seen from outside.\u000a\u000a- Has one address.","properties":{"id":{"type":"integer","minimum":0,"maximum":255},"name":{"type":"string","description":"The name shown to others.","minLength":1,"maxLength":80,"pattern":"^\\S"},"e_mail":{"type":"string","format":"email"},"score":{"type":"number","minimum":0.5,"exclusiveMaximum":10},"kind":{"$ref":"#/$defs/Kind"},"home":{"$ref":"#/$defs/SchemaAddress"},"parcels":{"$ref":"#/$defs/SchemaAddress","description":"Where parcels go."},"tags":{"type":"array","items":{"type":"string"},"uniqueItems":true,"maxItems":3},"version":{"type":"integer"}},"required":["id","name","score","kind","home","tags"],"$defs":{"Kind":{"type":"string","description":"What someone may do.","enum":["admin","default","visitor"]},"SchemaAddress":{"type":"object","properties":{"city":{"type":"string"}},"required":["city"]}}}
        """#)
}

@Test func schemaRefersToTypesThatContainThemselves() throws {
    #expect(try text(SchemaTree.self) == ##"""
        "type":"object","properties":{"children":{"type":"array","items":{"$ref":"#"}},"byName":{"type":"object","additionalProperties":{"$ref":"#"}},"links":{"type":"array","items":{"anyOf":[{"$ref":"#/$defs/SchemaLink"},{"type":"null"}]}}},"required":["children","links"],"$defs":{"SchemaLink":{"type":"object","properties":{"to":{"$ref":"#"},"next":{"type":"array","items":{"$ref":"#/$defs/SchemaLink"}}},"required":["to","next"]}}}
        """##)
    #expect(try text([SchemaTree].self).hasPrefix(##""type":"array","items":{"$ref":"#/$defs/SchemaTree"},"$defs":{"SchemaTree":{"type":"object","properties":{"children":{"type":"array","items":{"$ref":"#/$defs/SchemaTree"}}"##))
}

@Test func schemaNamesGenericAndForeignTypes() throws {
    #expect(try text([String: SchemaPage<[SchemaAddress]>].self) == ##"""
        "type":"object","additionalProperties":{"$ref":"#/$defs/SchemaPage_Array_SchemaAddress"},"$defs":{"SchemaPage_Array_SchemaAddress":{"type":"object","properties":{"items":{"type":"array","items":{"type":"array","items":{"$ref":"#/$defs/SchemaAddress"}}},"größe":{"$ref":"#/$defs/Gr%C3%B6%C3%9Fe"}},"required":["items","größe"]},"SchemaAddress":{"type":"object","properties":{"city":{"type":"string"}},"required":["city"]},"Größe":{"type":"object","properties":{"w":{"type":"integer"}},"required":["w"]}}}
        """##)
}

@Test func schemaDescribesEnums() throws {
    #expect(try text(SchemaEvent.self) == #"""
        "anyOf":[{"type":"object","properties":{"move":{"type":"object","description":"Moved by a distance.","properties":{"x":{"type":"number"},"_1":{"type":"number"}},"required":["x"]}},"required":["move"],"additionalProperties":false},{"type":"object","properties":{"renamed":{"type":"object","description":"Moved by a distance.","properties":{"new":{"type":"string"}},"required":["new"]}},"required":["renamed"],"additionalProperties":false},{"type":"object","properties":{"stop":{"type":"object","properties":{}}},"required":["stop"],"additionalProperties":false}]}
        """#)
    #expect(try text(SchemaLevel.self) == #""type":"integer","enum":[16,17,18,-3,-2]}"#)
    #expect(SchemaLevel.next.rawValue == -2)
    #expect(try text(SchemaCount.self) == #""type":"integer","enum":[0,1,18446744073709551615]}"#)
    #expect(try text(SchemaRatio.self) == #""type":"number","enum":[0.5,0.1,2.0]}"#)
    #expect(try text(SchemaUser.Kind?.self) == ##""anyOf":[{"$ref":"#/$defs/Kind"},{"type":"null"}],"$defs":{"Kind":{"type":"string","description":"What someone may do.","enum":["admin","default","visitor"]}}}"##)
}

@JSONSchema @JSONCodable
struct SchemaValues: Codable, Equatable {
    var date: Date
    var data: Data
    var url: URL
    var amount: Decimal
    var exact: JSONNumber
    var any: JSON
    var ratio: Double
    var flags: [Bool?]
    var small: Int8
}

/// Whatever the options, what the coders write is valid.
@Test func encodedValuesAreValid() throws {
    let user = SchemaUser(id: 255, name: "A", email: nil, score: 2, kind: .guest, home: .init(city: "X"), parcels: .init(city: "Y"), tags: ["a", "b"])
    let tree = SchemaTree(children: [.init(children: [], links: [])], byName: ["a": .init(children: [], links: [nil])],
                          links: [.init(to: .init(children: [], links: []), next: [])])
    let events: [SchemaEvent] = [.move(x: 1, nil), .move(x: 1, 2), .rename(to: "n"), .stop]
    let values = SchemaValues(date: Date(timeIntervalSince1970: 1.5), data: Data([1, 255]), url: URL(string: "https://a.test/b")!, amount: 1.25,
                              exact: JSONNumber(integer: 7), any: ["a": nil], ratio: 0.5, flags: [true, nil], small: -128)
    var infinite = values; infinite.ratio = .infinity

    func check<Value: Codable & JSONEncodable & JSONSchemaDescribable>(_ value: Value, _ options: JSONCodingOptions, _ label: String) throws {
        let plan = try JSONSchemaCompiler().compile(Value.jsonSchemaDocument(options: options))
        let validator = JSONSchemaValidator(options: .init(formatAssertion: true))
        let direct = try JSONWriter().encode(value, coding: options)
        let result = try validator.validate(JSONParser().parse(direct), against: plan)
        #expect(result.isValid, "\(label): \(String(decoding: direct, as: UTF8.self))")
    }
    var all: [(String, JSONCodingOptions)] = [("default", .init())]
    var options = JSONCodingOptions(); options.dateStrategy = .iso8601; options.dataStrategy = .deferredToData; options.unknownMembers = .reject
    all.append(("strict", options))
    options.dateStrategy = .millisecondsSince1970; options.dataStrategy = .custom(encode: { _ in 1 }, decode: { _ in Data() })
    options.nonFiniteFloats = .convertToString(positiveInfinity: "+", negativeInfinity: "-", nan: "?")
    all.append(("custom", options))
    for (label, options) in all {
        try check(user, options, label); try check(tree, options, label); try check(events, options, label); try check(values, options, label)
    }
    try check(infinite, options, "infinite")
}

@Test func schemaFollowsTheCodingOptions() throws {
    var options = JSONCodingOptions(); options.dateStrategy = .iso8601; options.unknownMembers = .reject
    let schema = try SchemaValues.jsonSchemaDocument(options: options).raw
    #expect(schema["additionalProperties"] == false)
    #expect(schema["properties"]?["date"] == ["type": "string", "format": "date-time"])
    #expect(try SchemaValues.jsonSchemaDocument().raw["properties"]?["date"] == ["type": "number"])
    options.limits[.nodes] = 5
    #expect(throws: (any Error).self) { try SchemaValues.jsonSchemaDocument(options: options) }
}

/// A conformance by hand can describe a type in place or define it.
private struct Color: JSONSchemaDescribable {
    static func jsonSchema(in definitions: inout JSONSchemaDefinitions) -> JSON { ["type": "string", "pattern": "^#[0-9a-f]{6}$"] }
}
@Test func handWrittenSchemasStandInPlace() throws {
    #expect(try text(Color.self) == ##""type":"string","pattern":"^#[0-9a-f]{6}$"}"##)
    #expect(try text(Color?.self) == ##""type":["string","null"],"pattern":"^#[0-9a-f]{6}$"}"##)
}

private let schemaSpecs: [String: MacroSpec] = [
    "JSONSchema": MacroSpec(type: JSONSchemaMacro.self, conformances: ["JSONSchemaDescribable"]), "JSONConstraint": MacroSpec(type: JSONConstraintMacro.self)]
private func problems(_ source: String, _ messages: [String], line: Int = 1, column: Int = 1) -> [String] {
    var found: [String] = []
    assertMacroExpansion(source, expandedSource: "", diagnostics: messages.map { DiagnosticSpec(message: $0, line: line, column: column) }, macroSpecs: schemaSpecs) { failure in
        if !failure.message.hasPrefix("Macro expansion did not produce") { found.append(failure.message) }
    }
    return found
}
@Test func schemaProblemsAreCompileErrors() {
    #expect(problems("@JSONSchema class A { var a: Int = 1 }", ["@JSONSchema applies to structs and enums"]) == [])
    #expect(problems("@JSONSchema class A {}", ["Another message"]) != [])
    #expect(problems("@JSONSchema enum A {}", ["@JSONSchema needs at least one enum case"]) == [])
    #expect(problems("@JSONSchema struct A { var a = make() }", ["@JSONSchema needs an explicit type for 'a'"], column: 28) == [])
    #expect(problems("@JSONSchema struct A { @JSONConstraint(.uniqueItems) func a() {} }", ["@JSONConstraint applies to stored properties"], column: 24) == [])
}
