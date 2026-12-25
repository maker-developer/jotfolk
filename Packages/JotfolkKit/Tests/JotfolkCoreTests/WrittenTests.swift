import Foundation
import Testing
@testable import JotfolkCore

@Suite struct WrittenTests {
    private let day = Date(timeIntervalSince1970: 1_798_027_200) // Dec 23, 2026, at noon UTC

    private func said(_ locale: String) -> String {
        var style = Date.FormatStyle(locale: .written(from: Locale(identifier: locale))).day().month(.abbreviated)
        style.timeZone = .gmt
        return day.formatted(style)
    }

    @Test func spanishInTheUnitedStatesKeepsItsOrder() {
        #expect(said("es_US") == "23 dic")
        #expect(said("es_ES@rg=uszzzz") == "23 dic")
    }

    @Test func theRestStayAsTheyAre() {
        #expect(said("en_US") == "Dec 23")
        #expect(said("es_ES") == "23 dic")
        #expect(Locale.written(from: Locale(identifier: "es_MX")).region?.identifier == "MX")
    }

    @Test func theClockIsStillTheirs() {
        #expect(Locale.written(from: Locale(identifier: "es_US")).hourCycle == Locale(identifier: "es_US").hourCycle)
    }
}
