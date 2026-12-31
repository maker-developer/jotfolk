import Charts
import JotfolkCore
import JotfolkDesign
import SwiftUI

/// A chart laid on the sheet, drawn in the app's paints. It grows in when it appears and
/// follows its cells as they change.
struct SheetChartCard: View {
    static let size = CGSize(width: 320, height: 224)

    let chart: SheetChart
    let data: SheetChartData
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isGrown = false
    /// As wide as it's drawn, for how many labels fit under it.
    @State private var width: CGFloat = 292

    private static let paints: [OptionColor] = [.blue, .orange, .green, .purple, .pink, .yellow, .red, .brown]
    private func paint(_ index: Int) -> Color { Self.paints[index % Self.paints.count].chart }

    private struct Point: Identifiable {
        let id: Int
        let series: Int
        let place: Int
        let value: Double
    }

    private var points: [Point] {
        data.series.enumerated().flatMap { series, line in
            line.values.enumerated().compactMap { place, value in
                value.map { Point(id: series * 100_000 + place, series: series, place: place, value: isGrown || reduceMotion ? $0 : 0) }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty {
                Text(verbatim: title)
                    .font(.system(size: Theme.Size.label, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
            }
            if data.isEmpty {
                Text("These cells have no numbers yet.")
                    .font(.footnote)
                    .foregroundStyle(Theme.graphite)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                drawing
                if chart.kind != .donut, data.series.count > 1 { legend(data.series.map(\.name)) }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.card))
        .overlay { RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.line, lineWidth: 1) }
        .jfShadow(.resting)
        .onAppear { withAnimation(Theme.Motion.lively) { isGrown = true } }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        chart.title.isEmpty && data.series.count == 1 && Int(data.series[0].name) == nil ? data.series[0].name : chart.title
    }

    @ViewBuilder
    private var drawing: some View {
        if chart.kind == .donut { donut } else {
            let fits = max(Int((width - 30) / 44), 2)
            let step = max((data.labels.count + fits - 1) / fits, 1)
            let room = (width - 30) / CGFloat(max((data.labels.count + step - 1) / step, 1)) - 4
            Chart(points) { point in
                switch chart.kind {
                case .bars, .donut:
                    BarMark(x: .value("Place", String(point.place)), y: .value("Value", point.value))
                        .foregroundStyle(paint(point.series).opacity(0.82).gradient)
                        .position(by: .value("Series", String(point.series)))
                        .cornerRadius(4)
                case .line, .area:
                    if chart.kind == .area {
                        AreaMark(x: .value("Place", String(point.place)), y: .value("Value", point.value), series: .value("Series", String(point.series)), stacking: .unstacked)
                            .foregroundStyle(LinearGradient(colors: [paint(point.series).opacity(0.38), paint(point.series).opacity(0.04)], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                    }
                    LineMark(x: .value("Place", String(point.place)), y: .value("Value", point.value), series: .value("Series", String(point.series)))
                        .foregroundStyle(paint(point.series))
                        .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                    if data.labels.count <= 14 {
                        PointMark(x: .value("Place", String(point.place)), y: .value("Value", point.value))
                            .foregroundStyle(paint(point.series))
                            .symbolSize(26)
                    }
                }
            }
            .chartXScale(domain: data.labels.indices.map { String($0) })
            .chartXAxis {
                AxisMarks(values: stride(from: 0, to: data.labels.count, by: step).map { String($0) }) { mark in
                    AxisValueLabel {
                        if let place = mark.as(String.self).flatMap({ Int($0) }), data.labels.indices.contains(place), place % step == 0 {
                            Text(verbatim: data.labels[place]).font(.system(size: Theme.Size.micro)).foregroundStyle(Theme.graphite).lineLimit(1).frame(width: room)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { mark in
                    AxisGridLine().foregroundStyle(Theme.line)
                    AxisValueLabel {
                        if let value = mark.as(Double.self) {
                            Text(value, format: .number.notation(.compactName)).font(.system(size: Theme.Size.micro)).foregroundStyle(Theme.graphite)
                        }
                    }
                }
            }
            .chartLegend(.hidden)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
    }

    private var donut: some View {
        let values = data.series[0].values.enumerated().compactMap { place, value in value.flatMap { $0 > 0 ? (place, $0) : nil } }
        let total = values.reduce(0) { $0 + $1.1 }
        return HStack(spacing: 14) {
            Chart(values, id: \.0) { place, value in
                SectorMark(angle: .value("Value", isGrown || reduceMotion ? value : value * 0.001), innerRadius: .ratio(0.6), angularInset: 1.5)
                    .foregroundStyle(paint(place).opacity(0.85))
                    .cornerRadius(4)
            }
            .chartLegend(.hidden)
            .frame(maxWidth: 140)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(values.prefix(7), id: \.0) { place, value in
                    HStack(spacing: 6) {
                        Circle().fill(paint(place).opacity(0.85)).frame(width: 8, height: 8)
                        Text(verbatim: data.labels.indices.contains(place) ? data.labels[place] : "").lineLimit(1)
                        Spacer(minLength: 2)
                        Text(value / max(total, .leastNonzeroMagnitude), format: .percent.precision(.fractionLength(0))).foregroundStyle(Theme.graphite)
                    }
                    .font(.system(size: Theme.Size.note))
                    .foregroundStyle(Theme.ink)
                }
            }
            .frame(maxWidth: 230)
        }
        .frame(maxHeight: .infinity)
    }

    private func legend(_ names: [String]) -> some View {
        HStack(spacing: 12) {
            ForEach(names.indices.prefix(4), id: \.self) { index in
                HStack(spacing: 5) {
                    Circle().fill(paint(index)).frame(width: 7, height: 7)
                    Text(verbatim: names[index]).font(.system(size: Theme.Size.micro)).foregroundStyle(Theme.graphite).lineLimit(1)
                }
            }
        }
    }
}

/// Changes a chart: its kind, name and cells.
struct SheetChartEditor: View {
    let model: SheetModel
    let id: String
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var cells = ""

    private var chart: SheetChart? { model.sheet.charts.first { $0.id == id } }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let chart {
                    VStack(alignment: .leading, spacing: Theme.Space.l) {
                        SheetChartCard(chart: chart, data: model.calculator.chartData(sheet: model.index, chart.range))
                            .frame(height: 224)
                            .id(chart.kind)
                        HStack(spacing: Theme.Space.s) {
                            kind(.bars, .barChart, "Bars", chart)
                            kind(.line, .sync, "Line", chart)
                            kind(.area, .waveform, "Area", chart)
                            kind(.donut, .chartDonut, "Donut", chart)
                        }
                        field("Name", text: $title)
                            .onChange(of: title) { model.editChart(id) { $0.title = title } }
                        field("Cells", text: $cells)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.characters)
                            #endif
                            .onChange(of: cells) {
                                guard let range = SheetRange(cells) else { return }
                                model.editChart(id) { $0.range = range }
                            }
                        Button(role: .destructive) {
                            dismiss()
                            model.apply { $0.sheets[model.index].charts.removeAll { $0.id == id } }
                        } label: {
                            Label("Delete Chart", glyph: .trash).foregroundStyle(Theme.overdue)
                        }
                        .buttonStyle(.pressable)
                    }
                    .padding(Theme.Space.l)
                }
            }
            .background(Theme.page)
            .navigationTitle("Chart")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .onAppear {
            title = chart?.title ?? ""
            cells = chart?.range.description ?? ""
        }
        #if os(macOS)
        .frame(width: 420, height: 520)
        #endif
    }

    private func field(_ name: LocalizedStringKey, text: Binding<String>) -> some View {
        HStack {
            Text(name).foregroundStyle(Theme.graphite).frame(width: 74, alignment: .leading)
            TextField(name, text: text).textFieldStyle(.plain).foregroundStyle(Theme.ink)
        }
        .font(.jfBody)
        .padding(.horizontal, Theme.Space.m)
        .frame(height: 48)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
    }

    private func kind(_ kind: SheetChart.Kind, _ glyph: Glyph, _ name: LocalizedStringKey, _ chart: SheetChart) -> some View {
        let isOn = chart.kind == kind
        return Button {
            withAnimation(Theme.Motion.standard) { model.editChart(id) { $0.kind = kind } }
        } label: {
            VStack(spacing: 5) {
                if kind == .line || kind == .area { SheetLineMark(isFilled: kind == .area).frame(width: 24, height: 22) } else { GlyphIcon(glyph, size: 22, weight: GlyphStroke.control) }
                Text(name).font(.caption)
            }
            .foregroundStyle(isOn ? Theme.accent : Theme.ink2)
            .frame(maxWidth: .infinity, minHeight: 62)
            .background(isOn ? Theme.accentWash : Theme.paper, in: .rect(cornerRadius: Theme.Radius.card))
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A little rising line, in ink.
private struct SheetLineMark: View {
    let isFilled: Bool

    var body: some View {
        Canvas { context, size in
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: size.width * x, y: size.height * y) }
            var line = Path()
            line.move(to: at(0.06, 0.78))
            line.addCurve(to: at(0.94, 0.18), control1: at(0.4, 0.2), control2: at(0.55, 0.95))
            if isFilled {
                var area = line
                area.addLine(to: at(0.94, 0.95))
                area.addLine(to: at(0.06, 0.95))
                context.fill(area, with: .style(.foreground.opacity(0.22)))
            }
            context.stroke(line, with: .style(.foreground), style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
        }
    }
}
