import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The pieces of Home (`HomeView`): the line that says how today is going and leads to Today,
// the card of the page last worked on, the tiles that start something new, the recent pages
// as small sheets of paper and the favorites as tiles. Pages wear a soft color of their own,
// like the conversations in Jot's list.

// MARK: - Greeting

enum HomeGreeting {
    /// "Good morning, Alejandro", or only the greeting while the account has no name.
    static func line(name: String, at date: Date = .now) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        let greeting = switch hour {
        case 5..<13: String(localized: "Good morning")
        case 13..<20: String(localized: "Good afternoon")
        default: String(localized: "Good evening")
        }
        let first = name.split(separator: " ").first.map(String.init) ?? ""
        return first.isEmpty ? greeting : "\(greeting), \(first)"
    }
}

// MARK: - Page color and words

extension Page {
    /// A soft color for the page's badge on Home, the same on every launch and device.
    /// Databases are always lavender, so they read as tables at a glance.
    var homeTint: TagColor {
        if kind == .database { return .lavender }
        let colors: [TagColor] = [.sky, .sage, .peach, .lavender, .rose, .sand, .mint]
        let sum = uuid.uuidString.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return colors[sum % colors.count]
    }

    /// The first words written on the page, on one line, without repeating the title.
    func homePreview(limit: Int = 140) -> String? {
        let lines = plainTextCache
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let body = lines.first == title ? Array(lines.dropFirst()) : lines
        let text = body.prefix(4).joined(separator: " ")
        return text.isEmpty ? nil : String(text.prefix(limit))
    }

    /// The rows of a database page, outside the trash.
    var homeRowCount: Int {
        (database?.rows ?? []).filter { !$0.isTrashed }.count
    }

    /// The page's own to-dos: how many are done, of how many. `nil` when it has none.
    var homeTaskCount: (done: Int, total: Int)? {
        let todos = (blocks ?? []).filter { $0.type == .todo }
        guard !todos.isEmpty else { return nil }
        return (todos.filter(\.isChecked).count, todos.count)
    }
}

/// A page's icon on its soft color, in a rounded square (Jot's conversations use circles).
struct PageBadge: View {
    let page: Page
    var size: CGFloat = Theme.Control.regular
    var radius: CGFloat = 10

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(page.homeTint.background)
            .frame(width: size, height: size)
            .overlay {
                PageIconView(page.icon, size: size * 0.5)
                    .foregroundStyle(Theme.ink2)
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Today

/// How today is going, read from the dated to-dos: done today, still open for today (late
/// ones included) and how many of those are late.
struct HomeDay: Equatable {
    var done = 0
    var open = 0
    var late = 0

    var total: Int { done + open }
    var progress: Double { total == 0 ? 0 : Double(done) / Double(total) }

    init(todos: [Block], today: DueDay = .today()) {
        for block in todos {
            guard let due = block.dueDay, let page = block.page, page.trashedAt == nil else { continue }
            if block.isChecked {
                if due == today { done += 1 }
            } else if due <= today {
                open += 1
                if due < today { late += 1 }
            }
        }
    }
}

/// One line about today, on paper: a small ring of the day's progress, what is left, a tag for
/// late tasks and a chevron. Tapping it opens Today, where the tasks are.
struct HomeTodayLink: View {
    let day: HomeDay
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.m) {
                ZStack {
                    Circle()
                        .stroke(Theme.well, lineWidth: 3.5)
                    Circle()
                        .trim(from: 0, to: day.progress)
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if day.open == 0 {
                        GlyphIcon(.check, size: Theme.Icon.xs, weight: GlyphStroke.bar)
                            .foregroundStyle(Theme.accent)
                    }
                }
                .frame(width: 30, height: 30)
                .animation(Theme.Motion.gentle, value: day.progress)

                VStack(alignment: .leading, spacing: 1) {
                    Group {
                        if day.open > 0 {
                            Text("\(day.open) left for today")
                        } else {
                            Text("All Done for Today")
                        }
                    }
                    .font(.jfSecondary.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    Text("\(day.done) of \(day.total) done")
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                        .monospacedDigit()
                }
                .lineLimit(1)

                Spacer(minLength: Theme.Space.s)

                if day.late > 0 {
                    Text("\(day.late) past due")
                        .font(.jfLabel)
                        .foregroundStyle(Theme.overdue)
                        .monospacedDigit()
                        .lineLimit(1)
                        .jfTagPadding()
                        .background(Theme.overdue.opacity(0.12), in: .capsule)
                }
                GlyphIcon(.chevronRight, size: Theme.Icon.xs)
                    .foregroundStyle(Theme.graphite.opacity(0.6))
            }
            .padding(.leading, Theme.Space.m)
            .padding(.trailing, Theme.Space.l)
            .padding(.vertical, Theme.Space.s + Theme.Space.xxs)
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            .contentShape(.rect(cornerRadius: Theme.Radius.card))
        }
        .buttonStyle(.pressableCard)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Today"))
    }
}

