import Foundation

// How Jot fills databases: the values it writes, read for each property type, and what it
// changed in a database during one answer, so the whole of it can be undone.

/// A value Jot gives for a property, before it is stored.
public enum JotCell {
    public enum Input: Equatable, Sendable {
        case clear
        case text(String)
        case number(Double)
        case date(DueDay, end: DueDay?)
        case bool(Bool)
        /// Option names, for select, multi-select and status.
        case options([String])
        case url(String)
    }

    /// What a written value means for a property of this type; nil when it can't be one.
    public static func input(_ value: JSONValue, for type: PropertyType) -> Input? {
        if value == .null { return .clear }
        if let text = value.stringValue, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, value.arrayValue == nil {
            return .clear
        }
        switch type {
        case .text:
            return value.stringValue.map { .text($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        case .url:
            return value.stringValue.map { .url($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        case .number:
            if case .number(let number) = value { return .number(number) }
            let cleaned = (value.stringValue ?? "")
                .replacingOccurrences(of: "%", with: "")
                .replacingOccurrences(of: ",", with: ".")
                .trimmingCharacters(in: .whitespaces)
            return Double(cleaned).map(Input.number)
        case .checkbox:
            if case .bool(let bool) = value { return .bool(bool) }
            let word = fold(value.stringValue ?? "")
            if ["true", "yes", "si", "x", "1", "done", "hecho"].contains(word) { return .bool(true) }
            if ["false", "no", "0"].contains(word) { return .bool(false) }
            return nil
        case .date:
            return date(value)
        case .select, .status:
            guard let name = value.arrayValue?.first?.stringValue ?? value.stringValue else { return nil }
            return .options([name.trimmingCharacters(in: .whitespacesAndNewlines)])
        case .multiSelect, .person:
            let names = value.arrayValue?.compactMap(\.stringValue)
                ?? (value.stringValue ?? "").split(separator: ",").map(String.init)
            let cleaned = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            return cleaned.isEmpty ? .clear : .options(cleaned)
        case .relation, .formula, .rollup, .createdTime, .editedTime, .uniqueID:
            return nil
        }
    }

    /// A day ("2027-01-20"), a range ("2027-01-20/2027-01-24", or with "→" or " to "), or an
    /// object with start and end.
    private static func date(_ value: JSONValue) -> Input? {
        if let start = value["start"]?.stringValue.flatMap(day) {
            return .date(start, end: value["end"]?.stringValue.flatMap(day).map { max($0, start) })
        }
        guard let text = value.stringValue else { return nil }
        for separator in ["/", "→", " to ", " - ", " a "] where text.contains(separator) {
            let parts = text.components(separatedBy: separator)
            if parts.count == 2, let start = day(parts[0]), let end = day(parts[1]) {
                return .date(start, end: max(start, end))
            }
        }
        return day(text).map { .date($0, end: nil) }
    }

    private static func day(_ text: String) -> DueDay? {
        DueDay(string: String(text.trimmingCharacters(in: .whitespaces).prefix(10)))
    }

    /// The option a name stands for: the same name (ignoring case and accents), or, for a
    /// status, a common word for its group ("hecho", "en curso", "pendiente").
    public static func option(named name: String, in options: [PropertyOption], isStatus: Bool) -> PropertyOption? {
        let folded = fold(name)
        if let same = options.first(where: { fold($0.name) == folded }) { return same }
        guard isStatus else { return nil }
        let group: StatusGroup? = if doneWords.contains(folded) {
            .done
        } else if doingWords.contains(folded) {
            .inProgress
        } else if toDoWords.contains(folded) {
            .toDo
        } else {
            nil
        }
        return group.flatMap { group in options.first { $0.group == group } }
    }

    private static let doneWords: Set<String> = ["done", "complete", "completed", "finished", "hecho", "hecha", "completado", "completada", "terminado", "terminada", "listo", "lista", "finalizado"]
    private static let doingWords: Set<String> = ["in progress", "doing", "started", "en curso", "en progreso", "en proceso", "haciendo", "empezado", "empezada"]
    private static let toDoWords: Set<String> = ["to do", "todo", "not started", "pending", "pendiente", "sin empezar", "por hacer", "no empezado"]

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The property types Jot can create, by the names it uses.
    public static func propertyType(_ name: String) -> PropertyType? {
        switch fold(name).replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "").replacingOccurrences(of: " ", with: "") {
        case "text": .text
        case "number": .number
        case "date": .date
        case "status": .status
        case "select": .select
        case "multiselect", "tags": .multiSelect
        case "checkbox": .checkbox
        case "person", "people", "assignee", "assignees", "owner": .person
        case "url", "link": .url
        default: nil
        }
    }
}

/// A row as it was before Jot changed it: its title and stored values.
public struct RowSnapshot: Codable, Hashable, Sendable {
    public struct Cell: Codable, Hashable, Sendable {
        public var text: String
        public var number: Double?
        public var date: Date?
        public var dateEnd: Date?
        public var bool: Bool
        public var optionIDs: [String]
        public var url: String
        public var related: [UUID]

        public init(_ value: CellValue) {
            text = value.text
            number = value.number
            date = value.date
            dateEnd = value.dateEnd
            bool = value.bool
            optionIDs = value.optionIDs
            url = value.url
            related = value.related
        }

        public var value: CellValue {
            CellValue(text: text, number: number, date: date, dateEnd: dateEnd, bool: bool, optionIDs: optionIDs, url: url, related: related)
        }
    }

    public var rowID: UUID
    public var title: String
    public var cells: [UUID: Cell]

    public init(rowID: UUID, title: String, cells: [UUID: Cell]) {
        self.rowID = rowID
        self.title = title
        self.cells = cells
    }
}

/// What Jot changed in one database during an answer: one card, one Undo.
public struct DatabaseEdit: Codable, Hashable, Sendable {
    public var addedRows: [UUID] = []
    public var addedProperties: [UUID] = []
    /// The rows it changed, as they were before its first change.
    public var previous: [RowSnapshot] = []

    /// The rows it moved to the Trash, and the columns whose name it changed, with the one they had.
    public var trashedRows: [UUID]?
    public var renamed: [UUID: String]?

    public init() {}

    public var changedRows: Int { previous.filter { !addedRows.contains($0.rowID) }.count }
    public var isEmpty: Bool { addedRows.isEmpty && addedProperties.isEmpty && changedRows == 0 && trashedRows?.isEmpty != false && renamed?.isEmpty != false }
}
