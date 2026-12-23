import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// Account's profile: what the person has been writing, as a map of the last weeks where each
// day is a drop of ink, darker the more was written, and three numbers under it.

// MARK: - Reading

/// What was written each day of the last weeks, read from the notes on this device: every block
/// counts on the day it was written and, if later, on the day it was last edited; every page on
/// the day it was made.
struct AccountActivity: Equatable {
    /// One count per day, the first being the first day of the oldest week shown.
    var days: [Int]
    /// Where today is in `days`; the days after it haven't come yet.
    var todayIndex: Int
    var start: Date
    var weeks: Int
    /// Days in a row with something written, up to today (or yesterday, while today is empty).
    var streak: Int
    var pages: Int
    /// To-dos checked off since the first of the month.
    var doneThisMonth: Int

    static let empty = AccountActivity(days: [], todayIndex: 0, start: .now, weeks: 0, streak: 0, pages: 0, doneThisMonth: 0)

    /// The day at a place in the map.
    func date(of index: Int) -> Date { Calendar.current.date(byAdding: .day, value: index, to: start) ?? start }

    /// The pages last written in on a day, the most first.
    @MainActor
    func pages(on index: Int, in context: ModelContext) -> [String] {
        let from = date(of: index), to = date(of: index + 1)
        let blocks = (try? context.fetch(FetchDescriptor<Block>(predicate: #Predicate {
            ($0.updatedAt >= from && $0.updatedAt < to) || ($0.createdAt >= from && $0.createdAt < to)
        }))) ?? []
        var counts: [String: Int] = [:]
        for block in blocks { if let page = block.page, page.trashedAt == nil { counts[page.displayTitle, default: 0] += 1 } }
        return counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
    }

    var activeDays: Int { days.prefix(todayIndex + 1).filter { $0 > 0 }.count }

    @MainActor
    static func read(in context: ModelContext, weeks: Int = 18, calendar: Calendar = .current, now: Date = .now) -> AccountActivity {
        let today = calendar.startOfDay(for: now)
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let start = calendar.date(byAdding: .weekOfYear, value: -(weeks - 1), to: thisWeek) ?? thisWeek
        let count = weeks * 7
        var days = Array(repeating: 0, count: count)

        func index(of date: Date) -> Int? {
            guard date >= start else { return nil }
            let offset = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: date)).day ?? -1
            return (0..<count).contains(offset) ? offset : nil
        }

        let from = start
        var blocks = FetchDescriptor<Block>(predicate: #Predicate { $0.createdAt >= from || $0.updatedAt >= from })
        blocks.propertiesToFetch = [\.createdAt, \.updatedAt]
        for block in (try? context.fetch(blocks)) ?? [] {
            let made = index(of: block.createdAt)
            if let made { days[made] += 1 }
            if let edited = index(of: block.updatedAt), edited != made { days[edited] += 1 }
        }
        var made = FetchDescriptor<Page>(predicate: #Predicate { $0.createdAt >= from })
        made.propertiesToFetch = [\.createdAt]
        for page in (try? context.fetch(made)) ?? [] {
            if let day = index(of: page.createdAt) { days[day] += 1 }
        }

        let row = PageKind.row.rawValue
        let pages = (try? context.fetchCount(FetchDescriptor<Page>(predicate: #Predicate { $0.trashedAt == nil && $0.kindRaw != row }))) ?? 0
        let monthStart = calendar.dateInterval(of: .month, for: today)?.start ?? today
        let todo = BlockType.todo.rawValue
        let done = (try? context.fetchCount(FetchDescriptor<Block>(predicate: #Predicate {
            $0.typeRaw == todo && $0.isChecked && $0.updatedAt >= monthStart
        }))) ?? 0

        let todayIndex = index(of: today) ?? count - 1
        #if DEBUG
        // Screenshots: a few months of made-up writing (`-activityDemo`).
        if ProcessInfo.processInfo.arguments.contains("-activityDemo") {
            for day in 0...todayIndex {
                let seed = (day * 7919 + 13) % 97
                days[day] = seed < 30 ? 0 : (seed % 14)
            }
            days[todayIndex] = max(days[todayIndex], 6)
        }
        #endif

        var streak = 0
        var day = days[todayIndex] > 0 ? todayIndex : todayIndex - 1
        while day >= 0, days[day] > 0 {
            streak += 1
            day -= 1
        }

        return AccountActivity(days: days, todayIndex: todayIndex, start: start, weeks: weeks,
                               streak: streak, pages: pages, doneThisMonth: done)
    }
}

// MARK: - The map

/// The weeks side by side, each a column of seven days, every day a drop of ink: barely there
/// when nothing was written, deeper with more. Today has a fine ring. The drops come in from the
/// left when the sheet opens, like paint spreading on wet paper.
struct ActivityMap: View {
    let activity: AccountActivity
    var color: Color = Theme.accent
    /// A day with nothing written.
    var blank: Color = Theme.line
    /// The day looked at, and what a touch on a day does.
    var picked: Int?
    var pick: ((Int) -> Void)?

    @State private var reveal: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let gap: CGFloat = 3
    private static let edge: CGFloat = 2

    var body: some View {
        GeometryReader { proxy in
            let columns = max(activity.weeks, 1)
            // A little room around the grid, so today's ring isn't cut at the edge.
            let cell = (proxy.size.width - 2 * Self.edge - CGFloat(columns - 1) * Self.gap) / CGFloat(columns)
            Canvas { context, _ in
                context.translateBy(x: Self.edge, y: Self.edge)
                let peak = max(activity.days.max() ?? 0, 4)
                context.drawLayer { paint in
                    // Soft at the edges, like ink on paper.
                    paint.addFilter(.blur(radius: 0.5))
                    for (index, count) in activity.days.enumerated() where index <= activity.todayIndex {
                        let rect = Self.rect(index, cell: cell)
                        if count == 0 {
                            paint.fill(Path(roundedRect: rect.insetBy(dx: cell * 0.3, dy: cell * 0.3), cornerRadius: cell),
                                       with: .color(blank))
                            continue
                        }
                        let level = min(4, Int((4 * Double(count) / Double(peak)).rounded(.up)))
                        let opacity = [0, 0.24, 0.44, 0.66, 0.9][level]
                        // Each drop a little off round, the same on every look.
                        let wobble = CGFloat((index * 37) % 7) / 7 - 0.5
                        let drop = rect.insetBy(dx: cell * (0.06 + 0.03 * wobble), dy: cell * (0.06 - 0.03 * wobble))
                        paint.fill(Path(roundedRect: drop, cornerRadius: cell * 0.42, style: .continuous),
                                   with: .color(color.opacity(opacity)))
                    }
                }
                let ring = Self.rect(activity.todayIndex, cell: cell).insetBy(dx: -1.5, dy: -1.5)
                context.stroke(Path(roundedRect: ring, cornerRadius: cell * 0.5, style: .continuous),
                               with: .color(color), lineWidth: 1.2)
                if let picked, activity.days.indices.contains(picked) {
                    let ring = Self.rect(picked, cell: cell).insetBy(dx: -1.5, dy: -1.5)
                    context.stroke(Path(roundedRect: ring, cornerRadius: cell * 0.5, style: .continuous), with: .color(color), lineWidth: 2.2)
                }
            }
            .contentShape(.rect)
            .gesture(SpatialTapGesture().onEnded { tap in
                let step = cell + Self.gap
                pick?(Int((tap.location.x - Self.edge) / step) * 7 + min(6, max(0, Int((tap.location.y - Self.edge) / step))))
            }, including: pick == nil ? .none : .all)
            .mask(alignment: .leading) {
                // Starts well to the left so its soft edge never dims the first week.
                Rectangle()
                    .frame(width: proxy.size.width * reveal + 80)
                    .blur(radius: 10)
                    .offset(x: -50)
            }
        }
        .aspectRatio(CGFloat(max(activity.weeks, 1)) / 7.4, contentMode: .fit)
        .onAppear {
            guard reveal == 0 else { return }
            if reduceMotion {
                reveal = 1
            } else {
                withAnimation(.easeOut(duration: 0.9).delay(0.15)) { reveal = 1 }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Activity over the last \(activity.weeks) weeks"))
        .accessibilityValue(Text("\(activity.activeDays) days with writing"))
    }

    private static func rect(_ index: Int, cell: CGFloat) -> CGRect {
        let column = index / 7
        let row = index % 7
        return CGRect(x: CGFloat(column) * (cell + gap), y: CGFloat(row) * (cell + gap), width: cell, height: cell)
    }
}

// MARK: - Numbers

/// A number large and a word under it, counting up when it changes.
struct ActivityNumber: View {
    let value: Int
    let label: Text

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: "\(value)")
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.ink)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(value)))
            label
                .font(.footnote)
                .foregroundStyle(Theme.graphite)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Section

/// What they've been writing: the map, where a day says what it held when it's touched, and the
/// streak, the pages and the tasks done this month.
struct AccountActivitySection: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.calendar) private var calendar
    @State private var activity = AccountActivity.empty
    /// The numbers start at zero and count up once the map is read.
    @State private var shown = AccountActivity.empty
    @State private var picked: Int?
    @State private var said = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if activity.weeks > 0 {
                ActivityMap(activity: activity, picked: picked, pick: pick)
                Text(verbatim: said)
                    .font(.footnote)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(1)
                    .contentTransition(.opacity)
                    .frame(maxWidth: .infinity, minHeight: 18, alignment: .leading)
            }
            HStack(alignment: .top, spacing: Theme.Space.m) {
                ActivityNumber(value: shown.streak, label: shown.streak == 1 ? Text("day in a row") : Text("days in a row"))
                ActivityNumber(value: shown.pages, label: shown.pages == 1 ? Text("page") : Text("pages"))
                ActivityNumber(value: shown.doneThisMonth, label: shown.doneThisMonth == 1 ? Text("task this month") : Text("tasks this month"))
            }
            .padding(.top, Theme.Space.xs)
        }
        .jfFeedback(.jfSelect, trigger: picked)
        .task {
            activity = AccountActivity.read(in: modelContext, calendar: calendar)
            if picked == nil { said = since }
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(.snappy(duration: 0.6)) { shown = activity }
        }
    }

    private var since: String {
        String(localized: "Since \(activity.start.formatted(.dateTime.month(.wide)))")
    }

    /// Touching a day says what was written on it; touching it again lets it go.
    private func pick(_ day: Int) {
        guard activity.days.indices.contains(day), day <= activity.todayIndex else { return }
        withAnimation(Theme.Motion.quick) {
            guard picked != day else {
                picked = nil
                said = since
                return
            }
            picked = day
            let date = activity.date(of: day).formatted(.dateTime.day().month(.abbreviated))
            let pages = activity.pages(on: day, in: modelContext)
            said = switch pages.count {
            case 0: String(localized: "\(date) · nothing written")
            case 1, 2: "\(date) · \(pages.formatted(.list(type: .and)))"
            default: String(localized: "\(date) · \(pages[0]) and \(pages.count - 1) more")
            }
        }
    }
}
