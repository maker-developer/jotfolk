import Foundation
import Testing
@testable import JotfolkCore

/// What an agent's runs have used, read without anything they said.
struct AgentSpentTests {
    @Test func addsWhatWasReadAndWritten() throws {
        let rows = #"[{"input_tokens":1200,"output_tokens":300,"created_at":"2026-12-23T18:00:00.123456+00:00"},{"input_tokens":null,"output_tokens":50,"created_at":"2026-12-22T09:30:00+00:00"},{"output_tokens":9}]"#
        let spent = try AgentsAPI.spent(from: Data(rows.utf8))
        #expect(spent.map(\.tokens) == [1500, 50])
        #expect(spent[0].date > spent[1].date)
    }

    @Test func asksOnlyForTheFigures() throws {
        let agent = UUID()
        let url = try #require(AgentsAPI.spent(.jotfolk, accessToken: "x", agent: agent, since: Date(timeIntervalSince1970: 1_800_000_000)).url?.absoluteString)
        #expect(url.contains("select=input_tokens,output_tokens,created_at&"))
        #expect(url.contains("agent_id=eq.\(agent.uuidString.lowercased())"))
        #expect(url.contains("created_at=gte.2027-01-15"))
    }
}