// MARK: - Continue

/// The page last worked on, large: its badge, title, when it was edited and where it lives,
/// the first lines written on it, and how far along its to-dos are.
struct ContinueCard: View {
    let page: Page

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                PageBadge(page: page, size: 44, radius: 12)
                VStack(alignment: .leading, spacing: 1) {
                    Text(page.displayTitle)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    HStack(spacing: Theme.Space.xs) {
                        Text("Edited \(page.updatedAt, format: .relative(presentation: .named))")
                        if let parent = page.parent {
                            Text(verbatim: "·")
                            Text(parent.displayTitle)
                        }
                    }
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(1)
                }
            }

            if let preview = page.homePreview(limit: 220) {
                Text(preview)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(3)
                    .lineSpacing(2)
                    .multilineTextAlignment(.leading)
            } else if page.kind == .database {
                Text("\(page.homeRowCount) rows")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
            }

            if let tasks = page.homeTaskCount {
                HStack(spacing: Theme.Space.m - Theme.Space.xxs) {
                    Capsule()
                        .fill(Theme.well)
                        .frame(height: 5)
                        .overlay(alignment: .leading) {
                            GeometryReader { proxy in
                                Capsule()
                                    .fill(Theme.accent)
                                    .frame(width: proxy.size.width * CGFloat(tasks.done) / CGFloat(max(tasks.total, 1)))
                            }
                        }
                    Text("\(tasks.done) of \(tasks.total) done")
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jfCard()
        .contentShape(.rect(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Start

/// What a tile on Home starts: a blank page, a checklist, a page to draw on, or a table.
enum HomeStart: String, CaseIterable, Identifiable {
    case page, list, drawing, table

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .page: "Page"
        case .list: "List"
        case .drawing: "Drawing"
        case .table: "Table"
        }
    }

    var glyph: Glyph {
        switch self {
        case .page: .fileText
        case .list: .listTodo
        case .drawing: .penNib
        case .table: .table
        }
    }

    var tint: TagColor {
        switch self {
        case .page: .sky
        case .list: .sage
        case .drawing: .peach
        case .table: .lavender
        }
    }
}

/// A tile that starts something new: its glyph on a soft circle, and its name.
struct HomeStartTile: View {
    let start: HomeStart

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            Circle()
                .fill(start.tint.background)
                .frame(width: 34, height: 34)
                .overlay {
                    GlyphIcon(start.glyph, size: Theme.Icon.m)
                        .foregroundStyle(Theme.ink2)
                }
            Text(start.title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 84)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .contentShape(.rect(cornerRadius: Theme.Radius.card))
    }
}

// MARK: - Recent

/// A recent page as a small sheet of paper: its badge, title, the first words written on it
/// and when it was edited.
struct HomePageCard: View {
    let page: Page

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageBadge(page: page, size: 30, radius: 9)
                .padding(.bottom, Theme.Space.m)
            Text(page.displayTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if let preview = page.homePreview() {
                Text(preview)
                    .font(.caption)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .padding(.top, Theme.Space.xxs)
            } else if page.kind == .database {
                Text("\(page.homeRowCount) rows")
                    .font(.caption)
                    .foregroundStyle(Theme.graphite)
                    .padding(.top, Theme.Space.xxs)
            }
            Spacer(minLength: Theme.Space.s)
            Text(page.updatedAt, format: .relative(presentation: .named))
                .font(.caption2)
                .foregroundStyle(Theme.graphite.opacity(0.85))
                .lineLimit(1)
        }
        .padding(Theme.Space.m + Theme.Space.xxs)
        .frame(width: 150, height: 168, alignment: .topLeading)
        .jfCard()
        .contentShape(.rect(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Favorites

/// A favorite page as a tile: its badge and title, on paper.
struct HomeFavoriteTile: View {
    let page: Page

    var body: some View {
        HStack(spacing: Theme.Space.s + Theme.Space.xxs) {
            PageBadge(page: page, size: 32, radius: 9)
            Text(page.displayTitle)
                .font(.jfBody.weight(.medium))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(Theme.Space.s + Theme.Space.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .contentShape(.rect(cornerRadius: Theme.Radius.card))
    }
}
