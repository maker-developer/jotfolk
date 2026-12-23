#if os(iOS)
import JotfolkCore
import JotfolkDesign
import UIKit

/// Draws a slide, in the slide's own points: the only one that does, for the canvas, thumbnails,
/// the show, pictures and the PDF, so it's the same everywhere and sharp at any size.
nonisolated struct SlidePainter: @unchecked Sendable {
    let setup: DeckSetup
    let layout: SlideLayout
    let palette: DeckPalette
    /// The photos of the slide, by their key.
    var pictures: [String: Data] = [:]
    /// How many pixels a point of the slide takes, for photos to come no bigger than they're seen.
    var density: CGFloat = 2
    /// Says what the empty places are for, as the canvas does.
    var showsPlaces = false
    /// Bars instead of words, for the layouts to choose from.
    var isBare = false

    init(setup: DeckSetup, slide: Slide, pictures: [String: Data] = [:], density: CGFloat = 2) {
        self.setup = setup
        layout = slide.layout
        var palette = setup.palette(slide.layout)
        if let background = slide.background { palette.background = background.value(palette) }
        // Words keep being read on a background of the slide's own.
        if slide.background != nil, SlideInk.isDark(palette.background) != SlideInk.isDark(setup.palette(slide.layout).background) {
            let isDark = SlideInk.isDark(palette.background)
            palette.ink = isDark ? 0xFFFFFF : 0x15161A
            palette.soft = isDark ? 0xD5D8DE : 0x565A62
        }
        if slide.background != nil, palette.accent == palette.background { palette.accent = palette.ink }
        self.palette = palette
        self.pictures = pictures
        self.density = density
    }

    var size: CGSize { CGSize(width: setup.shape.width, height: setup.shape.height) }

    // MARK: - A whole slide

    /// `ink` is what's drawn by hand, the size of the slide. `number` is its place in the deck.
    func paint(_ slide: Slide, ink: UIImage? = nil, number: Int? = nil, in context: CGContext) {
        paintBack(in: context)
        // Under everything: a photo that reaches the edge covers the number instead of carrying it.
        paintFoot(number, in: context)
        for item in slide.items { paint(item, in: context, isTitled: Self.hasTitle(slide)) }
        if let ink { push(context) { ink.draw(in: CGRect(origin: .zero, size: size)) } }
    }

    static func hasTitle(_ slide: Slide) -> Bool { slide[.title].map { !$0.isEmpty } ?? false }

    /// The background and what the theme paints on it.
    func paintBack(in context: CGContext) {
        context.setFillColor(color(palette.background))
        // Past the edges: a slide rarely ends on a whole pixel, and what's left of the last one would be black.
        context.fill(CGRect(origin: .zero, size: size).insetBy(dx: -4, dy: -4))
        for item in setup.theme.decor(layout, setup.shape) { paint(item, in: context) }
    }

    /// The number and the footer, which covers go without.
    func paintFoot(_ number: Int?, in context: CGContext) {
        guard !layout.isCover, layout != .pictureFull else { return }
        let style = SlideTextStyle(face: setup.theme.bodyFace, size: 13, paint: .theme(.soft), anchor: .middle)
        push(context) {
            if setup.showsNumbers, let number, !isBare {
                var right = style
                right.align = .right
                SlideWords.laid([SlideParagraph(String(number))], right, palette, in: SlideLayout.numberFrame(setup.shape).cgRect.size).draw(.middle, in: SlideLayout.numberFrame(setup.shape).cgRect)
            }
            if !setup.footer.isEmpty, !isBare {
                SlideWords.laid([SlideParagraph(setup.footer)], style, palette, in: SlideLayout.footerFrame(setup.shape).cgRect.size).draw(.middle, in: SlideLayout.footerFrame(setup.shape).cgRect)
            }
        }
    }

    // MARK: - One thing

    func frame(_ item: SlideItem) -> CGRect { setup.frame(of: item, in: layout).cgRect }

    func style(_ item: SlideItem) -> SlideTextStyle {
        var style = setup.style(of: item, in: layout)
        // In a shape the color comes from what's under the words, and that's on this very slide.
        if item.kind == .shape, item.paint == nil, let fill = item.fill { style.paint = .hex(SlideInk.over(fill.value(palette))) }
        return style
    }

    /// An item where it goes. `only` is one of its paragraphs, by itself; `back` leaves out its words.
    func paint(_ item: SlideItem, in context: CGContext, isTitled: Bool = false, only: Int? = nil, writes: Bool = true) {
        let rect = frame(item)
        guard rect.width > 0 || rect.height > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        if item.angle != 0 {
            context.translateBy(x: rect.midX, y: rect.midY)
            context.rotate(by: item.angle)
            context.translateBy(x: -rect.midX, y: -rect.midY)
        }
        let isClear = item.opacity < 1
        if isClear {
            context.setAlpha(max(0, item.opacity))
            context.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        paint(item, on: rect, in: context, isTitled: isTitled, only: only, writes: writes)
        if isClear { context.endTransparencyLayer() }
    }

    /// The item itself, upright and whole, on a rectangle.
    func paint(_ item: SlideItem, on rect: CGRect, in context: CGContext, isTitled: Bool = false, only: Int? = nil, writes: Bool = true) {
        switch item.kind {
        case .shape:
            if only == nil { coat(item, Self.path(item, in: rect), in: context) }
            if writes { words(item, rect, in: context, only: only) }
        case .text:
            if only == nil, item.fill != nil || item.stroke != nil, item.strokeWidth > 0 || item.fill != nil { coat(item, Self.path(item, in: rect), in: context) }
            if writes { words(item, rect, in: context, only: only) }
        case .line: line(item, rect, in: context)
        case .picture: photo(item, rect, in: context, isTitled: isTitled)
        case .table: table(item, rect, in: context)
        case .chart: chart(item, rect, in: context)
        }
    }

    // MARK: Shapes

    static func path(_ item: SlideItem, in rect: CGRect) -> CGPath {
        let small = min(rect.width, rect.height)
        guard item.kind == .shape else { return round(rect, item.corner) }
        func polygon(_ points: [CGPoint]) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: points)
            path.closeSubpath()
            return path
        }
        switch item.shape {
        case .rectangle: return round(rect, item.corner)
        case .pill: return round(rect, small / 2)
        case .ellipse: return CGPath(ellipseIn: rect, transform: nil)
        case .diamond: return polygon([CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.midY), CGPoint(x: rect.midX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.midY)])
        case .triangle: return polygon([CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)])
        case .star:
            // PowerPoint's five points, reaching every side of its box.
            let points = (0..<10).map { index -> CGPoint in
                let angle = Double(index) * .pi / 5 - .pi / 2, reach = index.isMultiple(of: 2) ? 1 : 0.382
                return CGPoint(x: cos(angle) * reach, y: sin(angle) * reach)
            }
            let left = points.map(\.x).min()!, right = points.map(\.x).max()!, top = points.map(\.y).min()!, bottom = points.map(\.y).max()!
            return polygon(points.map { CGPoint(x: rect.minX + ($0.x - left) / (right - left) * rect.width, y: rect.minY + ($0.y - top) / (bottom - top) * rect.height) })
        }
    }

    static func round(_ rect: CGRect, _ corner: Double) -> CGPath {
        let corner = min(max(0, corner), min(rect.width, rect.height) / 2)
        return corner > 0 ? CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil) : CGPath(rect: rect, transform: nil)
    }

    private func coat(_ item: SlideItem, _ path: CGPath, in context: CGContext) {
        if let fill = item.fill {
            context.setFillColor(color(fill.value(palette)))
            context.addPath(path)
            context.fillPath()
        }
        guard let stroke = item.stroke, item.strokeWidth > 0 else { return }
        context.setStrokeColor(color(stroke.value(palette)))
        context.setLineWidth(item.strokeWidth)
        context.setLineJoin(.round)
        if item.isDashed { context.setLineDash(phase: 0, lengths: [item.strokeWidth * 3, item.strokeWidth * 2.4]) }
        context.addPath(path)
        context.strokePath()
        context.setLineDash(phase: 0, lengths: [])
    }

    // MARK: Words

    /// Where the words of an item go inside it: the middle of a shape, clear of its edges.
    static func room(_ item: SlideItem, in rect: CGRect) -> CGRect {
        guard item.kind == .shape else {
            return item.kind == .text && (item.fill != nil || item.stroke != nil && item.strokeWidth > 0) ? rect.insetBy(dx: min(14, rect.width / 6), dy: min(10, rect.height / 6)) : rect
        }
        func inset(_ x: CGFloat, _ top: CGFloat, _ bottom: CGFloat) -> CGRect {
            CGRect(x: rect.minX + rect.width * x, y: rect.minY + rect.height * top, width: rect.width * (1 - x * 2), height: rect.height * (1 - top - bottom))
        }
        switch item.shape {
        case .rectangle: return rect.insetBy(dx: min(12, rect.width / 8), dy: min(8, rect.height / 8))
        case .pill: return rect.insetBy(dx: min(rect.width / 4, min(rect.width, rect.height) * 0.3), dy: min(6, rect.height / 8))
        case .ellipse: return inset(0.146, 0.146, 0.146)
        case .diamond: return inset(0.25, 0.25, 0.25)
        case .triangle: return inset(0.25, 0.5, 0.04)
        case .star: return inset(0.3, 0.37, 0.22)
        }
    }

    private func words(_ item: SlideItem, _ rect: CGRect, in context: CGContext, only: Int?) {
        if isBare, item.role != .number {
            if item.role != nil { bars(item, rect, in: context) }
            return
        }
        if isBare {
            push(context) { SlideWords.laid([SlideParagraph("24")], style(item), palette, in: rect.size).draw(.bottom, in: rect) }
            return
        }
        guard !item.isEmpty || item.kind == .shape && !item.text.isEmpty else {
            if showsPlaces, item.kind == .text { hint(item, rect, in: context) }
            return
        }
        let style = style(item), room = Self.room(item, in: rect)
        push(context) { SlideWords.laid(item.paragraphs, style, palette, in: room.size).draw(style.anchor, in: room, only: only) }
    }

    /// What an empty place is for, in its own type and barely there.
    private func hint(_ item: SlideItem, _ rect: CGRect, in context: CGContext) {
        guard let text = Self.hint(item.role) else { return }
        var style = style(item)
        style.paint = .hex(SlideInk.mix(palette.background, style.paint.value(palette), 0.5))
        push(context) { SlideWords.laid([SlideParagraph(text, marker: SlideItem.marker(item.role))], style, palette, in: rect.size).draw(style.anchor, in: rect) }
    }

    static func hint(_ role: SlideRole?) -> String? {
        switch role {
        case .title: String(localized: "Tap to write the title")
        case .subtitle: String(localized: "Subtitle")
        case .body, .left, .right: String(localized: "Your ideas, one per line")
        case .leftTitle, .rightTitle: String(localized: "Heading")
        case .number: "100"
        case .caption: String(localized: "What the number says")
        case .quote: String(localized: "The words you quote")
        case .author: String(localized: "Who said it")
        case nil: String(localized: "Write here")
        case .picture, .table, .chart: nil
        }
    }

    /// The shape of the words, for the layouts.
    private func bars(_ item: SlideItem, _ rect: CGRect, in context: CGContext) {
        let style = style(item)
        let lines: [CGFloat] = switch item.role {
        case .title: [layout.isCover ? 0.8 : 0.5]
        case .subtitle: [0.62]
        case .body, .left, .right: [0.86, 0.7, 0.8, 0.55]
        case .caption: [0.8, 0.5]
        case .quote: [0.9, 0.96, 0.5]
        case .author: [0.26]
        case .leftTitle, .rightTitle: [0.42]
        default: [0.7]
        }
        let thick = style.size * 0.52, gap = max(style.size * 1.7, thick * 1.5)
        let tall = CGFloat(lines.count - 1) * gap + thick
        var y = SlideWords.top(style.anchor, tall, in: rect)
        let isList = SlideItem.marker(item.role) == .bullet
        for line in lines {
            let x = rect.minX + (isList ? style.size * 1.2 : 0), width = (rect.width - (isList ? style.size * 1.2 : 0)) * line
            let isStrong = [.title, .quote, .leftTitle, .rightTitle].contains(item.role)
            context.setFillColor(color(style.paint.value(palette)).copy(alpha: isStrong ? 0.92 : 0.38)!)
            context.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: thick), cornerWidth: thick / 2, cornerHeight: thick / 2, transform: nil))
            context.fillPath()
            if isList {
                context.setFillColor(color(palette.accent))
                context.fillEllipse(in: CGRect(x: rect.minX, y: y, width: thick, height: thick))
            }
            y += gap
        }
    }

    // MARK: Lines

    /// From where to where a line goes, before it's turned.
    static func ends(_ item: SlideItem, _ rect: CGRect) -> (CGPoint, CGPoint) {
        item.isRising ? (CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.minY)) : (CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY))
    }

    private func line(_ item: SlideItem, _ rect: CGRect, in context: CGContext) {
        let (start, end) = Self.ends(item, rect), width = max(0.5, item.strokeWidth == 0 ? 3 : item.strokeWidth)
        let paint = color((item.stroke ?? .theme(.ink)).value(palette))
        let reach = hypot(end.x - start.x, end.y - start.y), way = atan2(end.y - start.y, end.x - start.x)
        context.setStrokeColor(paint)
        context.setLineWidth(width)
        context.setLineCap(item.isDashed || item.hasHead ? .butt : .round)
        if item.isDashed { context.setLineDash(phase: 0, lengths: [width * 3, width * 2.4]) }
        let head = min(reach, width * 3.6 + 5)
        // The line stops inside the head, or its square end would peep out of the tip.
        let stop = item.hasHead ? CGPoint(x: end.x - cos(way) * head * 0.8, y: end.y - sin(way) * head * 0.8) : end
        context.move(to: start)
        context.addLine(to: stop)
        context.strokePath()
        context.setLineDash(phase: 0, lengths: [])
        guard item.hasHead else { return }
        let half = head * 0.46
        context.setFillColor(paint)
        context.move(to: end)
        context.addLine(to: CGPoint(x: end.x - cos(way) * head + sin(way) * half, y: end.y - sin(way) * head - cos(way) * half))
        context.addLine(to: CGPoint(x: end.x - cos(way) * head - sin(way) * half, y: end.y - sin(way) * head + cos(way) * half))
        context.closePath()
        context.fillPath()
    }

    // MARK: Photos

    private func photo(_ item: SlideItem, _ rect: CGRect, in context: CGContext, isTitled: Bool) {
        let path = Self.path(item, in: rect)
        guard let key = item.picture, let data = pictures[key], let image = SlidePhotos.image(key, data, longest: max(rect.width, rect.height) * density) else {
            if showsPlaces || isBare { place(rect, path, .image, String(localized: "Photo"), in: context) }
            return
        }
        let size = image.size, scale = item.fits ? min(rect.width / size.width, rect.height / size.height) : max(rect.width / size.width, rect.height / size.height)
        let drawn = CGRect(x: rect.midX - size.width * scale / 2, y: rect.midY - size.height * scale / 2, width: size.width * scale, height: size.height * scale)
        context.saveGState()
        // Seen whole, it's the photo that has the corners, not the box around it.
        context.addPath(item.fits ? Self.round(drawn, item.corner) : path)
        context.clip()
        push(context) { image.draw(in: drawn) }
        // White words over a photo that fills the slide rest on a shade, whatever the photo.
        if layout == .pictureFull, item.role == .picture, isTitled,
           let shade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [UIColor(white: 0, alpha: 0).cgColor, UIColor(white: 0, alpha: 0.3).cgColor, UIColor(white: 0, alpha: 0.7).cgColor] as CFArray, locations: [0, 0.5, 1]) {
            context.drawLinearGradient(shade, start: CGPoint(x: 0, y: rect.minY + rect.height * 0.5), end: CGPoint(x: 0, y: rect.maxY), options: [])
        }
        context.restoreGState()
        if let stroke = item.stroke, item.strokeWidth > 0 {
            var frame = item
            frame.fill = nil
            frame.stroke = stroke
            coat(frame, item.fits ? Self.round(drawn, item.corner) : path, in: context)
        }
    }

    /// Where something is still to come.
    private func place(_ rect: CGRect, _ path: CGPath, _ glyph: Glyph, _ name: String, in context: CGContext) {
        context.setFillColor(color(palette.surface))
        context.addPath(path)
        context.fillPath()
        let side = min(isBare ? 120 : 46, min(rect.width, rect.height) * 0.4)
        let words = isBare ? nil : NSAttributedString(string: name, attributes: [.font: SlideText.font(setup.theme.bodyFace, 17, bold: false, italic: false), .foregroundColor: UIColor(slide: palette.soft)])
        let tall = side + (words.map { $0.size().height + 8 } ?? 0)
        context.saveGState()
        context.translateBy(x: rect.midX - side / 2, y: rect.midY - tall / 2)
        context.scaleBy(x: side / 24, y: side / 24)
        context.setStrokeColor(color(palette.soft))
        context.setLineWidth(1.4)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.addPath(glyph.outline.cgPath)
        context.strokePath()
        context.restoreGState()
        if let words { push(context) { words.draw(at: CGPoint(x: rect.midX - words.size().width / 2, y: rect.midY - tall / 2 + side + 8)) } }
    }

    // MARK: Tables

    /// A table's rows and columns on a rectangle, for drawing it and for finding a cell under a finger.
    struct Grid {
        var columns: [CGFloat], rows: [CGFloat], scale: Double
        func cell(_ row: Int, _ column: Int, in rect: CGRect) -> CGRect {
            CGRect(x: rect.minX + columns[..<column].reduce(0, +), y: rect.minY + rows[..<row].reduce(0, +), width: columns[column], height: rows[row])
        }
    }

    static let pad = CGSize(width: 12, height: 9)

    /// A cell without its edges. Without a color behind, the table's first words start where the
    /// title does and its last ones end where the slide's do.
    static func inside(_ cell: CGRect, _ column: Int, of count: Int, isFlush: Bool) -> CGRect {
        cell.inset(by: UIEdgeInsets(top: pad.height, left: isFlush && column == 0 ? 0 : pad.width, bottom: pad.height, right: isFlush && column == count - 1 ? 0 : pad.width))
    }

    private func cellStyle(_ table: TableContent, _ style: SlideTextStyle, _ row: Int, _ column: Int, _ isNumeric: [Bool]) -> SlideTextStyle {
        var style = style
        let isHeader = table.hasHeaderRow && row == 0
        if isHeader || table.hasHeaderColumn && column == 0 { style.isBold = true }
        if isNumeric[column], style.align == .left { style.align = .right }
        style.after = 0
        return style
    }

    /// The columns of figures, which line up on the right.
    private static func numeric(_ table: TableContent) -> [Bool] {
        (0..<table.columnCount).map { column in
            let cells = (table.hasHeaderRow ? 1 : 0)..<table.rowCount
            let words = cells.map { table[$0, column].trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return column > 0 && !words.isEmpty && words.allSatisfy { word in
                word.contains(where: \.isNumber) && word.allSatisfy { $0.isNumber || $0.isWhitespace || ".,%€$£¥+-−–/:×x".contains($0) }
            }
        }
    }

    func grid(_ table: TableContent, _ style: SlideTextStyle, in size: CGSize) -> Grid {
        let numeric = Self.numeric(table), pad = Self.pad
        func measure(_ scale: Double) -> Grid {
            var style = style
            style.size *= scale
            // Each column as wide as it needs, and what's left shared out.
            let wants = (0..<table.columnCount).map { column in
                (0..<table.rowCount).map { row -> CGFloat in
                    let style = cellStyle(table, style, row, column, numeric)
                    return (table[row, column] as NSString).size(withAttributes: [.font: SlideText.font(style.face, style.size, bold: style.isBold, italic: style.isItalic)]).width + pad.width * 2 + 2
                }.max() ?? 40
            }
            let total = wants.reduce(0, +), count = CGFloat(max(1, wants.count))
            var columns: [CGFloat]
            if total <= size.width {
                let rest = (size.width - total) / count
                columns = wants.map { $0 + rest }
            } else {
                // No column so narrow that its words go down in single letters.
                let least = min(size.width / count, 70)
                let over = wants.map { max(0, $0 - least) }, sum = max(1, over.reduce(0, +))
                columns = over.map { least + $0 / sum * (size.width - least * count) }
            }
            columns = columns.map { $0 * size.width / max(1, columns.reduce(0, +)) }
            let rows = (0..<table.rowCount).map { row in
                (0..<table.columnCount).map { column -> CGFloat in
                    SlideWords.laid([SlideParagraph(table[row, column].isEmpty ? " " : table[row, column])], cellStyle(table, style, row, column, numeric), palette, in: CGSize(width: columns[column] - pad.width * 2, height: 9000), isLoose: true).height + pad.height * 2
                }.max() ?? 30
            }
            return Grid(columns: columns, rows: rows, scale: scale)
        }
        var scale = 1.0, grid = measure(1)
        while grid.rows.reduce(0, +) > size.height, scale > 0.5 {
            scale -= 0.08
            grid = measure(scale)
        }
        // A short table breathes a little more, but isn't stretched to the foot of its box.
        let tall = grid.rows.reduce(0, +), count = CGFloat(max(1, grid.rows.count))
        if tall < size.height {
            let extra = min((size.height - tall) / count, 14)
            grid.rows = grid.rows.map { $0 + extra }
        }
        return grid
    }

    private func table(_ item: SlideItem, _ rect: CGRect, in context: CGContext) {
        guard let table = item.table, isBare || !table.isEmpty else {
            if isBare { bones(rect, in: context) } else if showsPlaces { place(rect, Self.round(rect, 10), .table, String(localized: "Table"), in: context) }
            return
        }
        let style = style(item), grid = grid(table, style, in: rect.size), numeric = Self.numeric(table)
        let bottom = rect.minY + grid.rows.reduce(0, +)
        if let fill = item.fill {
            context.setFillColor(color(fill.value(palette)))
            context.addPath(Self.round(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: bottom - rect.minY), item.corner))
            context.fillPath()
        }
        var y = rect.minY
        for row in 0..<table.rowCount {
            for column in 0..<table.columnCount where !table[row, column].isEmpty {
                var style = cellStyle(table, style, row, column, numeric)
                style.size *= grid.scale
                if table.hasHeaderRow, row == 0, item.paint == nil { style.paint = .theme(.accent) }
                let cell = Self.inside(grid.cell(row, column, in: rect), column, of: table.columnCount, isFlush: item.fill == nil)
                push(context) { SlideWords.laid([SlideParagraph(table[row, column])], style, palette, in: cell.size, isLoose: true).draw(.middle, in: cell) }
            }
            y += grid.rows[row]
            // Lines only between rows: a firm one under the header, a hair under the rest.
            let isHeader = table.hasHeaderRow && row == 0
            guard row < table.rowCount - 1 || isHeader else { continue }
            context.setFillColor(color(isHeader ? palette.accent : SlideInk.mix(palette.background, palette.soft, 0.36)))
            context.fill(CGRect(x: rect.minX, y: y - (isHeader ? 1 : 0.4), width: rect.width, height: isHeader ? 2 : 0.8))
        }
    }

    /// A table without words, for the layouts.
    private func bones(_ rect: CGRect, in context: CGContext) {
        let rows = 5, columns = 3, tall = rect.height / CGFloat(rows), wide = rect.width / CGFloat(columns)
        for row in 0..<rows {
            for column in 0..<columns {
                context.setFillColor(color(row == 0 ? palette.accent : palette.ink).copy(alpha: row == 0 ? 0.9 : 0.32)!)
                context.addPath(CGPath(roundedRect: CGRect(x: rect.minX + wide * CGFloat(column), y: rect.minY + tall * (CGFloat(row) + 0.36), width: wide * (column == 0 ? 0.72 : 0.42), height: tall * 0.26), cornerWidth: 6, cornerHeight: 6, transform: nil))
                context.fillPath()
            }
            context.setFillColor(color(SlideInk.mix(palette.background, palette.soft, 0.4)))
            if row < rows - 1 { context.fill(CGRect(x: rect.minX, y: rect.minY + tall * CGFloat(row + 1), width: rect.width, height: 2.5)) }
        }
    }

    // MARK: Charts

    private func chart(_ item: SlideItem, _ rect: CGRect, in context: CGContext) {
        guard let chart = isBare ? SlideChart(kind: .columns, labels: ["1", "2", "3", "4", "5"], series: [.init(name: "", values: [3, 5, 4, 7, 9])], showsValues: false) : item.chart, !chart.isEmpty else {
            if showsPlaces { place(rect, Self.round(rect, 10), .barChart, String(localized: "Chart"), in: context) }
            return
        }
        push(context) { SlideChartPainter(chart: chart, style: style(item), palette: palette, isBare: isBare).paint(in: rect, context) }
    }

    // MARK: Helpers

    func color(_ value: UInt32) -> CGColor { UIColor(slide: value).cgColor }

    private func push(_ context: CGContext, _ draw: () -> Void) {
        UIGraphicsPushContext(context)
        draw()
        UIGraphicsPopContext()
    }
}

extension BoardRect {
    nonisolated var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    nonisolated init(slide rect: CGRect) { self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height) }
}

extension SlideInk {
    /// A color between two.
    nonisolated static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
        func part(_ shift: UInt32) -> UInt32 {
            let x = Double((a >> shift) & 0xFF), y = Double((b >> shift) & 0xFF)
            return UInt32((x + (y - x) * min(max(t, 0), 1)).rounded()) << shift
        }
        return part(16) | part(8) | part(0)
    }
}

// MARK: - Photos

/// The photos of the slides, decoded once at about the size they're seen.
nonisolated enum SlidePhotos {
    nonisolated(unsafe) private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 160_000_000
        return cache
    }()

    static func image(_ key: String, _ data: Data, longest: CGFloat) -> UIImage? {
        let most: CGFloat = longest <= 420 ? 420 : longest <= 1300 ? 1300 : 2800
        // Two files can have their photos under the same name: their size tells them apart.
        let name = "\(key) \(data.count) \(Int(most))" as NSString
        if let known = cache.object(forKey: name) { return known }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: most,
                  kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary) else { return nil }
        let made = UIImage(cgImage: image)
        cache.setObject(made, forKey: name, cost: image.bytesPerRow * image.height)
        return made
    }
}
#endif
