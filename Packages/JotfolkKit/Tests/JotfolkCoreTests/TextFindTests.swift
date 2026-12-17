import Foundation
import Testing
@testable import JotfolkCore

struct TextFindTests {
    @Test func ignoresCaseAndAccents() {
        let text = "El corazón late. CORAZON y Corazón."
        #expect(TextFind.ranges(of: "corazon", in: text).count == 3)
        #expect(TextFind.ranges(of: "Corazón", in: text).first == 3..<10)
    }

    @Test func countsInUTF16AndDoesNotOverlap() {
        #expect(TextFind.ranges(of: "aa", in: "aaaa") == [0..<2, 2..<4])
        // The emoji takes two UTF-16 units.
        #expect(TextFind.ranges(of: "b", in: "🫀b") == [2..<3])
        #expect(TextFind.ranges(of: "", in: "abc").isEmpty)
        #expect(TextFind.ranges(of: "x", in: "").isEmpty)
    }

    @Test func replacesAndKeepsFormatting() {
        let text = "la vena y la vena"
        // "vena" bold the first time.
        let rich = RichText(runs: [.init(location: 3, length: 4, marks: .bold)])
        let ranges = TextFind.ranges(of: "vena", in: text)
        let (newText, newRich) = TextFind.replacing(ranges, in: text, rich: rich, with: "arteria")
        #expect(newText == "la arteria y la arteria")
        #expect(newRich.marks(at: 3) == .bold)
        #expect(newRich.marks(at: 9) == .bold)
        #expect(newRich.marks(at: 10) == [])
        #expect(newRich.marks(at: 16) == [])
    }

    @Test func replacesWithNothing() {
        let (text, _) = TextFind.replacing([0..<3], in: "no sé", rich: .empty, with: "")
        #expect(text == "sé")
    }
}
