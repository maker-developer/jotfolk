import Foundation

/// How words go into the file: sizes, faces and colors by level, and paragraphs with their runs.
///
/// A place of a layout already says how its words look, so there only what's an item's own is
/// written. Words on their own say it all, and twice: as the list's style, which is what's typed in
/// PowerPoint next, and on each run, for the readers that don't look any further.
struct PptxWords {
    let setup: DeckSetup
    let palette: DeckPalette
    /// How much of the item is seen.
    var alpha = 1.0
    /// Those of the theme's that on this slide are others, and whether its map is turned round.
    private var turned: [SlidePaint.Slot] = []
    private var isTurned = false

    static let footSize = 13.0

    /// For a slide; with nothing on it, for its layout.
    init(setup: DeckSetup, slide: Slide) {
        self.setup = setup
        palette = Pptx.palette(setup, slide)
        turned = Pptx.turned(setup, slide)
        isTurned = Pptx.isTurned(setup, slide)
    }

    // MARK: Colors

    func color(_ paint: SlidePaint, alpha: Double = 1) -> String {
        let (tag, value) = switch paint {
        case .theme(let slot) where turned.contains(slot): ("a:srgbClr", OfficeXML.hex(palette[slot]))
        // Turned round, `bg2` is where the soft ink is: the surface goes by its own name.
        case .theme(.surface) where isTurned: ("a:schemeClr", Pptx.key(.surface))
        case .theme(let slot): ("a:schemeClr", Pptx.slots[slot]!)
        case .hex(let value): ("a:srgbClr", OfficeXML.hex(value))
        }
        let part = alpha.isFinite ? Int((min(max(alpha, 0), 1) * 100_000).rounded()) : 100_000
        return part >= 100_000 ? "<\(tag) val=\"\(value)\"/>" : "<\(tag) val=\"\(value)\"><a:alpha val=\"\(part)\"/></\(tag)>"
    }

    func fill(_ paint: SlidePaint, alpha: Double = 1) -> String { "<a:solidFill>\(color(paint, alpha: alpha))</a:solidFill>" }

    // MARK: Boxes

    static func box(_ anchor: SlideAnchor, shrinks: Bool = true, edges: (x: Double, y: Double)? = nil, fit: Double = 1) -> String {
        "<a:bodyPr vert=\"horz\" wrap=\"square\"\(insets(edges ?? (0, 0))) rtlCol=\"0\" anchor=\"\(name(anchor))\">\(shrinks ? autofit(fit) : "<a:noAutofit/>")</a:bodyPr>"
    }

    /// Words that don't fit are made smaller, here as in the app. PowerPoint only works out how much
    /// when they're next written in: until then, it takes what the file says.
    private static func autofit(_ fit: Double) -> String { fit >= 1 ? "<a:normAutofit/>" : "<a:normAutofit fontScale=\"\(Int((fit * 100_000).rounded()))\"/>" }

    private static func insets(_ edges: (x: Double, y: Double)) -> String {
        let x = Pptx.emu(edges.x), y = Pptx.emu(edges.y)
        return " lIns=\"\(x)\" tIns=\"\(y)\" rIns=\"\(x)\" bIns=\"\(y)\""
    }

    /// What words keep from the edges of what's painted behind them, over what PowerPoint already
    /// takes off by itself in a shape that isn't square; `nil` with nothing behind.
    static func edges(_ item: SlideItem, _ rect: BoardRect) -> (x: Double, y: Double)? {
        let small = min(rect.width, rect.height)
        guard item.kind == .shape else {
            guard item.fill != nil || (item.stroke != nil && item.strokeWidth > 0) else { return nil }
            let round = min(item.corner, small / 2) * 0.29289
            return (max(0, min(14, rect.width / 6) - round), max(0, min(10, rect.height / 6) - round))
        }
        switch item.shape {
        case .rectangle:
            let round = min(item.corner, small / 2) * 0.29289
            return (max(0, min(12, rect.width / 8) - round), max(0, min(8, rect.height / 8) - round))
        case .pill: return (max(0, min(rect.width / 4, small * 0.3) - small * 0.14645), 0)
        case .ellipse, .diamond, .triangle, .star: return (0, 0)
        }
    }

