import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The pieces of the calendar and the notices: plain headings, the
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
    /// A day it will come back on: it can't be ticked yet.
    var isEcho = false
    let toggle: () -> Void

    private var isDone: Bool { block.isChecked }
    private var isLate: Bool { due < today && !isDone }

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            if isEcho {
                GlyphIcon(.sync, size: 19, weight: 1.9).foregroundStyle(Theme.graphite).frame(width: CalendarRowMetrics.lead, height: CalendarRowMetrics.lead)
            } else {
                Button(action: toggle) {
                    Checkbox(isChecked: isDone)
                        .frame(width: CalendarRowMetrics.lead, height: CalendarRowMetrics.lead)
                        .contentShape(.rect.inset(by: -Theme.Space.s))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(isDone ? Text("Mark as not done") : Text("Mark as done"))
            }

            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(Self.text(of: block))
                    .font(.jfBody)
                    .foregroundStyle(isDone ? Theme.graphite : Theme.ink)
                    .animatedStrikethrough(isDone)
                    .lineLimit(3)
                HStack(spacing: Theme.Space.xs) {
                    PageGlyph(page: page, size: Theme.Icon.xs)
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
                    if let priority = block.priority { PriorityFlag(priority: priority, isDone: isDone) }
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
                if let priority = block.priority { PriorityFlag(priority: priority, isDone: block.isChecked) }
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
            InkSceneDrawIn(scene: .day, width: 220)
            Text("Nothing due").font(.jfHeading3).foregroundStyle(Theme.ink)
            Text("Write what you have to do and when, and it shows up here.").font(.jfSecondary).foregroundStyle(Theme.graphite).multilineTextAlignment(.center).frame(maxWidth: 300)
            EmptyScreenButton("New Task", action: newTask).padding(.top, Theme.Space.m)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Space.l)
        .jfArrival(2)
    }
}
