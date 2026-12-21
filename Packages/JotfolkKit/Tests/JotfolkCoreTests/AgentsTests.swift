import Foundation
import Testing
@testable import JotfolkCore

struct AgentsTests {
    @Test func readsAnAgentTheServerAnswers() throws {
        let data = Data("""
        {"id":"0b5c8a8e-6d1f-4a51-9a4d-1d2a3b4c5d6e","name":"Escritor","icon":"feather","instructions":"Escribe",
         "schedule":{"every":"week","at":"08:30","days":[1,3],"tz":"Europe/Madrid"},"next_run_at":"2026-12-21T07:30:00+00:00",
         "can_write":true,"write_root":null,"web":false,"enabled":true,"time_zone":"Europe/Madrid","memory":["uno"],
         "last_run_at":null,"created_at":"2026-12-20T10:00:00.123456+00:00"}
        """.utf8)
        let agent = try AgentsAPI.agent(from: data)
        #expect(agent.name == "Escritor")
        #expect(agent.schedule == AgentSchedule(every: .week, at: "08:30", days: [1, 3], timeZone: "Europe/Madrid"))
        #expect(agent.web == false)
        #expect(agent.memory == ["uno"])
        #expect(agent.nextRunAt != nil)
    }

    @Test func schedulesWriteOnlyWhatTheyNeed() {
        #expect(AgentSchedule(every: .hour, at: "08:00", days: [1]).json == .object(["every": .string("hour")]))
        #expect(AgentSchedule(every: .day, at: "07:15", days: [1]).json == .object(["every": .string("day"), "at": .string("07:15")]))
        #expect(AgentSchedule(every: .week, at: "09:00", days: [5, 1]).json
            == .object(["every": .string("week"), "at": .string("09:00"), "days": .array([.number(1), .number(5)])]))
    }

    @Test func readsTimesPeopleWrite() {
        #expect(AgentSchedule.time("8") == "08:00")
        #expect(AgentSchedule.time("8:30") == "08:30")
        #expect(AgentSchedule.time("20h") == "20:00")
        #expect(AgentSchedule.time("25:00") == nil)
        #expect(AgentSchedule.time("") == nil)
    }

    @Test func readsRunsAndSteps() throws {
        let runs = try AgentsAPI.runs(from: Data("""
        [{"id":"0b5c8a8e-6d1f-4a51-9a4d-1d2a3b4c5d6e","agent_id":"1b5c8a8e-6d1f-4a51-9a4d-1d2a3b4c5d6e","trigger":"chat",
          "request":"","status":"waiting","steps":3,"input_tokens":1200,"output_tokens":80,"summary":null,"error":null,
          "created_at":"2026-12-20T10:00:00+00:00","finished_at":null}]
        """.utf8))
        #expect(runs.first?.status == .waiting)
        #expect(runs.first?.status.isActive == false)
        let steps = try AgentsAPI.steps(from: Data("""
        [{"id":7,"kind":"tool","tool":"search_pages","subject":"libro","detail":"2","failed":false,"created_at":"2026-12-20T10:00:01+00:00"},
         {"id":8,"kind":"nonsense"}]
        """.utf8))
        #expect(steps.map(\.id) == [7])
    }

    @Test func readsCardsForHome() throws {
        let cards = try AgentsAPI.cards(from: Data("""
        [{"agent_id":"0b5c8a8e-6d1f-4a51-9a4d-1d2a3b4c5d6e","title":"Hoy","body":"Tres cosas.",
          "figures":[{"label":"Pendientes","value":"3","note":"+1"},{"label":"sin valor"}],
          "items":[{"text":"Llamar al banco","detail":"hoy"},{"text":"Pagar luz","done":true},{"detail":"sin texto"}],
          "page":null,"updated_at":"2026-12-20T10:00:00+00:00"},
         {"title":"sin agente"}]
        """.utf8))
        #expect(cards.count == 1)
        #expect(cards[0].figures == [AgentCard.Figure(label: "Pendientes", value: "3", note: "+1")])
        #expect(cards[0].items.map(\.text) == ["Llamar al banco", "Pagar luz"])
        #expect(cards[0].items[1].done)
        #expect(cards[0].page == nil)
        #expect(cards[0].links.isEmpty)
    }

    @Test func readsCardLinks() throws {
        let cards = try AgentsAPI.cards(from: Data("""
        [{"agent_id":"0b5c8a8e-6d1f-4a51-9a4d-1d2a3b4c5d6e","title":"Noticias","body":"",
          "links":[{"url":"https://www.elpais.com/a","title":"Primera","text":"Qué pasó.","image":"https://elpais.com/a.jpg"},
                   {"url":"https://example.com/b","title":"Segunda","source":"Reuters","image":"file:///x"},
                   {"url":"javascript:alert(1)","title":"Mala"},
                   {"url":"https://example.com/c"}]}]
        """.utf8))
        #expect(cards[0].links.map(\.title) == ["Primera", "Segunda"])
        #expect(cards[0].links[0].host == "elpais.com")
        #expect(cards[0].links[0].image?.absoluteString == "https://elpais.com/a.jpg")
        #expect(cards[0].links[1].source == "Reuters")
        #expect(cards[0].links[1].image == nil)
    }
}
