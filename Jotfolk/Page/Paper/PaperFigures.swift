#if os(iOS)
import JotfolkCore
import JotfolkDesign
import SwiftUI
import UIKit

/// Something in a document that isn't words, ready to draw: how tall each of its rows is, and what goes
/// in them. A row never goes over two sheets.
///
/// On a sheet it's worked out as on paper and only then made bigger or smaller, so that a table takes the
/// same rows whatever size it's seen at.
@MainActor
class PaperFigure {
    let heights: [CGFloat]
    /// How many rows are said again on each sheet the rest goes over to.
    let header: Int
    /// From its own measures to the galley's.
    fileprivate(set) var zoom: CGFloat

    init(heights: [CGFloat], header: Int = 0, zoom: CGFloat = 1) {
        self.heights = heights.map { $0 * zoom }
        self.header = header
        self.zoom = zoom
    }

    final func draw(_ row: Int, in rect: CGRect, _ context: CGContext) {
        guard zoom != 1 else { paint(row, in: rect, context); return }
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: zoom, y: zoom)
        paint(row, in: CGRect(x: 0, y: 0, width: rect.width / zoom, height: rect.height / zoom), context)
        context.restoreGState()
    }

    fileprivate func paint(_ row: Int, in rect: CGRect, _ context: CGContext) {}

    static func make(_ line: PaperLine, galley: PaperGalley) -> PaperFigure {
        let ink = galley.ink.onPaper
        switch line.object {
        case .table(let table): return PaperTableFigure(table, ink: ink, widths: galley.keptWidths(line.id))
        case .picture(let photo): return PaperPhotoFigure(photo, line.look, galley: galley, ink: ink)
        case .rule: return PaperRuleFigure(ink)
        case .contents: return PaperContentsFigure(galley, ink: ink)
        case .formula(let source): return PaperFormulaFigure(source, line.look, ink: ink)
        case .sheets(let stills): return PaperStillsFigure(stills, ink: ink)
        case nil: return PaperFigure(heights: [1])
        }
    }
}

// MARK: - Tables

/// A table as it's printed: fine lines, its header in bold on a soft tone, and each column as wide as
/// what's in it asks for.
final class PaperTableFigure: PaperFigure {
    let table: TableContent
    let widths: [CGFloat]
    let size: CGFloat
    let pad: CGSize
    /// The same, in its own measures.
    private let own: [CGFloat]
    private let ownPad: CGSize
    private let ink: PaperInk
    private let cells: [[NSAttributedString]]
    /// The cell being written in, which its own editor shows.
    var writing: (row: Int, column: Int)?

    init(_ table: TableContent, ink: PaperInk, widths kept: [CGFloat]? = nil) {
        self.table = table
        self.ink = ink
        let body = ink.style(.body)
        var size = ink.size(body.size * (ink.isPaper ? 0.92 : 0.86)), pad = CGSize(width: ink.space(body.size * 0.55), height: ink.space(body.size * 0.36))
        // What each column would take on one line, and what its longest word needs.
        func wanted(_ size: CGFloat) -> (whole: [CGFloat], word: [CGFloat]) {
            var whole = [CGFloat](repeating: 0, count: table.columnCount), word = whole
            for (row, values) in table.rows.enumerated() {
                for (column, text) in values.enumerated() where !text.isEmpty {
                    let font = Self.font(table, row, column, size, ink)
                    whole[column] = max(whole[column], ceil((text as NSString).size(withAttributes: [.font: font]).width) + pad.width * 2 + 1)
                    for piece in text.split(whereSeparator: \.isWhitespace) { word[column] = max(word[column], ceil((String(piece) as NSString).size(withAttributes: [.font: font]).width) + pad.width * 2 + 1) }
                }
            }
            return (whole, word)
        }
        var needs = wanted(size)
        // Too many columns for the paper: everything in it a little smaller.
        let tightest = needs.word.reduce(0, +)
        if tightest > ink.width {
            let shrink = max(0.62, ink.width / tightest)
            size *= shrink
            pad = CGSize(width: pad.width * shrink, height: pad.height * shrink)
            needs = wanted(size)
        }
        let own = kept?.count == table.columnCount ? kept!.map { $0 / ink.zoom } : Self.share(needs.whole, needs.word, ink.width)
        self.size = size * ink.zoom
        self.pad = CGSize(width: pad.width * ink.zoom, height: pad.height * ink.zoom)
        widths = own.map { $0 * ink.zoom }
        self.own = own
        ownPad = pad
        cells = table.rows.enumerated().map { row, values in values.enumerated().map { column, text in Self.words(text, table, row, column, size, ink) } }
        let least = Self.font(table, table.hasHeaderRow ? 1 : 0, 1, size, ink).lineHeight
        let heights = cells.map { row in
            zip(row, own).reduce(least) { max($0, Self.height($1.0, $1.1 - pad.width * 2)) } + pad.height * 2
        }
        super.init(heights: heights, header: table.hasHeaderRow && heights.count > 1 ? 1 : 0, zoom: ink.zoom)
    }