    static func name(_ anchor: SlideAnchor) -> String { switch anchor { case .top: "t"; case .middle: "ctr"; case .bottom: "b" } }
    static func name(_ align: PaperAlign) -> String { switch align { case .left: "l"; case .center: "ctr"; case .right: "r"; case .justify: "just" } }

    // MARK: Levels

    /// Whether a place is set in the theme's face for titles.
    static func isHead(_ role: SlideRole?, in layout: SlideLayout) -> Bool {
        switch role {
        case .title: layout != .number
        case .quote, .number: true
        default: false
        }
    }

    /// All that a level of a list says of its words.
    func level(_ style: SlideTextStyle, _ depth: Int, marker: SlideParagraph.Marker = .none, isHead: Bool = false, number: Int? = nil) -> String {
        let tag = "a:lvl\(number ?? depth + 1)pPr", unit = style.size * Pptx.step
        let left = Pptx.emu(unit * Double(depth + (marker == .none ? 0 : 1)))
        var spaces = "<a:lnSpc><a:spcPct val=\"\(Int((style.line * 100_000).rounded()))\"/></a:lnSpc><a:spcBef><a:spcPts val=\"0\"/></a:spcBef>"
        spaces += "<a:spcAft><a:spcPts val=\"\(Pptx.hundredths(style.after * (depth == 0 ? 1 : 0.7)))\"/></a:spcAft>"
        let theme = isHead ? (style.face == setup.theme.headFace ? "mj" : nil) : (style.face == setup.theme.bodyFace ? "mn" : nil)
        let latin = theme.map { "<a:latin typeface=\"+\($0)-lt\"/><a:ea typeface=\"+\($0)-ea\"/><a:cs typeface=\"+\($0)-cs\"/>" } ?? "<a:latin typeface=\"\(style.face.name)\"/>"
        return "<\(tag) marL=\"\(left)\" indent=\"\(marker == .none ? 0 : -Pptx.emu(unit))\" algn=\"\(Self.name(style.align))\" defTabSz=\"914400\" rtl=\"0\" eaLnBrk=\"1\" latinLnBrk=\"0\" hangingPunct=\"1\">"
            + spaces + bullet(marker, depth, style)
            + "<a:defRPr sz=\"\(Pptx.hundredths(style.size * Pptx.shrink(depth)))\" b=\"\(style.isBold ? 1 : 0)\" i=\"\(style.isItalic ? 1 : 0)\" kern=\"1200\"\(style.tracking == 0 ? "" : " spc=\"\(Pptx.hundredths(style.tracking))\"")>\(fill(style.paint, alpha: alpha))\(latin)</a:defRPr></\(tag)>"
    }

    /// A paragraph's mark. They're in the accent, except beside words that have a color of their own.
    private func bullet(_ marker: SlideParagraph.Marker, _ depth: Int, _ style: SlideTextStyle) -> String {
        let tint = style.paint == .theme(.ink) ? "<a:buClr>\(color(.theme(.accent), alpha: alpha))</a:buClr>" : "<a:buClrTx/>"
        return switch marker {
        case .none: "<a:buNone/>"
        // A dash, so the second level isn't mistaken for the first.
        case .bullet: tint + "<a:buFont typeface=\"Arial\"/><a:buChar char=\"\(depth == 1 ? "–" : "•")\"/>"
        case .number: tint + "<a:buFont typeface=\"+mj-lt\"/><a:buAutoNum type=\"arabicPeriod\"/>"
        }
    }

    // MARK: An item's words

    /// The words of an item. `isPlaced`: its layout says how they look, and this only what changes.
    func body(_ item: SlideItem, in layout: SlideLayout, isPlaced: Bool) -> String {
        var style = setup.style(of: item, in: layout)
        let rect = setup.frame(of: item, in: layout), edges = Self.edges(item, rect), fit = PptxFit.scale(item, style, in: rect, edges)
        // In a shape the color comes from what's under the words, and that's on this very slide.
        if item.kind == .shape, item.paint == nil, let fill = item.fill { style.paint = .hex(SlideInk.over(fill.value(palette))) }
        // Its place gives it its layout's color, which on this slide can be another.
        var item = item
        if isPlaced, item.paint == nil, case .theme(let slot) = style.paint, setup.palette(layout)[slot] != palette[slot] { item.paint = style.paint }
        var box = Self.box(style.anchor, edges: edges, fit: fit), levels = "<a:lstStyle/>"
        if isPlaced {
            box = "<a:bodyPr\(edges.map(Self.insets) ?? "")\(item.anchor.map { " anchor=\"\(Self.name($0))\"" } ?? "")>\(Self.autofit(fit))</a:bodyPr>"
            if item.size != nil || item.face != nil || item.isBold != nil || item.paint != nil || item.align != nil {
                let isList = SlideItem.marker(item.role) == .bullet, unit = style.size * Pptx.step
                levels = "<a:lstStyle>" + (0..<(isList ? 5 : 1)).map { depth in
                    let place = item.size == nil || !isList ? "" : " marL=\"\(Pptx.emu(unit * Double(depth + 1)))\" indent=\"\(-Pptx.emu(unit))\""
                    let tint = item.paint == nil || !isList ? "" : style.paint == .theme(.ink) ? "<a:buClr>\(color(.theme(.accent)))</a:buClr>" : "<a:buClrTx/>"
                    let size = item.size == nil ? "" : " sz=\"\(Pptx.hundredths(style.size * Pptx.shrink(depth)))\"\(style.tracking == 0 ? "" : " spc=\"\(Pptx.hundredths(style.tracking))\"")", bold = item.isBold.map { " b=\"\($0 ? 1 : 0)\"" } ?? ""
                    return "<a:lvl\(depth + 1)pPr\(place)\(item.align.map { " algn=\"\(Self.name($0))\"" } ?? "")>\(tint)<a:defRPr\(size)\(bold)>\(item.paint.map { fill($0, alpha: alpha) } ?? "")\(item.face.map(Self.latin) ?? "")</a:defRPr></a:lvl\(depth + 1)pPr>"
                }.joined() + "</a:lstStyle>"
            }
        } else {
            // Ten levels would be too many for a label: those it uses, and the first.
            let deepest = min(max(item.paragraphs.map(\.level).max() ?? 0, 0), 4)
            levels = "<a:lstStyle>" + (0...deepest).map { level(style, $0) }.joined() + "</a:lstStyle>"
        }
        let usual = isPlaced ? SlideItem.marker(item.role) : .none
        let paragraphs = item.paragraphs.map { paragraph($0, item, style, usual: usual, isPlaced: isPlaced) }.joined()
        return "<p:txBody>\(box)\(levels)\(paragraphs.isEmpty ? "<a:p><a:endParaRPr/></a:p>" : paragraphs)</p:txBody>"
    }

    static func latin(_ face: PaperFace) -> String { "<a:latin typeface=\"\(face.name)\"/>" }

    private func paragraph(_ paragraph: SlideParagraph, _ item: SlideItem, _ style: SlideTextStyle, usual: SlideParagraph.Marker, isPlaced: Bool) -> String {
        let level = min(max(paragraph.level, 0), 4), unit = style.size * Pptx.step
        var marks = level == 0 ? "" : " lvl=\"\(level)\"", mark = ""
        if paragraph.marker != usual {
            marks = " marL=\"\(Pptx.emu(unit * Double(level + (paragraph.marker == .none ? 0 : 1))))\"" + marks + " indent=\"\(paragraph.marker == .none ? 0 : -Pptx.emu(unit))\""
            mark = bullet(paragraph.marker, level, style)
        }
        if let align = isPlaced ? item.align : style.align == .left ? nil : style.align { marks += " algn=\"\(Self.name(align))\"" }
        let look = marks.isEmpty && mark.isEmpty ? "" : mark.isEmpty ? "<a:pPr\(marks)/>" : "<a:pPr\(marks)>\(mark)</a:pPr>"
        var runs = ""
        for piece in paragraph.rich.segments(of: paragraph.text) {
            let own = run(piece.marks, item, style, level, isPlaced: isPlaced)
            let lines = piece.text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\u{2028}" || $0 == "\r\n" }
            for (index, line) in lines.enumerated() {
                if index > 0 { runs += "<a:br>\(own)</a:br>" }
                if !line.isEmpty { runs += "<a:r>\(own)<a:t>\(OfficeXML.escaped(String(line)))</a:t></a:r>" }
            }
        }
        if paragraph.text.isEmpty { runs = run([], item, style, level, isPlaced: isPlaced).replacingOccurrences(of: "a:rPr", with: "a:endParaRPr") }
        return "<a:p>\(look)\(runs)</a:p>"
    }

    /// What a run says over its paragraph.
    private func run(_ marks: TextMarks, _ item: SlideItem, _ style: SlideTextStyle, _ level: Int, isPlaced: Bool) -> String {
        var look = "", inside = ""
        if let size = marks.size { look += " sz=\"\(Pptx.hundredths(size))\"" } else if item.size != nil || !isPlaced { look += " sz=\"\(Pptx.hundredths(style.size * Pptx.shrink(level)))\"" }
        if marks.contains(.bold), !style.isBold { look += " b=\"1\"" } else if item.isBold != nil || !isPlaced { look += " b=\"\(style.isBold ? 1 : 0)\"" }
        // In words that are already slanted, what stands out is upright.
        if marks.contains(.italic) { look += " i=\"\(style.isItalic ? 0 : 1)\"" }
        if marks.contains(.underline) { look += " u=\"sng\"" }
        if marks.contains(.strikethrough) { look += " strike=\"sngStrike\"" }
        if marks.contains(.superscript) { look += " baseline=\"30000\"" } else if marks.contains(.subscript) { look += " baseline=\"-25000\"" }
        let onDark = Pptx.isDark(palette.background)
        if let ink = marks.color { inside += fill(.hex(Pptx.words(ink, onDark: onDark)), alpha: alpha) }
        else if marks.contains(.date) { inside += fill(.theme(.accent), alpha: alpha) }
        else if item.paint != nil || !isPlaced || alpha < 1 { inside += fill(style.paint, alpha: alpha) }
        if let back = marks.background { inside += "<a:highlight>\(color(.hex(Pptx.behind(back, onDark: onDark))))</a:highlight>" }
        else if marks.contains(.highlight) { inside += "<a:highlight>\(color(.hex(onDark ? Pptx.marker.dark : Pptx.marker.light)))</a:highlight>" }
        if let face = marks.face ?? item.face { inside += Self.latin(face) }
        return inside.isEmpty ? "<a:rPr\(look)/>" : "<a:rPr\(look)>\(inside)</a:rPr>"
    }

    // MARK: Cells

    /// The words of a table's cell, a paragraph per line.
    func cell(_ text: String, _ style: SlideTextStyle) -> String {
        let look = " sz=\"\(Pptx.hundredths(style.size))\" b=\"\(style.isBold ? 1 : 0)\""
        let inside = fill(style.paint, alpha: alpha) + (style.face == setup.theme.bodyFace ? "<a:latin typeface=\"+mn-lt\"/>" : Self.latin(style.face))
        return text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            "<a:p><a:pPr algn=\"\(Self.name(style.align))\"/>" + (line.isEmpty ? "<a:endParaRPr\(look)>\(inside)</a:endParaRPr></a:p>" : "<a:r><a:rPr\(look)>\(inside)</a:rPr><a:t>\(OfficeXML.escaped(String(line)))</a:t></a:r></a:p>")
        }.joined()
    }
}

