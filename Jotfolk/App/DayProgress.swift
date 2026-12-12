import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData

extension Notification.Name {
    /// The last task due today (or late) was just done.
    static let jotDayDone = Notification.Name("jotDayDone")
}

/// Notices when a to-do gets done, and when it was the last one for today: a tick for each
/// task, and a celebration for the day.
@MainActor
enum DayProgress {
    /// A to-do that is still to do and due today or earlier.
    static func isOpenToday(_ block: Block, today: DueDay = .today()) -> Bool {
        guard block.type == .todo, !block.isChecked, let due = block.dueDay else { return false }
        return due <= today
    }

    /// Call right after checking a to-do on or off, with whether it was open for today before.
    static func didToggle(_ block: Block, wasOpenToday: Bool, today: DueDay = .today()) {
        // Done means checked, or a repeating task moved on to its next day.
        let isDone = block.isChecked || (wasOpenToday && !isOpenToday(block, today: today))
        guard isDone else { return }
        guard wasOpenToday, let context = block.modelContext, remainingToday(in: context, today: today) == 0 else {
            Sounds.play(.done)
            return
        }
        Sounds.play(.dayDone)
        NotificationCenter.default.post(name: .jotDayDone, object: nil)
    }

    private static func remainingToday(in context: ModelContext, today: DueDay) -> Int {
        let todo = BlockType.todo.rawValue
        let open = (try? context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.typeRaw == todo && $0.isChecked == false }))) ?? []
        return open.filter { block in
            guard let due = block.dueDay, due <= today, let page = block.page else { return false }
            return page.trashedAt == nil
        }.count
    }
}
