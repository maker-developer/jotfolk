#if os(iOS)
import JotfolkCore
import JotfolkData
import JotfolkDesign
import PencilKit
import SwiftUI
import UIKit

// How everything on a drawing's board is painted: cut paper and gouache, like the app's faces.
// The same code draws the board on screen, its picture in Projects and the file it's shared as.

extension BoardPoint {
    var cg: CGPoint { CGPoint(x: x, y: y) }
    init(_ point: CGPoint) { self.init(Double(point.x), Double(point.y)) }
}

extension BoardRect {
    var cg: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    init(_ rect: CGRect) { self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height) }
}

extension BoardPaint {
    /// The coat on a note.
    var coat: UIColor {
        switch self {
        case .ink: Self.pair(0x3B3F4A, 0xD9D6CC)
        case .honey: Self.pair(0xFADB7E, 0x8D6C1F)
        case .coral: Self.pair(0xF8B8A2, 0x934E38)
        case .rose: Self.pair(0xF6BACE, 0x8E4860)
        case .violet: Self.pair(0xD0C3F5, 0x5B4BA0)
        case .sky: Self.pair(0xB8D3F7, 0x375A93)
        case .teal: Self.pair(0xADDFE0, 0x216A6E)
        case .sage: Self.pair(0xBADFBC, 0x336F4C)
        case .paper: Self.pair(0xFFFFFF, 0x2C2D31)
        }
    }

    /// The second coat, showing under the lower edge.
    var under: UIColor {
        switch self {
        case .ink: Self.pair(0x23262E, 0xAAA698)
        case .honey: Self.pair(0xE8BC4B, 0x6B5013)
        case .coral: Self.pair(0xE98F72, 0x713823)
        case .rose: Self.pair(0xE58FAB, 0x6C3347)
        case .violet: Self.pair(0xAC99E6, 0x44377E)
        case .sky: Self.pair(0x8FB4E8, 0x274271)
        case .teal: Self.pair(0x7DC4C6, 0x154E51)
        case .sage: Self.pair(0x8FC494, 0x225237)
        case .paper: Self.pair(0xDDDCD7, 0x1B1C1F)
        }
    }

    /// Its full color: lines, arrows and edges.
    var strong: UIColor {
        switch self {
        case .ink: Self.pair(0x2A2D36, 0xE8E5DC)
        case .honey: Self.pair(0xCF8E22, 0xE3AC4C)
        case .coral: Self.pair(0xDC5F40, 0xEB8264)
        case .rose: Self.pair(0xDB6389, 0xEA8BAA)
        case .violet: Self.pair(0x7C64CC, 0xA493EA)
        case .sky: Self.pair(0x4A7BD4, 0x7AA4EE)
        case .teal: Self.pair(0x25959A, 0x4FBCC0)
        case .sage: Self.pair(0x3B9767, 0x62BE8D)
        case .paper: Self.pair(0xB9B7B0, 0x77797F)
        }
    }

    /// Words on its coat.
    var words: UIColor {
        self == .ink ? Self.pair(0xFFF8EA, 0x23252B) : Self.pair(0x24252C, 0xFBF6EA)
    }

