// SPDX-License-Identifier: Apache-2.0
import JSONMacros
import JSONMacrosPlugin
import JSONPathMacros
import SwiftSyntaxMacroExpansion
import SwiftSyntaxMacrosGenericTestSupport
import Testing

private let pathSpecs: [String: MacroSpec] = ["jsonPath": MacroSpec(type: JSONPathMacro.self)]

@Test func jsonPathQueriesEvaluateLikeRuntimeCompiledOnes() throws {
    let store = #json("""
        {"store": {"book": [
          {"title": "Sayings", "price": 8.95},
          {"title": "Sword", "price": 12.99},
          {"title": "Moby", "price": 8.99}
        ]}}
        """)
    let cheap = #jsonPath("$.store.book[?@.price < 10].title")
    let runtime = try JSONPathCompiler().compile("$.store.book[?@.price < 10].title")
    let matches = try cheap.evaluate(store)
    #expect(matches.map(\.value) == ["Sayings", "Moby"])
    #expect(matches.map(\.normalizedPath) == (try runtime.evaluate(store)).map(\.normalizedPath))
    // The plan is compiled once per query text and shared.
    for _ in 0..<3 { #expect(try #jsonPath("$..price").evaluate(store).count == 3) }
}

@Test func expansionOfAJSONPathQuery() {
    assertMacroExpansion(
        #"""
        let q = #jsonPath("$.a['b\"c']")
        """#,
        expandedSource: #"""
        let q = _JSONPathMacroSupport.query("$.a['b\"c']")
        """#,
        macroSpecs: pathSpecs,
        failureHandler: { Issue.record(Comment(rawValue: $0.message + "\n" + "\($0)")) }
    )
}

@Test func jsonPathErrorsPointIntoTheQuery() {
    assertMacroExpansion(
        #"""
        let a = #jsonPath("$.store..[")
        let b = #jsonPath("$[9007199254740992]")
        let c = #jsonPath("\(name)")
        """#,
        expandedSource: #"""
        let a = _JSONPathMacroSupport.query("$.store..[")
        let b = _JSONPathMacroSupport.query("$[9007199254740992]")
        let c = _JSONPathMacroSupport.query("$")
        """#,
        diagnostics: [
            DiagnosticSpec(message: "Invalid JSONPath: invalid syntax", line: 1, column: 30),
            DiagnosticSpec(message: "Invalid JSONPath: integer outside the interoperable range", line: 2, column: 38),
            DiagnosticSpec(message: "#jsonPath needs a string literal without interpolation", line: 3, column: 9),
        ],
        macroSpecs: pathSpecs,
        failureHandler: { Issue.record(Comment(rawValue: $0.message + "\n" + "\($0)")) }
    )
}
