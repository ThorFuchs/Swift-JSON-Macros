// SPDX-License-Identifier: Apache-2.0
import JSON
import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxMacros

/// `#json("...")`: parses the literal with Swift-JSON while compiling and expands to
/// the `JSON` value built directly, so the program never parses it at run time and a
/// syntax error is reported at its column in the literal.
public struct JSONLiteralMacro: ExpressionMacro {
    public static func expansion(of node: some FreestandingMacroExpansionSyntax,
                                 in context: some MacroExpansionContext) throws -> ExprSyntax {
        guard let argument = node.arguments.first?.expression,
              let literal = argument.as(StringLiteralExprSyntax.self),
              let text = literal.representedLiteralValue else {
            context.diagnose(Diagnostic(node: node, message: JSONMacroMessage(
                message: "#json needs a string literal without interpolation", id: "json-literal")))
            return "JSON.null"
        }
        var syntax = JSONSyntax.strict
        if let option = node.arguments.first(where: { $0.label?.text == "syntax" })?.expression {
            switch option.trimmedDescription {
            case ".strict", "JSONSyntax.strict": syntax = .strict
            case ".jsonc", "JSONSyntax.jsonc": syntax = .jsonc
            default:
                context.diagnose(Diagnostic(node: option, message: JSONMacroMessage(
                    message: "#json reads the syntax only as .strict or .jsonc", id: "json-syntax")))
                return "JSON.null"
            }
        }
        let value: JSON
        do {
            value = try JSONParser(options: .init(limits: .balanced, syntax: syntax)).parse(text)
        } catch let failure as JSONFailure {
            let offset = failure.location.map { Int($0.byteOffset) }
            let position = offset.flatMap { sourcePosition(ofByte: $0, in: literal, text: text) }
            context.diagnose(Diagnostic(node: literal, position: position, message: JSONMacroMessage(
                message: "Invalid JSON: \(explanation(of: failure))", id: "json-invalid")))
            return "JSON.null"
        } catch {
            context.diagnose(Diagnostic(node: literal, message: JSONMacroMessage(
                message: "Invalid JSON: \(error)", id: "json-invalid")))
            return "JSON.null"
        }
        return ExprSyntax(stringLiteral: swiftExpression(for: value))
    }

    /// Swift source that builds `value` with explicit types, so even large literals
    /// type-check quickly. Numbers keep their exact spelling.
    static func swiftExpression(for value: JSON) -> String {
        switch value {
        case .null: return "JSON.null"
        case .boolean(let boolean): return "JSON.boolean(\(boolean))"
        case .string(let string): return "JSON.string(\(swiftString(string)))"
        case .number(let number):
            return "JSON.number(_JSONMacroSupport.number(\(swiftString(number.originalLexeme ?? number.description))))"
        case .array(let elements):
            return "JSON.array([\(elements.map(swiftExpression).joined(separator: ", "))])"
        case .object(let object):
            guard !object.members.isEmpty else { return "JSON.object([:] as JSONObject)" }
            let members = object.members.map { "(\(swiftString($0.key.string)), \(swiftExpression(for: $0.value)))" }
            return "JSON.object(JSONObject(dictionaryLiteral: \(members.joined(separator: ", "))))"
        }
    }

    /// A Swift string literal for `string`, escaping what a literal cannot hold as is.
    static func swiftString(_ string: String) -> String {
        var result = "\""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\\": result += "\\\\"
            case "\"": result += "\\\""
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            case _ where scalar.value < 0x20 || scalar.value == 0x7F || (0x2028...0x2029).contains(scalar.value):
                result += "\\u{\(String(scalar.value, radix: 16))}"
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }

    static func explanation(of failure: JSONFailure) -> String {
        switch failure.code {
        case .invalidSyntax: "unexpected character"
        case .unexpectedEOF: "the value ends too early"
        case .trailingData: "text after the value"
        case .duplicateKey: "duplicate key"
        case .invalidNumber: "invalid number"
        case .invalidUTF8: "invalid UTF-8"
        case .unterminatedComment: "unterminated comment"
        case .limitExceeded: "exceeds the balanced limits"
        default: "\(failure.category).\(failure.code)"
        }
    }

    /// Where byte `offset` of the literal's value is in the source, or nil when the
    /// value is not the source text itself (escape sequences, for example).
    ///
    /// The value of a multi-line literal is its lines without their indentation and
    /// without the newline before the closing delimiter; the map is checked against
    /// the represented value, so any other difference falls back to the literal.
    static func sourcePosition(ofByte offset: Int, in literal: StringLiteralExprSyntax, text: String) -> AbsolutePosition? {
        var bytes: [UInt8] = []
        var positions: [AbsolutePosition] = []
        for segment in literal.segments {
            guard let segment = segment.as(StringSegmentSyntax.self) else { return nil }
            // A multi-line literal keeps each line's indentation in trivia; take it along.
            let start = segment.position
            for (index, byte) in segment.description.utf8.enumerated() {
                bytes.append(byte)
                positions.append(start.advanced(by: index))
            }
        }
        if literal.openingQuote.tokenKind == .multilineStringQuote {
            let indentation = literal.closingQuote.leadingTrivia.sourceLength.utf8Length
            var kept: [(UInt8, AbsolutePosition)] = []
            var column = 0
            for (byte, position) in zip(bytes, positions) {
                if column < indentation && (byte == 32 || byte == 9) { column += 1; continue }
                kept.append((byte, position))
                column = byte == 10 ? 0 : indentation
            }
            if kept.last?.0 == 10 { kept.removeLast() }
            bytes = kept.map(\.0)
            positions = kept.map(\.1)
        }
        guard bytes.elementsEqual(text.utf8) else { return nil }
        if offset < positions.count { return positions[offset] }
        return offset == positions.count ? positions.last.map { $0.advanced(by: 1) } : nil
    }
}
