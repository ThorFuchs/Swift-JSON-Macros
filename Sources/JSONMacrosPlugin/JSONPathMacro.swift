// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONPath
import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxMacros

/// `#jsonPath("...")`: compiles the query while building, reports a refusal at its
/// column, and expands to the plan shared at run time.
public struct JSONPathMacro: ExpressionMacro {
    public static func expansion(of node: some FreestandingMacroExpansionSyntax,
                                 in context: some MacroExpansionContext) throws -> ExprSyntax {
        guard let literal = node.arguments.first?.expression.as(StringLiteralExprSyntax.self),
              let query = literal.representedLiteralValue else {
            context.diagnose(Diagnostic(node: node, message: JSONMacroMessage(
                message: "#jsonPath needs a string literal without interpolation", id: "path-literal")))
            return "_JSONPathMacroSupport.query(\"$\")"
        }
        do {
            _ = try JSONPathCompiler().compile(query)
        } catch let failure as JSONPathCompilationFailure {
            let position = JSONLiteralMacro.sourcePosition(ofByte: Int(failure.byteOffset), in: literal, text: query)
            let reason = switch failure.reason {
            case .invalidSyntax: "invalid syntax"
            case .integerOutOfRange: "integer outside the interoperable range"
            case .nestingLimit: "nested too deeply"
            }
            context.diagnose(Diagnostic(node: literal, position: position, message: JSONMacroMessage(
                message: "Invalid JSONPath: \(reason)", id: "path-invalid")))
        } catch {
            context.diagnose(Diagnostic(node: literal, message: JSONMacroMessage(
                message: "Invalid JSONPath: \(error)", id: "path-invalid")))
        }
        return "_JSONPathMacroSupport.query(\(raw: JSONLiteralMacro.swiftString(query)))"
    }
}
