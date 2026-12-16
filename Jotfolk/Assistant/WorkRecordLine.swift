import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Under an answer that made several things, the app's own count of them, read from the notes
/// themselves: "In your notes: 1 database (0 rows) · 3 to-dos · 2 new pages". It sits under the
/// answer's words, so anything the words claim that the notes don't bear out shows at once.
struct WorkRecordLine: View {
    let changes: [AssistantChange]
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        let record = AssistantTools(repository: PageRepository(context: modelContext)).record(of: changes)
        let parts = Self.parts(of: record)
        if !parts.isEmpty {
            Label {
                Text(String(localized: "In your notes: \(parts.joined(separator: " · "))"))
            } icon: {
                ChatSymbol("checkmark.circle", size: Theme.Icon.s)
            }
            .font(.jfSecondary)
            .foregroundStyle(Theme.graphite)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        }
    }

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
