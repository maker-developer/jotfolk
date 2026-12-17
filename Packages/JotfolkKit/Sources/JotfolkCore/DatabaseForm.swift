import Foundation

/// A form on a database: each property is a question, and every answer adds a row.
public enum DatabaseForm {
    /// Whether a property of this type can be a question. Worked-out values, links to other
    /// rows and people are filled in by the team, not by whoever answers.
    public static func asks(_ type: PropertyType) -> Bool {
        switch type {
        case .text, .number, .date, .status, .select, .multiSelect, .checkbox, .url: true
        default: false
        }
    }

    /// Questions a new form leaves out until someone adds them: a row's status is the team's
    /// to set.
    public static func hiddenByDefault(_ type: PropertyType) -> Bool {
        type == .status
    }

    /// The required questions left unanswered, in the order given. A required checkbox must
    /// be ticked ("I agree"); the title is `DatabaseField.title`.
    public static func missing(
        required: [UUID],
        title: String,
        values: [UUID: CellValue],
        types: [UUID: PropertyType]
    ) -> [UUID] {
        required.filter { id in
            if id == DatabaseField.title {
                return title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            guard let type = types[id], asks(type) else { return false }
            return (values[id] ?? CellValue()).isEmpty(for: type)
        }
    }

    /// A number as typed in a form: "1.5", "1,5" or "1 200". `nil` when it isn't one.
    public static func number(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let compact = trimmed.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{00A0}", with: "")
        if let value = Double(compact) { return value }
        // A comma for decimals, as in Spanish: only when there's one and no dot.
        if compact.filter({ $0 == "," }).count == 1, !compact.contains(".") {
            return Double(compact.replacingOccurrences(of: ",", with: "."))
        }
        return nil
    }

    /// Whether a link looks complete enough to keep ("jotfolk.app", "https://…").
    public static func isLink(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return false }
        let withScheme = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: withScheme), let host = url.host() else { return false }
        return host.contains(".")
    }
}
