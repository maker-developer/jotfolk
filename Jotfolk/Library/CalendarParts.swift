import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The pieces of the Today screen (`CalendarView`): its plain headings, the day's progress, the
// rows given to the person, the task rows, the card a long press shows and the empty page.
// Quiet rows straight on the white page, like Pages and the assistant's drawer.

// MARK: - Metrics

enum CalendarRowMetrics {
    /// The column on the left, for a checkbox or a database's icon, as wide as the icons in
    /// Pages so the words of every row start on the same line.
    static let lead: CGFloat = 30
    static let insets = EdgeInsets(top: Theme.Space.s, leading: Theme.Space.m + Theme.Space.xxs, bottom: Theme.Space.s, trailing: Theme.Space.l)

    /// A small line drawing beside a row's secondary text (a bell, the repeat, a person), at the
    /// controls' line, in the text's own color.
    static func glyph(_ glyph: Glyph) -> some View {
        GlyphIcon(glyph, size: 15, weight: GlyphStroke.control + 0.15)
    }
}

// MARK: - Heading

/// A section's name, with how many it holds in a lighter tone, and on the right whatever the
/// section offers (the day's progress, a button). Plain gray, as Pages and the drawer write theirs.
struct CalendarSectionHeader<Accessory: View>: View {
    let title: Text
    var count: Int?
    var tint: Color = Theme.graphite
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
            title
                .foregroundStyle(tint)
            if let count {
                Text(verbatim: "\(count)")
                    .monospacedDigit()
                    .foregroundStyle(tint.opacity(0.5))
                    .contentTransition(.numericText(value: Double(count)))
            }
            Spacer(minLength: Theme.Space.s)
            accessory
        }
        .font(.jfSecondary)
        .textCase(nil)
        .padding(.top, Theme.Space.s)
        .animation(Theme.Motion.standard, value: count)
        .accessibilityElement(children: .contain)
    }
}

extension CalendarSectionHeader where Accessory == EmptyView {
    init(_ title: LocalizedStringKey, count: Int? = nil, tint: Color = Theme.graphite) {
        self.init(title: Text(title), count: count, tint: tint) { EmptyView() }
    }

    init(_ title: Text, count: Int? = nil, tint: Color = Theme.graphite) {
        self.init(title: title, count: count, tint: tint) { EmptyView() }
    }
}

extension CalendarSectionHeader {
    init(_ title: LocalizedStringKey, count: Int? = nil, tint: Color = Theme.graphite, @ViewBuilder accessory: () -> Accessory) {
        self.init(title: Text(title), count: count, tint: tint, accessory: accessory)
    }
}

// MARK: - The day's progress

/// "4 of 7 done" and a fine line that fills with the app's watercolors as tasks are checked.
/// When the last one is done, a check draws itself in.
struct DayTally: View {
    let done: Int
    let total: Int

    private var isComplete: Bool { total > 0 && done >= total }
    private var fraction: CGFloat { total == 0 ? 0 : min(1, CGFloat(done) / CGFloat(total)) }

    private static let width: CGFloat = 44
    private static let paint = LinearGradient(colors: Array(AssistantRing.paintColors.prefix(4)), startPoint: .leading, endPoint: .trailing)

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            if isComplete {
                DrawnCheck()
                    .transition(.opacity)
            }
            Text("\(done) of \(total) done")
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(done)))
                .foregroundStyle(isComplete ? Theme.ink : Theme.graphite)
            Capsule()
                .fill(Theme.line)
                .frame(width: Self.width, height: 4)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(Self.paint)
                        .frame(width: Self.width * fraction)
                        .opacity(done == 0 ? 0 : 1)
                }
        }
        .font(.jfSecondary)
        .animation(Theme.Motion.standard, value: done)
        .animation(Theme.Motion.standard, value: total)
        .accessibilityElement(children: .combine)
    }
}

/// A check that draws itself in as it appears.
private struct DrawnCheck: View {
    @State private var drawn = false

    var body: some View {
        Image(systemName: "checkmark")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .symbolEffect(.drawOn, isActive: !drawn)
            .onAppear { drawn = true }
    }
}

// MARK: - Assigned row

/// A database row given to the person: its database's icon in the left column, its title, the
/// database it lives in, and on the right its day (brick red when late, ink when today).
struct AssignedTaskRow: View {
    let item: AssignedRow
    let today: DueDay

    private var due: DueDay { DueDay(item.date) }

    private var dueColor: Color {
        if due < today { return Theme.overdue }
        return due == today ? Theme.ink : Theme.graphite
    }

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            PageBadge(page: item.database, size: CalendarRowMetrics.lead, radius: 9, plain: true)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(item.row.displayTitle)
                    .font(.jfBody)
                    .foregroundStyle(item.row.title.isEmpty ? Theme.graphite : Theme.ink)
                    .lineLimit(2)
                HStack(spacing: Theme.Space.xs) {
                    CalendarRowMetrics.glyph(.user)
                    Text(item.database.displayTitle)
                        .lineLimit(1)
                }
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
            }
            Spacer(minLength: Theme.Space.s)
            Text(DueFormat.label(for: due, today: today))
                .font(.jfSecondary)
                .monospacedDigit()
                .foregroundStyle(dueColor)
                .lineLimit(1)
                .fixedSize()
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Task row