    static func pair(_ light: UInt32, _ dark: UInt32) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? hex(dark) : hex(light) }
    }

    static func hex(_ value: UInt32) -> UIColor {
        UIColor(red: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}

extension BoardTone {
    /// Fixed papers keep their look in both modes; `auto` follows the device.
    var style: UIUserInterfaceStyle {
        switch self {
        case .auto: .unspecified
        case .night: .dark
        default: .light
        }
    }

    var paper: UIColor {
        switch self {
        case .auto: BoardPaint.pair(0xFBFAF7, 0x17181A)
        case .white: .white
        case .cream: BoardPaint.hex(0xFAF1DC)
        case .kraft: BoardPaint.hex(0xDDC3A0)
        case .night: BoardPaint.hex(0x1D2433)
        }
    }

    var rule: UIColor {
        switch self {
        case .auto: BoardPaint.pair(0xD4D3CE, 0x3A3C41)
        case .white: BoardPaint.hex(0xD5D8DE)
        case .cream: BoardPaint.hex(0xDCCDA9)
        case .kraft: BoardPaint.hex(0xBC9D74)
        case .night: BoardPaint.hex(0x3D4760)
        }
    }

    var name: LocalizedStringKey {
        switch self {
        case .auto: "Automatic"
        case .white: "White"
        case .cream: "Cream"
        case .kraft: "Kraft"
        case .night: "Night"
        }
    }
}

/// What a card says about the page it stands for.
struct BoardCard {
    var title: String
    var line: String
    var face: UIImage?
}

/// Where the painter gets what isn't in the item itself.
struct BoardSources {
    var picture: (String) -> UIImage? = { _ in nil }
    var card: (UUID) -> BoardCard? = { _ in nil }
}

enum BoardPainter {
    /// How far an item paints outside its frame (edges, the section's title, tape).
    static func bleed(_ kind: BoardKind) -> UIEdgeInsets {
        switch kind {
        case .section: UIEdgeInsets(top: 38, left: 4, bottom: 4, right: 4)
        case .picture: UIEdgeInsets(top: 14, left: 5, bottom: 7, right: 5)
        default: UIEdgeInsets(top: 4, left: 4, bottom: 7, right: 4)
        }
    }

    /// Paints an item with its frame's corner at the origin, upright.
    static func paint(_ item: BoardItem, in context: CGContext, sources: BoardSources, writes: Bool = true) {
        let size = CGSize(width: item.frame.width, height: item.frame.height)
        let rect = CGRect(origin: .zero, size: size)
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        switch item.kind {
        case .note:
            let sheet = cutPaper(rect, seed: item.id)
            coat(sheet, rect, item.paint, in: context, seed: item.id)
            if writes { write(item, in: context) }
        case .shape:
            let outline = path(item.shape, in: rect.insetBy(dx: 1.5, dy: 1.5))
            if item.paint == .paper {
                context.addPath(outline)
                context.setFillColor(item.paint.coat.cgColor)
                context.fillPath()
                context.addPath(outline)
                context.setStrokeColor(item.paint.strong.cgColor)
                context.setLineWidth(1.8)
                context.setLineJoin(.round)
                context.strokePath()
            } else {
                coat(outline, rect, item.paint, in: context, seed: item.id)
            }
            if writes { write(item, in: context) }
        case .text:
            if writes { write(item, in: context) }
        case .section:
            section(item, rect, in: context, writes: writes)
        case .picture:
            photo(item, rect, in: context, image: item.picture.flatMap(sources.picture))
        case .card:
            card(item, rect, in: context, card: item.page.flatMap(sources.card))
        case .arrow:
            break
        }
    }

    // MARK: Gouache

    /// A flat coat with a darker one showing under its lower edge, and a dry brush across it.
    private static func coat(_ shape: CGPath, _ rect: CGRect, _ paint: BoardPaint, in context: CGContext, seed: UUID) {
        context.saveGState()
        context.addPath(shape)
        context.setFillColor(paint.under.cgColor)
        context.fillPath()
        context.addPath(shape)
        context.clip()
        context.translateBy(x: -0.6, y: -3)
        context.addPath(shape)
        context.setFillColor(paint.coat.cgColor)
        context.fillPath()
        context.addPath(shape)
        context.clip()
        var dice = Dice(seed)
        context.setLineCap(.round)
        // On a dark coat the same light would cut through the words.
        let light = UITraitCollection.current.userInterfaceStyle == .dark ? 0.35 : 1.0
        for index in 0..<(paint == .paper || rect.height < 40 ? 0 : 5) {
            let y = rect.minY + rect.height * dice.roll(0.06, 0.94)
            let x = rect.minX + rect.width * dice.roll(-0.05, 0.5)
            let length = rect.width * dice.roll(0.25, 0.6)
            context.setStrokeColor(UIColor.white.withAlphaComponent((index.isMultiple(of: 2) ? 0.16 : 0.1) * light).cgColor)
            context.setLineWidth(dice.roll(1, 4))
            context.move(to: CGPoint(x: x, y: y))
            context.addCurve(to: CGPoint(x: x + length, y: y + dice.roll(-5, 5)),
                             control1: CGPoint(x: x + length * 0.3, y: y + dice.roll(-4, 4)), control2: CGPoint(x: x + length * 0.7, y: y + dice.roll(-4, 4)))
            context.strokePath()
        }
        context.restoreGState()
    }

    /// A sheet cut by hand: its sides bow a little, each its own way.
    static func cutPaper(_ rect: CGRect, seed: UUID) -> CGPath {
        var dice = Dice(seed)
        let r = min(9, min(rect.width, rect.height) * 0.12)
        func bow() -> CGFloat { dice.roll(-1.4, 1.4) }
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.minY), control: CGPoint(x: rect.midX, y: rect.minY + bow()))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - r), control: CGPoint(x: rect.maxX + bow(), y: rect.midY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.maxY), control: CGPoint(x: rect.midX, y: rect.maxY + bow()))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY + r), control: CGPoint(x: rect.minX + bow(), y: rect.midY))
        path.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.closeSubpath()
        return path
    }

    static func path(_ shape: BoardShape, in rect: CGRect) -> CGPath {
        func rounded(_ points: [CGPoint], _ radius: CGFloat) -> CGPath {
            let path = CGMutablePath()
            let last = points[points.count - 1]
            path.move(to: CGPoint(x: (last.x + points[0].x) / 2, y: (last.y + points[0].y) / 2))
            for (index, point) in points.enumerated() {
                path.addArc(tangent1End: point, tangent2End: points[(index + 1) % points.count], radius: radius)
            }
            path.closeSubpath()
            return path
        }
        let small = min(rect.width, rect.height)
        switch shape {
        case .rectangle: return CGPath(roundedRect: rect, cornerWidth: min(14, small / 2), cornerHeight: min(14, small / 2), transform: nil)
        case .pill: return CGPath(roundedRect: rect, cornerWidth: small / 2, cornerHeight: small / 2, transform: nil)
        case .ellipse: return CGPath(ellipseIn: rect, transform: nil)
        case .diamond:
            return rounded([CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.midY), CGPoint(x: rect.midX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.midY)], small * 0.07)
        case .triangle:
            return rounded([CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)], small * 0.06)
        case .star:
            return rounded((0..<10).map { index in
                let angle = Double(index) * .pi / 5 - .pi / 2, reach = index.isMultiple(of: 2) ? 0.5 : 0.24
                return CGPoint(x: rect.midX + cos(angle) * rect.width * reach, y: rect.midY + sin(angle) * rect.height * reach)
            }, small * 0.025)
        }
    }

    // MARK: Words

    /// Where the words of an item go, inside its own frame.
    static func room(_ item: BoardItem) -> CGRect {
        let rect = CGRect(x: 0, y: 0, width: item.frame.width, height: item.frame.height)
        switch item.kind {
        case .note: return rect.insetBy(dx: 14, dy: 12)
        case .text: return rect
        case .section: return CGRect(x: 12, y: -31, width: max(20, rect.width - 24), height: 24)
        case .shape:
            switch item.shape {
            case .diamond: return rect.insetBy(dx: rect.width * 0.23, dy: rect.height * 0.23)
            case .triangle: return CGRect(x: rect.width * 0.24, y: rect.height * 0.42, width: rect.width * 0.52, height: rect.height * 0.5)
            case .star: return rect.insetBy(dx: rect.width * 0.28, dy: rect.height * 0.32)
            case .ellipse: return rect.insetBy(dx: rect.width * 0.14, dy: rect.height * 0.14)
            case .rectangle, .pill: return rect.insetBy(dx: 12, dy: 8)
            }
        default: return rect.insetBy(dx: 12, dy: 10)
        }
    }

    static func isCentered(_ item: BoardItem) -> Bool { item.kind == .shape || item.kind == .note }

    static func font(_ item: BoardItem, text: String) -> UIFont {
        switch item.kind {
        case .section: return rounded(15, .bold)
        case .text:
            let size = item.fontSize == 0 ? 22 : item.fontSize
            return .systemFont(ofSize: size, weight: size >= 28 ? .bold : .medium)
        case .note, .shape:
            // As big as fits, up to its own size: short notes shout, long ones settle.
            let room = room(item).size
            let top = item.fontSize == 0 ? min(26, max(13, item.frame.height * 0.16)) : item.fontSize
            var size = top
            while size > 9 {
                let font = rounded(size, .semibold)
                let box = (text as NSString).boundingRect(with: CGSize(width: room.width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font], context: nil)
                let longest = text.split(whereSeparator: \.isWhitespace).max { $0.count < $1.count }.map { (String($0) as NSString).size(withAttributes: [.font: font]).width } ?? 0
                if box.height <= room.height, longest <= room.width { break }
                size -= 1
            }
            return rounded(size, .semibold)
        default: return .systemFont(ofSize: 14)
        }
    }

    static func rounded(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        let font = UIFont.systemFont(ofSize: size, weight: weight)
        return font.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? font
    }

    static func color(_ item: BoardItem) -> UIColor {
        switch item.kind {
        case .text: item.paint == .paper ? BoardPaint.ink.strong : item.paint.strong
        case .section: BoardPaint.paper.words
        default: item.paint.words
        }
    }

    private static func write(_ item: BoardItem, in context: CGContext) {
        guard !item.text.isEmpty else { return }
        let style = NSMutableParagraphStyle()
        style.alignment = isCentered(item) ? .center : .natural
        style.lineBreakMode = .byWordWrapping
        let words = NSAttributedString(string: item.text, attributes: [.font: font(item, text: item.text), .foregroundColor: color(item), .paragraphStyle: style])
        var room = room(item)
        if isCentered(item) {
            let height = min(room.height, ceil(words.boundingRect(with: CGSize(width: room.width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height))
            room = CGRect(x: room.minX, y: room.midY - height / 2, width: room.width, height: height)
        }
        words.draw(with: room, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine], context: nil)
    }

    /// The height a text needs at its width.
    static func height(ofText item: BoardItem) -> Double {
        let text = item.text.isEmpty ? " " : item.text
        let box = (text as NSString).boundingRect(with: CGSize(width: item.frame.width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font(item, text: text)], context: nil)
        return Double(ceil(box.height)) + 2
    }

    // MARK: The rest

    private static func section(_ item: BoardItem, _ rect: CGRect, in context: CGContext, writes: Bool) {
        let shape = CGPath(roundedRect: rect, cornerWidth: 20, cornerHeight: 20, transform: nil)
        context.addPath(shape)
        context.setFillColor(item.paint.coat.withAlphaComponent(item.paint == .paper ? 0.55 : 0.2).cgColor)
        context.fillPath()
        context.addPath(shape)
        context.setStrokeColor(item.paint.strong.withAlphaComponent(0.55).cgColor)
        context.setLineWidth(1.6)
        context.strokePath()
        guard writes, !item.text.isEmpty else { return }
        // Its title on a strip of paint.
        let font = font(item, text: item.text)
        let width = min(rect.width - 8, ceil((item.text as NSString).size(withAttributes: [.font: font]).width) + 24)
        let tab = CGRect(x: 0, y: -34, width: width, height: 27)
        coat(CGPath(roundedRect: tab, cornerWidth: 10, cornerHeight: 10, transform: nil), tab, item.paint, in: context, seed: item.id)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        (item.text as NSString).draw(in: CGRect(x: 12, y: -31, width: width - 22, height: 21), withAttributes: [.font: font, .foregroundColor: item.paint.words, .paragraphStyle: style])
    }

    private static func photo(_ item: BoardItem, _ rect: CGRect, in context: CGContext, image: UIImage?) {
        // A print: a white edge, and a strip of tape holding it.
        let sheet = cutPaper(rect, seed: item.id)
        context.addPath(sheet)
        context.setFillColor(BoardPaint.pair(0xFFFFFF, 0xEDEAE2).cgColor)
        context.fillPath()
        let edge = BoardItem.photoEdge
        let inside = CGRect(x: edge, y: edge, width: rect.width - edge * 2, height: max(0, rect.height - edge - item.photoFoot))
        if !item.text.isEmpty {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            style.lineBreakMode = .byTruncatingTail
            (item.text as NSString).draw(in: CGRect(x: 10, y: inside.maxY + 4, width: rect.width - 20, height: 20), withAttributes: [
                .font: rounded(14, .semibold), .foregroundColor: UIColor(white: 0.2, alpha: 1), .paragraphStyle: style,
            ])
        }
        context.saveGState()
        context.addPath(CGPath(roundedRect: inside, cornerWidth: 4, cornerHeight: 4, transform: nil))
        context.clip()
        if let image {
            let scale = max(inside.width / max(1, image.size.width), inside.height / max(1, image.size.height))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(x: inside.midX - size.width / 2, y: inside.midY - size.height / 2, width: size.width, height: size.height))
        } else {
            context.setFillColor(BoardPaint.sky.coat.withAlphaComponent(0.4).cgColor)
            context.fill(inside)
        }
        context.restoreGState()
        context.saveGState()
        context.translateBy(x: rect.midX, y: 0)
        context.rotate(by: -0.05)
        let tape = CGRect(x: -min(34, rect.width * 0.2), y: -10, width: min(68, rect.width * 0.4), height: 20)
        context.addPath(cutPaper(tape, seed: item.id))
        context.setFillColor(item.paint.coat.withAlphaComponent(0.78).cgColor)
        context.fillPath()
        context.restoreGState()
    }

    private static func card(_ item: BoardItem, _ rect: CGRect, in context: CGContext, card: BoardCard?) {
        let sheet = CGPath(roundedRect: rect, cornerWidth: 18, cornerHeight: 18, transform: nil)
        coat(sheet, rect, .paper, in: context, seed: item.id)
        context.addPath(sheet)
        context.setStrokeColor(BoardPaint.paper.strong.withAlphaComponent(0.4).cgColor)
        context.setLineWidth(1)
        context.strokePath()
        let face = CGRect(x: 14, y: rect.midY - 21, width: 42, height: 42)
        card?.face?.draw(in: face)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let words = BoardPaint.paper.words
        let x: CGFloat = 68, width = rect.width - x - 14
        let line = card?.line ?? ""
        let title = card?.title ?? String(localized: "This page is no longer here")
        (title as NSString).draw(in: CGRect(x: x, y: line.isEmpty ? rect.midY - 11 : rect.midY - 21, width: width, height: 22), withAttributes: [
            .font: UIFont.systemFont(ofSize: 16, weight: .semibold), .foregroundColor: words.withAlphaComponent(card == nil ? 0.5 : 1), .paragraphStyle: style,
        ])
        guard !line.isEmpty else { return }
        (line as NSString).draw(in: CGRect(x: x, y: rect.midY + 2, width: width, height: 18), withAttributes: [
            .font: UIFont.systemFont(ofSize: 13), .foregroundColor: words.withAlphaComponent(0.6), .paragraphStyle: style,
        ])
    }

    // MARK: Arrows

    static let arrowWidth: CGFloat = 3

    static func shaft(_ curve: BoardCurve) -> CGPath {
        let path = CGMutablePath()
        path.move(to: curve.start.cg)
        path.addCurve(to: curve.end.cg, control1: curve.control1.cg, control2: curve.control2.cg)
        return path
    }

    /// Its point: two strokes of the same brush.
    static func head(_ curve: BoardCurve) -> CGPath {
        let back = curve.arrival + .pi, size = 15.0
        let path = CGMutablePath()
        path.move(to: CGPoint(x: curve.end.x + cos(back + 0.52) * size, y: curve.end.y + sin(back + 0.52) * size))
        path.addLine(to: curve.end.cg)
        path.addLine(to: CGPoint(x: curve.end.x + cos(back - 0.52) * size, y: curve.end.y + sin(back - 0.52) * size))
        return path
    }

    static let labelFont = rounded(14, .semibold)

    static func labelFrame(_ item: BoardItem, _ curve: BoardCurve) -> CGRect {
        let size = (item.text as NSString).size(withAttributes: [.font: labelFont]), middle = curve.point(at: 0.5)
        return CGRect(x: middle.x - size.width / 2 - 9, y: middle.y - 13, width: ceil(size.width) + 18, height: 26)
    }

    static func paintLabel(_ item: BoardItem, in rect: CGRect, context: CGContext) {
        UIGraphicsPushContext(context)
        coat(CGPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 12, cornerHeight: 12, transform: nil), rect, item.paint == .ink ? .paper : item.paint, in: context, seed: item.id)
        (item.text as NSString).draw(at: CGPoint(x: rect.minX + 9, y: rect.minY + 3.5), withAttributes: [.font: labelFont, .foregroundColor: (item.paint == .ink ? BoardPaint.paper : item.paint).words])
        UIGraphicsPopContext()
    }

    static func paintArrow(_ item: BoardItem, _ curve: BoardCurve, in context: CGContext) {
        context.saveGState()
        context.setStrokeColor(item.paint.strong.cgColor)
        context.setLineWidth(arrowWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        if item.isDashed { context.setLineDash(phase: 0, lengths: [1, 9]) }
        context.addPath(shaft(curve))
        context.strokePath()
        context.setLineDash(phase: 0, lengths: [])
        if item.hasHead { context.addPath(head(curve)); context.strokePath() }
        context.restoreGState()
        if !item.text.isEmpty { paintLabel(item, in: labelFrame(item, curve), context: context) }
    }

    // MARK: Everything

    /// Every item, in board points.
    static func paint(_ board: Board, in context: CGContext, sources: BoardSources) {
        for item in board.layered {
            if item.kind == .arrow {
                paintArrow(item, board.curve(of: item), in: context)
                continue
            }
            context.saveGState()
            let center = item.frame.center
            context.translateBy(x: center.x, y: center.y)
            context.rotate(by: item.angle)
            context.translateBy(x: -item.frame.width / 2, y: -item.frame.height / 2)
            if item.kind == .note || item.kind == .picture {
                context.setShadow(offset: CGSize(width: 0, height: 4), blur: 10, color: UIColor.black.withAlphaComponent(0.14).cgColor)
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                paint(item, in: context, sources: sources)
                context.endTransparencyLayer()
            } else {
                paint(item, in: context, sources: sources)
            }
            context.restoreGState()
        }
    }
}

