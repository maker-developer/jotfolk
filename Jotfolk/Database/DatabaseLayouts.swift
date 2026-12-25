import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

extension DatabaseViewType {
    var title: LocalizedStringKey {
        switch self {
        case .table: "Table"
        case .board: "Board"
        case .calendar: "Calendar"
        case .gallery: "Gallery"
        case .list: "List"
        case .timeline: "Timeline"
        case .chart: "Chart"
        case .form: "Form"
        }
    }

    var defaultName: String {
        switch self {
        case .table: String(localized: "Table")
        case .board: String(localized: "Board")
        case .calendar: String(localized: "Calendar")
        case .gallery: String(localized: "Gallery")
        case .list: String(localized: "List")
        case .timeline: String(localized: "Timeline")
        case .chart: String(localized: "Chart")
        case .form: String(localized: "Form")
        }
    }

    var glyph: Glyph {
        switch self {
        case .table: .table
        case .board: .kanban
        case .calendar: .calendar
        case .gallery: .grid
        case .list: .list
        case .timeline: .chartGantt
        case .chart: .barChart
        case .form: .clipboardList
        }
    }
}

// MARK: - Calendar

/// Rows on the days of a month, by a date property. Tap a day to see its rows or add one;
/// drag a row to another day to move it.
struct DatabaseCalendar: View {
    let database: Database
    let view: ViewDefinition
    let rows: [Page]
    let onOpen: (Page) -> Void
    @Environment(\.modelContext) private var modelContext
    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
    @State private var openDay: DayItem?
    @State private var targetedDay: Date?
    @State private var isShowingUndated = false

    private var repository: PageRepository { PageRepository(context: modelContext) }
    // The week start from Settings (set on the whole app in `RootView`).
    @Environment(\.calendar) private var calendar

    private var dateProperty: PropertyDefinition? {
        let dates = database.orderedProperties.filter { $0.type == .date }
        return view.settings.dateProperty.flatMap { id in dates.first { $0.uuid == id } } ?? dates.first
    }

