import Foundation

// Words in a PowerPoint file. How they look is said in up to seven places, from the presentation down
// to the run; here it's worked out, and then said again as the app does: what's its place's isn't
// said, what's all of an item's is the item's, and what's left is the run's.

/// How a run looks in the end.
struct PptxLook {
    var size = 18.0
    var isBold = false, isItalic = false, isUnderlined = false, isStruck = false, isCapital = false
    var raise = 0.0
    var ink: PptxTone?
    var back: PptxTone?
    var face = "+mn-lt"
    /// In a table, the color of its headings.
    var head: PptxTone?

    /// With what a node of the file says over it.
    mutating func take(_ node: XMLNodes.Node?, _ part: PptxPart) {
        guard let node else { return }
        if let size = node.number("sz") { self.size = min(max(size / 100, 1), 1000) }
        if let on = node.flag("b") { isBold = on }
        if let on = node.flag("i") { isItalic = on }
        if let line = node["u"] { isUnderlined = line != "none" }
        if let line = node["strike"] { isStruck = line != "noStrike" }
        if let letters = node["cap"] { isCapital = letters == "all" }
        if let raise = node.number("baseline") { self.raise = raise }
        for child in node.children {
            switch child.name {
            case "solidFill", "gradFill", "pattFill": if case .tone(let tone)? = part.colors.fill(child, part.relations) { ink = tone }
            case "highlight": back = part.colors.tone(in: child)
            case "latin": if let name = child["typeface"], !name.isEmpty { face = name }
            case "hlinkClick":
                // A link is seen as one, though it leads nowhere from here.
                guard child.link("id")?.isEmpty == false else { continue }
                isUnderlined = true
                if let color = part.colors.theme.colors["hlink"] { ink = PptxTone(value: color) }
            default: break
            }
        }
    }
}

/// The words of a shape, each with its look, before knowing whose place they fill.
struct PptxText {
    struct Run { var text: String; var look: PptxLook }
    struct Line {
        var runs: [Run] = []
        var level = 0
        var marker = SlideParagraph.Marker.none
        var align = PaperAlign.left
        var text: String { runs.map(\.text).joined() }
    }

    var lines: [Line] = []
    var anchor = SlideAnchor.top
    /// What it keeps from its box: left, top, right, bottom, in points of the file.
    var edges = (left: 7.2, top: 3.6, right: 7.2, bottom: 3.6)
    /// Quarters its words are turned inside it.
    var turn = 0
    var wraps = true
    /// How its first level looks before any run says otherwise.
    private var base = (look: PptxLook(), align: PaperAlign.left)

    init(lines: [Line]) { self.lines = lines }

    /// How much of the words is seen, when it's the same for all.
    var alpha: Double? {
        let all = Set(lines.flatMap { $0.runs.map { $0.look.ink?.alpha ?? 1 } })
        return all.count == 1 ? all.first : nil
    }

