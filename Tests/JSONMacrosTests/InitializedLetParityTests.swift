// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSONMacros
import Testing

// Deliberately use the same type on both paths. Overload selection is static:
// Decodable/Encodable-only generic contexts cannot see the direct conformance.
private func synthesisDecode<T: Decodable>(_ type: T.Type, _ data: Data,
                                             coding: JSONCodingOptions = .init()) throws -> T {
    try JSONParser().decode(type, from: data, coding: coding)
}
private func synthesisEncode<T: Encodable>(_ value: T, _ writer: JSONWriter) throws -> Data {
    try writer.encode(value)
}

private func decodeSignature<T: Equatable>(_ body: () throws -> T) -> Outcome<T> {
    do { return .value(try body()) }
    catch let error as DecodingError {
        func path(_ context: DecodingError.Context) -> String {
            context.codingPath.map(\.stringValue).joined(separator: "/")
        }
        switch error {
        case .keyNotFound(let key, let c): return .error("missing \(key.stringValue) @\(path(c))")
        case .typeMismatch(_, let c): return .error("type @\(path(c))")
        case .valueNotFound(_, let c): return .error("null @\(path(c))")
        case .dataCorrupted(let c): return .error("corrupt @\(path(c))")
        @unknown default: return .error(String(describing: error))
        }
    } catch let error as JSONFailure {
        return .error("JSONFailure \(error)")
    } catch { return .error(String(describing: error)) }
}

private enum Outcome<T: Equatable>: Equatable {
    case value(T)
    case error(String)
}

private func compareDecode<T: Decodable & JSONDecodable & Equatable>(
    _ type: T.Type, _ input: String
) -> Outcome<T> {
    let data = Data(input.utf8)
    let native = decodeSignature { try JSONParser().decode(type, from: data) }
    let synthesized = decodeSignature { try synthesisDecode(type, data) }
    #expect(native == synthesized, "\(input): direct=\(native), synthesized=\(synthesized)")
    return synthesized
}

private func compareEncode<T: Encodable & JSONEncodable>(
    _ value: T, sortedExpected: String
) throws {
    for order in [JSONWritingOptions.KeyOrder.insertion, .scalar] {
        for indentation in [nil, 2] as [Int?] {
            var options = JSONWritingOptions()
            options.keyOrder = order
            options.indentation = indentation
            let writer = JSONWriter(options: options)
            let direct = try writer.encode(value)
            let oracle = try synthesisEncode(value, writer)
            #expect(direct == oracle, "order=\(order), indentation=\(String(describing: indentation)); direct=\(String(decoding: direct, as: UTF8.self)), Codable=\(String(decoding: oracle, as: UTF8.self))")
            if order == .scalar && indentation == nil {
                #expect(String(decoding: oracle, as: UTF8.self) == sortedExpected)
            }
        }
    }
}

@JSONCodable
private struct ImplicitConstants: Codable, Equatable {
    let kind: String = "account"
    let inferred = "inferred"
    let present: Int? = 7
    let absent: Int? = nil
    let qualifiedAbsent: Swift.Optional<Int> = nil
    var id: Int
}