/// The same small chances every time for the same thing, so a sheet keeps its cut.
private struct Dice {
    private var state: UInt64
    init(_ seed: UUID) {
        let u = seed.uuid
        state = UInt64(u.0) << 40 | UInt64(u.3) << 32 | UInt64(u.7) << 24 | UInt64(u.10) << 16 | UInt64(u.13) << 8 | UInt64(u.15) | 1
    }

    mutating func roll(_ low: CGFloat, _ high: CGFloat) -> CGFloat {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return low + (high - low) * CGFloat(state >> 40) / CGFloat(1 << 24)
    }
}

// MARK: - A whole board as a picture

@MainActor
enum BoardPicture {
    /// The room everything on a drawing takes, ink and all; `nil` when there's nothing.
    static func bounds(_ board: Board, _ drawing: PKDrawing) -> CGRect? {
        var rect: CGRect? = board.items.isEmpty ? nil : board.items.map { board.bounds(of: $0).cg.inset(by: $0.kind == .arrow ? .zero : BoardPainter.bleed($0.kind).negated) }.reduce(nil) { $0?.union($1) ?? $1 }
        if !drawing.strokes.isEmpty { rect = rect?.union(drawing.bounds) ?? drawing.bounds }
        return rect.flatMap { $0.isNull || $0.isInfinite ? nil : $0 }
    }

