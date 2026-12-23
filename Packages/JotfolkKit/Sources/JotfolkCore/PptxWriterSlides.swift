import Foundation

// What's on a slide: words, shapes, lines, photos, tables and charts, back to front.

extension PptxWriter {
    /// Why a slide can go from one to the next with `morph`: what both have is called the same, with
    /// two exclamation marks, which is how PowerPoint is told that they're the same thing.
    func morphNames() -> [[UUID: String]] {
        var all = [[UUID: String]](repeating: [:], count: deck.pages.count)
        for index in deck.pages.indices.dropFirst() where (deck.pages[index].slide.transition ?? setup.transition) == .morph {
            let before = Set(deck.pages[index - 1].slide.items.map(\.id))
            for item in deck.pages[index].slide.items where before.contains(item.id) {
                let name = "!!\(Self.name(item)) \(item.id.uuidString.prefix(8))"
                all[index][item.id] = name
                all[index - 1][item.id] = name
            }
        }
        return all
    }

    private static func name(_ item: SlideItem) -> String {
        if let role = item.role { return name(role) }
        return switch item.kind {
        case .text: "TextBox"
        case .shape: "Shape"
        case .line: item.hasHead ? "Arrow" : "Line"
        case .picture: "Picture"
        case .table: "Table"
        case .chart: "Chart"
        }
    }

