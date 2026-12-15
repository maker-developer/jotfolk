import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The pieces of the Today screen (`TodayView`): the rows given to the person, as small paper
// cards, and the task rows.

// MARK: - Assigned card

/// A database row given to the person, as a small sheet of paper: who it's for, its database,
/// its title and its day (brick red when late, the accent when today).
struct AssignedCard: View {
    let item: AssignedRow
    let today: DueDay

    private var due: DueDay { DueDay(item.date) }

    private var dueColor: Color {
        if due < today { return Theme.overdue }
        return due == today ? Theme.accent : Theme.graphite
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s) {
                GlyphIcon(.user, size: Theme.Icon.s)
                    .foregroundStyle(Theme.ink2)
                    .frame(width: 28, height: 28)
                    .background(TagColor.sky.background, in: .circle)
                PageIconView(item.database.icon, size: Theme.Icon.xs)
                    .foregroundStyle(Theme.graphite)
                Text(item.database.displayTitle)
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(1)
            }
            Text(item.row.displayTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(item.row.title.isEmpty ? Theme.graphite : Theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .padding(.top, Theme.Space.m)
            Spacer(minLength: Theme.Space.s)
            Text(DueFormat.label(for: due, today: today))
                .font(.jfLabel)
                .foregroundStyle(dueColor)
                .lineLimit(1)
        }
        .padding(Theme.Space.m + Theme.Space.xxs)
        .frame(width: 200, height: 128, alignment: .topLeading)
        .jfCard()
        .contentShape(.rect(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Task row

/// One task: its checkbox, its text and the page it lives in, and on the right its time (or
/// its day, under Overdue and Later, brick red while late).
struct TodayTaskRow: View {
    let block: Block
    let page: Page
    let due: DueDay
    let today: DueDay
    /// Whether the section header doesn't already say the day.
    let showsDay: Bool
    let toggle: () -> Void

    private var isDone: Bool { block.isChecked }
    private var isLate: Bool { due < today && !isDone }

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.s) {
            Button(action: toggle) {
                Checkbox(isChecked: isDone)
                    .frame(width: Theme.Control.compact, height: Theme.Control.compact)
                    .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(isDone ? Text("Mark as not done") : Text("Mark as done"))

            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(taskText)
                    .font(.jfBody)
                    .foregroundStyle(isDone ? Theme.graphite : Theme.ink)
                    .animatedStrikethrough(isDone)
                    .lineLimit(3)
                HStack(spacing: Theme.Space.xs) {
                    PageIconView(page.icon, size: Theme.Icon.xs)
                    Text(page.displayTitle)
                        .lineLimit(1)
                    if showsDay, let time = block.reminderTime {
                        Text(verbatim: "·")
                        GlyphIcon(ReminderFormat.glyph(for: block), size: Theme.Icon.xs)
                        Text(verbatim: ReminderFormat.label(for: time))
                            .lineLimit(1)
                    }
                    if let rule = block.repeatRule {
                        GlyphIcon(.sync, size: Theme.Icon.xs)
                            .accessibilityLabel(Text(verbatim: RepeatFormat.label(for: rule)))
                    }
                }
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
            }

            Spacer(minLength: Theme.Space.s)

            trailing
                .font(.jfLabel)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        }
        .contentShape(.rect)
    }

    /// The day under Overdue and Later; otherwise the reminder time, with its bell or clock.
    @ViewBuilder
    private var trailing: some View {
        if showsDay {
            Text(DueFormat.label(for: due, today: today))
                .foregroundStyle(isLate ? Theme.overdue : Theme.graphite)
        } else if let time = block.reminderTime {
            HStack(spacing: Theme.Space.xxs) {
                GlyphIcon(ReminderFormat.glyph(for: block), size: Theme.Icon.xs)
                Text(verbatim: ReminderFormat.label(for: time))
            }
            .foregroundStyle(isDone ? Theme.graphite : Theme.accent)
        }
    }

    private var taskText: String {
        let text = block.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? String(localized: "Untitled task") : text
    }
}