    var body: some View {
        if let property = dateProperty {
            let byDay = Dictionary(grouping: rows.compactMap { row -> (Date, Page)? in
                guard let date = repository.value(of: property.uuid, in: row).date else { return nil }
                return (calendar.startOfDay(for: date), row)
            }, by: \.0).mapValues { $0.map(\.1) }
            let undated = rows.filter { repository.value(of: property.uuid, in: $0).date == nil }
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                monthHeader
                weekdayHeader
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
                    ForEach(days, id: \.self) { day in
                        dayCell(day, rows: day.map { byDay[$0] ?? [] } ?? [], property: property)
                    }
                }
                if !undated.isEmpty {
                    Button { isShowingUndated = true } label: {
                        Text("No date (\(undated.count))")
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                    }
                    .buttonStyle(.pressable)
                }
            }
            .sheet(item: $openDay) { item in
                DaySheet(database: database, property: property, day: item.date, rows: byDay[item.date] ?? [], onOpen: { row in
                    openDay = nil
                    onOpen(row)
                })
            }
            .sheet(isPresented: $isShowingUndated) {
                DaySheet(database: database, property: property, day: nil, rows: undated, onOpen: { row in
                    isShowingUndated = false
                    onOpen(row)
                })
            }
        } else {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text("A calendar places rows on days by a date property.")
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

    private var monthHeader: some View {
        HStack(spacing: Theme.Space.s) {
            Text(month, format: .written.month(.wide).year())
                .jfText(.heading3)
                .foregroundStyle(Theme.ink)
            Spacer()
            Button("Today") {
                withAnimation(Theme.Motion.quick) { month = calendar.dateInterval(of: .month, for: .now)?.start ?? .now }
            }
            .font(.jfSecondary)
            .buttonStyle(.pressable)
            .foregroundStyle(Theme.graphite)
            stepButton(.chevronLeft, by: -1, label: "Previous Month")
            stepButton(.chevronRight, by: 1, label: "Next Month")
        }
    }

    private func stepButton(_ glyph: Glyph, by months: Int, label: LocalizedStringKey) -> some View {
        Button {
            withAnimation(Theme.Motion.quick) { month = calendar.date(byAdding: .month, value: months, to: month) ?? month }
        } label: {
            GlyphIcon(glyph, size: Theme.Icon.s)
                .foregroundStyle(Theme.ink2)
                .frame(width: Theme.Control.compact, height: Theme.Control.compact)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(label))
    }

    private var weekdayHeader: some View {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        let ordered = Array(symbols[first...] + symbols[..<first])
        return HStack(spacing: 2) {
            ForEach(Array(ordered.enumerated()), id: \.offset) { _, symbol in
                Text(symbol.uppercased())
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    /// The month's days, with blanks before the first so it starts on the right weekday.
    private var days: [Date?] {
        guard let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        let weekday = calendar.component(.weekday, from: month)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        let dates = range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: month) }
        return Array(repeating: nil, count: leading) + dates.map { Optional($0) }
    }

    @ViewBuilder
    private func dayCell(_ day: Date?, rows: [Page], property: PropertyDefinition) -> some View {
        if let day {
            let isToday = calendar.isDateInToday(day)
            Button { openDay = DayItem(date: day) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(calendar.component(.day, from: day))")
                        .font(.jfLabel.monospacedDigit())
                        .foregroundStyle(isToday ? Theme.onAccent : Theme.ink2)
                        .frame(width: 22, height: 22)
                        .background(isToday ? Theme.accent : .clear, in: .circle)
                    ForEach(rows.prefix(2)) { row in
                        // Narrow iPhone days shrink the name a little before cutting it.
                        Text(row.displayTitle)
                            .font(.caption2.weight(.medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .allowsTightening(true)
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, Theme.Space.xxs)
                            .padding(.vertical, 1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.accent.opacity(0.14), in: .rect(cornerRadius: Theme.Radius.mark))
                            .draggable(row.uuid.uuidString)
                    }
                    if rows.count > 2 {
                        Text("+\(rows.count - 2)")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Theme.graphite)
                    }
                    Spacer(minLength: 0)
                }
                .padding(Theme.Space.xxs)
                .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
                .background(targetedDay == day ? Theme.accent.opacity(0.12) : Theme.paper.opacity(0.6), in: .rect(cornerRadius: Theme.Radius.small))
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .dropDestination(for: String.self) { items, _ in
                guard let text = items.first, let id = UUID(uuidString: text),
                      let row = database.liveRows.first(where: { $0.uuid == id }) else { return false }
                var value = repository.value(of: property.uuid, in: row)
                value.date = day
                withAnimation(Theme.Motion.quick) { repository.setValue(value, for: property, in: row) }
                return true
            } isTargeted: { isTargeted in
                if isTargeted { targetedDay = day } else if targetedDay == day { targetedDay = nil }
            }
            .accessibilityLabel(Text("\(day.formatted(date: .complete, time: .omitted)), \(rows.count) rows"))
        } else {
            Color.clear.frame(minHeight: 74)
        }
    }
}

private struct DayItem: Identifiable {
    let date: Date
    var id: Date { date }
}

/// The rows of one day (or with no date), with a button to add one there.
struct DaySheet: View {
    let database: Database
    let property: PropertyDefinition
    let day: Date?
    let rows: [Page]
    let onOpen: (Page) -> Void
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        NavigationStack {
            List {
                Group {
                    ForEach(rows) { row in
                        Button { onOpen(row) } label: {
                            HStack {
                                PageIconView(row.icon, size: 18).foregroundStyle(Theme.graphite)
                                Text(row.displayTitle).foregroundStyle(Theme.ink)
                            }
                        }
                    }
                    if let day {
                        Button {
                            let repository = PageRepository(context: modelContext)
                            let row = repository.addRow(to: database, values: [property.uuid: CellValue(date: day)])
                            onOpen(row)
                        } label: {
                            Label("New", glyph: .plus)
                        }
                    }
                }
                .listRowBackground(Theme.paper)
            }
            .jfGroupedBackground()
            .navigationTitle(day.map { Text($0, format: .written.weekday(.wide).day().month(.wide)) } ?? Text("No Date"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .sheetClose()
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Gallery

/// Rows as cards: the row's cover (or the start of its text), its title and a few properties.
struct DatabaseGallery: View {
    let database: Database
    let view: ViewDefinition
    let rows: [Page]
    let onOpen: (Page) -> Void
    @Environment(\.modelContext) private var modelContext

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        let hidden = Set(view.settings.hidden)
        let properties = database.orderedProperties.filter { !hidden.contains($0.uuid) }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Theme.Space.m)], spacing: Theme.Space.m) {
            ForEach(rows) { row in
                Button { onOpen(row) } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        preview(of: row)
                            .frame(height: 96)
                            .frame(maxWidth: .infinity)
                            .clipped()
                        VStack(alignment: .leading, spacing: 5) {
                            Text(row.displayTitle)
                                .font(.jfSecondary.weight(.semibold))
                                .foregroundStyle(row.title.isEmpty ? Theme.graphite : Theme.ink)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            ForEach(properties.filter { !repository.value(of: $0.uuid, in: row).isEmpty(for: $0.type) }.prefix(3)) { property in
                                CardValue(property: property, value: repository.value(of: property.uuid, in: row))
                            }
                        }
                        .padding(Theme.Space.s)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.card))
                    .clipShape(.rect(cornerRadius: Theme.Radius.card))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.line))
                    .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .contextMenu {
                    Button(role: .destructive) {
                        Sounds.delete()
                        withAnimation(Theme.Motion.quick) { repository.deleteRow(row) }
                    } label: { Label("Delete", glyph: .trash) }
                }
            }
            Button {
                let row = withAnimation(Theme.Motion.quick) { repository.newRow(in: database, view: view) }
                onOpen(row)
            } label: {
                VStack(spacing: Theme.Space.xs) {
                    GlyphIcon(.plus, size: Theme.Icon.m)
                    Text("New").font(.jfSecondary)
                }
                .foregroundStyle(Theme.graphite)
                .frame(maxWidth: .infinity, minHeight: 150)
                .background(Theme.paper.opacity(0.6), in: .rect(cornerRadius: Theme.Radius.card))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
        }
    }

    @ViewBuilder
    private func preview(of row: Page) -> some View {
        if let cover = repository.cover(of: row) {
            if let preset = PageRepository.coverPreset(of: cover).flatMap(CoverPreset.init(rawValue:)) {
                preset.gradient
            } else {
                GalleryCoverImage(data: cover.data)
            }
        } else {
            let text = row.orderedBlocks.prefix(4).map(\.plainText).filter { !$0.isEmpty }.joined(separator: "\n")
            ZStack(alignment: .topLeading) {
                Theme.paper
                Text(text)
                    .font(.caption2)
                    .foregroundStyle(Theme.graphite)
                    .padding(Theme.Space.s)
            }
        }
    }
}

