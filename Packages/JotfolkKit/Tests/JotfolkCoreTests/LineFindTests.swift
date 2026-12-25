import Foundation
import Testing
@testable import JotfolkCore

@Suite struct LineFindTests {
    private let said = (0..<40).map { index in
        switch index {
        case 10: "[1:00] Lo del presupuesto lo vemos mañana"
        case 30: "[3:00] El precio final son noventa euros"
        case 31: "[3:06] y lo pagamos en marzo"
        default: "[0:\(index)] línea \(index)"
        }
    }.joined(separator: "\n")

    @Test func bringsTheLinesAroundTheWords() {
        let found = LineFind.around("PRESUPUESTO", in: said, lines: 1)
        #expect(found.count == 1)
        #expect(found.text == "…\n[0:9] línea 9\n[1:00] Lo del presupuesto lo vemos mañana\n[0:11] línea 11")
    }

    @Test func wordsNearEachOtherCountWhenNobodySaidThemTogether() {
        #expect(LineFind.around("precio marzo", in: said, lines: 0).text.contains("noventa"))
        #expect(LineFind.around("noventa precio", in: said, lines: 0) == ("…\n[3:00] El precio final son noventa euros", 1))
    }

    @Test func saysWhenTheyArentThereAndKeepsToItsSize() {
        #expect(LineFind.around("astronauta", in: said) == ("", 0))
        let long = LineFind.around("línea", in: said, most: 100)
        #expect(long.text.count < 200 && long.text.contains("and more"))
    }
}
