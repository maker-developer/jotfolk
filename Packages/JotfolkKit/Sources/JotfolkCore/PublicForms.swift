import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// A form anyone can answer from a link, without an account. The app writes what the form asks
// (its "spec") to the server; the web shows it at /f/<slug> and sends the answers back; the
// owner's app turns each answer into a row and takes it off the server. See the migration
// `public_forms.sql` and /web.

/// What a public form asks, as the web reads it.
public enum PublicForm {
    /// The question that fills the row's title.
    public static let titleID = "title"

    /// One question: a property of the database (or the title), how it's answered, and its
    /// choices.
    public struct Question: Equatable, Sendable {
        public enum Kind: String, Sendable {
            case text, number, date, choice, choices, checkbox, link
        }

        public var id: String
        public var name: String
        public var kind: Kind
        public var isRequired: Bool
        public var options: [(id: String, name: String)]

        public init(id: String, name: String, kind: Kind, isRequired: Bool, options: [(id: String, name: String)] = []) {
            self.id = id
            self.name = name
            self.kind = kind
            self.isRequired = isRequired
            self.options = options
        }

        public static func == (a: Question, b: Question) -> Bool {
            a.id == b.id && a.name == b.name && a.kind == b.kind && a.isRequired == b.isRequired
                && a.options.map(\.id) == b.options.map(\.id) && a.options.map(\.name) == b.options.map(\.name)
        }
    }

    /// How a property of this type is answered on the web; `nil` when a form can't ask it.
    public static func kind(for type: PropertyType) -> Question.Kind? {
        guard DatabaseForm.asks(type) else { return nil }
        switch type {
        case .number: return .number
        case .date: return .date
        case .select, .status: return .choice
        case .multiSelect: return .choices
        case .checkbox: return .checkbox
        case .url: return .link
        default: return .text
        }
    }

    /// The spec the server keeps: the form's name, description and questions. Nothing about
    /// the rows already in the database.
    public static func spec(title: String, description: String?, questions: [Question]) -> JSONValue {
        var object: [String: JSONValue] = [
            "v": .number(1),
            "title": .string(String(title.prefix(300))),
            "questions": .array(questions.prefix(60).map { question in
                var item: [String: JSONValue] = [
                    "id": .string(question.id),
                    "name": .string(String(question.name.prefix(300))),
                    "type": .string(question.kind.rawValue),
                    "required": .bool(question.isRequired),
                ]
                if !question.options.isEmpty {
                    item["options"] = .array(question.options.prefix(100).map {
                        .object(["id": .string($0.id), "name": .string(String($0.name.prefix(200)))])
                    })
                }
                return .object(item)
            }),
        ]
        if let description, !description.isEmpty {
            object["description"] = .string(String(description.prefix(2000)))
        }
        return .object(object)
    }

    /// The row an answer from the web makes: its title and the values of the questions it
    /// answered. Answers that don't fit their question (a choice the form doesn't have, a date
    /// that isn't one) are left out; the web already checked them, so this is only a guard.
    public static func row(from answers: JSONValue, questions: [Question], calendar: Calendar = .current) -> (title: String, values: [UUID: CellValue]) {
        var title = ""
        var values: [UUID: CellValue] = [:]
        for question in questions {
            guard let answer = answers[question.id] else { continue }
            if question.id == titleID {
                title = String((answer.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
                continue
            }
            guard let id = UUID(uuidString: question.id) else { continue }
            let known = Set(question.options.map(\.id))
            switch question.kind {
            case .text:
                if let text = answer.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                    values[id] = CellValue(text: String(text.prefix(5000)))
                }
            case .link:
                if let text = answer.stringValue?.trimmingCharacters(in: .whitespaces), DatabaseForm.isLink(text) {
                    values[id] = CellValue(url: String(text.prefix(2000)))
                }
            case .number:
                if case .number(let number) = answer {
                    values[id] = CellValue(number: number)
                } else if let number = answer.stringValue.flatMap(DatabaseForm.number) {
                    values[id] = CellValue(number: number)
                }
            case .date:
                if let date = answer.stringValue.flatMap({ day($0, calendar: calendar) }) {
                    values[id] = CellValue(date: date)
                }
            case .choice:
                if let option = answer.stringValue, known.contains(option) {
                    values[id] = CellValue(optionIDs: [option])
                }
            case .choices:
                let picked = Set((answer.arrayValue ?? []).compactMap(\.stringValue))
                let ordered = question.options.map(\.id).filter(picked.contains)
                if !ordered.isEmpty { values[id] = CellValue(optionIDs: ordered) }
            case .checkbox:
                if answer.boolValue == true { values[id] = CellValue(bool: true) }
            }
        }
        return (title, values)
    }

    /// "2026-12-24" as the start of that day.
    public static func day(_ text: String, calendar: Calendar = .current) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]), (1900...2200).contains(parts[0]) else { return nil }
        let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        // 31 February rolls over into March: not a day.
        guard let date, calendar.component(.month, from: date) == parts[1] else { return nil }
        return date
    }
}