    var isEmpty: Bool { lines.allSatisfy { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }

    /// `boxes` and `lists` go from what says the most to what says the least: the shape's own first, its layout's, its master's…
    /// `ink`, the color its shape's style gives words. `isExact`: the file is ours, where what fits is worked out again.
    init?(_ body: XMLNodes.Node?, boxes: [XMLNodes.Node?], lists: [XMLNodes.Node?], ink: PptxTone? = nil, isExact: Bool = false, _ part: PptxPart) {
        guard let body else { return nil }
        let boxes = boxes.compactMap { $0 }
        func said(_ name: String) -> String? { boxes.lazy.compactMap { $0[name] }.first }
        func inset(_ name: String, _ usual: Double) -> Double { boxes.lazy.compactMap { $0.number(name) }.first.map { min(max($0 / Pptx.unit, 0), 400) } ?? usual }
        anchor = switch said("anchor") { case "ctr": .middle; case "b": .bottom; default: .top }
        edges = (inset("lIns", 7.2), inset("tIns", 3.6), inset("rIns", 7.2), inset("bIns", 3.6))
        turn = switch said("vert") { case "vert", "eaVert", "mongolianVert": 1; case "vert270": 3; default: 0 }
        wraps = said("wrap") != "none"
        // What PowerPoint made smaller for it to fit is kept as small.
        let scale = isExact ? 1 : min(max((boxes.first?.child("normAutofit")?.number("fontScale") ?? 100_000) / 100_000, 0.1), 1)
        let own = lists.first ?? nil, others = lists.dropFirst().compactMap { $0 }.reversed()

        /// What each level says before its paragraphs.
        var known: [Int: (PptxLook, Line)] = [:]
        func start(_ level: Int) -> (PptxLook, Line) {
            if let start = known[level] { return start }
            var look = PptxLook(), line = Line()
            look.ink = part.colors.named("tx1")
            func take(_ list: XMLNodes.Node) {
                for level in [list.child("defPPr"), list.child("lvl\(level + 1)pPr")] {
                    Self.take(level, &line)
                    look.take(level?.child("defRPr"), part)
                }
            }
            others.forEach(take)
            // A style's color is over the presentation's, and under what the shape itself says.
            if let ink { look.ink = ink }
            if let own { take(own) }
            known[level] = (look, line)
            return (look, line)
        }

        let first = start(0)
        base = (first.0, first.1.align)
        for node in body.children where node.name == "p" {
            guard lines.count < 1000 else { break }
            let own = node.child("pPr"), level = min(max(Int(own?.number("lvl") ?? 0), 0), 8)
            var (look, line) = start(level)
            Self.take(own, &line)
            line.level = min(level, 4)
            look.size *= scale
            for piece in node.children {
                switch piece.name {
                case "r", "fld", "br":
                    var own = look
                    own.size /= scale
                    own.take(piece.child("rPr"), part)
                    own.size *= scale
                    var text = piece.name == "br" ? "\n" : (piece.child("t")?.text ?? "").replacingOccurrences(of: "\u{0B}", with: "\n")
                    if own.isCapital { text = text.uppercased() }
                    if !text.isEmpty { line.runs.append(Run(text: text, look: own)) }
                // A formula, as its letters.
                case "m", "oMath", "oMathPara":
                    let text = piece.all("t").map(\.text).joined()
                    if !text.isEmpty { line.runs.append(Run(text: text, look: look)) }
                default: break
                }
            }
            lines.append(line)
        }
        // Nothing but lines without words is nothing.
        if isEmpty { lines = [] }
    }

    private static func take(_ node: XMLNodes.Node?, _ line: inout Line) {
        guard let node else { return }
        switch node["algn"] {
        case "l": line.align = .left
        case "ctr": line.align = .center
        case "r": line.align = .right
        case "just", "justLow", "dist", "thaiDist": line.align = .justify
        default: break
        }
        for child in node.children {
            switch child.name {
            case "buNone": line.marker = .none
            case "buChar", "buBlip": line.marker = .bullet
            case "buAutoNum": line.marker = .number
            default: break
            }
        }
    }

    // MARK: As the app says it

    /// What most of the letters have, and whether they all do.
    private static func most<T: Hashable>(_ parts: [(T, Int)]) -> (value: T, isAll: Bool)? {
        guard !parts.isEmpty else { return nil }
        var counts: [T: Int] = [:], order: [T] = []
        for (value, count) in parts { if counts[value] == nil { order.append(value) }; counts[value, default: 0] += count }
        return order.max { counts[$0]! < counts[$1]! }.map { ($0, order.count == 1) }
    }

    /// Gives an item these words, saying of them only what `style`, its place's, doesn't already.
    /// `zoom` is how much bigger the slide is here than in its file.
    ///
    /// In a file of ours (`turned` says which of the theme's colors this slide changes) what's an item's own is in its list's style, and what's in its
    /// runs is theirs. In any other the runs say it all, so the item takes what most of its letters have.
    func give(to item: inout SlideItem, style: SlideTextStyle, palette: DeckPalette, theme: PptxTheme, zoom: Double, turned: [SlidePaint.Slot]?) {
        let isExact = turned != nil
        let runs = lines.flatMap { line in line.runs.map { (run: $0, level: line.level, letters: $0.text.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count) } }
        let read = runs.filter { $0.letters > 0 }

        // Sizes, as they'd be at the first level: deeper ones are smaller already.
        func bare(_ size: Double, _ level: Int) -> Double { (size * zoom / Pptx.shrink(level) * 100).rounded() / 100 }
        var size = bare(base.look.size, 0)
        if !isExact || read.contains(where: { $0.run.look.size > 127.5 && abs(bare($0.run.look.size, $0.level) - size) > 0.06 }) {
            let top = read.map(\.level).min() ?? 0
            size = Self.most(read.filter { $0.level == top }.map { (bare($0.run.look.size, $0.level), $0.letters) }) ?? size
        }
        if !read.isEmpty || isExact, abs(size - style.size) > 0.06 { item.size = size }

        // Bold is only ever added by a run, so it's all of the item's when they all have it.
        let isBold = isExact ? base.look.isBold && read.allSatisfy(\.run.look.isBold) : read.allSatisfy(\.run.look.isBold)
        if !read.isEmpty || isExact, isBold != style.isBold { item.isBold = isBold }

        let face = PaperFace(named: theme.face(isExact ? base.look.face : Self.most(read.map { ($0.run.look.face, $0.letters) }) ?? ""))
        if let face, face != style.face { item.face = face }

        var ink = base.look.ink
        if !isExact || !read.contains(where: { $0.run.look.ink == ink }) && !read.allSatisfy({ Self.isMark($0.run.look.ink) }) { ink = Self.most(read.map { ($0.run.look.ink, $0.letters) }) ?? ink }
        if let ink, !read.isEmpty || isExact {
            if let turned { item.paint = ink.paint(turned, palette, over: style.paint) } else if !Pptx.isAlike(ink.value, style.paint.value(palette)) {
                // The theme's, while it's the same color here.
                item.paint = ink.slot.flatMap { palette[$0] == ink.value ? .theme($0) : nil } ?? .hex(ink.value)
            }
        }
        let align = isExact && read.isEmpty ? base.align : Self.most(lines.filter { !$0.runs.isEmpty }.map { ($0.align, max($0.text.utf16.count, 1)) }) ?? style.align
        if align != style.align { item.align = align }
        if anchor != style.anchor { item.anchor = anchor }

        item.paragraphs = lines.map { line in
            var text = "", marks: [TextMarks] = []
            for run in line.runs {
                var mark: TextMarks = [], look = run.look
                if look.isBold, !isBold { mark.insert(.bold) }
                if look.isItalic != style.isItalic { mark.insert(.italic) }
                if look.isUnderlined { mark.insert(.underline) }
                if look.isStruck { mark.insert(.strikethrough) }
                if look.raise > 0 { mark.insert(.superscript) } else if look.raise < 0 { mark.insert(.subscript) }
                if let back = look.back {
                    if let color = Self.near(back.value, behind: true) { mark = mark.with(color, background: true) } else { mark.insert(.highlight) }
                }
                look.size *= zoom
                // In a list of theirs, what's a hair bigger or smaller than ours isn't on purpose.
                let own = size * Pptx.shrink(line.level)
                if abs(look.size - own) > (isExact || line.level == 0 ? 0.3 : max(0.3, own * 0.055)) { mark = mark.with(size: look.size) }
                if let face = PaperFace(named: theme.face(look.face)), face != item.face ?? style.face { mark = mark.with(face: face) }
                if let color = look.ink, color.value != ink?.value {
                    // In the accent, the only mark that follows it.
                    if color.slot == .accent || !isExact && color.value == palette.accent { mark.insert(.date) }
                    else if isExact || Pptx.distance(color.value, ink?.value ?? 0) > 60 { mark = mark.with(Self.near(color.value, behind: false), background: false) }
                }
                text += run.text
                marks += Array(repeating: mark, count: run.text.utf16.count)
            }
            return SlideParagraph(text, rich: RichText(perUnit: marks), level: line.level, marker: line.marker)
        }
    }

    /// What most of the letters have.
    private static func most<T: Hashable>(_ parts: [(T, Int)]) -> T? {
        var counts: [T: Int] = [:], order: [T] = []
        for (value, count) in parts { if counts[value] == nil { order.append(value) }; counts[value, default: 0] += count }
        // The first to come, when they're even.
        return order.enumerated().max { (counts[$0.element]!, -$0.offset) < (counts[$1.element]!, -$1.offset) }?.element
    }

    /// Whether a run's color is one that a mark can say.
    private static func isMark(_ tone: PptxTone?) -> Bool {
        guard let tone else { return true }
        return tone.slot == .accent || OptionColor.allCases.contains { Pptx.words($0, onDark: false) == tone.value || Pptx.words($0, onDark: true) == tone.value }
    }

    /// The one of the app's colors that's most like another: words, or what's behind them. `nil`,
    /// behind them, is the highlighter.
    private static func near(_ value: UInt32, behind: Bool) -> OptionColor? {
        if !behind { return OptionColor.allCases.min { away($0) < away($1) } }
        let marker = min(Pptx.distance(value, Pptx.marker.light), Pptx.distance(value, Pptx.marker.dark), Pptx.distance(value, 0xFFFF00), Pptx.distance(value, 0xFFFF99))
        let best = OptionColor.allCases.min { away($0) < away($1) }!
        return marker <= away(best) ? nil : best

        func away(_ color: OptionColor) -> Double {
            behind ? min(Pptx.distance(value, Pptx.behind(color, onDark: false)), Pptx.distance(value, Pptx.behind(color, onDark: true)))
                : min(Pptx.distance(value, Pptx.words(color, onDark: false)), Pptx.distance(value, Pptx.words(color, onDark: true)))
        }
    }
}