    static func sources(_ block: Block, face: Bool = true) -> BoardSources {
        let pictures = block.canvas?.pictures ?? [:]
        let context = block.modelContext
        return BoardSources(
            picture: { pictures[$0].flatMap { UIImage(data: $0) } },
            card: { id in
                guard let context, let page = PageRepository(context: context).page(with: id), !page.isTrashed else { return nil }
                return card(of: page)
            }
        )
    }

    static func card(of page: Page) -> BoardCard {
        let renderer = ImageRenderer(content: PageGlyph(page: page, size: 42).foregroundStyle(Theme.ink).frame(width: 42, height: 42)
            .environment(\.colorScheme, UITraitCollection.current.userInterfaceStyle == .dark ? .dark : .light))
        renderer.scale = 3
        let line = page.plainTextCache.split(separator: "\n").first { $0 != page.title }.map(String.init) ?? ""
        return BoardCard(title: page.displayTitle, line: line, face: renderer.uiImage)
    }

    /// The drawing on its paper, fitted to what's on it.
    static func image(of block: Block, dark: Bool, longest: CGFloat, padding: CGFloat = 40, onPaper: Bool = true) -> UIImage? {
        guard let canvas = block.canvas else { return nil }
        let board = block.board, drawing = (try? PKDrawing(data: canvas.drawing)) ?? PKDrawing()
        guard let rect = bounds(board, drawing)?.insetBy(dx: -padding, dy: -padding).integral else { return nil }
        let scale = min(3, longest / max(rect.width, rect.height))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = onPaper
        let traits = traits(board.tone, dark: dark)
        var image: UIImage?
        traits.performAsCurrent {
            image = UIGraphicsImageRenderer(size: CGSize(width: max(1, (rect.width * scale).rounded(.down)), height: max(1, (rect.height * scale).rounded(.down))), format: format).image { renderer in
                let context = renderer.cgContext
                context.scaleBy(x: scale, y: scale)
                context.translateBy(x: -rect.minX, y: -rect.minY)
                draw(board, drawing, paper: onPaper ? canvas.paper : nil, rect, scale: scale, sources: sources(block), in: context)
            }
        }
        return image
    }

