import Foundation

/// Charts as PowerPoint's own, with the workbook their numbers come from, so they go on being
/// charts there: "Edit Data" opens them in Excel.
enum PptxCharts {
    /// How a chart's to be painted on its slide.
    struct Look {
        var style: SlideTextStyle
        var words: PptxWords
        var isTall = false
    }

    static let sheet = "Sheet1"

    /// The numbers in rows, as Excel wants them: names on top, labels on the left.
    static func workbook(_ chart: SlideChart) -> Workbook {
        var cells: [String: SheetCell] = [:]
        func put(_ column: Int, _ row: Int, _ input: String) { cells[CellAddress(column: column, row: row).description] = SheetCell(input: input) }
        // The mark before a label keeps it as it's written: "2024" is a name here, not a number.
        for (index, series) in chart.series.enumerated() where !series.name.isEmpty { put(index + 1, 0, "'" + series.name) }
        for (row, label) in chart.labels.enumerated() {
            if !label.isEmpty { put(0, row + 1, "'" + label) }
            for (index, series) in chart.series.enumerated() { if let value = number(series, row) { put(index + 1, row + 1, "\(value)") } }
        }
        return Workbook(sheets: [Sheet(name: sheet, cells: cells)])
    }

    private static func number(_ series: SlideChart.Series, _ index: Int) -> Double? {
        series.values.indices.contains(index) ? series.values[index].flatMap { $0.isFinite ? $0 : nil } : nil
    }

    // MARK: Writing