// MARK: - Fitting

/// About how much room words take, without their face at hand: enough to share a table's width out,
/// and to tell what's written in a box from what doesn't fit in it.
enum PptxFit {
    static func width(_ text: Substring, _ size: Double, isBold: Bool) -> Double {
        func ems(_ letter: UnicodeScalar) -> Double {
            switch letter {
            case "i", "j", "l", "t", "f", "r", "I", ".", ",", ":", ";", "'", "|", "!", "(", ")", "-", " ": 0.3
            case "m", "w", "M", "W", "%", "@", "—": 0.86
            case "A"..."Z": 0.67
            case _ where letter.value > 0x2E80: 1
            default: 0.54
            }
        }
        return text.unicodeScalars.reduce(0) { $0 + ems($1) } * size * (isBold ? 1.05 : 1)
    }

    /// How tall a line of a face is, in times its size.
    static func height(_ face: PaperFace) -> Double { face == .avenir ? 1.36 : 1.18 }

    /// How many lines a text takes in a width, broken between words.
    static func lines(_ text: String, _ size: Double, isBold: Bool, in room: Double) -> Double {
        text.split(separator: "\n", omittingEmptySubsequences: false).reduce(0) { sum, line in
            var count = 1.0, at = 0.0
            for word in line.split(separator: " ", omittingEmptySubsequences: false) {
                let wide = width(word, size, isBold: isBold)
                if at > 0, at + wide > room { count += 1; at = 0 }
                // One that's longer than the line goes on in the next.
                count += (max(0, wide - 1) / room).rounded(.down)
                at += wide + 0.3 * size
            }
            return sum + count
        }
    }