    /// The drawing as a PDF page of its own size, its words and shapes sharp at any size.
    static func pdf(of block: Block) -> Data? {
        guard let canvas = block.canvas else { return nil }
        let board = block.board, drawing = (try? PKDrawing(data: canvas.drawing)) ?? PKDrawing()
        guard let rect = bounds(board, drawing)?.insetBy(dx: -40, dy: -40).integral else { return nil }
        var data: Data?
        traits(board.tone, dark: false).performAsCurrent {
            data = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: rect.size)).pdfData { renderer in
                renderer.beginPage()
                let context = renderer.cgContext
                context.translateBy(x: -rect.minX, y: -rect.minY)
                draw(board, drawing, paper: canvas.paper, rect, scale: min(3, 6000 / max(rect.width, rect.height)), sources: sources(block), in: context)
            }
        }
        return data
    }

    private static func traits(_ tone: BoardTone, dark: Bool) -> UITraitCollection {
        UITraitCollection(userInterfaceStyle: tone.style == .unspecified ? (dark ? .dark : .light) : tone.style)
    }

    private static func draw(_ board: Board, _ drawing: PKDrawing, paper: PaperStyle?, _ rect: CGRect, scale: CGFloat, sources: BoardSources, in context: CGContext) {
        if let paper {
            context.setFillColor(board.tone.paper.cgColor)
            context.fill(rect)
            rule(paper, tone: board.tone, rect, in: context)
        }
        BoardPainter.paint(board, in: context, sources: sources)
        if !drawing.strokes.isEmpty {
            let ink = drawing.bounds.insetBy(dx: -8, dy: -8).intersection(rect)
            UIGraphicsPushContext(context)
            drawing.image(from: ink, scale: max(0.5, scale)).draw(in: ink)
            UIGraphicsPopContext()
        }
    }

    private static func rule(_ paper: PaperStyle, tone: BoardTone, _ rect: CGRect, in context: CGContext) {
        guard paper != .blank else { return }
        var step = CGFloat(CanvasMetrics.paperSpacing)
        while rect.width / step > 90 { step *= 2 }
        context.setFillColor(tone.rule.cgColor)
        let thin = step / 28
        let left = (rect.minX / step).rounded(.down) * step, top = (rect.minY / step).rounded(.down) * step
        if paper != .dots {
            for y in stride(from: top, through: rect.maxY, by: step) { context.fill(CGRect(x: rect.minX, y: y, width: rect.width, height: thin)) }
            if paper == .grid { for x in stride(from: left, through: rect.maxX, by: step) { context.fill(CGRect(x: x, y: rect.minY, width: thin, height: rect.height)) } }
            return
        }
        for y in stride(from: top, through: rect.maxY, by: step) {
            for x in stride(from: left, through: rect.maxX, by: step) { context.fillEllipse(in: CGRect(x: x - thin * 1.2, y: y - thin * 1.2, width: thin * 2.4, height: thin * 2.4)) }
        }
    }
}

