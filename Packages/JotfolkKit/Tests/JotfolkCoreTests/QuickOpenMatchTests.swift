import Testing
@testable import JotfolkCore

struct QuickOpenMatchTests {
    @Test func ranksStartBeforeWordBeforeAnywhere() throws {
        let start = try #require(QuickOpenMatch.score("Fisiología", query: "fisio"))
        let word = try #require(QuickOpenMatch.score("Apuntes de fisiología", query: "fisio"))
        let inside = try #require(QuickOpenMatch.score("Neurofisiología", query: "fisio"))
        #expect(start > word)
        #expect(word > inside)
    }

    @Test func ignoresCaseAndAccents() {
        #expect(QuickOpenMatch.score("Cálculo", query: "CALCULO") != nil)
        #expect(QuickOpenMatch.score("Plan de estudio", query: "plan de estudio") == 1000)
    }

    @Test func findsWordsInAnyOrderAndInitials() {
        #expect(QuickOpenMatch.score("Plan de estudio", query: "estudio plan") != nil)
        #expect(QuickOpenMatch.score("Plan de estudio", query: "pde") != nil)
        #expect(QuickOpenMatch.score("Plan de estudio", query: "xyz") == nil)
        #expect(QuickOpenMatch.score("Plan de estudio", query: "   ") == nil)
    }
}
