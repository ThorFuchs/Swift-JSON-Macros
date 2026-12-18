// SPDX-License-Identifier: Apache-2.0
@_exported import JSONPath
import Synchronization

/// An RFC 9535 JSONPath query checked while compiling.
///
/// The query is compiled with Swift-JSON's JSONPath compiler and `.balanced` limits
/// when the program is built, so a syntax error is a compile error at its column in
/// the literal. At run time the plan is compiled once per query text and shared.
///
/// ```swift
/// let titles = #jsonPath("$.store.book[?@.price < 10].title")
/// let matches = try titles.evaluate(document)
/// ```
///
/// - Parameter query: A string literal without interpolation holding one query.
/// - Returns: The compiled query.
@freestanding(expression)
public macro jsonPath(_ query: String) -> CompiledJSONPath =
    #externalMacro(module: "JSONMacrosPlugin", type: "JSONPathMacro")

/// Support for code that `#jsonPath` generates; not for direct use.
public enum _JSONPathMacroSupport {
    private static let plans = Mutex<[String: CompiledJSONPath]>([:])

    /// The compiled plan for a query that compiled while building, made on first use.
    ///
    /// - Parameter query: Query text that `#jsonPath` checked.
    /// - Returns: The shared compiled plan.
    public static func query(_ query: String) -> CompiledJSONPath {
        if let plan = plans.withLock({ $0[query] }) { return plan }
        let plan: CompiledJSONPath
        do { plan = try JSONPathCompiler().compile(query) } catch {
            preconditionFailure("#jsonPath checked \(query) while compiling: \(error)")
        }
        return plans.withLock { plans in
            if let existing = plans[query] { return existing }
            plans[query] = plan
            return plan
        }
    }
}