/// One of the account's form links.
public struct FormLink: Equatable, Sendable {
    public var view: UUID
    public var slug: String
    public var isOpen: Bool

    public init(view: UUID, slug: String, isOpen: Bool) {
        self.view = view
        self.slug = slug
        self.isOpen = isOpen
    }

    init?(row: JSONValue) {
        guard let view = row["view"]?.stringValue.flatMap(UUID.init(uuidString:)),
              let slug = row["slug"]?.stringValue, PublishingAPI.isSlug(slug)
        else { return nil }
        self.init(view: view, slug: slug, isOpen: row["is_open"]?.boolValue ?? false)
    }
}

/// An answer waiting on the server for the owner's app.
public struct FormResponse: Equatable, Sendable {
    public var id: UUID
    public var slug: String
    public var answers: JSONValue

    public init(id: UUID, slug: String, answers: JSONValue) {
        self.id = id
        self.slug = slug
        self.answers = answers
    }

    init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue.flatMap(UUID.init(uuidString:)),
              let slug = row["slug"]?.stringValue,
              let answers = row["answers"], answers.objectValue != nil
        else { return nil }
        self.init(id: id, slug: slug, answers: answers)
    }
}

public enum FormsAPI {
    /// The link people open: `<site>/f/<slug>`.
    public static func webLink(slug: String) -> URL {
        PublishingAPI.site.appendingPathComponent("f").appendingPathComponent(slug)
    }

    /// Opens (or updates) a form view's link. Answers its slug: see `PublishingAPI.slug(from:)`.
    public static func publish(_ config: CloudConfig, accessToken: String, databasePage: UUID, view: UUID, spec: JSONValue) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "form_publish", [
            "p_database_page": SyncFields.uuid(databasePage), "p_view": SyncFields.uuid(view), "p_spec": spec,
        ])
    }

    public static func close(_ config: CloudConfig, accessToken: String, view: UUID) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "form_close", ["p_view": SyncFields.uuid(view)])
    }

    public static func mine(_ config: CloudConfig, accessToken: String) -> URLRequest {
        select(config, accessToken: accessToken, "form_links?select=view,slug,is_open")
    }

    public static func links(from data: Data) throws -> [FormLink] {
        guard let rows = try JSONValue(data: data).arrayValue else { throw SyncFailure.server(200, "Unexpected answer.") }
        return rows.compactMap(FormLink.init(row:))
    }

    /// The answers waiting for the account's forms, oldest first.
    public static func responses(_ config: CloudConfig, accessToken: String) -> URLRequest {
        select(config, accessToken: accessToken, "form_responses?select=id,slug,answers&order=created_at.asc&limit=200")
    }

    public static func responses(from data: Data) throws -> [FormResponse] {
        guard let rows = try JSONValue(data: data).arrayValue else { throw SyncFailure.server(200, "Unexpected answer.") }
        return rows.compactMap(FormResponse.init(row:))
    }

    /// The app made rows of these answers: they leave the server.
    public static func take(_ config: CloudConfig, accessToken: String, ids: [UUID]) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "form_take", ["p_ids": .array(ids.map(SyncFields.uuid))])
    }

    private static func select(_ config: CloudConfig, accessToken: String, _ path: String) -> URLRequest {
        var request = URLRequest(url: URL(string: config.url.appendingPathComponent("rest/v1").absoluteString + "/" + path)!, timeoutInterval: 30)
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }
}
