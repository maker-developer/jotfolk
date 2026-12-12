import Testing
@testable import JotfolkCore

struct FractionalIndexTests {
    @Test func firstKeyIsMidAlphabet() throws {
        #expect(try FractionalIndex.key(between: nil, and: nil) == "V")
    }

    @Test func keyBetweenSortsBetween() throws {
        let pairs: [(String?, String?)] = [
            (nil, "V"), ("V", nil), ("V", "W"), ("a", "b"), ("az", "b"), ("1", "2"), ("V", "V1"), ("zz", nil), (nil, "01"),
        ]
        for (lower, upper) in pairs {
            let key = try FractionalIndex.key(between: lower, and: upper)
            if let lower { #expect(lower < key, "\(lower) < \(key)") }
            if let upper { #expect(key < upper, "\(key) < \(upper)") }
            #expect(!key.hasSuffix("0"))
        }
    }

    @Test func appendingManyKeepsOrder() {
        var keys: [String] = []
        var last: String?
        for _ in 0..<500 {
            let next = FractionalIndex.key(after: last)
            keys.append(next)
            last = next
        }
        #expect(keys == keys.sorted())
        #expect(Set(keys).count == keys.count)
    }

    @Test func prependingManyKeepsOrder() {
        var keys: [String] = []
        var first: String?
        for _ in 0..<500 {
            let next = FractionalIndex.key(before: first)
            keys.insert(next, at: 0)
            first = next
        }
        #expect(keys == keys.sorted())
        #expect(Set(keys).count == keys.count)
    }

    @Test func repeatedInsertionBetweenTwoKeys() throws {
        let lower = "V"
        var upper = "W"
        for _ in 0..<200 {
            let key = try FractionalIndex.key(between: lower, and: upper)
            #expect(lower < key && key < upper)
            upper = key
        }
    }

    @Test func manyKeysAscend() throws {
        let keys = try FractionalIndex.keys(count: 50, between: "a", and: "b")
        #expect(keys.count == 50)
        #expect(keys == keys.sorted())
        #expect(keys.allSatisfy { "a" < $0 && $0 < "b" })
    }

    @Test func rejectsInvalidInput() {
        #expect(throws: FractionalIndex.KeyError.invalidOrder) { try FractionalIndex.key(between: "b", and: "a") }
        #expect(throws: FractionalIndex.KeyError.invalidOrder) { try FractionalIndex.key(between: "a", and: "a") }
        #expect(throws: FractionalIndex.KeyError.trailingZero) { try FractionalIndex.key(between: "a0", and: nil) }
        #expect(throws: FractionalIndex.KeyError.invalidCharacter) { try FractionalIndex.key(between: "a-", and: nil) }
    }
}
