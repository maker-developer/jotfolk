import Foundation

/// Somewhere in the app an agent can be working: where its cursor goes. Always a real thing, by
/// its id, never a spot made up.
public enum AgentPlace: Hashable, Sendable {
    /// Its own thread.
    case chat
    case home
    case projects
    case calendar
    /// A folder, open.
    case folder(UUID)
    /// A page, by its title.
    case page(UUID)
    /// A block of a page.
    case block(UUID, in: UUID)
    /// Where the next thing written in a page would go.
    case end(of: UUID)
    /// A row of a database, in the page the database is.
    case row(UUID, in: UUID)
    /// A day of the calendar.
    case day(DueDay)
    /// A to-do on its day.
    case task(UUID, on: DueDay)
    /// The web: there's nothing of it on screen.
    case web(String)

    /// The page that has to be open to see it, if any.
    public var page: UUID? {
        switch self {
        case .page(let id), .block(_, let id), .end(let id), .row(_, let id): id
        default: nil
        }
    }

    /// The day the calendar has to show.
    public var day: DueDay? {
        switch self {
        case .day(let day), .task(_, let day): day
        default: nil
        }
    }
}

extension AgentPlace {
    /// As the agents' server says it: {"in":"page","page":…,"block":…,"day":…,"url":…}.
    public init?(json: JSONValue?) {
        guard let json, let kind = json["in"]?.stringValue else { return nil }
        func id(_ key: String) -> UUID? { json[key]?.stringValue.flatMap(UUID.init(uuidString:)) }
        let day = json["day"]?.stringValue.flatMap(DueDay.init(string:))
        switch kind {
        case "chat": self = .chat
        case "home": self = .home
        case "projects": self = .projects
        case "calendar":
            if let day { self = id("block").map { .task($0, on: day) } ?? .day(day) } else { self = .calendar }
        case "page", "database":
            guard let page = id("page") else { return nil }
            if let block = id("block") { self = .block(block, in: page) } else if let row = id("row") { self = .row(row, in: page) } else { self = json["end"]?.boolValue == true ? .end(of: page) : .page(page) }
        case "web": self = .web(json["url"]?.stringValue ?? "")
        default: return nil
        }
    }
}