    /// Shares the paper's width among the columns: each its longest word at least, and the rest by what's
    /// written in them, so a column of numbers doesn't take what one of words needs.
    private static func share(_ whole: [CGFloat], _ word: [CGFloat], _ width: CGFloat) -> [CGFloat] {
        guard !whole.isEmpty else { return [] }
        let even = width / CGFloat(whole.count)
        let least = word.map { max($0, min(even * 0.5, even)) }, floor = least.reduce(0, +)
        guard floor < width else { return least.map { $0 * width / floor } }
        let wants = zip(whole, least).map { max(min($0, width * 0.6) - $1, 0) + even * 0.35 }, total = wants.reduce(0, +)
        return zip(least, wants).map { $0 + (width - floor) * $1 / total }
    }

    static func isHeader(_ table: TableContent, _ row: Int, _ column: Int) -> Bool { (table.hasHeaderRow && row == 0) || (table.hasHeaderColumn && column == 0) }

    static func font(_ table: TableContent, _ row: Int, _ column: Int, _ size: CGFloat, _ ink: PaperInk) -> UIFont {
        ink.font(ink.style(.body).face, size, bold: isHeader(table, row, column))
    }

    static func attributes(_ table: TableContent, _ row: Int, _ column: Int, _ size: CGFloat, _ ink: PaperInk) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakStrategy = []
        paragraph.lineHeightMultiple = 1.08
        return [.font: font(table, row, column, size, ink), .foregroundColor: ink.color(ink.style(.body).color), .paragraphStyle: paragraph]
    }

    private static func words(_ text: String, _ table: TableContent, _ row: Int, _ column: Int, _ size: CGFloat, _ ink: PaperInk) -> NSAttributedString {
        NSAttributedString(string: text, attributes: attributes(table, row, column, size, ink))
    }

    private static func height(_ text: NSAttributedString, _ width: CGFloat) -> CGFloat {
        guard text.length > 0 else { return 0 }
        return ceil(text.boundingRect(with: CGSize(width: max(width, 8), height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
    }

    /// Where a cell is in its row, words and edges.
    func frame(column: Int, in rect: CGRect) -> CGRect {
        CGRect(x: rect.minX + widths.prefix(column).reduce(0, +), y: rect.minY, width: widths[column], height: rect.height)
    }

    override func paint(_ row: Int, in rect: CGRect, _ context: CGContext) {
        let line = max(0.5, ink.space(0.5))
        var x = rect.minX
        for column in own.indices {
            let cell = CGRect(x: x, y: rect.minY, width: own[column], height: rect.height)
            x += own[column]
            if Self.isHeader(table, row, column) {
                context.setFillColor(ink.panel.cgColor)
                context.fill(cell)
            }
            guard writing == nil || writing! != (row, column) else { continue }
            cells[row][column].draw(with: cell.insetBy(dx: ownPad.width, dy: ownPad.height), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }
        context.setStrokeColor(ink.hairline.cgColor)
        context.setLineWidth(line)
        context.stroke(rect)
        x = rect.minX
        for width in own.dropLast() {
            x += width
            context.move(to: CGPoint(x: x, y: rect.minY))
            context.addLine(to: CGPoint(x: x, y: rect.maxY))
        }
        context.strokePath()
    }
}

/// A spreadsheet's sheets, still, one under the other.
final class PaperStillsFigure: PaperFigure {
    private enum Row { case name(NSAttributedString), cells(PaperTableFigure, Int) }
    private let rows: [Row]

    init(_ stills: [PaperStill], ink: PaperInk) {
        var rows: [Row] = [], heights: [CGFloat] = []
        for still in stills {
            if let name = still.name {
                let words = NSAttributedString(string: name, attributes: ink.attributes(.words(.paragraph, name)))
                rows.append(.name(words))
                heights.append(ceil(words.size().height) + ink.space(ink.bodySize * 0.6))
            }
            let table = PaperTableFigure(still.table, ink: ink)
            for row in table.heights.indices { rows.append(.cells(table, row)); heights.append(table.heights[row] / ink.zoom) }
        }
        if rows.isEmpty {
            let words = NSAttributedString(string: String(localized: "Spreadsheet"), attributes: [.font: ink.font(ink.style(.body).face, ink.size(ink.bodySize)), .foregroundColor: ink.quiet])
            rows = [.name(words)]
            heights = [ceil(words.size().height)]
        }
        self.rows = rows
        super.init(heights: heights, header: stills.count == 1 && stills[0].name == nil && stills[0].table.hasHeaderRow && heights.count > 1 ? 1 : 0, zoom: ink.zoom)
    }

    override func paint(_ row: Int, in rect: CGRect, _ context: CGContext) {
        switch rows[row] {
        case .name(let words): words.draw(at: rect.origin)
        case .cells(let table, let row): table.paint(row, in: rect, context)
        }
    }
}

// MARK: - Pictures

final class PaperPhotoFigure: PaperFigure {
    private let photo: PaperPhoto
    private let align: PaperAlign
    private let size: CGSize
    private unowned let galley: PaperGalley

    init(_ photo: PaperPhoto, _ look: ParagraphLook, galley: PaperGalley, ink: PaperInk) {
        self.photo = photo
        self.galley = galley
        align = look.align ?? .center
        // Its own size on paper up to all the width, or the part of it that was asked for.
        let own = min(photo.width, ink.width)
        var width = look.width.map { min(max($0, 0.05), 1) * ink.width } ?? own
        var height = width * photo.height / max(photo.width, 1)
        let most = ink.isPaper ? ink.setup.room.height - 2 : 900
        if height > most { width *= most / height; height = most }
        size = CGSize(width: max(width, 4), height: max(height, 4))
        super.init(heights: [size.height], zoom: ink.zoom)
    }

    /// Where the picture is in the room its line has.
    func frame(in rect: CGRect) -> CGRect { place(CGSize(width: size.width * zoom, height: size.height * zoom), in: rect) }

    private func place(_ size: CGSize, in rect: CGRect) -> CGRect {
        let x = switch align {
        case .left: rect.minX
        case .right: rect.maxX - size.width
        default: rect.midX - size.width / 2
        }
        return CGRect(origin: CGPoint(x: x, y: rect.minY), size: size)
    }

    override func paint(_ row: Int, in rect: CGRect, _ context: CGContext) {
        let frame = place(size, in: rect), pixels = max(size.width, size.height) * zoom * 3
        guard let image = galley.pictures.image(photo.key, pixels: pixels, waits: galley.isPrinting) else {
            context.setFillColor(galley.ink.panel.cgColor)
            context.fill(frame)
            return
        }
        image.draw(in: frame)
    }
}

final class PaperRuleFigure: PaperFigure {
    private let ink: PaperInk

    init(_ ink: PaperInk) {
        self.ink = ink
        super.init(heights: [ink.space(ink.bodySize)], zoom: ink.zoom)
    }

    override func paint(_ row: Int, in rect: CGRect, _ context: CGContext) {
        context.setFillColor((ink.isPaper ? PaperInk.plain(0xB9BDC5) : UIColor(Theme.line)).cgColor)
        let line = max(0.7, ink.space(0.75))
        context.fill(CGRect(x: rect.minX, y: rect.midY - line / 2, width: rect.width, height: line))
    }
}

/// A formula on its own line, as big as the words around it ask for.
final class PaperFormulaFigure: PaperFigure {
    private let content: AnyView?
    private let size: CGSize
    private let align: PaperAlign
    private let hint: NSAttributedString?

    init(_ source: String, _ look: ParagraphLook, ink: PaperInk) {
        align = look.align ?? .center
        if source.trimmingCharacters(in: .whitespaces).isEmpty {
            content = nil
            let words = NSAttributedString(string: String(localized: "Tap to write a formula"), attributes: [.font: ink.font(ink.style(.body).face, ink.size(ink.bodySize)), .foregroundColor: ink.quiet])
            hint = words
            size = words.size()
        } else {
            let color = ink.color(ink.style(.body).color)
            let view = MathView(source, size: ink.size(ink.bodySize) * 1.25, color: Color(uiColor: color))
            content = AnyView(view)
            hint = nil
            size = ImageRenderer(content: view).uiImage?.size ?? CGSize(width: 40, height: 20)
        }
        super.init(heights: [ceil(size.height) + ink.space(ink.bodySize * 0.3)], zoom: ink.zoom)
    }

    override func paint(_ row: Int, in rect: CGRect, _ context: CGContext) {
        let shrink = min(1, rect.width / max(size.width, 1)), width = size.width * shrink
        let x = align == .left ? rect.minX : align == .right ? rect.maxX - width : rect.midX - width / 2
        if let hint { hint.draw(at: CGPoint(x: x, y: rect.midY - size.height / 2)); return }
        guard let content else { return }
        // As lines and letters, not as a picture of them: it's as sharp printed as on screen.
        let renderer = ImageRenderer(content: content.environment(\.colorScheme, UITraitCollection.current.userInterfaceStyle == .dark ? .dark : .light))
        renderer.render { size, draw in
            context.saveGState()
            context.translateBy(x: x, y: rect.midY + size.height * shrink / 2)
            context.scaleBy(x: shrink, y: -shrink)
            draw(context)
            context.restoreGState()
        }
    }
}

// MARK: - The contents

/// The document's headings with the page each is on, as a book's first page has them.
final class PaperContentsFigure: PaperFigure {
    private unowned let galley: PaperGalley
    private let ink: PaperInk
    private let headings: [PaperHeading]
    private let hint: NSAttributedString?

    init(_ galley: PaperGalley, ink: PaperInk) {
        self.galley = galley
        self.ink = ink
        headings = galley.headings
        let height = ink.size(ink.bodySize) * 1.75
        if headings.isEmpty {
            hint = NSAttributedString(string: String(localized: "The headings you write will be listed here"), attributes: [.font: ink.font(ink.style(.body).face, ink.size(ink.bodySize)), .foregroundColor: ink.quiet])
            super.init(heights: [height], zoom: ink.zoom)
        } else {
            hint = nil
            super.init(heights: headings.map { $0.level == 1 ? height * 1.08 : height }, zoom: ink.zoom)
        }
    }

    func heading(_ row: Int) -> PaperHeading? { row < headings.count ? headings[row] : nil }

    override func paint(_ row: Int, in rect: CGRect, _ context: CGContext) {
        let face = ink.style(.body).face, size = ink.size(ink.bodySize), color = ink.color(ink.style(.body).color)
        if let hint { hint.draw(at: CGPoint(x: rect.minX, y: rect.midY - hint.size().height / 2)); return }
        let heading = headings[row], font = ink.font(face, size, bold: heading.level == 1), inset = ink.step * CGFloat(heading.level - 1)
        let ending = NSMutableParagraphStyle()
        ending.lineBreakMode = .byTruncatingTail
        let words = NSAttributedString(string: heading.text.replacingOccurrences(of: "\n", with: " "), attributes: [.font: font, .foregroundColor: color, .paragraphStyle: ending])
        let number: NSAttributedString? = galley.headingPage(heading.id).map { NSAttributedString(string: String($0 + 1), attributes: [.font: ink.font(face, size), .foregroundColor: ink.quiet]) }
        let top = rect.midY - font.lineHeight / 2, end = rect.maxX - (number.map { ceil($0.size().width) } ?? 0), gap = size * 0.5
        let room = max(end - rect.minX - inset - gap * 2, 10), width = min(ceil(words.size().width), room)
        words.draw(with: CGRect(x: rect.minX + inset, y: top, width: width + 0.5, height: font.lineHeight), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        guard let number else { return }
        number.draw(at: CGPoint(x: end, y: top))
        let from = rect.minX + inset + width + gap, to = end - gap
        guard to > from + size else { return }
        // A row of dots leads the eye from the words to the number.
        let dot = max(0.9, size * 0.085), stride = size * 0.38, base = top + font.ascender - dot
        context.setFillColor(ink.quiet.withAlphaComponent(0.6).cgColor)
        // From the number backwards, so the dots of every row stand in line.
        var x = rect.maxX - gap * 3
        while x > to { x -= stride }
        while x > from { context.fillEllipse(in: CGRect(x: x, y: base, width: dot, height: dot)); x -= stride }
    }
}
#endif
