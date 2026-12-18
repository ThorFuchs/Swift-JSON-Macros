// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSONMacros
import JSONMacrosPlugin
import SwiftSyntaxMacroExpansion
import SwiftSyntaxMacrosGenericTestSupport
import Testing

private let literalSpecs: [String: MacroSpec] = ["json": MacroSpec(type: JSONLiteralMacro.self)]

/// The value `#json` builds equals what the parser returns at run time, down to the
/// written bytes (number spellings, member order, escapes).
@Test func jsonLiteralsMatchTheParser() throws {
    let cases: [(JSON, String)] = [
        (#json(#"{"name":"Ada","age":36,"admin":true,"tags":["math","engines"],"boss":null}"#),
         #"{"name":"Ada","age":36,"admin":true,"tags":["math","engines"],"boss":null}"#),
        (#json(#"[1.50, -0, 1e400, 12345678901234567890123, 2.5E-3, -7]"#),
         #"[1.50, -0, 1e400, 12345678901234567890123, 2.5E-3, -7]"#),
        (#json(#"{"quote\"":"line\nbreak \\ \u0001 \u00e9 \ud83d\ude00 \u2028","z":{},"a":[]}"#),
         #"{"quote\"":"line\nbreak \\ \u0001 \u00e9 \ud83d\ude00 \u2028","z":{},"a":[]}"#),
        (#json("\"plain\""), #""plain""#),
        (#json("true"), "true"),
        (#json(" null "), "null"),
        (#json("""
            {
              "nested": {"deep": [[[{"x": 1}]]]},
              "emoji": "😀"
            }
            """), "{\"nested\": {\"deep\": [[[{\"x\": 1}]]]}, \"emoji\": \"😀\"}"),
    ]
    for (built, text) in cases {
        let parsed = try JSONParser().parse(text)
        #expect(built == parsed, "\(text)")
        #expect(try JSONWriter().write(built) == JSONWriter().write(parsed), "\(text)")
    }
}

@Test func jsonLiteralsAcceptJSONC() throws {
    let settings = #json("""
        {
          // comments and trailing commas
          "theme": "dark", /* block */
          "sizes": [1, 2,],
        }
        """, syntax: .jsonc)
    #expect(settings == (try JSONParser().parse(#"{"theme":"dark","sizes":[1,2]}"#)))
}

@Test func expansionOfAJSONLiteral() {
    assertMacroExpansion(
        #"""
        let value = #json(#"{"a":[1.5,true,null],"b":"x","c":{}}"#)
        """#,
        expandedSource: #"""
        let value = JSON.object(JSONObject(dictionaryLiteral: ("a", JSON.array([JSON.number(_JSONMacroSupport.number("1.5")), JSON.boolean(true), JSON.null])), ("b", JSON.string("x")), ("c", JSON.object([:] as JSONObject))))
        """#,
        macroSpecs: literalSpecs,
        failureHandler: { Issue.record(Comment(rawValue: $0.message + "\n" + "\($0)")) }
    )
}

@Test func jsonLiteralErrorsPointIntoTheLiteral() {
    // Line 1: `let a = #json(#"` puts the value at column 17.
    assertMacroExpansion(
        #"""
        let a = #json(#"{"a":1,,"b":2}"#)
        let b = #json(#"{"k":1,"k":2}"#)
        let c = #json("""
            {
              "ok": true,
              "bad": tru
            }
            """)
        let d = #json("[1, 2")
        let e = #json("{\"a\": x}")
        """#,
        expandedSource: #"""
        let a = JSON.null
        let b = JSON.null
        let c = JSON.null
        let d = JSON.null
        let e = JSON.null
        """#,
        diagnostics: [
            DiagnosticSpec(message: "Invalid JSON: unexpected character", line: 1, column: 24),
            DiagnosticSpec(message: "Invalid JSON: duplicate key", line: 2, column: 24),
            DiagnosticSpec(message: "Invalid JSON: unexpected character", line: 6, column: 17),
            DiagnosticSpec(message: "Invalid JSON: the value ends too early", line: 9, column: 21),
            // Escapes make the source differ from the value: the whole literal is marked.
            DiagnosticSpec(message: "Invalid JSON: unexpected character", line: 10, column: 15),
        ],
        macroSpecs: literalSpecs,
        failureHandler: { Issue.record(Comment(rawValue: $0.message + "\n" + "\($0)")) }
    )
}

@Test func jsonLiteralArgumentDiagnostics() {
    assertMacroExpansion(
        #"""
        let a = #json("\(x)")
        let b = #json("{}", syntax: mode)
        """#,
        expandedSource: #"""
        let a = JSON.null
        let b = JSON.null
        """#,
        diagnostics: [
            DiagnosticSpec(message: "#json needs a string literal without interpolation", line: 1, column: 9),
            DiagnosticSpec(message: "#json reads the syntax only as .strict or .jsonc", line: 2, column: 29),
        ],
        macroSpecs: literalSpecs,
        failureHandler: { Issue.record(Comment(rawValue: $0.message + "\n" + "\($0)")) }
    )
}
