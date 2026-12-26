// SPDX-License-Identifier: Apache-2.0
// Built with default MainActor isolation, as new app targets are.
import Foundation
import JSONMacros
import JSONSchemaMacros
import Testing

@JSONCodable
struct Settings: Equatable { var theme: String; var size: Int? }

@JSONCodable
enum Theme: String { case light, dark }

@JSONCodable
enum Action: Equatable { case open(path: String), close }

@JSONCodable
final class Document { var title: String; init(title: String) { self.title = title } }

@Test func defaultMainActorIsolationCodes() throws {
    let settings = try JSONParser().decode(Settings.self, from: Data(#"{"theme":"dark"}"#.utf8))
    #expect(settings == Settings(theme: "dark", size: nil))
    #expect(try JSONWriter().encode([Action.open(path: "/a"), .close]) == Data(#"[{"open":{"path":"/a"}},{"close":{}}]"#.utf8))
    #expect(try JSONParser().decode(Theme.self, from: Data(#""light""#.utf8)) == .light)
    let document = try JSONParser().decode(Document.self, from: Data(#"{"title":"t"}"#.utf8))
    #expect(try JSONWriter().encode(document) == Data(#"{"title":"t"}"#.utf8))
}

/// Value types stay usable off the main actor, as with synthesized Codable.
nonisolated func decodeSettingsOffMainActor(_ data: Data) throws -> Settings {
    try JSONParser().decode(Settings.self, from: data)
}

@Test func valueTypesCodeOffTheMainActor() async throws {
    let settings = try await Task.detached { try decodeSettingsOffMainActor(Data(#"{"theme":"light","size":2}"#.utf8)) }.value
    #expect(settings == Settings(theme: "light", size: 2))
}

@JSONSchema
struct Described { var kind: DescribedKind; var name: String }
@JSONSchema
enum DescribedKind: String { case a, b }

nonisolated func describeOffMainActor() throws -> JSONSchemaDocument { try Described.jsonSchemaDocument() }

@Test func schemasAreDescribedOffTheMainActor() async throws {
    let schema = try await Task.detached { try describeOffMainActor() }.value
    #expect(schema.raw["required"] == ["kind", "name"])
}
