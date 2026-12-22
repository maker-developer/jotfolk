import Foundation
import JotfolkCore
import JotfolkData

/// What Jot does with the app itself, as the person's hand would: go somewhere and leave them
/// there, looking at what they asked for.
enum JotAppTools {
    static let open = "open_place"
    static let names: Set<String> = [open]

    static let declarations: [JSONValue] = [
        [
            "name": .string(open),
            "description": "Takes the person to a place of the app and leaves them there: a page or folder by its id, Home, Projects, or a day of the calendar. Use it when they ask to open, show or go to something, or when what you made is best seen in its place. You don't need it to work: your cursor goes to what you read and write by itself.",
            "parameters": [
                "type": "object",
                "properties": [
                    "place": ["type": "string", "enum": ["page", "folder", "home", "projects", "calendar"]],
                    "page": ["type": "string", "description": "The id of the page or folder."],
                    "day": ["type": "string", "description": "For the calendar: yyyy-MM-dd."],
                ],
                "required": ["place"],
            ],
        ],
    ]

    @MainActor
    static func perform(_ name: String, _ args: JSONValue, stage: AgentStage?, repository: PageRepository) async -> JSONValue {
        guard let stage else { return ["error": "The app isn't in front now."] }
        let place: AgentPlace
        var title = ""
        switch args["place"]?.stringValue ?? "" {
        case "home": place = .home
        case "projects": place = .projects
        case "calendar": place = args["day"]?.stringValue.flatMap(DueDay.init(string:)).map(AgentPlace.day) ?? .calendar
        case let kind:
            guard let reference = args["page"]?.stringValue, let page = AssistantTools(repository: repository, edits: EditSession()).findPage(reference), page.trashedAt == nil else {
                return ["error": "No page matches that id. Find it with search_notes first."]
            }
            title = page.displayTitle
            place = kind == "folder" || page.isFolder ? .folder(page.uuid) : .page(page.uuid)
        }
        await stage.take(AgentStage.jot, to: place)
        return ["ok": true, "opened": .string(title.isEmpty ? args["place"]?.stringValue ?? "" : title)]
    }
}
