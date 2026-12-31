import Foundation

/// How much a to-do matters. Most have none, and say nothing.
public enum TaskPriority: String, Codable, CaseIterable, Comparable, Sendable {
    case low, medium, high

    /// As someone writes it, in either language: "high", "Alta", "prioridad media".
    public init?(word: String) {
        let word = word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "prioridad ", with: "").replacingOccurrences(of: " priority", with: "")
        switch word {
        case "high", "alta", "alto", "urgent", "urgente": self = .high
        case "medium", "media", "medio", "normal": self = .medium
        case "low", "baja", "bajo": self = .low
        default: return nil
        }
    }

    private var rank: Int { switch self { case .low: 0; case .medium: 1; case .high: 2 } }
    public static func < (a: Self, b: Self) -> Bool { a.rank < b.rank }
}
