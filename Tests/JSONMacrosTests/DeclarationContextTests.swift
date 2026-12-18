// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSONMacros
import JSONMacrosPlugin
import SwiftSyntaxMacroExpansion
import SwiftSyntaxMacrosGenericTestSupport
import Testing

// Types in the declaration contexts Codable supports: actor-isolated types, types nested
// in generic types and extensions, and types that list the coding protocols themselves.

@JSONCodable @MainActor
struct IsolatedPoint: Equatable { var x: Int; var tags: [String] }

@JSONCodable @MainActor
final class IsolatedBox { var value: Int; init(value: Int) { self.value = value } }

enum Catalog<Element> {
    @JSONCodable
    struct Entry: Equatable { var id: Int; var note: String? }
    @JSONCodable
    enum Kind: Equatable { case one(Int), none }
}

enum Namespace {}
extension Namespace {
    @JSONCodable
    struct Nested: Equatable { var id: Int }
}

/// Types named relative to the enclosing type, as nested models usually are.
enum Venue {
    @JSONCodable struct Area: Equatable { var id: Int }
    @JSONCodable struct Seat: Equatable { var area: Area; var spare: [Area]? }
    @JSONCodable enum Spot: Equatable { case at(Area), nowhere }
    @JSONCodable struct Row: Equatable { var seats: [Seat]; var next: [Self]? }
}

@propertyWrapper
struct Clamped: Equatable {
    var value: Int
    init(wrappedValue: Int) { value = min(max(wrappedValue, 0), 10) }
    var wrappedValue: Int { get { value } set { value = min(max(newValue, 0), 10) } }
}

/// Property wrappers are coded through their wrapped value.
@JSONCodable
struct Wrapped: Equatable { @Clamped var level: Int; var name: String }

@JSONCodable
class WrappedRoot { @Clamped var level: Int; init(level: Int) { self.level = level } }

/// One annotation for several bindings types all of them, as in Swift.
@JSONCodable
struct SharedAnnotation: Equatable { var a, b: Int; var c = 1, d: String }

@JSONCodable
struct Listed: JSONDecodable, JSONEncodable, Equatable { var id: Int }

@JSONCodable
struct HalfListed: JSONEncodable, Equatable { var id: Int }

@JSONCodable
enum ListedState: String, JSONDecodable { case on, off }

@JSONCodable
class ListedRoot: JSONDecodable, JSONEncodable {
    var id: Int
    init(id: Int) { self.id = id }
}

private func text(_ data: Data) -> String { String(decoding: data, as: UTF8.self) }

nonisolated private func decodeIsolatedPoint(_ input: String) throws -> IsolatedPoint {
    try JSONParser().decode(IsolatedPoint.self, from: Data(input.utf8))
}