extension UIEdgeInsets {
    var negated: UIEdgeInsets { UIEdgeInsets(top: -top, left: -left, bottom: -bottom, right: -right) }
}

/// A drawing seen small (Projects, a page, its history): drawn once for each version of it.
struct BoardThumbnail: View {
    let block: Block
    var fills = false
    @Environment(\.colorScheme) private var colorScheme
    @State private var image: UIImage?

    private static let cache = NSCache<NSString, UIImage>()
    private var key: String { "\(block.uuid)-\(block.updatedAt.timeIntervalSince1970)-\(colorScheme == .dark)" }

    var body: some View {
        ZStack {
            Color(block.board.tone.paper)
            if let image {
                Image(uiImage: image).resizable().interpolation(.high).aspectRatio(contentMode: fills ? .fill : .fit)
            }
        }
        .environment(\.colorScheme, block.board.tone.style == .unspecified ? colorScheme : (block.board.tone.style == .dark ? .dark : .light))
        .task(id: key) {
            if let ready = Self.cache.object(forKey: key as NSString) { image = ready; return }
            guard let made = BoardPicture.image(of: block, dark: colorScheme == .dark, longest: 900, padding: 24) else { image = nil; return }
            Self.cache.setObject(made, forKey: key as NSString)
            image = made
        }
    }
}
#endif