    /// What an item's words have to be made smaller by to be all inside: 1 while they fit, a half at the least.
    static func scale(_ item: SlideItem, _ style: SlideTextStyle, in rect: BoardRect, _ edges: (x: Double, y: Double)?) -> Double {
        guard !item.isEmpty || item.kind == .shape, !item.text.isEmpty, rect.width > 1, rect.height > 1 else { return 1 }
        // What's left inside a shape that isn't square, in times its box.
        let inside = switch item.kind == .shape ? item.shape : .rectangle {
        case .rectangle, .pill: 1.0
        case .ellipse: 0.707
        case .diamond, .triangle: 0.5
        case .star: 0.4
        }
        let wide = max(style.size, rect.width * inside - (edges?.x ?? 0) * 2), tall = rect.height * inside - (edges?.y ?? 0) * 2
        func fits(_ scale: Double) -> Bool {
            var all = 0.0, last = 0.0
            for paragraph in item.paragraphs {
                // The biggest of its runs says how tall its lines are, and most of the time how wide.
                let own = paragraph.rich.runs.compactMap(\.marks.size).max() ?? 0, size = max(style.size * Pptx.shrink(paragraph.level), own) * scale
                let indent = style.size * scale * Pptx.step * Double(paragraph.level + (paragraph.marker == .none ? 0 : 1)), room = max(size, wide - indent)
                // A long word isn't cut in two.
                if paragraph.text.split(whereSeparator: \.isWhitespace).contains(where: { (8..<40).contains($0.count) && width($0, size, isBold: style.isBold) > room * 1.04 }) { return false }
                last = style.after * scale * (paragraph.level == 0 ? 1 : 0.7)
                all += lines(paragraph.text, size, isBold: style.isBold, in: room) * size * height(style.face) * style.line + last
            }
            // A little over isn't seen, and this isn't that exact.
            return all - last <= tall * 1.04 + style.size * 0.12
        }
        return stride(from: 1.0, to: 0.5, by: -0.025).first(where: fits) ?? 0.5
    }
}
