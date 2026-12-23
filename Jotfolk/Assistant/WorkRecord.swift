import Foundation
import JotfolkCore
import JotfolkData

/// The app's own count of what an answer made, read from the notes themselves: "1 database (0
/// rows) · 3 to-dos · 2 new pages", so anything its words claim that the notes don't bear out
/// shows at once.
enum WorkRecord {
    /// The counts, in the order a person reads a job: what holds data, then to-dos, pages, files.
    static func parts(of record: AssistantRecord) -> [String] {
        var parts: [String] = []
        if !record.databases.isEmpty {
            let rows = record.databases.reduce(0) { $0 + $1.rows }
            parts.append(String(localized: "\(record.databases.count) databases") + " " + String(localized: "(\(rows) rows)"))
        }
        if record.newTasks > 0 { parts.append(String(localized: "\(record.newTasks) to-dos")) }
        if record.newPages > 0 { parts.append(String(localized: "\(record.newPages) new pages")) }
        if record.newFiles > 0 { parts.append(String(localized: "\(record.newFiles) files")) }
        if record.changedFiles > 0 { parts.append(String(localized: "\(record.changedFiles) files changed")) }
        if record.changedPages > 0 { parts.append(String(localized: "\(record.changedPages) pages changed")) }
        if !record.trashed.isEmpty { parts.append(String(localized: "\(record.trashed.count) in the Trash")) }
        return parts
    }
}