/// One task: its checkbox, its text and the page it lives in, and on the right its time (or
/// its day, under Overdue and Later, brick red while late).
struct CalendarTaskRow: View {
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
        HStack(alignment: .center, spacing: Theme.Space.m) {
            Button(action: toggle) {
                Checkbox(isChecked: isDone)
                    .frame(width: CalendarRowMetrics.lead, height: CalendarRowMetrics.lead)
                    .contentShape(.rect.inset(by: -Theme.Space.s))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(isDone ? Text("Mark as not done") : Text("Mark as done"))

            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(Self.text(of: block))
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
                        CalendarRowMetrics.glyph(ReminderFormat.glyph(for: block))
                        Text(verbatim: ReminderFormat.label(for: time))
                            .lineLimit(1)
                    }
                    if let rule = block.repeatRule {
                        CalendarRowMetrics.glyph(.sync)
                            .accessibilityLabel(Text(verbatim: RepeatFormat.label(for: rule)))
                    }
                }
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
            }

            Spacer(minLength: Theme.Space.s)

            trailing
                .font(.jfSecondary)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        }
        .contentShape(.rect)
    }

    /// The day under Overdue and Later; otherwise the reminder time, with its bell or alarm.
    @ViewBuilder
    private var trailing: some View {
        if showsDay {
            Text(DueFormat.label(for: due, today: today))
                .foregroundStyle(isLate ? Theme.overdue : Theme.graphite)
        } else if let time = block.reminderTime {
            HStack(spacing: Theme.Space.xxs) {
                CalendarRowMetrics.glyph(ReminderFormat.glyph(for: block))
                Text(verbatim: ReminderFormat.label(for: time))
            }
            .foregroundStyle(isDone ? Theme.graphite : Theme.ink)
        }
    }

    static func text(of block: Block) -> String {
        let text = block.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? String(localized: "Untitled task") : text
    }
}

// MARK: - Peek

/// What a long press on a task shows above its menu: the page it lives in, the task in large
/// type, its day, time and repeat, and the start of the page fading out below.
struct TaskPeek: View {
    let block: Block
    let page: Page
    let due: DueDay
    let today: DueDay

    private var excerpt: String {
        String(page.plainTextCache.prefix(500)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        let excerpt = excerpt
        let isLate = due < today && !block.isChecked
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.s) {
                PageBadge(page: page, size: 26, radius: 8, plain: true)
                Text(page.displayTitle)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(1)
            }
            Text(CalendarTaskRow.text(of: block))
                .font(.jfHeading3)
                .foregroundStyle(block.isChecked ? Theme.graphite : Theme.ink)
                .strikethrough(block.isChecked)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Theme.Space.m) {
                detail(DueFormat.label(for: due, today: today), glyph: .calendar)
                    .foregroundStyle(isLate ? Theme.overdue : Theme.graphite)
                if let time = block.reminderTime {
                    detail(ReminderFormat.label(for: time), glyph: ReminderFormat.glyph(for: block))
                }
                if let rule = block.repeatRule {
                    detail(RepeatFormat.label(for: rule), glyph: .sync)
                }
            }
            .font(.footnote)
            .foregroundStyle(Theme.graphite)
            if !excerpt.isEmpty {
                Text(verbatim: excerpt)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.ink2)
                    .lineSpacing(3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .mask {
                        LinearGradient(stops: [.init(color: .black, location: 0.5), .init(color: .clear, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                    .padding(.top, Theme.Space.xs)
            }
        }
        .padding(Theme.Space.l)
        .frame(width: 320, height: excerpt.isEmpty ? nil : 300, alignment: .topLeading)
        .background(Theme.page)
    }

    private func detail(_ text: String, glyph: Glyph) -> some View {
        HStack(spacing: Theme.Space.xxs) {
            CalendarRowMetrics.glyph(glyph)
            Text(verbatim: text)
                .lineLimit(1)
        }
    }
}

// MARK: - Empty

/// Nothing dated yet: a desk calendar with its day ticked off, a sun and a sprig, and a way to
/// add the first task.
struct CalendarEmptyState: View {
    let newTask: () -> Void

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            CalendarInk(width: 240)
                .padding(.bottom, Theme.Space.xs)
            Text("Nothing due")
                .font(.jfHeading3)
                .foregroundStyle(Theme.ink)
            Text("Give a to-do a date from the ⋯ menu while you write, and it shows up here.")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
            Button(action: newTask) {
                Text("New Task")
                    .font(.jfBody.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, Theme.Space.l + Theme.Space.xs)
                    .frame(height: Theme.Control.touch)
                    .background(Theme.paper, in: .capsule)
            }
            .buttonStyle(.pressable)
            .padding(.top, Theme.Space.m)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Theme.Space.xl)
        .padding(.vertical, Theme.Space.xxl)
        .jfArrival(0)
    }
}
