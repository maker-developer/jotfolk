import Foundation
import Testing
@testable import JotfolkCore

@Suite("Public form links")
struct PublicFormsTests {
    private let config = CloudConfig(url: URL(string: "https://example.supabase.co")!, publishableKey: "key")
    private let date = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000001")!
    private let reason = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000002")!
    private let hours = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000003")!
    private let told = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000004")!
    private let tags = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000005")!
    private let site = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000006")!

    private var questions: [PublicForm.Question] {
        [
            .init(id: PublicForm.titleID, name: "Tu nombre", kind: .text, isRequired: true),
            .init(id: date.uuidString, name: "Desde", kind: .date, isRequired: true),
            .init(id: reason.uuidString, name: "Motivo", kind: .choice, isRequired: false, options: [("vac", "Vacaciones"), ("med", "Médico")]),
            .init(id: hours.uuidString, name: "Horas", kind: .number, isRequired: false),
            .init(id: told.uuidString, name: "Avisé", kind: .checkbox, isRequired: false),
            .init(id: tags.uuidString, name: "Temas", kind: .choices, isRequired: false, options: [("a", "A"), ("b", "B")]),
            .init(id: site.uuidString, name: "Web", kind: .link, isRequired: false),
        ]
    }

    @Test func kindsFollowPropertyTypes() {
        #expect(PublicForm.kind(for: .text) == .text)
        #expect(PublicForm.kind(for: .select) == .choice)
        #expect(PublicForm.kind(for: .multiSelect) == .choices)
        #expect(PublicForm.kind(for: .url) == .link)
        #expect(PublicForm.kind(for: .formula) == nil)
        #expect(PublicForm.kind(for: .person) == nil)
    }

    @Test func specHoldsQuestionsNotRows() throws {
        let spec = PublicForm.spec(title: "Días libres", description: "", questions: questions)
        #expect(spec["v"] == .number(1))
        #expect(spec["title"]?.stringValue == "Días libres")
        #expect(spec["description"] == nil)
        let items = try #require(spec["questions"]?.arrayValue)
        #expect(items.count == 7)
        #expect(items[0]["id"]?.stringValue == "title")
        #expect(items[1]["type"]?.stringValue == "date")
        #expect(items[1]["required"]?.boolValue == true)
        #expect(items[2]["options"]?.arrayValue?.count == 2)
        #expect(items[3]["options"] == nil)
    }

    @Test func answersBecomeARow() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        let answers = try JSONValue(data: Data("""
        {"title": "  Lucía ", "\(date.uuidString)": "2026-12-24", "\(reason.uuidString)": "med",
         "\(hours.uuidString)": 1.5, "\(told.uuidString)": true, "\(tags.uuidString)": ["b", "zz", "a"],
         "\(site.uuidString)": "jotfolk.com", "stranger": "x"}
        """.utf8))
        let (title, values) = PublicForm.row(from: answers, questions: questions, calendar: calendar)
        #expect(title == "Lucía")
        #expect(values[date]?.date == calendar.date(from: DateComponents(year: 2026, month: 12, day: 24)))
        #expect(values[reason]?.optionIDs == ["med"])
        #expect(values[hours]?.number == 1.5)
        #expect(values[told]?.bool == true)
        #expect(values[tags]?.optionIDs == ["a", "b"])
        #expect(values[site]?.url == "jotfolk.com")
        #expect(values.count == 6)
    }

    @Test func answersThatDontFitAreLeftOut() throws {
        let answers = try JSONValue(data: Data("""
        {"\(date.uuidString)": "2026-02-31", "\(reason.uuidString)": "other", "\(hours.uuidString)": "doce",
         "\(told.uuidString)": false, "\(site.uuidString)": "not a link"}
        """.utf8))
        let (title, values) = PublicForm.row(from: answers, questions: questions)
        #expect(title.isEmpty)
        #expect(values.isEmpty)
        #expect(PublicForm.day("2026-1-5") != nil)
        #expect(PublicForm.day("hoy") == nil)
    }

    @Test func requestsReachTheirFunctions() throws {
        let view = UUID(uuidString: "6A0F0C1E-0000-4000-8000-0000000000AA")!
        let publish = FormsAPI.publish(config, accessToken: "t", databasePage: date, view: view, spec: .object([:]))
        #expect(publish.url?.absoluteString == "https://example.supabase.co/rest/v1/rpc/form_publish")
        let body = try JSONValue(data: try #require(publish.httpBody))
        #expect(body["p_view"]?.stringValue?.lowercased() == view.uuidString.lowercased())
        #expect(FormsAPI.responses(config, accessToken: "t").url?.absoluteString
            == "https://example.supabase.co/rest/v1/form_responses?select=id,slug,answers&order=created_at.asc&limit=200")
        #expect(FormsAPI.take(config, accessToken: "t", ids: [view]).url?.lastPathComponent == "form_take")
        #expect(FormsAPI.webLink(slug: "0123456789abcdef0123").absoluteString.hasSuffix("/f/0123456789abcdef0123"))
    }

    @Test func linksAndResponsesParse() throws {
        let links = try FormsAPI.links(from: Data("""
        [{"view": "6A0F0C1E-0000-4000-8000-0000000000AA", "slug": "0123456789abcdef0123", "is_open": true},
         {"view": "nope", "slug": "0123456789abcdef0123", "is_open": true}]
        """.utf8))
        #expect(links == [FormLink(view: UUID(uuidString: "6A0F0C1E-0000-4000-8000-0000000000AA")!, slug: "0123456789abcdef0123", isOpen: true)])
        let responses = try FormsAPI.responses(from: Data("""
        [{"id": "6A0F0C1E-0000-4000-8000-0000000000BB", "slug": "0123456789abcdef0123", "answers": {"title": "Ana"}},
         {"id": "6A0F0C1E-0000-4000-8000-0000000000CC", "slug": "0123456789abcdef0123", "answers": "x"}]
        """.utf8))
        #expect(responses.count == 1)
        #expect(responses[0].answers["title"]?.stringValue == "Ana")
    }
}