    func slide(_ page: Presentation.Page, number: Int, names: [UUID: String], _ relations: inout Relations) -> String {
        let slide = page.slide, layout = slide.layout, words = PptxWords(setup: setup, slide: slide)
        var id = 1, shapes = "", moving: [PptxMotion.Mover] = [], taken = Set<Pptx.Place>()
        let isTitled = slide[.title].map { !$0.isEmpty } ?? false
        for item in slide.items {
            // The first one in a place has it; another with the same part to play goes on its own.
            var place = item.role.flatMap { SlideItem.place($0).kind == item.kind ? Pptx.place($0, in: layout) : nil }
            if let there = place, !taken.insert(there).inserted { place = nil }
            var words = words
            words.alpha = item.opacity
            guard let made = write(item, id: id + 1, name: names[item.id] ?? "\(Self.name(item)) \(id)", place: place, page, words, &relations) else { continue }
            id += 1
            shapes += made.xml
            if let step = item.step, step > 0, made.isSeen { moving.append(PptxMotion.Mover(item, shape: id, step: step)) }
            // White words over a photo that fills the slide rest on a shade, whatever the photo.
            if layout == .pictureFull, item.role == .picture, item.picture != nil, isTitled {
                id += 1
                shapes += shade(id, setup.frame(of: item, in: layout), &relations)
            }
        }
        if let ink = page.ink, !ink.isEmpty {
            id += 1
            let picture = relations.add("image", keep(ink, mime: PptxPicture(ink)?.mime ?? "image/png"))
            shapes += "<p:pic><p:nvPicPr><p:cNvPr id=\"\(id)\" name=\"Ink \(id - 1)\"/><p:cNvPicPr><a:picLocks noChangeAspect=\"1\"/></p:cNvPicPr><p:nvPr/></p:nvPicPr><p:blipFill><a:blip r:embed=\"\(picture)\"/><a:stretch><a:fillRect/></a:stretch></p:blipFill><p:spPr>\(Self.frame(BoardRect(x: 0, y: 0, width: setup.shape.width, height: setup.shape.height)))<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></p:spPr></p:pic>"
        }
        // Covers and photos that fill the slide go without a foot.
        if !layout.isCover, layout != .pictureFull {
            if !setup.footer.isEmpty { id += 1; shapes += foot(id, .footer, words, saying: setup.footer) }
            if setup.showsNumbers { id += 1; shapes += foot(id, .number, words, saying: String(number)) }
        }
        let back = slide.background.map { background -> String in
            // By its own name, for the map can be turned round; or as it is, where the theme has another.
            if case .theme(let slot) = background, setup.palette(layout)[slot] == Pptx.master(setup, layout)[slot] { return Self.paint("<a:schemeClr val=\"\(Pptx.key(slot))\"/>") }
            return Self.paint("<a:srgbClr val=\"\(OfficeXML.hex(background.value(setup.palette(layout))))\"/>")
        } ?? ""
        // On a background of its own, the shapes the theme paints on its covers would be out of place.
        let hides = slide.background != nil && layout.isCover ? " showMasterSp=\"0\"" : ""
        return "<p:sld \(Pptx.names)\(hides)\(slide.isHidden ? " show=\"0\"" : "")><p:cSld>\(back)<p:spTree>\(Self.treeHead)\(shapes)</p:spTree></p:cSld>\(Self.map(setup, slide))"
            + PptxMotion.transition(slide.transition ?? setup.transition) + PptxMotion.timing(moving) + "</p:sld>"
    }

    static let shadeName = "Shade"

    /// A photo of nothing but shade, clear on top. As a gradient of PowerPoint's it'd be the same
    /// there, but Quick Look would paint it black.
    private func shade(_ id: Int, _ rect: BoardRect, _ relations: inout Relations) -> String {
        let half = BoardRect(x: rect.x, y: rect.y + rect.height / 2, width: rect.width, height: rect.height / 2)
        let file = relations.add("image", keep(Self.shade, mime: "image/png"))
        return "<p:pic><p:nvPicPr><p:cNvPr id=\"\(id)\" name=\"\(Self.shadeName) \(id - 1)\"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr><p:blipFill><a:blip r:embed=\"\(file)\"/><a:stretch><a:fillRect/></a:stretch></p:blipFill><p:spPr>\(Self.frame(half))<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></p:spPr></p:pic>"
    }

    /// Black from nothing to 0.3 half way down, and to 0.7 at the foot.
    private static let shade: Data = {
        let rows = 128
        return PptxPicture.png(width: 2, height: rows) { _, y in
            let way = Double(y) / Double(rows - 1)
            return UInt8(((way < 0.5 ? way * 0.6 : 0.3 + (way - 0.5) * 0.8) * 255).rounded())
        }
    }()

    // MARK: One thing

    /// A shape of a layout's: nobody touches it from a slide.
    func shape(_ item: SlideItem, id: Int, name: String, _ layout: SlideLayout, _ words: PptxWords, isDecor: Bool) -> String {
        var words = words
        words.alpha = item.opacity
        let rect = setup.frame(of: item, in: layout)
        return "<p:sp><p:nvSpPr><p:cNvPr id=\"\(id)\" name=\"\(name)\"/><p:cNvSpPr/><p:nvPr userDrawn=\"1\"/></p:nvSpPr><p:spPr>\(Self.frame(rect, angle: item.angle))\(coat(item, rect, words))</p:spPr></p:sp>"
    }

    /// An item as PowerPoint has it, and whether there's something to see; `nil` when there's nothing to write.
    private func write(_ item: SlideItem, id: Int, name: String, place: Pptx.Place?, _ page: Presentation.Page, _ words: PptxWords, _ relations: inout Relations) -> (xml: String, isSeen: Bool)? {
        let layout = page.slide.layout, rect = setup.frame(of: item, in: layout)
        let mark = "<p:nvPr>\(place.map(Self.mark) ?? "")</p:nvPr>".replacingOccurrences(of: "<p:nvPr></p:nvPr>", with: "<p:nvPr/>")
        // In its place, a shape says nothing of where it is; and so it follows its layout.
        let spot = place != nil && item.frame == nil && item.angle == 0 ? "" : Self.frame(rect, angle: item.angle)
        func head(_ own: String = "") -> String {
            let words = [.picture, .table, .chart].contains(item.kind) ? item.text : ""
            return "<p:cNvPr id=\"\(id)\" name=\"\(name)\"\(words.isEmpty ? "" : " descr=\"\(Pptx.attribute(words))\"")><a:extLst><a:ext uri=\"\(Pptx.creation)\"><a16:creationId xmlns:a16=\"http://schemas.microsoft.com/office/drawing/2014/main\" id=\"{\(item.id.uuidString)}\"/></a:ext>\(own)</a:extLst></p:cNvPr>"
        }
        let locks = place == nil ? "" : "<a:spLocks noGrp=\"1\"/>"
        func empty() -> (String, Bool)? {
            guard place != nil else { return nil }
            return ("<p:sp><p:nvSpPr>\(head())<p:cNvSpPr>\(locks)</p:cNvSpPr>\(mark)</p:nvSpPr>\(props(spot))</p:sp>", false)
        }

        switch item.kind {
        case .text, .shape:
            let isText = item.kind == .text
            let props = place != nil ? "<p:cNvSpPr>\(locks)</p:cNvSpPr>" : isText ? "<p:cNvSpPr txBox=\"1\"/>" : "<p:cNvSpPr/>"
            let paint = place != nil && item.fill == nil && item.stroke == nil && item.corner == 0 ? "" : coat(item, rect, words)
            return ("<p:sp><p:nvSpPr>\(head())\(props)\(mark)</p:nvSpPr>\(self.props(spot + paint))\(words.body(item, in: layout, isPlaced: place != nil))</p:sp>", !isText || !item.isEmpty || !paint.isEmpty && item.fill != nil)
        case .line:
            let width = item.strokeWidth == 0 ? 3 : max(0.5, item.strokeWidth)
            let line = "<a:ln w=\"\(Pptx.emu(width))\" cap=\"\(item.isDashed || item.hasHead ? "flat" : "rnd")\">\(words.fill(item.stroke ?? .theme(.ink), alpha: item.opacity))<a:prstDash val=\"\(item.isDashed ? "dash" : "solid")\"/><a:round/>\(item.hasHead ? "<a:tailEnd type=\"triangle\"/>" : "")</a:ln>"
            return ("<p:cxnSp><p:nvCxnSpPr>\(head())<p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr>\(Self.frame(rect, angle: item.angle, flipV: item.isRising))<a:prstGeom prst=\"\(item.hasHead ? "straightConnector1" : "line")\"><a:avLst/></a:prstGeom>\(line)</p:spPr></p:cxnSp>", true)
        case .picture:
            guard let key = item.picture, let data = page.pictures[key], !data.isEmpty else { return empty() }
            return (picture(item, data, rect, place: place, spot: spot, head: head, mark: mark, words, &relations), true)
        case .table:
            guard let table = item.table else { return empty() }
            var style = setup.style(of: item, in: layout)
            style.after = 0
            let made = PptxTables.xml(table, item, style, in: rect, words)
            let box = BoardRect(x: rect.x, y: rect.y, width: rect.width, height: made.height)
            return (graphic(head(own(item, box, scale: made.scale)), mark, box, uri: Pptx.table, made.xml), true)
        case .chart:
            guard let chart = item.chart, !chart.labels.isEmpty, !chart.series.isEmpty else { return empty() }
            let file = relations.add("chart", keep(chart, PptxCharts.Look(style: setup.style(of: item, in: layout), words: words, isTall: rect.height > rect.width)))
            return (graphic(head(), mark, rect, uri: Pptx.chart, "<c:chart xmlns:c=\"\(Pptx.chart)\" r:id=\"\(file)\"/>"), true)
        }
    }

    private func props(_ inside: String) -> String { inside.isEmpty ? "<p:spPr/>" : "<p:spPr>\(inside)</p:spPr>" }

    private func graphic(_ head: String, _ mark: String, _ rect: BoardRect, uri: String, _ xml: String) -> String {
        "<p:graphicFrame><p:nvGraphicFramePr>\(head)<p:cNvGraphicFramePr><a:graphicFrameLocks noGrp=\"1\"/></p:cNvGraphicFramePr>\(mark)</p:nvGraphicFramePr>\(Self.frame(rect, tag: "p:xfrm"))<a:graphic><a:graphicData uri=\"\(uri)\">\(xml)</a:graphicData></a:graphic></p:graphicFrame>"
    }

    /// Where an item was put, when what's written is only what it takes of it.
    private func own(_ item: SlideItem, _ rect: BoardRect, scale: Double = 1) -> String {
        let at = [rect.x, rect.y, rect.width, rect.height].map { String(Pptx.emu($0)) }.joined(separator: " ")
        let frame = item.frame.map { " frame=\"\([$0.x, $0.y, $0.width, $0.height].map { String(Pptx.emu($0)) }.joined(separator: " "))\"" } ?? ""
        let shrunk = scale == 1 ? "" : " scale=\"\(scale)\""
        return "<a:ext uri=\"\(Pptx.own)\"><jf:place xmlns:jf=\"\(Pptx.ownNames)\" at=\"\(at)\"\(frame)\(shrunk)/></a:ext>"
    }

    // MARK: Paint

    /// A shape's outline, its fill and its stroke.
    private func coat(_ item: SlideItem, _ rect: BoardRect, _ words: PptxWords) -> String {
        geometry(item, rect) + (item.fill.map { words.fill($0, alpha: item.opacity) } ?? "<a:noFill/>") + stroke(item, words)
    }

    private func stroke(_ item: SlideItem, _ words: PptxWords) -> String {
        guard let stroke = item.stroke, item.strokeWidth > 0 else { return "<a:ln><a:noFill/></a:ln>" }
        return "<a:ln w=\"\(Pptx.emu(item.strokeWidth))\">\(words.fill(stroke, alpha: item.opacity))<a:prstDash val=\"\(item.isDashed ? "dash" : "solid")\"/><a:round/></a:ln>"
    }

    private func geometry(_ item: SlideItem, _ rect: BoardRect) -> String {
        let name: String = switch item.kind == .shape ? item.shape : .rectangle {
        case .rectangle: "rect"
        case .pill: "roundRect"
        case .ellipse: "ellipse"
        case .diamond: "diamond"
        case .triangle: "triangle"
        case .star: "star5"
        }
        if item.kind == .shape, item.shape == .pill { return "<a:prstGeom prst=\"roundRect\"><a:avLst><a:gd name=\"adj\" fmla=\"val 50000\"/></a:avLst></a:prstGeom>" }
        let small = min(rect.width, rect.height)
        guard name == "rect", item.corner > 0, small > 0 else { return "<a:prstGeom prst=\"\(name)\"><a:avLst/></a:prstGeom>" }
        return "<a:prstGeom prst=\"roundRect\"><a:avLst><a:gd name=\"adj\" fmla=\"val \(Int((min(item.corner / small, 0.5) * 100_000).rounded()))\"/></a:avLst></a:prstGeom>"
    }

    // MARK: Photos

    private func picture(_ item: SlideItem, _ data: Data, _ rect: BoardRect, place: Pptx.Place?, spot: String, head: (String) -> String, mark: String, _ words: PptxWords, _ relations: inout Relations) -> String {
        let photo = PptxPicture(data), seen = photo?.seen ?? (width: 0, height: 0), hasSize = seen.width > 0 && seen.height > 0 && rect.width > 0 && rect.height > 0
        var box = rect, crop = "", spot = spot, note = ""
        if hasSize {
            let wide = rect.width / seen.width, tall = rect.height / seen.height
            if item.fits {
                // Seen whole, the shape is the photo itself, in the middle of the place it has.
                let scale = min(wide, tall)
                box = BoardRect(x: rect.x + (rect.width - seen.width * scale) / 2, y: rect.y + (rect.height - seen.height * scale) / 2, width: seen.width * scale, height: seen.height * scale)
                note = own(item, box)
            } else {
                // Filling its place, what's cut off is the same on both sides.
                let scale = max(wide, tall)
                let x = max(0, Int(((1 - wide / scale) * 50_000).rounded())), y = max(0, Int(((1 - tall / scale) * 50_000).rounded()))
                let isTurned = (photo?.quarters ?? 0) % 2 == 1
                crop = "<a:srcRect l=\"\(isTurned ? y : x)\" t=\"\(isTurned ? x : y)\" r=\"\(isTurned ? y : x)\" b=\"\(isTurned ? x : y)\"/>"
            }
        }
        // PowerPoint pays no attention to which way up the camera was: it's the shape that's turned,
        // on a frame as the photo lies in its file. It does the same with the ones it puts in itself.
        let quarters = photo?.quarters ?? 0, isMirrored = photo?.isMirrored ?? false
        if item.fits && hasSize || quarters != 0 || isMirrored {
            var lying = box
            if quarters % 2 == 1 { lying = BoardRect(x: box.center.x - box.height / 2, y: box.center.y - box.width / 2, width: box.height, height: box.width) }
            spot = Self.frame(lying, angle: item.angle + Double(quarters) * .pi / 2, flipH: isMirrored)
        }
        let file = relations.add("image", keep(data, mime: photo?.mime ?? "image/png"))
        let fade = item.opacity < 1 ? "<a:alphaModFix amt=\"\(Int((min(max(item.opacity, 0), 1) * 100_000).rounded()))\"/>" : ""
        let blip = fade.isEmpty ? "<a:blip r:embed=\"\(file)\"/>" : "<a:blip r:embed=\"\(file)\">\(fade)</a:blip>"
        let edge = item.stroke != nil && item.strokeWidth > 0 ? stroke(item, words) : ""
        let look = place != nil && item.corner == 0 ? "" : geometry(item, box)
        return "<p:pic><p:nvPicPr>\(head(note))<p:cNvPicPr><a:picLocks\(place == nil ? "" : " noGrp=\"1\"") noChangeAspect=\"1\"/></p:cNvPicPr>\(mark)</p:nvPicPr><p:blipFill>\(blip)\(crop)<a:stretch><a:fillRect/></a:stretch></p:blipFill>\(props(spot + look + edge))</p:pic>"
    }
}

