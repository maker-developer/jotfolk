import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI
import SwiftData

/// Rows as bars across days, from a start date to an end date. Touch and hold a bar, then
/// drag it to move it; drag its right edge to change when it ends. Tap it to open the row.
struct DatabaseTimeline: View {
    let database: Database
    let view: ViewDefinition
    let rows: [Page]
    let onOpen: (Page) -> Void
    @Environment(\.modelContext) private var modelContext
    @State private var position = ScrollPosition(edge: .leading)
    @GestureState private var drag: BarDrag?
    @State private var isShowingUndated = false

    private struct BarDrag: Equatable {
        var row: UUID
        var days: Int
        var resizing: Bool
    }

    private var repository: PageRepository { PageRepository(context: modelContext) }
    // The week start from Settings (set on the whole app in `RootView`).
    @Environment(\.calendar) private var calendar
    private static let laneHeight: CGFloat = 38
    private static let headerHeight: CGFloat = 44

    private var startProperty: PropertyDefinition? {
        let dates = database.orderedProperties.filter { $0.type == .date }
        return view.settings.dateProperty.flatMap { id in dates.first { $0.uuid == id } } ?? dates.first
    }

    private var endProperty: PropertyDefinition? {
        guard let id = view.settings.endProperty, id != startProperty?.uuid else { return nil }
        return database.property(id).flatMap { $0.type == .date ? $0 : nil }
    }

    /// The property whose option colours the bars: the first status, else the first select.
    private var colorProperty: PropertyDefinition? {
        database.orderedProperties.first { $0.type == .status } ?? database.orderedProperties.first { $0.type == .select }
    }

    private var scale: TimelineScale { view.settings.timelineScale ?? .month }

