#if os(iOS)
import JotfolkCore
import UIKit

// The words of a slide. They're laid out by TextKit the same way wherever they're seen: on the
// canvas, in a thumbnail, in the show, in the PDF and in the field they're written in, so a line
// never breaks somewhere else when it starts being edited.

extension NSAttributedString.Key {
    /// What a run has of its own (`TextMarks`), kept beside how it looks.
    nonisolated static let slideMarks = NSAttributedString.Key("jotfolk.slide.marks")
    nonisolated static let slideLevel = NSAttributedString.Key("jotfolk.slide.level")
    nonisolated static let slideMarker = NSAttributedString.Key("jotfolk.slide.marker")
}

extension UIColor {
    nonisolated convenience init(slide value: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
    }

    /// As 0xRRGGBB.
    nonisolated var slideValue: UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: nil)
        func byte(_ value: CGFloat) -> UInt32 { UInt32(max(0, min(255, (value * 255).rounded()))) }
        return byte(r) << 16 | byte(g) << 8 | byte(b)
    }
}

nonisolated enum SlideText {
    // MARK: Fonts

    private static let lock = NSLock()
    nonisolated(unsafe) private static var fonts: [String: UIFont] = [:]

    static func font(_ face: PaperFace, _ size: Double, bold: Bool, italic: Bool) -> UIFont {
        let size = max(1, size), key = "\(face.rawValue) \(size) \(bold) \(italic)"
        lock.lock()
        defer { lock.unlock() }
        if let font = fonts[key] { return font }
        let base = UIFontDescriptor(fontAttributes: [.family: face.family])
        var traits: UIFontDescriptor.SymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        let font = UIFont(descriptor: traits.isEmpty ? base : base.withSymbolicTraits(traits) ?? base, size: size)
        if fonts.count > 400 { fonts.removeAll() }
        fonts[key] = font
        return font
    }

    /// Deeper in a list, a little smaller.
    static func shrink(_ level: Int) -> Double { level == 0 ? 1 : level == 1 ? 0.9 : 0.82 }

    /// How far in each level of a list goes, in times the size of its words.
    static let step = 1.05

    // MARK: To and from the model

    static func attributes(marks: TextMarks, level: Int, marker: SlideParagraph.Marker, style: SlideTextStyle, palette: DeckPalette, scale: Double) -> [NSAttributedString.Key: Any] {
        let base = style.size * scale * shrink(level)
        var size = (marks.size.map { $0 * scale } ?? base)
        let isScript = marks.contains(.superscript) || marks.contains(.subscript)
        let raise = marks.contains(.superscript) ? size * 0.34 : marks.contains(.subscript) ? -size * 0.14 : 0
        if isScript { size *= 0.62 }
        let isDark = SlideInk.isDark(palette.background)
        var ink = UIColor(slide: style.paint.value(palette))
        if let color = marks.color { ink = UIColor(slide: SlideInk.words(color, onDark: isDark)) }
        let unit = style.size * scale * step
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = switch style.align { case .left: .natural; case .center: .center; case .right: .right; case .justify: .justified }
        paragraph.lineHeightMultiple = style.line
        paragraph.paragraphSpacing = style.after * scale * (level == 0 ? 1 : 0.7)
        paragraph.lineBreakStrategy = .standard
        let indent = unit * Double(level + (marker == .none ? 0 : 1))
        paragraph.headIndent = indent
        paragraph.firstLineHeadIndent = indent
        var all: [NSAttributedString.Key: Any] = [
            .font: font(marks.face ?? style.face, size, bold: style.isBold || marks.contains(.bold), italic: style.isItalic || marks.contains(.italic)),
            .foregroundColor: ink, .paragraphStyle: paragraph,
            .slideMarks: marks.rawValue, .slideLevel: level, .slideMarker: marker.rawValue,
        ]
        if style.tracking != 0 { all[.kern] = style.tracking * scale }
        if raise != 0 { all[.baselineOffset] = raise }
        if marks.contains(.underline) { all[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if marks.contains(.strikethrough) { all[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        if let back = marks.background { all[.backgroundColor] = UIColor(slide: SlideInk.behind(back, onDark: isDark)) } else if marks.contains(.highlight) {
            all[.backgroundColor] = UIColor(slide: isDark ? 0x6A5A1E : 0xF8E7A2)
        }
        return all
    }

    static func string(_ paragraphs: [SlideParagraph], style: SlideTextStyle, palette: DeckPalette, scale: Double) -> NSMutableAttributedString {
        let whole = NSMutableAttributedString()
        for (index, paragraph) in paragraphs.enumerated() {
            for piece in paragraph.rich.segments(of: paragraph.text) {
                whole.append(NSAttributedString(string: piece.text, attributes: attributes(marks: piece.marks, level: paragraph.level, marker: paragraph.marker, style: style, palette: palette, scale: scale)))
            }
            if index < paragraphs.count - 1 {
                whole.append(NSAttributedString(string: "\n", attributes: attributes(marks: [], level: paragraph.level, marker: paragraph.marker, style: style, palette: palette, scale: scale)))
            }
        }
        return whole
    }

    /// What a field holds, as the slide keeps it. `last` is how its last line goes when it's empty
    /// and has nothing to say so.
    static func paragraphs(from string: NSAttributedString, last: (level: Int, marker: SlideParagraph.Marker)) -> [SlideParagraph] {
        let text = string.string as NSString
        var all: [SlideParagraph] = []
        var start = 0
        while true {
            let rest = NSRange(location: start, length: text.length - start)
            let end = text.range(of: "\n", options: [], range: rest).location
            let stop = end == NSNotFound ? text.length : end
            let range = NSRange(location: start, length: stop - start)
            var marks: [TextMarks] = []
            marks.reserveCapacity(range.length)
            string.enumerateAttribute(.slideMarks, in: range) { value, part, _ in
                marks += Array(repeating: TextMarks(rawValue: value as? Int ?? 0), count: part.length)
            }
            var level = last.level, marker = last.marker
            if start < text.length {
                level = string.attribute(.slideLevel, at: start, effectiveRange: nil) as? Int ?? 0
                marker = (string.attribute(.slideMarker, at: start, effectiveRange: nil) as? String).flatMap(SlideParagraph.Marker.init) ?? .none
            }
            all.append(SlideParagraph(text.substring(with: range), rich: RichText(perUnit: marks), level: level, marker: marker))
            guard end != NSNotFound else { return all }
            start = end + 1
        }
    }
}

extension SlideInk {
    nonisolated static func isDark(_ color: UInt32) -> Bool { over(color) == 0xFFFFFF }

    /// A color of words that's read on the slide, light or dark.
    nonisolated static func words(_ color: OptionColor, onDark: Bool) -> UInt32 {
        switch color {
        case .gray: onDark ? 0xB9BCC2 : 0x6B6E75
        case .brown: onDark ? 0xE2C7B3 : 0x7A5236
        case .orange: onDark ? 0xF7B27C : 0xB9581A
        case .yellow: onDark ? 0xF2D769 : 0x927108
        case .green: onDark ? 0x9BDDA9 : 0x2C7A41
        case .blue: onDark ? 0x9DBEF7 : 0x2458B0
        case .purple: onDark ? 0xD1B8F0 : 0x6A3FA0
        case .pink: onDark ? 0xF3AFD0 : 0xA8326D
        case .red: onDark ? 0xF6A79E : 0xB6342C
        }
    }

    nonisolated static func behind(_ color: OptionColor, onDark: Bool) -> UInt32 {
        switch color {
        case .gray: onDark ? 0x44464B : 0xE6E6E8
        case .brown: onDark ? 0x54402F : 0xF0E0D2
        case .orange: onDark ? 0x63401F : 0xFBDDC2
        case .yellow: onDark ? 0x5E511B : 0xF8E9A8
        case .green: onDark ? 0x26503A : 0xD2ECD8
        case .blue: onDark ? 0x27406E : 0xD3E2FB
        case .purple: onDark ? 0x47326A : 0xE6D9F7
        case .pink: onDark ? 0x5F2E48 : 0xF9D5E6
        case .red: onDark ? 0x63302C : 0xFAD4CF
        }
    }
}

// MARK: - Bullets and numbers

/// Lays the lines out and draws each one's bullet or number, which aren't part of the words.
nonisolated final class SlideLines: NSLayoutManager {
    var markerColor = UIColor.black
    /// How the last line goes when there's nothing on it yet.
    var last: (level: Int, marker: SlideParagraph.Marker) = (0, .none)
    /// The font and indent of that empty line.
    var lastAttributes: [NSAttributedString.Key: Any] = [:]

    override func drawBackground(forGlyphRange glyphs: NSRange, at origin: CGPoint) {
        super.drawBackground(forGlyphRange: glyphs, at: origin)
        guard let storage = textStorage else { return }
        let text = storage.string as NSString
        let range = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        var start = 0
        while start < text.length {
            let line = text.paragraphRange(for: NSRange(location: start, length: 0))
            if line.location >= range.location, line.location < NSMaxRange(range) || range.length == 0 {
                let glyph = glyphIndexForCharacter(at: line.location)
                let rect = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                draw(storage.attributes(at: line.location, effectiveRange: nil), at: line.location, x: origin.x + rect.minX, baseline: origin.y + rect.minY + location(forGlyphAt: glyph).y)
            }
            start = NSMaxRange(line)
        }
        // A last line with nothing on it has no glyphs: its bullet goes where its words will.
        if text.length == 0 || text.hasSuffix("\n"), last.marker != .none, let font = lastAttributes[.font] as? UIFont, NSMaxRange(range) >= text.length {
            let rect = extraLineFragmentRect
            guard rect.height > 0 else { return }
            draw(lastAttributes, at: text.length, x: origin.x + rect.minX, baseline: origin.y + rect.maxY + font.descender)
        }
    }

    private func draw(_ attributes: [NSAttributedString.Key: Any], at place: Int, x: CGFloat, baseline: CGFloat) {
        guard let marker = (attributes[.slideMarker] as? String).flatMap(SlideParagraph.Marker.init), marker != .none,
              let font = attributes[.font] as? UIFont, let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle else { return }
        let level = attributes[.slideLevel] as? Int ?? 0
        let unit = paragraph.headIndent / CGFloat(level + 1), left = x + paragraph.headIndent - unit
        if marker == .bullet {
            let middle = baseline - font.xHeight / 2
            markerColor.setFill()
            if level == 1 {
                // A dash, so the second level isn't mistaken for the first.
                UIBezierPath(roundedRect: CGRect(x: left + unit * 0.04, y: middle - font.pointSize * 0.035, width: font.pointSize * 0.44, height: font.pointSize * 0.08), cornerRadius: font.pointSize * 0.04).fill()
            } else {
                let side = font.pointSize * (level == 0 ? 0.27 : 0.22)
                UIBezierPath(ovalIn: CGRect(x: left + unit * 0.06, y: middle - side / 2, width: side, height: side)).fill()
            }
        } else {
            let words = NSAttributedString(string: "\(number(at: place, level: level)).", attributes: [.font: font, .foregroundColor: markerColor])
            // Two figures don't run into the words: they start further out.
            let width = words.size().width
            words.draw(at: CGPoint(x: min(left, x + paragraph.headIndent - width - font.pointSize * 0.18), y: baseline - font.ascender))
        }
    }

    /// Which one it is of its list: the ones before it on the same level, as far as something else.
    private func number(at place: Int, level: Int) -> Int {
        guard let storage = textStorage else { return 1 }
        let text = storage.string as NSString
        var count = 1, start = place
        while start > 0 {
            let line = text.paragraphRange(for: NSRange(location: start - 1, length: 0))
            let other = storage.attribute(.slideLevel, at: line.location, effectiveRange: nil) as? Int ?? 0
            let isNumber = storage.attribute(.slideMarker, at: line.location, effectiveRange: nil) as? String == SlideParagraph.Marker.number.rawValue
            if other < level || other == level && !isNumber { break }
            if other == level { count += 1 }
            start = line.location
        }
        return count
    }
}

// MARK: - Laid out

/// Words laid in a box: as big as they can be, down to half, for all of them to fit.
nonisolated final class SlideWords {
    let storage: NSTextStorage
    let lines = SlideLines()
    let container: NSTextContainer
    let scale: Double
    let height: CGFloat
    /// How wide the widest line is.
    let width: CGFloat

    private init(_ paragraphs: [SlideParagraph], _ style: SlideTextStyle, _ palette: DeckPalette, width: CGFloat, scale: Double) {
        self.scale = scale
        storage = NSTextStorage(attributedString: SlideText.string(paragraphs, style: style, palette: palette, scale: scale))
        container = NSTextContainer(size: CGSize(width: max(1, width), height: 100_000))
        container.lineFragmentPadding = 0
        lines.usesFontLeading = false
        lines.addTextContainer(container)
        storage.addLayoutManager(lines)
        lines.markerColor = UIColor(slide: Self.marker(style, palette))
        if let last = paragraphs.last {
            lines.last = (last.level, last.marker)
            lines.lastAttributes = SlideText.attributes(marks: [], level: last.level, marker: last.marker, style: style, palette: palette, scale: scale)
        }
        let used = Self.used(lines, container)
        height = used.height
        self.width = used.width
    }

    /// Bullets are in the accent, except on words that have a color of their own.
    static func marker(_ style: SlideTextStyle, _ palette: DeckPalette) -> UInt32 { style.paint == .theme(.ink) ? palette.accent : style.paint.value(palette) }

    /// What the lines take, without the space after the last one.
    static func used(_ lines: NSLayoutManager, _ container: NSTextContainer) -> CGSize {
        lines.ensureLayout(for: container)
        var bottom: CGFloat = 0, right: CGFloat = 0
        lines.enumerateLineFragments(forGlyphRange: lines.glyphRange(for: container)) { _, used, _, _, _ in
            bottom = max(bottom, used.maxY)
            right = max(right, used.maxX)
        }
        bottom = max(bottom, lines.extraLineFragmentRect.maxY)
        return CGSize(width: right, height: bottom)
    }

    private struct Box: Hashable {
        var paragraphs: [SlideParagraph], style: SlideTextStyle, width: CGFloat, height: CGFloat
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var fits: [Box: Double] = [:]

    /// The words at the size that lets them all in. `isLoose` never makes them smaller.
    static func laid(_ paragraphs: [SlideParagraph], _ style: SlideTextStyle, _ palette: DeckPalette, in size: CGSize, isLoose: Bool = false) -> SlideWords {
        if isLoose { return SlideWords(paragraphs, style, palette, width: size.width, scale: 1) }
        let box = Box(paragraphs: paragraphs, style: style, width: size.width.rounded(), height: size.height.rounded())
        lock.lock()
        let known = Self.fits[box]
        lock.unlock()
        if let known { return SlideWords(paragraphs, style, palette, width: size.width, scale: known) }
        let least = 0.5
        func isIn(_ words: SlideWords) -> Bool { words.height <= size.height + style.size * 0.12 }
        // A word that's too long for the box would be cut in two: first, small enough for that.
        var high = max(least, min(1, longest(paragraphs, style, palette).map { Double(size.width / $0) } ?? 1))
        high = (high * 50).rounded(.down) / 50
        var words = SlideWords(paragraphs, style, palette, width: size.width, scale: high)
        if !isIn(words) {
            // In steps of a fiftieth, so the size doesn't tremble while something's written.
            var low = Int(least * 50), top = Int(high * 50)
            while low < top {
                let middle = (low + top + 1) / 2
                if isIn(SlideWords(paragraphs, style, palette, width: size.width, scale: Double(middle) / 50)) { low = middle } else { top = middle - 1 }
            }
            words = SlideWords(paragraphs, style, palette, width: size.width, scale: Double(low) / 50)
        }
        lock.lock()
        if Self.fits.count > 1200 { Self.fits.removeAll() }
        Self.fits[box] = words.scale
        lock.unlock()
        return words
    }

    /// How wide the longest word is, with its list's indent.
    private static func longest(_ paragraphs: [SlideParagraph], _ style: SlideTextStyle, _ palette: DeckPalette) -> CGFloat? {
        var most: CGFloat?
        for paragraph in paragraphs {
            guard let word = paragraph.text.split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "/" }).max(by: { $0.count < $1.count }), word.count > 7, word.count < 40 else { continue }
            let attributes = SlideText.attributes(marks: [], level: paragraph.level, marker: paragraph.marker, style: style, palette: palette, scale: 1)
            let indent = (attributes[.paragraphStyle] as? NSParagraphStyle)?.headIndent ?? 0
            most = max(most ?? 0, ceil((String(word) as NSString).size(withAttributes: attributes).width) + indent + 1)
        }
        return most
    }

    /// Where the words start in a box, by what they hold on to.
    static func top(_ anchor: SlideAnchor, _ height: CGFloat, in rect: CGRect) -> CGFloat {
        switch anchor {
        case .top: rect.minY
        case .middle: rect.midY - height / 2
        case .bottom: rect.maxY - height
        }
    }

    /// Draws them in the current context. `only`: just one of its paragraphs, for the show.
    func draw(_ anchor: SlideAnchor, in rect: CGRect, only: Int? = nil) {
        let origin = CGPoint(x: rect.minX, y: Self.top(anchor, height, in: rect))
        var glyphs = lines.glyphRange(for: container)
        if let only {
            guard let range = Self.range(of: only, in: storage.string as NSString) else { return }
            glyphs = lines.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        }
        lines.drawBackground(forGlyphRange: glyphs, at: origin)
        lines.drawGlyphs(forGlyphRange: glyphs, at: origin)
    }

    private static func range(of paragraph: Int, in text: NSString) -> NSRange? {
        var start = 0
        for index in 0... {
            guard start < text.length else { return nil }
            let line = text.paragraphRange(for: NSRange(location: start, length: 0))
            if index == paragraph { return line }
            start = NSMaxRange(line)
        }
        return nil
    }
}
#endif
