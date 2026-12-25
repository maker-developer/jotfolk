#if os(iOS)
import JotfolkCore
import UIKit

/// Draws a slide's chart. Quiet by default: the figures on the marks instead of a ruler beside
/// them, one color when there's one series, and names only when there's more than one.
nonisolated struct SlideChartPainter {
    let chart: SlideChart
    let style: SlideTextStyle
    let palette: DeckPalette
    var isBare = false

    private var kind: SlideChart.Kind { chart.kind }
    private var count: Int { max(chart.labels.count, chart.series.map(\.values.count).max() ?? 0) }

    func paint(in rect: CGRect, _ cg: CGContext) {
        guard rect.width > 30, rect.height > 30, count > 0 else { return }
        if kind == .pie || kind == .donut { slices(rect, cg); return }
        var plot = rect
        if chart.series.count > 1, !isBare { plot = plot.inset(by: UIEdgeInsets(top: names(in: rect, cg) + 14, left: 0, bottom: 0, right: 0)) }
        if kind == .bars { bars(plot, cg) } else { upright(plot, cg) }
    }

    // MARK: Words

    private func font(_ size: Double? = nil, bold: Bool = false) -> UIFont { SlideText.font(style.face, size ?? style.size, bold: bold, italic: false) }
    private var soft: UIColor { UIColor(slide: style.paint.value(palette)) }
    private var strong: UIColor { UIColor(slide: palette.ink) }

    private func write(_ text: String, _ font: UIFont, _ color: UIColor, at point: CGPoint, align: NSTextAlignment = .left, most: CGFloat = .greatestFiniteMagnitude) {
        var text = text
        let all: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        var size = (text as NSString).size(withAttributes: all)
        if size.width > most, most > 0 {
            while text.count > 1, ((text + "…") as NSString).size(withAttributes: all).width > most { text.removeLast() }
            text = text.trimmingCharacters(in: .whitespaces) + "…"
            size = (text as NSString).size(withAttributes: all)
        }
        let x = align == .center ? point.x - size.width / 2 : align == .right ? point.x - size.width : point.x
        (text as NSString).draw(at: CGPoint(x: x, y: point.y), withAttributes: all)
    }

    private func width(_ text: String, _ font: UIFont) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }

    /// A figure, short: 12,4 · 1.250 · 2,3 M. A series called "…%" has them in percent.
    private func say(_ value: Double, _ series: Int = 0) -> String {
        let isPercent = chart.series.indices.contains(series) && chart.series[series].name.contains("%")
        // A half goes up, as people round, not to the even one.
        let figure = FloatingPointFormatStyle<Double>.number.rounded(rule: .toNearestOrAwayFromZero)
        let text = value.formatted(abs(value) >= 1_000_000 ? figure.notation(.compactName).precision(.fractionLength(0...1)) : figure.precision(.fractionLength(0...(abs(value) < 100 ? 1 : 0))))
        return isPercent ? text + " %" : text
    }

    private func color(_ index: Int) -> UInt32 {
        let all = palette.series
        guard index >= all.count else { return all[index] }
        return SlideInk.mix(all[index % all.count], palette.background, 0.4)
    }

    /// What each color is, in a row on top. Answers how tall it is.
    private func names(in rect: CGRect, _ cg: CGContext) -> CGFloat {
        let font = font(), dot = font.pointSize * 0.72
        var x = rect.minX, y = rect.minY
        for (index, series) in chart.series.enumerated() where !series.name.isEmpty {
            let wide = dot + 7 + width(series.name, font)
            if x + wide > rect.maxX, x > rect.minX { x = rect.minX; y += font.lineHeight + 5 }
            cg.setFillColor(UIColor(slide: color(index)).cgColor)
            cg.fillEllipse(in: CGRect(x: x, y: y + (font.lineHeight - dot) / 2, width: dot, height: dot))
            write(series.name, font, strong, at: CGPoint(x: x + dot + 7, y: y), most: rect.maxX - x - dot - 7)
            x += wide + 22
        }
        return y - rect.minY + font.lineHeight
    }

    // MARK: The ruler

    private var values: [Double] { chart.series.flatMap { $0.values.compactMap { $0 } } }

    /// From where to where the values go, in round steps.
    private func ruler(steps: Double) -> (low: Double, high: Double, step: Double) {
        let least = min(0, values.min() ?? 0), most = max(0, values.max() ?? 1), span = max(most - least, 1e-9)
        let rough = span / steps, power = pow(10, floor(log10(rough)))
        let step = ([1, 2, 2.5, 5, 10].first { $0 * power >= rough - 1e-12 } ?? 10) * power
        return (floor(least / step + 1e-9) * step, ceil(most / step - 1e-9) * step, step)
    }

    // MARK: Columns, lines and areas

    private func upright(_ rect: CGRect, _ cg: CGContext) {
        let font = font(), isColumns = kind == .columns, many = chart.series.count
        let band = rect.width / CGFloat(count)
        // Figures over the marks when they fit; else, a ruler at the left.
        let figure = self.font(many > 1 ? style.size * 0.92 : style.size * 1.14, bold: true)
        let widest = chart.series.enumerated().flatMap { index, series in series.values.compactMap { $0.map { width(say($0, index), figure) } } }.max() ?? 0
        let hasRoom = isColumns ? widest < band * 0.74 / CGFloat(many) + 6 : many == 1 && widest < band
        let writes = chart.showsValues && !isBare && hasRoom, hasRuler = !writes && !isBare || !isColumns && many > 1 && !isBare
        var ruler = ruler(steps: 4)
        if writes, isColumns { ruler.high = max(0, values.max() ?? 1); ruler.low = min(0, values.min() ?? 0) }
        // A line says how something changes: with its figures on it, it doesn't have to start from zero.
        if writes, kind == .line, let least = values.min(), let most = values.max(), least > 0 { ruler.high = most; ruler.low = max(0, least - (most - least) * 0.5) }
        if ruler.high <= ruler.low { ruler.high = ruler.low + 1 }
        var plot = rect
        let below = isBare ? 0 : font.lineHeight + 9
        plot.size.height -= below
        if writes { plot.origin.y += figure.lineHeight + 5; plot.size.height -= figure.lineHeight + 5 } else if hasRuler { plot.origin.y += font.lineHeight / 2; plot.size.height -= font.lineHeight / 2 }
        if writes, isColumns, ruler.low < 0 { plot.size.height -= figure.lineHeight + 4 }
        func y(_ value: Double) -> CGFloat { plot.maxY - (value - ruler.low) / (ruler.high - ruler.low) * plot.height }

        if hasRuler {
            var marks: [Double] = [], at = ruler.low
            while at <= ruler.high + ruler.step * 0.01 { marks.append(abs(at) < ruler.step * 1e-6 ? 0 : at); at += ruler.step }
            let left = (marks.map { width(say($0), font) }.max() ?? 0) + 12
            plot.origin.x += left
            plot.size.width -= left
            for mark in marks {
                cg.setFillColor(UIColor(slide: SlideInk.mix(palette.background, palette.soft, mark == 0 ? 0.6 : 0.26)).cgColor)
                cg.fill(CGRect(x: plot.minX, y: y(mark) - 0.5, width: plot.width, height: 1))
                write(say(mark), font, soft, at: CGPoint(x: plot.minX - 12, y: y(mark) - font.lineHeight / 2), align: .right)
            }
        }
        let step = plot.width / CGFloat(count)
        func center(_ index: Int) -> CGFloat { plot.minX + step * (CGFloat(index) + 0.5) }

        if isColumns {
            let group = step * (many == 1 ? 0.6 : 0.74), gap = many > 1 ? min(4, group / CGFloat(many) * 0.12) : 0, wide = min((group - gap * CGFloat(many - 1)) / CGFloat(many), 92)
            let all = wide * CGFloat(many) + gap * CGFloat(many - 1)
            for (index, series) in chart.series.enumerated() {
                for (place, value) in series.values.prefix(count).enumerated() {
                    guard let value else { continue }
                    let x = center(place) - all / 2 + (wide + gap) * CGFloat(index), top = min(y(value), y(0)), tall = max(abs(y(value) - y(0)), 1.5)
                    cg.setFillColor(UIColor(slide: color(index)).cgColor)
                    cg.addPath(Self.capped(CGRect(x: x, y: top, width: wide, height: tall), value >= 0 ? .up : .down, min(5, wide / 4)))
                    cg.fillPath()
                    if writes { write(say(value, index), figure, strong, at: CGPoint(x: x + wide / 2, y: value >= 0 ? top - figure.lineHeight - 3 : top + tall + 3), align: .center) }
                }
            }
            if !hasRuler, !isBare {
                cg.setFillColor(UIColor(slide: SlideInk.mix(palette.background, palette.soft, 0.6)).cgColor)
                cg.fill(CGRect(x: plot.minX, y: y(0) - 0.5, width: plot.width, height: 1.2))
            }
        } else {
            let thick = max(2.5, style.size * 0.24)
            for (index, series) in chart.series.enumerated() {
                let ink = UIColor(slide: color(index))
                // A value that's missing leaves a gap instead of a fall to zero.
                var runs: [[(place: Int, value: Double)]] = [[]]
                for (place, value) in series.values.prefix(count).enumerated() {
                    if let value { runs[runs.count - 1].append((place, value)) } else if !runs[runs.count - 1].isEmpty { runs.append([]) }
                }
                for run in runs where !run.isEmpty {
                    let points = run.map { CGPoint(x: center($0.place), y: y($0.value)) }
                    if kind == .area {
                        cg.saveGState()
                        cg.beginPath()
                        cg.addLines(between: [CGPoint(x: points[0].x, y: y(0))] + points + [CGPoint(x: points[points.count - 1].x, y: y(0))])
                        cg.closePath()
                        cg.setFillColor(ink.withAlphaComponent(many > 1 ? 0.22 : 0.26).cgColor)
                        cg.fillPath()
                        cg.restoreGState()
                    }
                    cg.setStrokeColor(ink.cgColor)
                    cg.setLineWidth(thick)
                    cg.setLineJoin(.round)
                    cg.setLineCap(.round)
                    cg.beginPath()
                    cg.addLines(between: points)
                    cg.strokePath()
                    let isEvery = points.count <= 12 && many == 1
                    for (place, point) in points.enumerated() where isEvery || place == points.count - 1 {
                        let side = thick * 2.7
                        cg.setFillColor(ink.cgColor)
                        cg.fillEllipse(in: CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side))
                        if isEvery {
                            cg.setFillColor(UIColor(slide: palette.background).cgColor)
                            cg.fillEllipse(in: CGRect(x: point.x - side / 4, y: point.y - side / 4, width: side / 2, height: side / 2))
                        }
                        if writes { write(say(run[place].value, index), figure, strong, at: CGPoint(x: point.x, y: point.y - figure.lineHeight - thick * 2), align: .center) }
                    }
                }
            }
        }
        guard !isBare else { return }
        // As many names as fit without touching.
        let wide = chart.labels.map { width($0, font) }.max() ?? 0, every = max(1, Int(ceil(min(wide, step * 3 - 8) / max(1, step - 6))))
        for (index, label) in chart.labels.prefix(count).enumerated() where index % every == 0 {
            write(label, font, soft, at: CGPoint(x: center(index), y: rect.maxY - font.lineHeight), align: .center, most: step * CGFloat(every) - 6)
        }
    }

    // MARK: Bars

    private func bars(_ rect: CGRect, _ cg: CGContext) {
        let many = chart.series.count, name = font(style.size * 1.1), figure = font(style.size * (many > 1 ? 0.95 : 1.14), bold: true)
        let left = isBare ? 0 : min((chart.labels.map { width($0, name) }.max() ?? 0) + 16, rect.width * 0.36)
        let right = chart.showsValues && !isBare ? (chart.series.enumerated().flatMap { index, series in series.values.compactMap { $0.map { width(say($0, index), figure) } } }.max() ?? 0) + 12 : 0
        let low = min(0, values.min() ?? 0), high = max(0, values.max() ?? 1), span = max(high - low, 1e-9)
        let plot = CGRect(x: rect.minX + left, y: rect.minY, width: rect.width - left - right, height: rect.height), band = plot.height / CGFloat(count)
        func x(_ value: Double) -> CGFloat { plot.minX + (value - low) / span * plot.width }
        let group = min(band * (many == 1 ? 0.58 : 0.76), CGFloat(many) * 46), gap: CGFloat = many > 1 ? 2.5 : 0, tall = (group - gap * CGFloat(many - 1)) / CGFloat(many)
        for place in 0..<count {
            let middle = plot.minY + band * (CGFloat(place) + 0.5)
            for (index, series) in chart.series.enumerated() {
                guard series.values.indices.contains(place), let value = series.values[place] else { continue }
                let y = middle - group / 2 + (tall + gap) * CGFloat(index), start = min(x(value), x(0)), wide = max(abs(x(value) - x(0)), 1.5)
                cg.setFillColor(UIColor(slide: color(index)).cgColor)
                cg.addPath(Self.capped(CGRect(x: start, y: y, width: wide, height: tall), value >= 0 ? .right : .left, min(5, tall / 4)))
                cg.fillPath()
                if right > 0 { write(say(value, index), figure, strong, at: CGPoint(x: max(start + wide, x(0)) + 8, y: y + (tall - figure.lineHeight) / 2)) }
            }
            if !isBare, chart.labels.indices.contains(place) { write(chart.labels[place], name, strong, at: CGPoint(x: plot.minX - 16, y: middle - name.lineHeight / 2), align: .right, most: left - 16) }
        }
    }

    // MARK: Pies

    private func slices(_ rect: CGRect, _ cg: CGContext) {
        let all = (chart.series.first?.values ?? []).enumerated().compactMap { index, value in value.map { (index, max(0, $0)) } }.filter { $0.1 > 0 }
        let total = all.reduce(0) { $0 + $1.1 }
        guard total > 0 else { return }
        let name = font(style.size * 1.22), figure = font(style.size * 1.22, bold: true)
        func label(_ index: Int) -> String { chart.labels.indices.contains(index) ? chart.labels[index] : "" }
        func share(_ value: Double) -> String { (value / total).formatted(.percent.precision(.fractionLength(0))) }
        let widest = isBare ? 0 : (all.map { width(label($0.0), name) }.max() ?? 0) + (chart.showsValues ? 24 + (all.map { width(share($0.1), figure) }.max() ?? 0) : 0) + name.pointSize * 0.72 + 12
        let side = min(rect.height, rect.width * (isBare ? 1 : 0.55)), gap: CGFloat = isBare ? 0 : 52
        let legend = min(widest, rect.width - side - gap), whole = side + (isBare ? 0 : gap + legend)
        let circle = CGRect(x: rect.midX - whole / 2, y: rect.midY - side / 2, width: side, height: side), center = CGPoint(x: circle.midX, y: circle.midY)
        var angle = -CGFloat.pi / 2
        for (place, slice) in all.enumerated() {
            let turn = CGFloat(slice.1 / total) * .pi * 2
            let path = CGMutablePath()
            if kind == .donut {
                path.addArc(center: center, radius: side / 2, startAngle: angle, endAngle: angle + turn, clockwise: false)
                path.addArc(center: center, radius: side * 0.31, startAngle: angle + turn, endAngle: angle, clockwise: true)
            } else {
                path.move(to: center)
                path.addArc(center: center, radius: side / 2, startAngle: angle, endAngle: angle + turn, clockwise: false)
            }
            path.closeSubpath()
            cg.setFillColor(UIColor(slide: color(place)).cgColor)
            cg.addPath(path)
            cg.fillPath()
            if all.count > 1 {
                // The slices are parted by the slide itself.
                cg.setStrokeColor(UIColor(slide: palette.background).cgColor)
                cg.setLineWidth(max(2, side * 0.01))
                cg.addPath(path)
                cg.strokePath()
            }
            angle += turn
        }
        guard !isBare else { return }
        let row = min(name.lineHeight * 1.75, rect.height / CGFloat(all.count)), dot = name.pointSize * 0.72, x = circle.maxX + gap
        var y = rect.midY - row * CGFloat(all.count) / 2
        for (place, slice) in all.enumerated() {
            let top = y + (row - name.lineHeight) / 2
            cg.setFillColor(UIColor(slide: color(place)).cgColor)
            cg.fillEllipse(in: CGRect(x: x, y: y + (row - dot) / 2, width: dot, height: dot))
            let figures = chart.showsValues ? width(share(slice.1), figure) + 24 : 0
            write(label(slice.0), name, strong, at: CGPoint(x: x + dot + 12, y: top), most: legend - dot - 12 - figures)
            if chart.showsValues { write(share(slice.1), figure, strong, at: CGPoint(x: x + legend, y: top), align: .right) }
            y += row
        }
    }

    private enum Side { case up, down, left, right }

    /// A bar with its far end rounded and its foot square on the line.
    private static func capped(_ rect: CGRect, _ side: Side, _ corner: CGFloat) -> CGPath {
        let corner = min(corner, min(rect.width, rect.height) / 2)
        let corners: UIRectCorner = switch side {
        case .up: [.topLeft, .topRight]
        case .down: [.bottomLeft, .bottomRight]
        case .right: [.topRight, .bottomRight]
        case .left: [.topLeft, .bottomLeft]
        }
        return UIBezierPath(roundedRect: rect, byRoundingCorners: corners, cornerRadii: CGSize(width: corner, height: corner)).cgPath
    }
}
#endif