// MARK: - List

/// Rows one under another: icon, title and the visible properties as small chips.
struct DatabaseList: View {
    let database: Database
    let view: ViewDefinition
    let rows: [Page]
    let onOpen: (Page) -> Void
    @Environment(\.modelContext) private var modelContext
    @State private var folded: Set<String> = []

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        let hidden = Set(view.settings.hidden)
        let properties = database.orderedProperties.filter { !hidden.contains($0.uuid) }
        // Lazy, so a list of hundreds of rows only builds the ones on screen.
        LazyVStack(alignment: .leading, spacing: 0) {
            if let grouping = view.grouping(in: database) {
                let dates = view.settings.dateGrouping ?? .week
                ForEach(repository.grouped(rows, by: grouping, dates: dates), id: \.key) { group in
                    GroupHeader(
                        key: group.key, property: grouping, dates: dates, count: group.rows.count,
                        isFolded: folded.contains(group.key.id)
                    ) {
                        withAnimation(Theme.Motion.quick) { folded.formSymmetricDifference([group.key.id]) }
                    }
                    .padding(.top, Theme.Space.s)
                    if !folded.contains(group.key.id) {
                        ForEach(group.rows) { row in
                            item(row, properties: properties.filter { $0.uuid != grouping.uuid })
                        }
                        newButton(values: group.key.value(for: grouping).map { [grouping.uuid: $0] } ?? [:])
                    }
                }
            } else {
                ForEach(rows) { row in
                    item(row, properties: properties)
                }
                newButton(values: [:])
            }
        }
    }

    private func item(_ row: Page, properties: [PropertyDefinition]) -> some View {
        Button { onOpen(row) } label: {
            HStack(spacing: Theme.Space.s) {
                PageIconView(row.icon, size: 16)
                    .foregroundStyle(Theme.graphite)
                Text(row.displayTitle)
                    .font(.jfBody)
                    .foregroundStyle(row.title.isEmpty ? Theme.graphite : Theme.ink)
                    .lineLimit(1)
                Spacer(minLength: Theme.Space.s)
                HStack(spacing: Theme.Space.xs) {
                    ForEach(properties.filter { !repository.value(of: $0.uuid, in: row).isEmpty(for: $0.type) }.prefix(2)) { property in
                        CardValue(property: property, value: repository.value(of: property.uuid, in: row))
                    }
                }
                .lineLimit(1)
            }
            .padding(.vertical, Theme.Space.row)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line.opacity(0.7)).frame(height: 1) }
        .contextMenu {
            Button(role: .destructive) {
                Sounds.delete()
                withAnimation(Theme.Motion.quick) { repository.deleteRow(row) }
            } label: { Label("Delete", glyph: .trash) }
        }
    }

    private func newButton(values: [UUID: CellValue]) -> some View {
        Button {
            let row = withAnimation(Theme.Motion.quick) { repository.newRow(in: database, view: view, values: values) }
            onOpen(row)
        } label: {
            Label("New", glyph: .plus)
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .padding(.vertical, Theme.Space.row)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
    }
}

/// A row's cover photo, decoded off the main thread.
private struct GalleryCoverImage: View {
    let data: Data?
    @State private var image: Image?

    var body: some View {
        ZStack {
            Theme.paper
            if let image { image.resizable().scaledToFill() }
        }
        .task(id: data?.count) { image = await ImageData.decode(data) }
    }
}
