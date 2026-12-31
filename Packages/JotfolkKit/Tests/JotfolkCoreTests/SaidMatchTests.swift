import Foundation
import Testing
@testable import JotfolkCore

struct SaidMatchTests {
    @Test func findsWordsWhateverTheirAccents() throws {
        let match = try #require(SaidMatch.find("cafe manana", in: "Compra café mañana,\nque se acaba."))
        #expect(match.before == "Compra ")
        #expect(match.words == "café mañana")
        #expect(match.after == ", que se acaba.")
    }

    @Test func everyWordHasToBeThere() {
        #expect(SaidMatch.find("leche pan", in: "Compra pan y leche")?.words == "leche")
        #expect(SaidMatch.find("leche queso", in: "Compra pan y leche") == nil)
        #expect(SaidMatch.find("   ", in: "Compra pan") == nil)
    }

    /// "3" isn't what "13" says: it's still found, after what was really looked for.
    @Test func whatWasLookedForIsToldFromWhatOnlyHasIt() throws {
        #expect(SaidMatch.find("lesson 3", in: "Lesson 13 is ready, and so is lesson 3.") == SaidMatch(before: "Lesson 13 is ready, and so is ", words: "lesson 3", after: ".", isWhole: true))
        #expect(SaidMatch.find("lesson 3", in: "Lesson 13 is ready")?.isWhole == false)
        #expect(SaidMatch.find("less", in: "The lesson is ready")?.isWhole == true)
        #expect(SaidMatch.find("ready lesson", in: "The lesson is ready")?.isWhole == false)
        #expect(SaidMatch.find("port", in: "An export of the report, at port 80")?.after == " 80")
    }

    @Test func longWordsAreCutAroundThem() throws {
        let text = String(repeating: "palabra ", count: 40) + "tormenta" + String(repeating: " otra", count: 60)
        let match = try #require(SaidMatch.find("tormenta", in: text))
        #expect(match.before.hasPrefix("…palabra") && match.before.count <= 32)
        #expect(match.after.hasSuffix("…") && match.after.count == 121)
    }

    @Test func asksTheServerForTheLongestWord() throws {
        #expect(SaidMatch.key("la \"reunión\", ¿no?") == "reunión")
        #expect(SaidMatch.key("a ,") == nil)
        let config = CloudConfig(url: URL(string: "https://x.test")!, publishableKey: "k")
        let url = try #require(AgentsAPI.search(config, accessToken: "t", word: "reunión").url?.absoluteString.removingPercentEncoding)
        // Vowels are left open, since the server minds accents.
        #expect(url.contains("or=(request.ilike.*r__n__n*,summary.ilike.*r__n__n*)"))
        #expect(url.contains("limit=100"))
        #expect(AgentsAPI.runs(config, accessToken: "t", agent: UUID(), limit: 60).url?.absoluteString.contains("limit=60") == true)
    }
}
