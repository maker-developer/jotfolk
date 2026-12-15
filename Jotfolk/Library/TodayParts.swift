import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The pieces of the Today screen (`TodayView`): the day card at the top, with a ring of the
// day's progress around Jot's cat and the coming week below it; the rows given to the person,
// as small paper cards; and the task rows.

// MARK: - The day in numbers

/// How today stands: tasks done today, tasks still open for today (late ones included), how
/// many of those are late, and when the next task after today is due.
struct DaySummary: Equatable {
    var done = 0
    var open = 0
    var overdue = 0
    /// The next day with an open task after today, as it reads ("Tomorrow", "Friday").
    var next: String?

    var total: Int { done + open }
    var progress: Double { total == 0 ? 0 : Double(done) / Double(total) }

    /// The cat shows how the day goes: asleep with nothing to do, working once a task is
    /// done, happy when everything is.
    var mood: JotCat.Mood {
        if total == 0 { return .sleeping }
        if open == 0 { return .happy }
        return done > 0 ? .writing : .idle
    }
}

/// One of the next seven days in the week strip, and how many open tasks fall on it.
struct WeekDayCount: Identifiable, Equatable {
    /// Days from today: 0 is today.
    let offset: Int
    let day: DueDay
    let count: Int
    var id: Int { offset }
}

// MARK: - Day card

/// The top of Today: the ring and the cat, what is done and what is left, a tag for late
/// tasks, and the week. A day in the week takes the list to its tasks; the tag to the late ones.
struct TodayDayCard: View {
    let summary: DaySummary
    let week: [WeekDayCount]
    let select: (Int) -> Void
    let showOverdue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.l) {
                DayRing(progress: summary.progress, mood: summary.mood)
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    headline
                        .jfText(.heading3)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                    HStack(spacing: Theme.Space.s) {
                        subline
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                            .lineLimit(summary.total == 0 && summary.next == nil ? 3 : 1)
                        if summary.overdue > 0 {
                            Button(action: showOverdue) {
                                Text("\(summary.overdue) overdue")
                                    .font(.jfLabel)
                                    .foregroundStyle(Theme.overdue)
                                    .jfTagPadding()
                                    .background(Theme.overdue.opacity(0.12), in: .capsule)
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)

            Rectangle()
                .fill(Theme.line)
                .frame(height: 0.75)
                .padding(.vertical, Theme.Space.m)

            WeekStrip(week: week, select: select)
        }
        .padding(Theme.Space.l)
        .jfCard()
        .animation(Theme.Motion.standard, value: summary)
    }

    private var headline: Text {
        if summary.total == 0 {
            return summary.next == nil ? Text("Nothing due") : Text("Nothing for today")
        }
        if summary.open == 0 { return Text("All Done for Today") }
        return Text("\(summary.done) of \(summary.total) done")
    }

    private var subline: Text {
        if summary.open == 0, let next = summary.next {
            return Text("Next up: \(next)")
        }
        if summary.total == 0 {
            return Text("Give a to-do a date from the ⋯ menu while you write, and it shows up here.")
        }
        if summary.open == 0 { return Text("Every task is checked off. Well done!") }
        return Text("\(summary.open) left")
    }
}

/// The day's progress as a ring that fills with the accent, Jot's cat inside it.
struct DayRing: View {
    let progress: Double
    let mood: JotCat.Mood
    var size: CGFloat = 68

    private var lineWidth: CGFloat { size * 0.075 }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.well, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            JotCat(mood: mood, size: size * 0.52)
                .foregroundStyle(Theme.ink2)
        }
        .frame(width: size, height: size)
        .animation(Theme.Motion.gentle, value: progress)
        .accessibilityHidden(true)
    }
}

// MARK: - Week

/// Today and the six days after it, each with a dot for every open task (up to three).
/// Today is filled with the accent.
struct WeekStrip: View {
    let week: [WeekDayCount]
    let select: (Int) -> Void

    var body: some View {
        HStack(spacing: Theme.Space.xs + Theme.Space.xxs) {
            ForEach(week) { day in
                Button { select(day.offset) } label: {
                    WeekDayChip(day: day)
                }
                .buttonStyle(.pressable)
                .disabled(day.count == 0)
            }
        }
    }
}

private struct WeekDayChip: View {
    let day: WeekDayCount

    private var isToday: Bool { day.offset == 0 }

    var body: some View {
        let date = day.day.date()
        VStack(spacing: 3) {
            Text(date, format: .dateTime.weekday(.narrow))
                .font(.caption2.weight(.semibold))
                .opacity(0.75)
            Text(date, format: .dateTime.day())
                .font(.body.weight(.semibold))
                .monospacedDigit()
            HStack(spacing: 3) {
                ForEach(0..<min(day.count, 3), id: \.self) { _ in
                    Circle()
                        .fill(isToday ? Theme.onAccent : Theme.accent)
                        .frame(width: 5, height: 5)
                }
            }
            .frame(height: 5)
        }
        .foregroundStyle(isToday ? Theme.onAccent : Theme.ink)
        .frame(maxWidth: .infinity)
        .frame(height: 62)
        .background(isToday ? Theme.accent : Theme.paper, in: .rect(cornerRadius: Theme.Radius.control + Theme.Space.xxs, style: .continuous))
        .contentShape(.rect(cornerRadius: Theme.Radius.control + Theme.Space.xxs, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(date, format: .dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityValue(Text("\(day.count) to-dos"))
    }
}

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