    static func xml(_ chart: SlideChart, _ look: Look, workbook: String) -> String {
        let isRound = chart.kind == .pie || chart.kind == .donut, words = look.words, size = look.style.size
        let series = chart.kind == .donut ? Array(chart.series.prefix(1)) : chart.series, many = isRound ? 1 : series.count, count = chart.labels.count
        func paint(_ index: Int, alpha: Double = 1) -> String {
            // Past the theme's own, the same again, paler.
            words.fill(.theme(Pptx.series[index % Pptx.series.count]), alpha: alpha * words.alpha * (index < Pptx.series.count ? 1 : 0.6))
        }
        func text(_ size: Double, _ paint: SlidePaint, bold: Bool = false) -> String {
            let face = look.style.face == words.setup.theme.bodyFace ? "+mn-lt" : look.style.face.name
            return "<c:txPr><a:bodyPr/><a:lstStyle/><a:p><a:pPr><a:defRPr sz=\"\(Pptx.size(size))\" b=\"\(bold ? 1 : 0)\">\(words.fill(paint, alpha: words.alpha))<a:latin typeface=\"\(face)\"/></a:defRPr></a:pPr><a:endParaRPr/></a:p></c:txPr>"
        }
        let none = "<c:spPr><a:noFill/><a:ln><a:noFill/></a:ln></c:spPr>", round = "<a:prstDash val=\"solid\"/><a:round/>"

        // The figures on the marks, when they're asked for; shares, on a pie.
        func figures(_ place: String?, isShare: Bool = false) -> String {
            guard chart.showsValues else { return "" }
            func mark(_ paint: SlidePaint) -> String {
                "<c:numFmt formatCode=\"\(isShare ? "0%" : "General")\" sourceLinked=\"0\"/>\(none)\(text(size * (many > 1 ? 0.92 : 1.14), paint, bold: true))\(place.map { "<c:dLblPos val=\"\($0)\"/>" } ?? "")"
                    + "<c:showLegendKey val=\"0\"/><c:showVal val=\"\(isShare ? 0 : 1)\"/><c:showCatName val=\"0\"/><c:showSerName val=\"0\"/><c:showPercent val=\"\(isShare ? 1 : 0)\"/><c:showBubbleSize val=\"0\"/>"
            }
            // On a slice, black or white, whichever is read on its color.
            let each = isShare ? (0..<count).map { "<c:dLbl><c:idx val=\"\($0)\"/>\(mark(.hex(SlideInk.over(words.palette[Pptx.series[$0 % Pptx.series.count]]))))</c:dLbl>" }.joined() : ""
            return "<c:dLbls>\(each)\(mark(.theme(.ink)))\(isShare ? "<c:showLeaderLines val=\"0\"/>" : "")</c:dLbls>"
        }
        let names = "<c:cat><c:strRef><c:f>\(sheet)!$A$2:$A$\(count + 1)</c:f><c:strCache><c:ptCount val=\"\(count)\"/>\(chart.labels.enumerated().map { "<c:pt idx=\"\($0)\"><c:v>\(OfficeXML.escaped($1))</c:v></c:pt>" }.joined())</c:strCache></c:strRef></c:cat>"
        func body(_ index: Int, _ look: String, _ extra: String = "", _ end: String = "") -> String {
            let one = series[index], column = CellAddress.columnName(index + 1)
            let points = (0..<count).compactMap { place in number(one, place).map { "<c:pt idx=\"\(place)\"><c:v>\($0)</c:v></c:pt>" } }.joined()
            return "<c:ser><c:idx val=\"\(index)\"/><c:order val=\"\(index)\"/><c:tx><c:strRef><c:f>\(sheet)!$\(column)$1</c:f><c:strCache><c:ptCount val=\"1\"/><c:pt idx=\"0\"><c:v>\(OfficeXML.escaped(one.name))</c:v></c:pt></c:strCache></c:strRef></c:tx>\(look)\(extra)\(names)"
                + "<c:val><c:numRef><c:f>\(sheet)!$\(column)$2:$\(column)$\(count + 1)</c:f><c:numCache><c:formatCode>General</c:formatCode><c:ptCount val=\"\(count)\"/>\(points)</c:numCache></c:numRef></c:val>\(end)</c:ser>"
        }

        // With the figures there, a ruler beside them says the same twice.
        let isUpright = chart.kind != .bars, hasRuler = !chart.showsValues || chart.kind == .line && many > 1 || chart.kind == .area && many > 1
        let line = "<a:ln w=\"12700\">\(words.fill(.theme(.soft), alpha: 0.6 * words.alpha))\(round)</a:ln>", hair = "<a:ln w=\"9525\">\(words.fill(.theme(.soft), alpha: 0.26 * words.alpha))\(round)</a:ln>"
        let axes = "<c:catAx><c:axId val=\"111111111\"/><c:scaling><c:orientation val=\"\(isUpright ? "minMax" : "maxMin")\"/></c:scaling><c:delete val=\"0\"/><c:axPos val=\"\(isUpright ? "b" : "l")\"/><c:numFmt formatCode=\"General\" sourceLinked=\"0\"/><c:majorTickMark val=\"none\"/><c:minorTickMark val=\"none\"/><c:tickLblPos val=\"low\"/>"
            + "<c:spPr><a:noFill/>\(isUpright ? line : "<a:ln><a:noFill/></a:ln>")</c:spPr>\(text(isUpright ? size : size * 1.1, isUpright ? look.style.paint : .theme(.ink)))<c:crossAx val=\"222222222\"/><c:crosses val=\"autoZero\"/><c:auto val=\"0\"/><c:lblAlgn val=\"ctr\"/><c:lblOffset val=\"100\"/><c:noMultiLvlLbl val=\"0\"/></c:catAx>"
            + "<c:valAx><c:axId val=\"222222222\"/><c:scaling><c:orientation val=\"minMax\"/></c:scaling><c:delete val=\"\(hasRuler ? 0 : 1)\"/><c:axPos val=\"\(isUpright ? "l" : "b")\"/>\(hasRuler ? "<c:majorGridlines><c:spPr>\(hair)</c:spPr></c:majorGridlines>" : "")<c:numFmt formatCode=\"General\" sourceLinked=\"0\"/><c:majorTickMark val=\"none\"/><c:minorTickMark val=\"none\"/><c:tickLblPos val=\"nextTo\"/>"
            + "\(none)\(text(size, look.style.paint))<c:crossAx val=\"111111111\"/><c:crosses val=\"\(isUpright ? "autoZero" : "max")\"/><c:crossBetween val=\"between\"/></c:valAx>"
        let ids = "<c:axId val=\"111111111\"/><c:axId val=\"222222222\"/>"

        let plot: String
        switch chart.kind {
        case .columns, .bars:
            let bars = series.indices.map { body($0, "<c:spPr>\(paint($0))</c:spPr><c:invertIfNegative val=\"0\"/>", figures("outEnd")) }.joined()
            plot = "<c:barChart><c:barDir val=\"\(isUpright ? "col" : "bar")\"/><c:grouping val=\"clustered\"/><c:varyColors val=\"0\"/>\(bars)<c:gapWidth val=\"\(many == 1 ? 67 : min(35 * many, 500))\"/><c:overlap val=\"\(many == 1 ? 0 : -6)\"/>\(ids)</c:barChart>\(axes)"
        case .line:
            let stroke = Pptx.emu(max(2.5, size * 0.24))
            let lines = series.indices.map { index in
                let marker = many == 1 && count <= 12 ? "<c:marker><c:symbol val=\"circle\"/><c:size val=\"8\"/><c:spPr><a:solidFill><a:schemeClr val=\"bg1\"/></a:solidFill><a:ln w=\"\(stroke)\">\(paint(index))</a:ln></c:spPr></c:marker>" : "<c:marker><c:symbol val=\"none\"/></c:marker>"
                return body(index, "<c:spPr><a:ln w=\"\(stroke)\" cap=\"rnd\">\(paint(index))<a:round/></a:ln></c:spPr>\(marker)", figures("t"), "<c:smooth val=\"0\"/>")
            }.joined()
            plot = "<c:lineChart><c:grouping val=\"standard\"/><c:varyColors val=\"0\"/>\(lines)<c:marker val=\"1\"/>\(ids)</c:lineChart>\(axes)"
        case .area:
            let areas = series.indices.map { body($0, "<c:spPr>\(paint($0, alpha: 0.26))<a:ln w=\"\(Pptx.emu(max(2.5, size * 0.24)))\">\(paint($0))<a:round/></a:ln></c:spPr>", figures(nil)) }.joined()
            plot = "<c:areaChart><c:grouping val=\"standard\"/><c:varyColors val=\"0\"/>\(areas)\(ids)</c:areaChart>\(axes)"
        case .pie, .donut:
            // A color for each slice, parted by the slide itself.
            let slices = (0..<count).map { "<c:dPt><c:idx val=\"\($0)\"/><c:bubble3D val=\"0\"/><c:spPr>\(paint($0))<a:ln w=\"25400\"><a:solidFill><a:schemeClr val=\"bg1\"/></a:solidFill></a:ln></c:spPr></c:dPt>" }.joined()
            // A pie shows its first series and keeps the rest; a donut would show them all, one inside another.
            let inside = series.indices.map { body($0, "", slices + figures(chart.kind == .pie ? "inEnd" : nil, isShare: true)) }.joined()
            plot = chart.kind == .pie ? "<c:pieChart><c:varyColors val=\"1\"/>\(inside)<c:firstSliceAng val=\"0\"/></c:pieChart>" : "<c:doughnutChart><c:varyColors val=\"1\"/>\(inside)<c:firstSliceAng val=\"0\"/><c:holeSize val=\"62\"/></c:doughnutChart>"
        }
        let legend = isRound || many > 1 ? "<c:legend><c:legendPos val=\"\(isRound && !look.isTall ? "r" : isRound ? "b" : "t")\"/><c:overlay val=\"0\"/>\(text(isRound ? size * 1.15 : size, .theme(.ink)))</c:legend>" : ""
        return "<c:chartSpace xmlns:c=\"\(Pptx.chart)\" xmlns:a=\"\(OfficeXML.drawing)\" xmlns:r=\"\(OfficeXML.office)\"><c:date1904 val=\"0\"/><c:roundedCorners val=\"0\"/><c:chart><c:autoTitleDeleted val=\"1\"/><c:plotArea><c:layout/>\(plot)\(none)</c:plotArea>\(legend)<c:plotVisOnly val=\"1\"/><c:dispBlanksAs val=\"gap\"/></c:chart>\(none)"
            + "\(text(size, look.style.paint, bold: look.style.isBold))<c:externalData r:id=\"\(workbook)\"><c:autoUpdate val=\"0\"/></c:externalData></c:chartSpace>"
    }

    // MARK: Reading

    /// The chart in a file, from the numbers kept in it: its workbook isn't opened.
    static func read(_ root: XMLNodes.Node) -> SlideChart? {
        guard let plot = root.child("chart", "plotArea") else { return nil }
        let groups = plot.children.filter { $0.name.hasSuffix("Chart") && !$0.children.filter { $0.name == "ser" }.isEmpty }
        guard let first = groups.first else { return nil }
        let kind: SlideChart.Kind = switch first.name {
        case "barChart", "bar3DChart": first.child("barDir")?["val"] == "bar" ? .bars : .columns
        case "lineChart", "line3DChart", "stockChart", "radarChart", "scatterChart": .line
        case "areaChart", "area3DChart", "surfaceChart", "surface3DChart": .area
        case "pieChart", "pie3DChart", "ofPieChart": .pie
        case "doughnutChart": .donut
        default: .columns
        }
        var labels: [String] = [], series: [SlideChart.Series] = []
        for ser in groups.flatMap({ $0.children.filter { $0.name == "ser" } }).prefix(40) {
            if labels.isEmpty, let names = ser.child("cat") ?? ser.child("xVal") { labels = self.labels(names) }
            let values = points(ser.child("val") ?? ser.child("yVal")).map { $0.flatMap { Double($0.trimmingCharacters(in: .whitespaces)) }.flatMap { $0.isFinite ? $0 : nil } }
            let name = ser.child("tx").map { tx in points(tx).compactMap { $0 }.joined(separator: " ").nonEmpty ?? tx.child("v")?.text ?? "" } ?? ""
            series.append(SlideChart.Series(name: name, values: values))
        }
        let count = max(labels.count, series.map(\.values.count).max() ?? 0)
        guard count > 0 else { return nil }
        // Every one the same length, so a label never loses its number; without labels, they're counted.
        if labels.isEmpty { labels = (1...count).map(String.init) }
        labels += Array(repeating: "", count: count - labels.count)
        series = series.map { SlideChart.Series(name: $0.name, values: $0.values + Array(repeating: nil, count: count - $0.values.count)) }
        let shows = groups.flatMap { $0.all("dLbls") }.contains { marks in ["showVal", "showPercent"].contains { isOn(marks.child($0)) } }
        return SlideChart(kind: kind, labels: labels, series: series, showsValues: shows)
    }

    private static func isOn(_ node: XMLNodes.Node?) -> Bool { node.map { !["0", "false"].contains($0["val"] ?? "1") } ?? false }

    /// The points kept of a range, each in its place.
    private static func points(_ node: XMLNodes.Node?) -> [String?] {
        guard let kept = node?.first(["strCache", "numCache", "strLit", "numLit", "lvl"]) else { return [] }
        let marks = kept.children.filter { $0.name == "pt" }
        let most = marks.compactMap { $0["idx"].flatMap { Int($0) } }.max() ?? -1
        let count = min(max(kept.child("ptCount")?["val"].flatMap { Int($0) } ?? 0, most + 1), 2000)
        guard count > 0 else { return [] }
        var all = [String?](repeating: nil, count: count)
        for mark in marks { if let index = mark["idx"].flatMap({ Int($0) }), all.indices.contains(index) { all[index] = mark.child("v")?.text } }
        return all
    }

    private static func labels(_ node: XMLNodes.Node) -> [String] {
        let code = (node.first(["numCache", "numLit"])?.child("formatCode")?.text ?? "").lowercased()
        let isDay = code.contains("yy") || code.contains("mmm") || code.contains("d") && code.contains("m")
        return points(node).map { text in
            guard let text else { return "" }
            if isDay, let day = Double(text), abs(day) < 3_000_000 { return SheetDate.iso(Int(day)) }
            return text
        }
    }
}

extension XMLNodes.Node {
    /// The first with one of these names, however far down.
    func first(_ names: Set<String>) -> XMLNodes.Node? {
        for child in children {
            if names.contains(child.name) { return child }
            if let found = child.first(names) { return found }
        }
        return nil
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
