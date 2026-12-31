import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// How a to-do's priority reads. One without any shows nothing.

extension TaskPriority {
    var title: LocalizedStringResource {
        switch self {
        case .low: "Low Priority"
        case .medium: "Medium Priority"
        case .high: "High Priority"
        }
    }

    /// Only the high one speaks up.
    var tint: Color { self == .high ? Theme.overdue : Theme.graphite }
}

/// The small flag beside a to-do's other facts.
struct PriorityFlag: View {
    let priority: TaskPriority
    var isDone = false
    var size: CGFloat = 12

    var body: some View {
        Image(systemName: priority == .low ? "flag" : "flag.fill")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(isDone ? Theme.graphite : priority.tint)
            .accessibilityLabel(Text(priority.title))
    }
}

/// The choices, shared by the editor's More menu and the chip's menu.
struct PriorityMenuItems: View {
    let block: Block
    let editor: PageEditor

    var body: some View {
        ForEach(TaskPriority.allCases.reversed(), id: \.self) { priority in
            Button { editor.setPriority(priority, for: block) } label: {
                Label { Text(priority.title) } icon: { (block.priority == priority ? Glyph.check : .flag).image }
            }
        }
        if block.priority != nil {
            Divider()
            Button(role: .destructive) { editor.setPriority(nil, for: block) } label: { Label("No Priority", glyph: .minus) }
        }
    }
}