    var body: some View {
        if let start = startProperty {
            let end = endProperty
            let placed = rows.compactMap { row in repository.span(of: row, start: start, end: end).map { (row: row, span: $0) } }
            let undated = rows.filter { repository.span(of: $0, start: start, end: end) == nil }
            let window = TimelineSpan.window(for: placed.map(\.span), today: .now)
            let dayWidth = CGFloat(scale.dayWidth)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                toolbar(start: start, origin: window.start, dayWidth: dayWidth)
                ScrollView(.horizontal, showsIndicators: false) {
                    ZStack(alignment: .topLeading) {
                        grid(origin: window.start, days: window.days, dayWidth: dayWidth, lanes: placed.count)
                        VStack(alignment: .leading, spacing: 0) {
                            Color.clear.frame(height: Self.headerHeight)
                            ForEach(placed, id: \.row.id) { item in
                                lane(item.row, span: item.span, origin: window.start, dayWidth: dayWidth, start: start, end: end)
                            }
                        }
                    }
                    .frame(width: CGFloat(window.days) * dayWidth, alignment: .leading)
                }
                .scrollPosition($position)
                .task(id: scale) { scrollToToday(origin: window.start, dayWidth: dayWidth, animated: false) }
                .jfFeedback(.jfSelect, trigger: drag?.days)
                .background(Theme.paper.opacity(0.4), in: .rect(cornerRadius: Theme.Radius.card))
                footer(undated: undated, start: start)
            }
            .sheet(isPresented: $isShowingUndated) {
                DaySheet(database: database, property: start, day: nil, rows: undated, onOpen: { row in
                    isShowingUndated = false
                    onOpen(row)
                })
            }
        } else {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text("A timeline places rows across days by a date property.")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                Button {
                    repository.addProperty(String(localized: "Date"), type: .date, to: database, names: .localized)
                } label: { Label("Add a Date Property", glyph: .plus) }
            }
            .padding(Theme.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card))
        }
    }

    // MARK: Toolbar

    private func toolbar(start: PropertyDefinition, origin: Date, dayWidth: CGFloat) -> some View {
        HStack(spacing: Theme.Space.s) {
            Picker("Zoom", selection: Binding(
                get: { scale },
                set: { next in
                    var config = view.settings
                    config.timelineScale = next
                    repository.setSettings(config, of: view)
                }
            )) {
                ForEach(TimelineScale.allCases, id: \.self) { scale in
                    Text(scale.title).tag(scale)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Spacer(minLength: 0)
            Button("Today") { scrollToToday(origin: origin, dayWidth: dayWidth, animated: true) }
                .font(.jfSecondary)
                .buttonStyle(.pressable)
        }
    }

    private func scrollToToday(origin: Date, dayWidth: CGFloat, animated: Bool) {
        let days = calendar.dateComponents([.day], from: origin, to: calendar.startOfDay(for: .now)).day ?? 0
        // Today a little in from the left, with the days before it in view.
        let x = max(0, CGFloat(days) * dayWidth - 3 * max(dayWidth, 24))
        if animated {
            withAnimation(Theme.Motion.quick) { position.scrollTo(x: x) }
        } else {
            position.scrollTo(x: x)
        }
    }

    // MARK: Grid

    /// Month names and days across the top, week lines and today's line down the lanes.
    private func grid(origin: Date, days: Int, dayWidth: CGFloat, lanes: Int) -> some View {
        let scale = scale
        let calendar = calendar
        let height = Self.headerHeight + CGFloat(max(lanes, 3)) * Self.laneHeight + Theme.Space.s
        return Canvas { context, size in
            let today = calendar.startOfDay(for: .now)
            for index in 0..<days {
                guard let day = calendar.date(byAdding: .day, value: index, to: origin) else { continue }
                let x = CGFloat(index) * dayWidth
                let parts = calendar.dateComponents([.day, .weekday], from: day)
                let isWeekStart = parts.weekday == calendar.firstWeekday
                let isWeekend = calendar.isDateInWeekend(day)
                if scale == .week, isWeekend {
                    context.fill(Path(CGRect(x: x, y: Self.headerHeight, width: dayWidth, height: size.height)), with: .color(Theme.line.opacity(0.35)))
                }
                if isWeekStart || (scale == .week) {
                    let line = Path(CGRect(x: x, y: Self.headerHeight - 6, width: 1, height: size.height))
                    context.fill(line, with: .color(Theme.line.opacity(isWeekStart ? 0.9 : 0.4)))
                }
                if parts.day == 1 || index == 0 {
                    let name = Text(day, format: .dateTime.month(scale == .quarter ? .abbreviated : .wide).year())
                        .font(.jfLabel)
                        .foregroundStyle(Theme.ink2)
                    context.draw(name, at: CGPoint(x: x + 6, y: 12), anchor: .leading)
                }
                let showsNumber = scale == .week || (scale == .month && isWeekStart)
                if showsNumber {
                    let isToday = day == today
                    let label = scale == .week
                        ? Text(day, format: .dateTime.weekday(.narrow).day())
                        : Text(day, format: .dateTime.day())
                    context.draw(
                        label.font(.jfLabel.monospacedDigit()).foregroundStyle(isToday ? Theme.accent : Theme.graphite),
                        at: CGPoint(x: scale == .week ? x + dayWidth / 2 : x + 4, y: 31),
                        anchor: scale == .week ? .center : .leading
                    )
                }
            }
            // Today.
            if let offset = calendar.dateComponents([.day], from: origin, to: today).day, offset >= 0, offset < days {
                let x = CGFloat(offset) * dayWidth + dayWidth / 2
                context.fill(Path(CGRect(x: x - 0.75, y: Self.headerHeight - 4, width: 1.5, height: size.height)), with: .color(Theme.accent))
                context.fill(Path(ellipseIn: CGRect(x: x - 3, y: Self.headerHeight - 7, width: 6, height: 6)), with: .color(Theme.accent))
            }
            context.fill(Path(CGRect(x: 0, y: Self.headerHeight - 1, width: size.width, height: 1)), with: .color(Theme.line))
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    // MARK: Bars

    private func lane(_ row: Page, span: TimelineSpan, origin: Date, dayWidth: CGFloat, start: PropertyDefinition, end: PropertyDefinition?) -> some View {
        var shown = span
        if let drag, drag.row == row.uuid {
            shown = drag.resizing ? span.resized(by: drag.days) : span.moved(by: drag.days)
        }
        let x = CGFloat(shown.offset(from: origin)) * dayWidth
        let width = max(CGFloat(shown.days()) * dayWidth - 2, 14)
        let option = colorProperty.flatMap { property in
            repository.value(of: property.uuid, in: row).optionIDs.first.flatMap { id in property.settings.options.first { $0.id == id } }
        }
        let titleInside = width >= 96
        let isDragging = drag?.row == row.uuid
        return HStack(spacing: Theme.Space.xs) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: Theme.Radius.tag)
                    .fill(option?.color.fill ?? Theme.paper)
                RoundedRectangle(cornerRadius: Theme.Radius.tag)
                    .strokeBorder(isDragging ? Theme.accent : Theme.line, lineWidth: isDragging ? 1.5 : 1)
                if titleInside {
                    title(row, color: option?.color.text ?? Theme.ink)
                        .padding(.leading, 8)
                        .padding(.trailing, 14)
                }
            }
            .frame(width: width, height: 28)
            .overlay(alignment: .trailing) { resizeHandle(row, span: span, dayWidth: dayWidth, start: start, end: end) }
            .contentShape(.rect)
            .onTapGesture { onOpen(row) }
            .gesture(moveGesture(row, span: span, dayWidth: dayWidth, start: start, end: end))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(row.displayTitle))
            .accessibilityValue(Text(verbatim: shown.start.formatted(.dateTime.day().month()) + " – " + shown.end.formatted(.dateTime.day().month())))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onOpen(row) }
            if !titleInside {
                title(row, color: Theme.ink2)
            }
        }
        .offset(x: x + 1)
        .frame(height: Self.laneHeight, alignment: .leading)
        .zIndex(isDragging ? 1 : 0)
    }

    private func title(_ row: Page, color: Color) -> some View {
        Text(row.displayTitle)
            .font(.jfSecondary.weight(.medium))
            .foregroundStyle(row.title.isEmpty ? Theme.graphite : color)
            .lineLimit(1)
            .fixedSize()
    }

    private func moveGesture(_ row: Page, span: TimelineSpan, dayWidth: CGFloat, start: PropertyDefinition, end: PropertyDefinition?) -> some Gesture {
        LongPressGesture(minimumDuration: 0.25)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .updating($drag) { value, state, _ in
                guard case .second(true, let dragged) = value else { return }
                state = BarDrag(row: row.uuid, days: Self.days(dragged?.translation.width ?? 0, dayWidth), resizing: false)
            }
            .onEnded { value in
                guard case .second(true, let dragged) = value else { return }
                commit(span.moved(by: Self.days(dragged?.translation.width ?? 0, dayWidth)), of: row, was: span, start: start, end: end)
            }
    }

    private static func days(_ width: CGFloat, _ dayWidth: CGFloat) -> Int {
        Int((width / dayWidth).rounded())
    }

    private func resizeHandle(_ row: Page, span: TimelineSpan, dayWidth: CGFloat, start: PropertyDefinition, end: PropertyDefinition?) -> some View {
        Capsule()
            .fill(Theme.graphite.opacity(0.45))
            .frame(width: 3, height: 12)
            .frame(width: 14, height: 28)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 2)
                    .updating($drag) { value, state, _ in
                        state = BarDrag(row: row.uuid, days: Self.days(value.translation.width, dayWidth), resizing: true)
                    }
                    .onEnded { value in
                        commit(span.resized(by: Self.days(value.translation.width, dayWidth)), of: row, was: span, start: start, end: end)
                    }
            )
            .accessibilityHidden(true)
    }

    private func commit(_ next: TimelineSpan, of row: Page, was span: TimelineSpan, start: PropertyDefinition, end: PropertyDefinition?) {
        guard next != span else { return }
        repository.setSpan(next, of: row, start: start, end: end)
    }

    // MARK: Footer

    private func footer(undated: [Page], start: PropertyDefinition) -> some View {
        HStack(spacing: Theme.Space.m) {
            Button {
                let today = calendar.startOfDay(for: .now)
                let row = withAnimation(Theme.Motion.quick) {
                    repository.newRow(in: database, view: view, values: [start.uuid: CellValue(date: today)])
                }
                onOpen(row)
            } label: {
                Label("New", glyph: .plus)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            if !undated.isEmpty {
                Button { isShowingUndated = true } label: {
                    Text("No date (\(undated.count))")
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                }
                .buttonStyle(.pressable)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.xxs)
    }
}

extension TimelineScale {
    var title: LocalizedStringKey {
        switch self {
        case .week: "Week"
        case .month: "Month"
        case .quarter: "Quarter"
        }
    }
}