@Test func parityInitializedLetImplicitKeysEncode() throws {
    let value = ImplicitConstants(id: 3)
    try compareEncode(value, sortedExpected: #"{"id":3,"inferred":"inferred","kind":"account","present":7}"#)
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    #expect(String(decoding: try encoder.encode(value), as: UTF8.self) ==
            #"{"id":3,"inferred":"inferred","kind":"account","present":7}"#)
}

@Test func parityInitializedLetImplicitKeysDecode() {
    // All values of a known initialized let are ignored semantically, including
    // incompatible (but syntactically valid) kinds. Missing constants are fine.
    let cases = [
        #"{"id":3}"#,
        #"{"id":3,"kind":"other","inferred":"override","present":99,"absent":1,"qualifiedAbsent":2}"#,
        #"{"kind":{"arbitrary":[1,true,null]},"id":3,"present":false,"absent":[]}"#,
        #"{"kind":null,"inferred":null,"present":null,"absent":null,"qualifiedAbsent":null,"id":3}"#,
    ]
    for input in cases {
        #expect(compareDecode(ImplicitConstants.self, input) == .value(ImplicitConstants(id: 3)))
    }
    // Ignored values must STILL satisfy grammar and duplicate-key validation.
    for input in [
        #"{"id":3,"kind":tru}"#,
        #"{"id":3,"kind":{"x":1,"x":2}}"#,
        #"{"id":3,"kind":1,"k\u0069nd":2}"#,
        #"{"id":3,"kind":1,"kind":2}"#,
    ] {
        if case .value = compareDecode(ImplicitConstants.self, input) {
            Issue.record("Invalid JSON accepted: \(input)")
        }
    }
}

@Test func parityInitializedLetKnownVersusUnknownStrict() throws {
    var strict = JSONCodingOptions()
    strict.unknownMembers = .reject
    let known = Data(#"{"id":3,"kind":{},"inferred":null,"present":false,"absent":4,"qualifiedAbsent":2}"#.utf8)
    let value = ImplicitConstants(id: 3)
    #expect(try synthesisDecode(ImplicitConstants.self, known, coding: strict) == value)
    #expect(try JSONParser().decode(ImplicitConstants.self, from: known, coding: strict) == value)
    let emitted = try JSONWriter().encode(value)
    #expect(try JSONParser().decode(ImplicitConstants.self, from: emitted, coding: strict) == value)

    let unknown = Data(#"{"id":3,"alien":0}"#.utf8)
    #expect(try synthesisDecode(ImplicitConstants.self, unknown, coding: strict) == value)
    #expect(decodeSignature { try JSONParser().decode(ImplicitConstants.self, from: unknown, coding: strict) }
            == .error("corrupt @alien"))
}

@Test func parityInitializedLetSkippedValuesHonorGrammarCeilings() {
    let data = Data(#"{"id":3,"kind":{"x":["oversized"]}}"#.utf8)
    for (metric, ceiling) in [(JSONResourceMetric.nodes, UInt64(2)),
                              (.objectMembers, 1), (.stringBytes, 2)] {
        var limits = JSONLimits.balanced
        limits[metric] = ceiling
        let coding = JSONCodingOptions(limits: limits)
        let native = decodeSignature { try JSONParser().decode(ImplicitConstants.self, from: data, coding: coding) }
        let synthesized = decodeSignature { try synthesisDecode(ImplicitConstants.self, data, coding: coding) }
        #expect(native == synthesized, "\(metric): direct=\(native), synthesized=\(synthesized)")
        if case .value = synthesized { Issue.record("Ceiling did not reject: \(metric)") }
    }
}

@JSONCodable
private struct ExplicitConstants: Codable, Equatable {
    @JSONName("wire_kind") let kind: String = "account"
    let excluded = "private"
    let revision: Int = 1
    var id: Int
    var privateCache: Int = 42

    enum CodingKeys: String, CodingKey {
        // Deliberately reorder the cases and rename one without @JSONName.
        case id, revision = "revision_number", kind = "wire_kind"
    }
}

@Test func parityInitializedLetExplicitKeysEncodeAndDecode() throws {
    let value = ExplicitConstants(id: 3, privateCache: 42)
    try compareEncode(value, sortedExpected: #"{"id":3,"revision_number":1,"wire_kind":"account"}"#)
    #expect(compareDecode(ExplicitConstants.self, #"{"id":3,"wire_kind":false,"excluded":[],"privateCache":99}"#) == .value(value))

    var strict = JSONCodingOptions()
    strict.unknownMembers = .reject
    let known = Data(#"{"id":3,"wire_kind":123}"#.utf8)
    #expect(try JSONParser().decode(ExplicitConstants.self, from: known, coding: strict) == value)
    for name in ["excluded", "privateCache", "kind", "revision"] {
        let data = Data("{\"id\":3,\"\(name)\":0}".utf8)
        #expect(decodeSignature { try JSONParser().decode(ExplicitConstants.self, from: data, coding: strict) }
                == .error("corrupt @\(name)"))
    }
}

@JSONCodable
private struct ConstantsOnly: Codable, Equatable {
    let kind: String = "only"
    let nilValue: String? = nil
}

@Test func parityInitializedLetOnlyModel() throws {
    let value = ConstantsOnly()
    try compareEncode(value, sortedExpected: #"{"kind":"only"}"#)
    #expect(compareDecode(ConstantsOnly.self, "{}") == .value(value))
    #expect(compareDecode(ConstantsOnly.self, #"{"kind":[],"nilValue":0}"#) == .value(value))
}

@JSONCodable
private struct MutableDefaults: Codable, Equatable {
    let required: Int
    let optional: Int?
    var count: Int = 10
    var memo: String? = "default"
    var computed: Int { count + 1 }
    static let shared = 1
}

@Test func parityInitializedLetAdjacentMutableAndUninitialized() throws {
    let result = compareDecode(MutableDefaults.self, #"{"required":1,"count":20}"#)
    let expected = MutableDefaults(required: 1, optional: nil, count: 20, memo: nil)
    #expect(result == .value(expected))
    try compareEncode(expected, sortedExpected: #"{"count":20,"required":1}"#)
    #expect(compareDecode(MutableDefaults.self, #"{"required":1,"count":20,"optional":null,"memo":null}"#) == .value(expected))
    #expect(compareDecode(MutableDefaults.self, #"{"count":20}"#) == .error("missing required @"))
    #expect(compareDecode(MutableDefaults.self, #"{"required":1}"#) == .error("missing count @"))
    // Compare kind and path, not unstable error description.
    _ = compareDecode(MutableDefaults.self, #"{"required":1,"count":null}"#)
    _ = compareDecode(MutableDefaults.self, #"{"required":1,"count":"not a number"}"#)
}
