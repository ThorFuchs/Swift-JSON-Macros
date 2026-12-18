// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSONMacros
import Testing

// A subclass codes its superclasses' members first, then its own, in one flat object.
@JSONCodable
class Animal {
    var name: String
    var legs: Int = 4
    var nickname: String?
    init(name: String, nickname: String? = nil) { self.name = name; self.nickname = nickname }
}

@JSONCodable
class Dog: Animal {
    @JSONName("good_boy") var good: Bool
    let kind = "dog"
    init(name: String, good: Bool) { self.good = good; super.init(name: name) }
}

@JSONCodable
final class Puppy: Dog {
    var age: Int
    init(name: String, age: Int) { self.age = age; super.init(name: name, good: true) }
}

/// A coded class whose superclass is not coded: coded on its own.
class Plain { var note = "plain"; init() {} }
@JSONCodable
class Sticker: Plain {
    var text: String
    init(text: String) { self.text = text }
}

/// Generic classes keep their tables in computed properties.
@JSONCodable
class Wrapper<Value: JSONDecodable & JSONEncodable> {
    var value: Value
    init(value: Value) { self.value = value }
}
@JSONCodable
final class Labeled<Value: JSONDecodable & JSONEncodable>: Wrapper<Value> {
    var label: String
    init(value: Value, label: String) { self.label = label; super.init(value: value) }
}

private func text(_ data: Data) -> String { String(decoding: data, as: UTF8.self) }
private func failure<T>(_ body: () throws -> T) -> String {
    do { _ = try body(); return "ok" } catch let error as DecodingError {
        if case .keyNotFound(let key, let context) = error {
            return "keyNotFound \(key.stringValue) \(context.codingPath.map(\.stringValue))"
        }
        return "\(error)"
    } catch { return "failure" }
}

@Test func subclassesCodeSuperclassMembersFirst() throws {
    let puppy = Puppy(name: "Rex", age: 1)
    let bytes = try JSONWriter().encode(puppy)
    #expect(text(bytes) == #"{"name":"Rex","legs":4,"good_boy":true,"kind":"dog","age":1}"#)
    // Encoding through the superclass type writes the dynamic type's members.
    let animal: Animal = puppy
    #expect(try JSONWriter().encode(animal) == bytes)

    let shuffled = Data(#"{"age":2,"kind":"cat","good_boy":false,"nickname":"R","name":"Max","legs":3}"#.utf8)
    let decoded = try JSONParser().decode(Puppy.self, from: shuffled)
    #expect((decoded.name, decoded.legs, decoded.nickname, decoded.good, decoded.kind, decoded.age)
            == ("Max", 3, "R", false, "dog", 2))
    let dog = try JSONParser().decode(Dog.self, from: bytes)
    #expect((dog.name, dog.good, type(of: dog) == Dog.self) == ("Rex", true, true))
    // A superclass ignores its subclasses' members unless unknown members are rejected.
    #expect(try JSONParser().decode(Animal.self, from: bytes).name == "Rex")
    var strict = JSONCodingOptions()
    strict.unknownMembers = .reject
    #expect(failure { try JSONParser().decode(Animal.self, from: bytes, coding: strict) }.contains("Path: good_boy"))
    #expect(try JSONParser().decode(Puppy.self, from: bytes, coding: strict).age == 1)
}

@Test func subclassesFailLikeTheirMembers() throws {
    let missingSuper = Data(#"{"legs":4,"good_boy":true,"age":1}"#.utf8)
    #expect(failure { try JSONParser().decode(Puppy.self, from: missingSuper) } == "keyNotFound name []")
    let missingOwn = Data(#"{"name":"Rex","legs":4,"good_boy":true}"#.utf8)
    #expect(failure { try JSONParser().decode(Puppy.self, from: missingOwn) } == "keyNotFound age []")
    let missingMiddle = Data(#"{"name":"Rex","legs":4,"age":1}"#.utf8)
    #expect(failure { try JSONParser().decode(Puppy.self, from: missingMiddle) } == "keyNotFound good_boy []")
    // One object: a member repeated across class levels is still a duplicate.
    let duplicate = Data(#"{"name":"Rex","legs":4,"good_boy":true,"age":1,"name":"Max"}"#.utf8)
    #expect(failure { try JSONParser().decode(Puppy.self, from: duplicate) } == "failure")
    let nested = Data(#"[{"name":"A","legs":4,"good_boy":true,"age":1},{"name":"B","legs":4,"good_boy":true}]"#.utf8)
    #expect(failure { try JSONParser().decode([Puppy].self, from: nested) } == #"keyNotFound age ["1"]"#)
}

@Test func otherAndGenericSuperclasses() throws {
    let sticker = try JSONParser().decode(Sticker.self, from: Data(#"{"text":"hi","note":"x"}"#.utf8))
    #expect((sticker.text, sticker.note) == ("hi", "plain"))
    #expect(text(try JSONWriter().encode(sticker)) == #"{"text":"hi"}"#)

    let labeled = Labeled(value: [1, 2], label: "pair")
    let bytes = try JSONWriter().encode(labeled)
    #expect(text(bytes) == #"{"value":[1,2],"label":"pair"}"#)
    let back = try JSONParser().decode(Labeled<[Int]>.self, from: bytes)
    #expect((back.value, back.label) == ([1, 2], "pair"))
}
