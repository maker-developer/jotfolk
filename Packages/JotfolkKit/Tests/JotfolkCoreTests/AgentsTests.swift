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
        #expect(steps.first?.place == nil)
    }

    @Test func readsWhereEachStepWas() throws {
        let page = try #require(UUID(uuidString: "0B5C8A8E-6D1F-4A51-9A4D-1D2A3B4C5D6E"))
        let block = try #require(UUID(uuidString: "1B5C8A8E-6D1F-4A51-9A4D-1D2A3B4C5D6E"))
        let day = try #require(DueDay(string: "2026-12-23"))
        // As supabase/functions/agents/places.ts writes them.
        let steps = try AgentsAPI.steps(from: Data("""
        [{"id":1,"kind":"going","tool":"append_to_page","place":{"in":"page","page":"\(page.uuidString.lowercased())","end":true}},
         {"id":2,"kind":"tool","tool":"append_to_page","place":{"in":"page","page":"\(page.uuidString.lowercased())",
          "block":"\(block.uuidString.lowercased())","last":"\(page.uuidString.lowercased())","blocks":["\(block.uuidString.lowercased())"]}},
         {"id":3,"kind":"tool","place":{"in":"calendar","day":"2026-12-23","block":"\(block.uuidString.lowercased())"}},
         {"id":4,"kind":"going","place":{"in":"calendar","day":"2026-12-23"}},
         {"id":5,"kind":"going","place":{"in":"calendar"}},
         {"id":6,"kind":"tool","place":{"in":"web","url":"https://example.com/a"}},
         {"id":7,"kind":"tool","place":{"in":"web"}},
         {"id":8,"kind":"tool","place":{"in":"home"}},
         {"id":9,"kind":"going","place":{"in":"projects"}},
         {"id":10,"kind":"done","place":{"in":"chat"}},
         {"id":11,"kind":"tool","place":null},
         {"id":12,"kind":"tool","place":{"in":"the moon"}},
         {"id":13,"kind":"tool","place":{"in":"page"}}]
        """.utf8))
        #expect(steps.map(\.place) == [
            .end(of: page), .block(block, in: page), .task(block, on: day), .day(day), .calendar,
            .web("https://example.com/a"), .web(""), .home, .projects, .chat, nil, nil, nil,
        ])
        #expect(steps.first?.kind == .going)
    }

    @Test func asksForThePlaceOfEachStep() throws {
        let run = try #require(UUID(uuidString: "0B5C8A8E-6D1F-4A51-9A4D-1D2A3B4C5D6E"))
        let asked = AgentsAPI.steps(.jotfolk, accessToken: "jwt", run: run, after: 7).url?.absoluteString ?? ""
        #expect(asked.contains("select=id,kind,tool,subject,detail,failed,place,created_at"))
        #expect(asked.contains("id=gt.7"))
    }

    @Test func readsAndPicksTheModel() throws {
        let read = try #require(AgentModels(data: Data(#"{"models":[{"id":"luna","available":true},{"id":"opus","name":"Claude Opus 9","available":false},{"id":"later","available":true}],"picked":"luna"}"#.utf8)))
        #expect(read.offered.map(\.model) == [.luna, .opus])
        #expect(read.offered.map(\.isAvailable) == [true, false])
        #expect(read.offered.map(\.name) == ["GPT-6 Luna", "Claude Opus 9"])
        #expect(read.picked == .luna)
        #expect(!read.draws)
        let new = try #require(AgentModels(data: Data(#"{"models":[{"id":"ember","name":"Muse Ember 1.1","available":true}],"picked":"ember","pictures":true}"#.utf8)))
        #expect(new.picked == .ember && new.draws)
        let picture = AgentModels.draw("Un faro", shape: "landscape", .jotfolk, accessToken: "jwt")
        #expect(picture.url?.path().hasSuffix("/functions/v1/jot/images") == true && picture.httpMethod == "POST")
        #expect(picture.httpBody.flatMap { try? JSONValue(data: $0) }?["shape"]?.stringValue == "landscape")
        let request = AgentModels.pick(.opus, .jotfolk, accessToken: "jwt", userID: "ABC")
        #expect(request.httpMethod == "PATCH")
        #expect(request.url?.query == "id=eq.abc")
        #expect(request.httpBody.map { String(decoding: $0, as: UTF8.self) } == #"{"ai_model":"opus"}"#)
    }

    /// Where the person is travels with their words and is never shown as theirs.
    @Test func whatTheAppSaysStaysApart() throws {
        let sent = AgentApp.request("Pon esto en Inicio", device: "phone-1", place: "On the page “Viaje” [\"x\"], at the top level.")
        let row: JSONValue = ["id": .string(UUID().uuidString), "agent_id": .string(UUID().uuidString), "trigger": "chat", "status": "running", "request": .string(sent)]
        let run = try #require(AgentRun(row: row))
        #expect(run.request == "Pon esto en Inicio")
        #expect(run.device == "phone-1")
        // Too many words lose their end, never the place: without it the agent would have no hands.
        let long = AgentApp.request(String(repeating: "a", count: 20_000), device: "phone-1", place: "Home")
        #expect(long.unicodeScalars.count <= 12_000)
        #expect(AgentApp.split(long).device == "phone-1" && AgentApp.split(long).words.count > 11_000)
        #expect(AgentApp.split("Hola").device == nil)
    }

    @Test func filesAndCallsTravelWithTheWords() throws {
        let pdf = JotDocument(name: "Tema 3", kind: .pdf, pages: ["a", "b"]), note = JotDocument(name: "Clase", kind: .audio, pages: ["x"], seconds: 125)
        let sent = AgentApp.request("Resúmelo", device: "d", place: "Home", files: [AgentFile(pdf), AgentFile(note)], before: [AgentFile(note)], call: "They: hola")
        let back = AgentApp.split(sent)
        #expect(back.words == "Resúmelo" && back.isSpoken)
        #expect(back.files == [AgentFile(pdf), AgentFile(note)])
        let said = try JSONValue(data: Data(sent.components(separatedBy: AgentApp.mark)[1].utf8))
        // The same line Jot is told, with the id read_document takes.
        #expect(said["files"]?.arrayValue?.first?.stringValue == pdf.line)
        #expect(said["hands"]?.intValue == 2)
        #expect(!AgentApp.split(AgentApp.request("Hola", device: "d", place: "x")).isSpoken)
    }

    @Test func photosAreGivenToTheAgentToLookAt() throws {
        let hash = String(repeating: "a", count: 64)
        let photo = AgentFile(JotDocument(name: "Foto", kind: .photo, pages: [""], file: hash, aspect: 0.75)), pdf = AgentFile(JotDocument(name: "Tema", kind: .pdf, pages: ["a"], file: "p"))
        let sent = AgentApp.request("", device: "d", place: "Home", files: [photo, pdf])
        let said = try JSONValue(data: Data(sent.components(separatedBy: AgentApp.mark)[1].utf8))
        #expect(said["photos"]?.arrayValue?.map(\.stringValue) == [hash])
        #expect(said["files"]?.arrayValue?.first?.stringValue?.contains("which you see") == true)
        let back = AgentApp.split(sent)
        #expect(back.words.isEmpty && back.files == [photo, pdf] && back.files[0].isSeen && !back.files[1].isSeen)
    }

    @Test func aCallIsKeptAndReadBack() throws {
        let call = AgentCall(agent: UUID(), seconds: 62, lines: [.init(isPerson: true, text: "Hola"), .init(isPerson: false, text: "Dime")])
        let config = CloudConfig(url: URL(string: "https://x.supabase.co")!, publishableKey: "k")
        let request = AgentsAPI.keep(config, accessToken: "t", call)
        #expect(request.httpMethod == "POST")
        var row = try #require(request.httpBody.flatMap { try? JSONValue(data: $0) }?.objectValue)
        row["created_at"] = "2026-12-23T12:00:00Z"
        let back = try #require(AgentsAPI.calls(from: JSONValue.array([.object(row)]).data()).first)
        #expect(back.lines == call.lines && back.seconds == 62 && back.id == call.id && back.agent == call.agent)
    }

    @Test func everyAgentHasAVoiceOfItsOwn() {
        #expect(CallVoice.allCases.count == 20)
        #expect(Set(CallVoice.offered(inSpanish: true)) == Set(CallVoice.allCases))
        #expect(CallVoice.offered(inSpanish: true).first == .skylark && CallVoice.offered(inSpanish: false).first?.accent == .english)
        let ids = (0..<200).map { _ in UUID() }
        for id in ids { #expect(CallVoice.of(id, inSpanish: true) == CallVoice.of(id, inSpanish: true)) }
        let voices = Set(ids.map { CallVoice.of($0, inSpanish: true) })
        #expect(voices.count == 11 && !voices.contains(.skylark) && voices.allSatisfy { $0.accent != .english })
        #expect(Agent(row: ["id": .string(UUID().uuidString), "name": "Doctor", "instructions": "x", "voice": "gravel"])?.voice == .gravel)
        // One from a newer app isn't an error.
        #expect(Agent(row: ["id": .string(UUID().uuidString), "name": "Doctor", "instructions": "x", "voice": "nueva"])?.voice == nil)
    }

    @Test func whatItFoundOnTheWebIsSeen() {
        let answer = AgentApp.answer(["shown": 1, "cards": ["cards": [["title": "Lámpara"]]]])
        let step = AgentStep(row: ["id": 7, "kind": "answer", "detail": .string(answer)])
        #expect(step?.kind == .found && step?.found == nil && step?.shown?["cards"]?.arrayValue?.count == 1)
        #expect(AgentStep(row: ["id": 8, "kind": "answer", "detail": .string(AgentApp.answer(["cards": ["cards": []]]))]) == nil)
        // A no, or what couldn't be done, isn't told as done.
        #expect(AgentStep(row: ["id": 9, "kind": "answer", "detail": .string(AgentApp.answer(["declined": true]))])?.kind == .refused)
        #expect(AgentStep(row: ["id": 10, "kind": "answer", "detail": .string(AgentApp.answer(["text": "no \"error\" at all"]))]) == nil)
    }

    @Test func aCallToTheAppIsWorkAndItsAnswerIsNotShown() throws {
        let steps = try AgentsAPI.steps(from: Data("""
        [{"id":1,"kind":"question","tool":"app.make_folder","subject":"Viaje","detail":"{\\"title\\":\\"Viaje\\"}"},
         {"id":2,"kind":"answer","detail":"\(AgentApp.mark){\\"ok\\":true}"},
         {"id":3,"kind":"question","tool":"ask_choice","subject":"¿Cuál?","detail":"{}"},
         {"id":4,"kind":"answer","detail":"La primera"}]
        """.utf8))
        #expect(steps.map(\.id) == [1, 3, 4])
        #expect(steps[0].kind == .tool && steps[0].tool == "make_folder" && steps[0].isForApp)
        #expect(steps[0].args?["title"]?.stringValue == "Viaje")
        #expect(steps[1].kind == .question && !steps[1].isForApp)
    }

    /// The server keeps 40,000 characters of an answer: a longer one still has to be read.
    @Test func aLongAnswerIsCutWhereItCanStillBeRead() throws {
        let long: JSONValue = ["rows": .array((0..<4000).map { .string("Fila «\($0)» \"con comillas\"\n") })]
        let answer = AgentApp.answer(long)
        #expect(answer.count <= 40_000)
        let read = try JSONValue(data: Data(answer.dropFirst(AgentApp.mark.count).utf8))
        #expect(read["result"]?.stringValue?.isEmpty == false)
        #expect(AgentApp.answer(["ok": true]) == AgentApp.mark + "{\"ok\":true}")
    }

    /// A server from before refuses the whole request for one column it doesn't give.
    @Test func leavesOutWhatAnOlderServerLacks() throws {
        let id = UUID()
        func words(_ request: URLRequest) -> String { request.url?.absoluteString ?? "" }
        #expect(words(AgentsAPI.runs(.jotfolk, accessToken: "jwt")).contains("quiet"))
        #expect(!words(AgentsAPI.runs(.jotfolk, accessToken: "jwt", agent: id, withQuiet: false)).contains("quiet"))
        #expect(!words(AgentsAPI.run(.jotfolk, accessToken: "jwt", id: id, withQuiet: false)).contains("quiet"))
        let steps = words(AgentsAPI.steps(.jotfolk, accessToken: "jwt", run: id, withPlace: false))
        #expect(!steps.contains("place"))
        #expect(steps.contains("failed,created_at"))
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

    @Test func whatTheMapFoundIsSeenAndNothingElseTheAppAnswers() throws {
        let place = FoundPlace(name: "Farmacia Sol", address: "Calle Mayor 3", meters: 240, phone: "+34 910 000 000", latitude: 40.41, longitude: -3.7)
        let answer = AgentApp.answer(["places": [place.json(distance: "240 m")], "from": "where the person is"])
        let step = try #require(AgentStep(row: ["id": 4, "kind": "answer", "detail": .string(answer)]))
        #expect(step.kind == .found && !step.isForApp)
        #expect(step.found?.places == [place])
        #expect(AgentStep(row: ["id": 5, "kind": "answer", "detail": .string(AgentApp.answer(["ok": true]))]) == nil)
        #expect(AgentStep(row: ["id": 6, "kind": "answer", "detail": .string(AgentApp.answer(["places": []]))]) == nil)
        #expect(AgentStep(row: ["id": 7, "kind": "answer", "detail": "33012"])?.kind == .answer)
    }

    @Test func aPlaceThatIsntOnEarthIsLeftOut() {
        #expect(FoundPlace(json: ["name": "X", "at": [200, 10]]) == nil)
        #expect(FoundPlace(json: ["name": "", "at": [20, 10]]) == nil)
        #expect(FoundPlace(json: ["name": "X"]) == nil)
        #expect(PlaceGroup(response: ["places": []]) == nil)
    }
}