@Test func globalActorStructsCodeFromAnyIsolation() throws {
    let point = try decodeIsolatedPoint(#"{"x":1,"tags":["a"]}"#)
    #expect(point == IsolatedPoint(x: 1, tags: ["a"]))
    #expect(text(try JSONWriter().encode(point)) == #"{"x":1,"tags":["a"]}"#)
}

@MainActor @Test func globalActorClassesGetIsolatedConformances() throws {
    let box = try JSONParser().decode(IsolatedBox.self, from: Data(#"{"value":7}"#.utf8))
    #expect(box.value == 7)
    #expect(text(try JSONWriter().encode(box)) == #"{"value":7}"#)
}

@Test func typesInGenericContextsAndExtensions() throws {
    let entry = Catalog<Int>.Entry(id: 1, note: "n")
    let bytes = try JSONWriter().encode(entry)
    #expect(text(bytes) == #"{"id":1,"note":"n"}"#)
    #expect(try JSONParser().decode(Catalog<Int>.Entry.self, from: bytes) == entry)
    #expect(try JSONParser().decode(Catalog<String>.Entry.self, from: bytes) == Catalog<String>.Entry(id: 1, note: "n"))
    let kinds: [Catalog<Int>.Kind] = [.one(2), .none]
    let kindBytes = try JSONWriter().encode(kinds)
    #expect(text(kindBytes) == #"[{"one":{"_0":2}},{"none":{}}]"#)
    #expect(try JSONParser().decode([Catalog<Int>.Kind].self, from: kindBytes) == kinds)
    let nested = Namespace.Nested(id: 3)
    #expect(try JSONParser().decode(Namespace.Nested.self, from: try JSONWriter().encode(nested)) == nested)
}

@Test func explicitlyListedConformancesGetMembers() throws {
    let data = Data(#"{"id":4}"#.utf8)
    #expect(try JSONParser().decode(Listed.self, from: data) == Listed(id: 4))
    #expect(try JSONWriter().encode(Listed(id: 4)) == data)
    #expect(try JSONParser().decode(HalfListed.self, from: data) == HalfListed(id: 4))
    #expect(try JSONWriter().encode(HalfListed(id: 4)) == data)
    #expect(try JSONParser().decode([ListedState].self, from: Data(#"["on","off"]"#.utf8)) == [.on, .off])
    #expect(try JSONParser().decode(ListedRoot.self, from: data).id == 4)
    #expect(try JSONWriter().encode(ListedRoot(id: 4)) == data)
}

@Test func siblingNestedTypesResolve() throws {
    let row = Venue.Row(seats: [Venue.Seat(area: .init(id: 1), spare: nil)], next: [Venue.Row(seats: [], next: nil)])
    let bytes = try JSONWriter().encode(row)
    #expect(text(bytes) == #"{"seats":[{"area":{"id":1}}],"next":[{"seats":[]}]}"#)
    #expect(try JSONParser().decode(Venue.Row.self, from: bytes) == row)
    let spots: [Venue.Spot] = [.at(.init(id: 2)), .nowhere]
    #expect(try JSONParser().decode([Venue.Spot].self, from: try JSONWriter().encode(spots)) == spots)
}

@Test func propertyWrappersCodeTheirWrappedValue() throws {
    let wrapped = try JSONParser().decode(Wrapped.self, from: Data(#"{"level":42,"name":"n"}"#.utf8))
    #expect(wrapped.level == 10)
    #expect(text(try JSONWriter().encode(wrapped)) == #"{"level":10,"name":"n"}"#)
    let root = try JSONParser().decode(WrappedRoot.self, from: Data(#"{"level":-3}"#.utf8))
    #expect(text(try JSONWriter().encode(root)) == #"{"level":0}"#)
}

@Test func bindingsShareTheirAnnotation() throws {
    let value = SharedAnnotation(a: 1, b: 2, c: 3, d: "x")
    let bytes = try JSONWriter().encode(value)
    #expect(text(bytes) == #"{"a":1,"b":2,"c":3,"d":"x"}"#)
    #expect(try JSONParser().decode(SharedAnnotation.self, from: bytes) == value)
}

private struct CacheOwner<T> {}

@Test func generatedStaticsInGenericContextsAreBuiltOnce() {
    let first = _JSONMacroSupport.cached(CacheOwner<Int>.self, 0) { JSONFieldTable(["a"]) }
    let again = _JSONMacroSupport.cached(CacheOwner<Int>.self, 0) { JSONFieldTable(["b"]) }
    #expect(first === again)
    let other = _JSONMacroSupport.cached(CacheOwner<Int>.self, 7) { JSONFieldTable(["b"]) }
    #expect(first !== other)
    let specialized = _JSONMacroSupport.cached(CacheOwner<String>.self, 0) { JSONFieldTable(["c"]) }
    #expect(first !== specialized)
}

@Test func diagnosticsForTuplePatterns() {
    assertMacroExpansion(
        """
        @JSONCodable
        struct Pair {
            var (a, b): (Int, Int)
        }
        """,
        expandedSource: """
        struct Pair {
            var (a, b): (Int, Int)
        }
        """,
        diagnostics: [
            DiagnosticSpec(message: "@JSONCodable needs one stored property per name; split this tuple pattern", line: 3, column: 9),
        ],
        macroSpecs: ["JSONCodable": MacroSpec(type: JSONCodableMacro.self, conformances: ["JSONDecodable", "JSONEncodable"]),
                     "JSONName": MacroSpec(type: JSONNameMacro.self)],
        failureHandler: { Issue.record(Comment(rawValue: $0.message + "\n" + "\($0)")) }
    )
}