// MARK: - Tables

/// A table as PowerPoint's, laid out as the app does: each column as wide as it needs and what's left
/// shared out, figures on the right, and lines only between rows.
enum PptxTables {
    static let pad = (x: 12.0, y: 9.0)

    static func xml(_ table: TableContent, _ item: SlideItem, _ style: SlideTextStyle, in rect: BoardRect, _ words: PptxWords) -> (xml: String, height: Double, scale: Double) {
        let numeric = numeric(table), rows = table.rowCount, columns = table.columnCount
        func look(_ row: Int, _ column: Int) -> SlideTextStyle {
            var style = style
            let isHeader = table.hasHeaderRow && row == 0
            if isHeader || table.hasHeaderColumn && column == 0 { style.isBold = true }
            if numeric[column], style.align == .left { style.align = .right }
            if isHeader, item.paint == nil { style.paint = .theme(.accent) }
            return style
        }
        func measure(_ scale: Double) -> (columns: [Double], rows: [Double]) {
            func size(_ row: Int, _ column: Int) -> SlideTextStyle { var style = look(row, column); style.size *= scale; return style }
            let wants = (0..<columns).map { column in (0..<rows).map { PptxTables.width(table[$0, column], size($0, column)) + pad.x * 2 + 2 }.max() ?? 40 }
            let total = wants.reduce(0, +), count = Double(columns)
            var wide = wants.map { $0 + (rect.width - total) / count }
            if total > rect.width {
                // No column so narrow that its words go down in single letters.
                let least = min(rect.width / count, 70), over = wants.map { max(0, $0 - least) }, sum = max(1, over.reduce(0, +))
                wide = over.map { least + $0 / sum * (rect.width - least * count) }
            }
            let tall = (0..<rows).map { row in
                (0..<columns).map { column -> Double in
                    let style = size(row, column), room = max(style.size, wide[column] - pad.x * 2)
                    let lines = table[row, column].split(separator: "\n", omittingEmptySubsequences: false).map { max(1, (PptxTables.width(String($0), style) / room).rounded(.up)) }.reduce(0, +)
                    return max(1, lines) * style.size * 1.2 * style.line + pad.y * 2
                }.max() ?? 30
            }
            return (wide, tall)
        }
        var scale = 1.0, grid = measure(1)
        while grid.rows.reduce(0, +) > rect.height, scale > 0.5 { scale -= 0.08; grid = measure(scale) }
        // A short table breathes a little more, but isn't stretched to the foot of its box.
        let extra = min(max(0, (rect.height - grid.rows.reduce(0, +)) / Double(rows)), 14)
        grid.rows = grid.rows.map { $0 + extra }

        // A firm line under the header, a hair under the rest. Both cells that share it say so.
        func line(_ tag: String, under row: Int) -> String {
            let isHeader = table.hasHeaderRow && row == 0
            guard row >= 0, row < rows - 1 || isHeader else { return "<a:\(tag) w=\"12700\"><a:noFill/></a:\(tag)>" }
            let paint = isHeader ? words.fill(.theme(.accent), alpha: item.opacity) : words.fill(.theme(.soft), alpha: 0.36 * item.opacity)
            return "<a:\(tag) w=\"\(isHeader ? 25_400 : 10_160)\" cap=\"flat\" cmpd=\"sng\" algn=\"ctr\">\(paint)<a:prstDash val=\"solid\"/></a:\(tag)>"
        }
        let none = "<a:lnL w=\"12700\"><a:noFill/></a:lnL><a:lnR w=\"12700\"><a:noFill/></a:lnR>", back = item.fill.map { words.fill($0, alpha: item.opacity) } ?? "<a:noFill/>"
        let body = (0..<rows).map { row in
            "<a:tr h=\"\(Pptx.emu(grid.rows[row]))\">" + (0..<columns).map { column in
                var style = look(row, column)
                style.size *= scale
                // Without a color behind, the first words start where the title does and the last end where the slide's do.
                let left = item.fill == nil && column == 0 ? 0 : pad.x, right = item.fill == nil && column == columns - 1 ? 0 : pad.x
                return "<a:tc><a:txBody><a:bodyPr/><a:lstStyle/>\(words.cell(table[row, column], style))</a:txBody><a:tcPr marL=\"\(Pptx.emu(left))\" marR=\"\(Pptx.emu(right))\" marT=\"\(Pptx.emu(pad.y))\" marB=\"\(Pptx.emu(pad.y))\" anchor=\"ctr\">\(none)\(line("lnT", under: row - 1))\(line("lnB", under: row))\(back)</a:tcPr></a:tc>"
            }.joined() + "</a:tr>"
        }.joined()
        let marks = (table.hasHeaderRow ? " firstRow=\"1\"" : "") + (table.hasHeaderColumn ? " firstCol=\"1\"" : "")
        // "No Style, No Grid": what's drawn is what each cell says.
        return ("<a:tbl><a:tblPr\(marks)><a:tableStyleId>{2D5ABB26-0587-4C30-8999-92F81FD0307C}</a:tableStyleId></a:tblPr><a:tblGrid>\(grid.columns.map { "<a:gridCol w=\"\(Pptx.emu($0))\"/>" }.joined())</a:tblGrid>\(body)</a:tbl>", grid.rows.reduce(0, +), scale)
    }

    /// The columns of figures, which line up on the right.
    static func numeric(_ table: TableContent) -> [Bool] {
        (0..<table.columnCount).map { column in
            let cells = ((table.hasHeaderRow ? 1 : 0)..<max(table.rowCount, 1)).map { table[$0, column].trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return column > 0 && !cells.isEmpty && cells.allSatisfy { word in word.contains(where: \.isNumber) && word.allSatisfy { $0.isNumber || $0.isWhitespace || ".,%€$£¥+-−–/:×x".contains($0) } }
        }
    }

    /// About how wide a text is, without its face at hand: enough to share a table's width out.
    static func width(_ text: String, _ style: SlideTextStyle) -> Double {
        func ems(_ letter: UnicodeScalar) -> Double {
            switch letter {
            case "i", "j", "l", "t", "f", "r", "I", ".", ",", ":", ";", "'", "|", "!", "(", ")", "-", " ": 0.3
            case "m", "w", "M", "W", "%", "@", "—": 0.86
            case "A"..."Z": 0.67
            case _ where letter.value > 0x2E80: 1
            default: 0.54
            }
        }
        return text.unicodeScalars.reduce(0) { $0 + ems($1) } * style.size * (style.isBold ? 1.05 : 1)
    }
}
