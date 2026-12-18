// SPDX-License-Identifier: Apache-2.0
import Synchronization

/// Support for code that `@JSONCodable` generates; not for direct use.
///
/// A type inside a generic context cannot have static stored properties, so its
/// generated field tables live here instead, built once per type and slot.
public enum _JSONMacroSupport {
    private struct Key: Hashable {
        let type: ObjectIdentifier
        let slot: Int
    }
    private final class Box<Value: Sendable>: Sendable {
        let value: Value
        init(_ value: Value) { self.value = value }
    }
    private static let values = Mutex<[Key: any Sendable]>([:])

    /// The value stored for a generated type and slot, made by `make` on first use.
    ///
    /// - Parameters:
    ///   - type: The generated type; each generic specialization has its own values.
    ///   - slot: Which of the type's values.
    ///   - make: Builds the value; it may run more than once under contention, and
    ///     the first stored result wins.
    /// - Returns: The stored value.
    public static func cached<Value: Sendable>(_ type: Any.Type, _ slot: Int, _ make: () -> Value) -> Value {
        let key = Key(type: ObjectIdentifier(type), slot: slot)
        if let stored = values.withLock({ $0[key] }) { return (stored as! Box<Value>).value }
        let made = Box(make())
        let stored = values.withLock { values in
            if let existing = values[key] { return existing }
            values[key] = made
            return made
        }
        return (stored as! Box<Value>).value
    }

    /// A number of a `#json` literal, with the exact spelling the macro checked.
    ///
    /// - Parameter lexeme: A JSON number token that parsed while compiling.
    /// - Returns: The number, keeping `lexeme` as its original spelling.
    public static func number(_ lexeme: String) -> JSONNumber {
        do { return try JSONNumber(parsing: lexeme) } catch {
            preconditionFailure("#json checked \(lexeme) as a JSON number: \(error)")
        }
    }
}
