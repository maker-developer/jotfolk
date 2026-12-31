import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI

/// A month of rows with the chosen day's under it. Swipe for another month; drag a row onto a
/// day to move it there, its length kept.
struct DatabaseMonth: View {
    @Bindable var model: DatabaseModel
    let view: ViewDefinition
    let rows: [Page]
    let canEdit: Bool
    let onOpen: (Page) -> Void

    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
    @State private var chosen: Date? = Calendar.current.startOfDay(for: .now)
    @State private var over: Date?
    @State private var showsUndated = false
    @State private var isForward = true

    private var property: PropertyDefinition? {
        let dates = model.database.orderedProperties.filter { $0.type == .date }
        return view.settings.dateProperty.flatMap { id in dates.first { $0.uuid == id } } ?? dates.first
    }

    var body: some View {
        if let property {
            let tint = (view.settings.tint.flatMap(model.database.property)
                ?? model.database.orderedProperties.first { $0.type == .status || $0.type == .select }).map { DatabaseColumn($0) }
            let (days, undated) = sorted(by: property)
            GeometryReader { room in
                let isWide = room.size.width > 700
                let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    VStack(spacing: 0) {
                        heading
                        weekdays
                        grid(days, property, tint, height: isWide ? room.size.height - 84 : min(room.size.height * 0.56, 470))
                    }
                    .gesture(DragGesture(minimumDistance: 24).onEnded { drag in
                        guard abs(drag.translation.width) > abs(drag.translation.height) * 1.4, abs(drag.translation.width) > 50 else { return }
                        step(drag.translation.width < 0 ? 1 : -1)
                    })
                    (isWide ? AnyView(Theme.line.frame(width: 0.5)) : AnyView(Theme.line.frame(height: 0.5)))
                    agenda(days, undated, property, tint).frame(maxWidth: isWide ? 340 : .infinity)
                }
            }
            .jfFeedback(.jfSelect, trigger: chosen)
            .jfFeedback(.jfSelect, trigger: over)
        } else {
            ScrollView { DatabaseCalendar(database: model.database, view: view, rows: rows, onOpen: onOpen).padding(Theme.Space.l) }
        }
    }

    /// Rows on each of their days, and those without one.
    private func sorted(by property: PropertyDefinition) -> (days: [Date: [Page]], undated: [Page]) {
        var days: [Date: [Page]] = [:], undated: [Page] = []
        for row in rows {
            let value = model.repository.storedValue(of: property.uuid, in: row)
            guard let date = value.date else { undated.append(row); continue }
            var day = calendar.startOfDay(for: date)
            let end = value.dateEnd.map { calendar.startOfDay(for: $0) } ?? day
            var count = 0
            while day <= end, count < 60 {
                days[day, default: []].append(row)
                day = calendar.date(byAdding: .day, value: 1, to: day) ?? .distantFuture
                count += 1
            }
        }
        return (days, undated)
    }

    private func step(_ months: Int) {
        isForward = months > 0
        withAnimation(reduceMotion ? nil : Theme.Motion.standard) {
            month = calendar.date(byAdding: .month, value: months, to: month) ?? month
            let today = calendar.startOfDay(for: .now)
            chosen = calendar.isDate(today, equalTo: month, toGranularity: .month) ? today : month
            showsUndated = false
        }
    }

    private var heading: some View {
        HStack(spacing: Theme.Space.xs) {
            Text(month, format: .written.month(.wide).year())
                .font(.system(size: Theme.Size.title, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .contentTransition(.numericText())
            Spacer(minLength: 0)
            if !calendar.isDate(month, equalTo: .now, toGranularity: .month) {
                Button("Today") {
                    isForward = month < .now
                    withAnimation(reduceMotion ? nil : Theme.Motion.standard) {
                        month = calendar.dateInterval(of: .month, for: .now)?.start ?? .now
                        chosen = calendar.startOfDay(for: .now)
                    }
                }
                .font(.system(size: Theme.Size.label, weight: .medium)).foregroundStyle(Theme.accent).buttonStyle(.pressable)
            }
            arrow(.chevronLeft, "Previous Month", -1)
            arrow(.chevronRight, "Next Month", 1)
        }
        .padding(.leading, Theme.Space.l)
        .padding(.trailing, Theme.Space.s)
        .frame(height: 50)
    }

    private func arrow(_ glyph: Glyph, _ name: LocalizedStringKey, _ months: Int) -> some View {
        Button { step(months) } label: {
            GlyphIcon(glyph, size: 19, weight: GlyphStroke.control).foregroundStyle(Theme.ink2).frame(width: 40, height: 44).contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(name))
    }

    private var weekdays: some View {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols, first = calendar.firstWeekday - 1
        return HStack(spacing: 0) {
            ForEach(Array((symbols[first...] + symbols[..<first]).enumerated()), id: \.offset) { _, symbol in
                Text(verbatim: symbol.uppercased()).font(.system(size: Theme.Size.note, weight: .medium)).foregroundStyle(Theme.graphite).frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, Theme.Space.s)
        .frame(height: 22)
    }

    /// Whole weeks, so the days around the month are there to drop on.
    private var weeks: [[Date]] {
        guard let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        let lead = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
        let count = (lead + range.count + 6) / 7
        return (0..<count).map { week in (0..<7).compactMap { calendar.date(byAdding: .day, value: week * 7 + $0 - lead, to: month) } }
    }

    private func grid(_ days: [Date: [Page]], _ property: PropertyDefinition, _ tint: DatabaseColumn?, height: CGFloat) -> some View {
        let weeks = weeks
        let tall = max((height - 6) / CGFloat(max(weeks.count, 1)), 44)
        let fits = max(Int((tall - 27) / 15), 1)
        return VStack(spacing: 0) {
            ForEach(weeks, id: \.first) { week in
                HStack(spacing: 0) {
                    ForEach(week, id: \.self) { day in cell(day, days[day] ?? [], property, tint, fits: fits).frame(height: tall) }
                }
            }
        }
        .padding(.horizontal, Theme.Space.s)
        .padding(.bottom, 6)
        .id(month)
        .transition(.asymmetric(
            insertion: .move(edge: isForward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: isForward ? .leading : .trailing).combined(with: .opacity)
        ))
        .clipped()
    }

    private func color(_ row: Page, _ tint: DatabaseColumn?) -> OptionColor {
        tint.flatMap { $0.config.option(model.repository.storedValue(of: $0.id, in: row).optionIDs.first)?.color } ?? .blue
    }

    private func cell(_ day: Date, _ rows: [Page], _ property: PropertyDefinition, _ tint: DatabaseColumn?, fits: Int) -> some View {
        let isToday = calendar.isDateInToday(day), isChosen = chosen == day && !showsUndated
        let isInside = calendar.isDate(day, equalTo: month, toGranularity: .month)
        let shown = rows.count > fits ? max(fits - 1, 1) : rows.count
        return Button {
            withAnimation(Theme.Motion.quick) { chosen = day; showsUndated = false }
        } label: {
            VStack(spacing: 2) {
                Text(verbatim: "\(calendar.component(.day, from: day))")
                    .font(.system(size: Theme.Size.label, weight: isToday ? .semibold : .regular)).monospacedDigit()
                    .foregroundStyle(isToday ? Theme.onAccent : isInside ? Theme.ink : Theme.graphite.opacity(0.5))
                    .frame(width: 23, height: 23)
                    .background(isToday ? Theme.accent : .clear, in: .circle)
                ForEach(rows.prefix(shown)) { row in
                    let color = color(row, tint)
                    Text(verbatim: row.displayTitle)
                        .font(.system(size: Theme.Size.micro, weight: .medium)).lineLimit(1)
                        .foregroundStyle(color.text)
                        .padding(.horizontal, 3)
                        .frame(maxWidth: .infinity, minHeight: 13, maxHeight: 13, alignment: .leading)
                        .background(color.fill, in: .rect(cornerRadius: Theme.Radius.mark))
                }
                if rows.count > shown {
                    Text(verbatim: "+\(rows.count - shown)").font(.system(size: Theme.Size.micro, weight: .medium)).foregroundStyle(Theme.graphite)
                }
                Spacer(minLength: 0)
            }
            .padding(2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(over == day ? Theme.accentTint : isChosen ? Theme.accentWash : .clear, in: .rect(cornerRadius: Theme.Radius.control))
            .overlay { RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(over == day ? Theme.accent : isChosen ? Theme.accent.opacity(0.35) : .clear, lineWidth: 1) }
            .opacity(isInside ? 1 : 0.6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .dropDestination(for: String.self) { items, _ in move(items, to: day, property) } isTargeted: { isOver in
            if isOver { over = day } else if over == day { over = nil }
        }
        .accessibilityLabel(Text("\(day.formatted(date: .complete, time: .omitted)), \(rows.count) rows"))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func move(_ items: [String], to day: Date, _ property: PropertyDefinition) -> Bool {
        over = nil
        guard canEdit, let id = items.first.flatMap(UUID.init(uuidString:)), let row = model.database.liveRows.first(where: { $0.uuid == id }) else { return false }
        model.edit(property, in: row) { value in
            if let start = value.date, let end = value.dateEnd {
                let length = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0
                value.dateEnd = calendar.date(byAdding: .day, value: length, to: day)
            }
            value.date = day
        }
        withAnimation(Theme.Motion.quick) { chosen = day; showsUndated = false }
        Sounds.play(.drop)
        return true
    }

    private func agenda(_ days: [Date: [Page]], _ undated: [Page], _ property: PropertyDefinition, _ tint: DatabaseColumn?) -> some View {
        let shown = showsUndated ? undated : chosen.flatMap { days[$0] } ?? []
        let hidden = Set(view.settings.hidden)
        let columns = model.database.orderedProperties.filter { $0.uuid != property.uuid && !hidden.contains($0.uuid) }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Space.s) {
                HStack(spacing: Theme.Space.s) {
                    Group {
                        if showsUndated { Text("No Date") } else if let chosen { Text(chosen, format: .written.weekday(.wide).day().month(.wide)) }
                    }
                    .font(.system(size: Theme.Size.label, weight: .semibold)).foregroundStyle(Theme.ink)
                    Spacer(minLength: 0)
                    if !undated.isEmpty {
                        Button { withAnimation(Theme.Motion.quick) { showsUndated.toggle() } } label: {
                            Text("No date (\(undated.count))")
                                .font(.system(size: Theme.Size.label, weight: .medium)).foregroundStyle(showsUndated ? Theme.accent : Theme.graphite)
                                .padding(.horizontal, 11).frame(height: 30)
                                .background(showsUndated ? Theme.accentWash : Theme.paper, in: .capsule)
                        }
                        .buttonStyle(.pressable)
                    }
                }
                .frame(height: 34)
                ForEach(shown) { row in item(row, columns, color(row, tint)) }
                if canEdit, !model.isPicking {
                    Button {
                        model.capture(with: showsUndated ? [:] : chosen.map { [property.uuid: CellValue(date: $0)] } ?? [:])
                    } label: {
                        Label("New", glyph: .plus).font(.system(size: Theme.Size.label)).foregroundStyle(Theme.graphite)
                            .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading).contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                }
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.s)
        }
    }

    private func item(_ row: Page, _ columns: [PropertyDefinition], _ color: OptionColor) -> some View {
        let isPicked = model.picked.contains(row.uuid)
        return Button { if model.isPicking { model.togglePicked(row) } else { onOpen(row) } } label: {
            HStack(spacing: Theme.Space.m) {
                Capsule().fill(color.chart).frame(width: 4, height: 34)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: row.displayTitle).font(.system(size: Theme.Size.control, weight: .medium)).foregroundStyle(row.title.isEmpty ? Theme.graphite : Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        ForEach(columns.filter { !model.repository.value(of: $0, in: row).isEmpty(for: $0.type) }.prefix(3)) { column in
                            CardValue(property: column, value: model.repository.value(of: column, in: row))
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(Theme.Space.s)
            .background(isPicked ? Theme.accentWash : Theme.paper, in: .rect(cornerRadius: Theme.Radius.card))
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .modifier(Drags(id: row.uuid, isOn: canEdit && !model.isPicking))
    }
}
