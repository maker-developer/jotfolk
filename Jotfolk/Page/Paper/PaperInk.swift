#if os(iOS)
import JotfolkCore
import JotfolkDesign
import SwiftUI
import UIKit

/// The two ways to see a document.
enum PaperSight: String {
    /// Across the screen, at a size to read and write.
    case write
    /// On its sheets of paper.
    case sheets
}

extension NSAttributedString.Key {
    /// What a stretch of a document was last dressed with, to dress again only what changed.
    static let paperStamp = NSAttributedString.Key("com.jotfolk.paper.stamp")
}

/// How a document's words are set: its styles turned into fonts, spaces and colors at the size they're
/// seen. On a sheet everything is as on paper, only bigger or smaller; across the screen the body is
/// comfortable to read, what's larger grows less, and the colors follow the dark.
@MainActor
final class PaperInk {
    let setup: PaperSetup
    let sight: PaperSight
    /// Points on screen for each point on paper.
    let scale: CGFloat
    /// The text's width, at this size.
    let width: CGFloat
    private let stamp = Int.random(in: 1...Int.max / 2)
    private var fonts: [FontKey: UIFont] = [:]
    private var looks: [PaperRole: PaperTextStyle] = [:]
    let bodySize: Double

    private struct FontKey: Hashable { var face: PaperFace, size: CGFloat, bold: Bool, italic: Bool }

    /// On paper, `scale` times its true size.
    init(sheets setup: PaperSetup, scale: CGFloat) {
        self.setup = setup
        self.scale = scale
        sight = .sheets
        width = setup.room.width * scale
        bodySize = setup.style(.body).size
    }

    /// Across `width` points of screen, the body `size` points big.
    init(writing setup: PaperSetup, width: CGFloat, size: CGFloat) {
        self.setup = setup
        self.width = width
        sight = .write
        bodySize = setup.style(.body).size
        scale = size / bodySize
    }

    var isPaper: Bool { sight == .sheets }

    /// The same at its true size, for what's worked out there and made bigger or smaller after.
    var onPaper: PaperInk {
        guard isPaper, scale != 1 else { return self }
        if let whole { return whole }
        let ink = PaperInk(sheets: setup, scale: 1)
        ink.zoom = scale
        whole = ink
        return ink
    }
    private var whole: PaperInk?
    private(set) var zoom: CGFloat = 1

    // MARK: Sizes

    /// A size of letter, in points of screen.
    func size(_ size: Double) -> CGFloat {
        guard !isPaper, size > bodySize else { return size * scale }
        return bodySize * scale * pow(size / bodySize, 0.66)
    }

    /// A space, in points of screen.
    func space(_ points: Double) -> CGFloat { points * scale }

    /// How far in each level of a list goes.
    var step: CGFloat { space(bodySize * 1.75) }
    /// Between a panel's edge and its words, above and below.
    var panelPad: CGFloat { space(bodySize * 0.65) }

    func style(_ role: PaperRole) -> PaperTextStyle {
        if let known = looks[role] { return known }
        let style = setup.style(role)
        looks[role] = style
        return style
    }

    func style(of line: PaperLine) -> PaperTextStyle { line.look.applied(to: style(line.role)) }

    /// Where a line's words begin and end.
    func insets(_ line: PaperLine) -> (left: CGFloat, right: CGFloat) {
        let style = style(line.role), inset = space(style.inset)
        guard !line.isList else { return (inset + step * CGFloat(line.indent + 1), 0) }
        return (inset + step * CGFloat(line.indent), line.role == .body ? 0 : inset)
    }

    // MARK: Colors

    func color(_ hex: UInt32) -> UIColor { isPaper ? Self.plain(hex) : Self.adapting(hex) }

    /// One of the app's colors, as it is on white paper or as the screen has it.
    func color(_ color: Color) -> UIColor {
        let color = UIColor(color)
        return isPaper ? color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)) : color
    }

    var hairline: UIColor { isPaper ? Self.plain(0xCFD2D8) : UIColor(Theme.line) }
    var panel: UIColor { isPaper ? Self.plain(0xF4F5F7) : UIColor(Theme.paper) }
    var quiet: UIColor { isPaper ? Self.plain(0x676A71) : UIColor(Theme.graphite) }

    static func plain(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    /// The same ink on a dark screen: black turns into the app's own, grays into its gray, and a color
    /// too dark to read there is lit.
    static func adapting(_ hex: UInt32) -> UIColor {
        let light = plain(hex)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
        light.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        let dark: UIColor
        if saturation < 0.2 || brightness < 0.18 {
            dark = UIColor(brightness < 0.24 ? Theme.ink : brightness < 0.36 ? Theme.ink2 : Theme.graphite).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        } else {
            dark = UIColor(hue: hue, saturation: min(saturation, 0.62), brightness: max(brightness, 0.92), alpha: 1)
        }
        // Black on the screen's own white is the app's ink too.
        let day = saturation < 0.2 && brightness < 0.12 ? UIColor(Theme.ink).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)) : light
        return UIColor { $0.userInterfaceStyle == .dark ? dark : day }
    }

    // MARK: Letters

    func font(_ face: PaperFace, _ size: CGFloat, bold: Bool = false, italic: Bool = false) -> UIFont {
        let key = FontKey(face: face, size: size, bold: bold, italic: italic)
        if let known = fonts[key] { return known }
        let font = Self.font(face, size, bold: bold, italic: italic, onScreen: !isPaper)
        fonts[key] = font
        return font
    }

    /// A face at a size, or the system's nearest when the device doesn't have it.
    static func font(_ face: PaperFace, _ size: CGFloat, bold: Bool, italic: Bool, onScreen: Bool = false) -> UIFont {
        var traits: UIFontDescriptor.SymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        // Courier is too thin to read lit from behind.
        if face == .courier, onScreen { return .monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular) }
        let base = UIFontDescriptor(fontAttributes: [.family: face.family])
        if let descriptor = base.withSymbolicTraits(traits) {
            let font = UIFont(descriptor: descriptor, size: size)
            if font.familyName == face.family { return font }
        }
        let system = UIFont.systemFont(ofSize: size).fontDescriptor
        let near = (face.isSerif ? system.withDesign(.serif) : face == .courier ? system.withDesign(.monospaced) : system) ?? system
        return UIFont(descriptor: near.withSymbolicTraits(traits) ?? near, size: size)
    }

    func font(of style: PaperTextStyle, _ marks: TextMarks = []) -> UIFont {
        let isBold = style.isBold || marks.contains(.bold), isItalic = style.isItalic || marks.contains(.italic)
        let points = size(marks.size ?? style.size)
        let isRaised = marks.contains(.superscript) || marks.contains(.subscript)
        return font(marks.face ?? style.face, isRaised ? points * 0.66 : points, bold: isBold, italic: isItalic)
    }

    // MARK: Attributes

    /// How a line's paragraph sits. The spaces above and below are the galley's: it knows what's beside it.
    func paragraph(_ line: PaperLine, _ style: PaperTextStyle) -> NSParagraphStyle {
        let result = NSMutableParagraphStyle()
        result.alignment = switch style.align {
        case .left: .natural
        case .center: .center
        case .right: .right
        case .justify: .justified
        }
        result.lineBreakStrategy = []
        result.tabStops = []
        result.defaultTabInterval = space(36)
        guard line.object == nil else { return result }
        let insets = insets(line)
        result.lineHeightMultiple = max(0.7, style.line)
        result.headIndent = insets.left
        result.firstLineHeadIndent = line.isList ? insets.left : max(0, insets.left + space(style.firstLine))
        result.tailIndent = insets.right > 0 ? -insets.right : 0
        // On a narrow screen justified words would be left far apart.
        if !isPaper, style.align == .justify { result.hyphenationFactor = 0.9 }
        return result
    }

    /// What a stretch of a line with some marks is written with.
    func attributes(_ line: PaperLine, _ marks: TextMarks = []) -> [NSAttributedString.Key: Any] {
        dresser(line)(marks)
    }

    /// The same for many stretches of one line.
    func dresser(_ line: PaperLine) -> (TextMarks) -> [NSAttributedString.Key: Any] {
        let style = style(of: line), paragraph = paragraph(line, style), stamp = stamp(line)
        let isDone = line.type == .todo && line.isChecked && line.isList
        let ink = line.isFixed ? color(Theme.accent) : isDone ? quiet : color(style.color)
        return { [self] marks in
            let font = font(of: style, marks)
            var result: [NSAttributedString.Key: Any] = [
                .font: font, .paragraphStyle: paragraph, .foregroundColor: ink, .jotMarks: marks.rawValue, .paperStamp: stamp &+ marks.rawValue,
            ]
            if style.tracking != 0 { result[.kern] = space(style.tracking) }
            if marks.contains(.underline) { result[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            if marks.contains(.strikethrough) || isDone {
                result[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                if isDone { result[.strikethroughColor] = quiet }
            }
            if marks.contains(.highlight) { result[.backgroundColor] = color(Theme.marker) }
            if marks.contains(.date) { result[.foregroundColor] = color(Theme.accent) }
            if let color = marks.color { result[.foregroundColor] = self.color(color.ink) }
            if let color = marks.background { result[.backgroundColor] = self.color(color.fill) }
            let points = size(marks.size ?? style.size)
            if marks.contains(.superscript) { result[.baselineOffset] = points * 0.33 } else if marks.contains(.subscript) { result[.baselineOffset] = -points * 0.14 }
            return result
        }
    }

    /// Changes with anything that changes how a line looks.
    private func stamp(_ line: PaperLine) -> Int {
        var hasher = Hasher()
        hasher.combine(stamp)
        hasher.combine(line.type)
        hasher.combine(line.look)
        hasher.combine(line.indent)
        hasher.combine(line.isFixed)
        hasher.combine(line.isChecked)
        return hasher.finalize() & ~0xFFF_FFFF
    }

    /// A line as it goes in the text, its end included.
    func text(_ line: PaperLine, attachment: (PaperLine) -> NSTextAttachment) -> NSAttributedString {
        let dress = dresser(line), shown = line.shown
        let result = NSMutableAttributedString(string: shown + "\n", attributes: dress([]))
        if line.object != nil {
            result.addAttribute(.attachment, value: attachment(line), range: NSRange(location: 0, length: 1))
            return result
        }
        let length = result.length - 1
        for run in line.rich.runs where run.location < length && run.location >= 0 && run.length > 0 {
            result.setAttributes(dress(run.marks), range: NSRange(location: run.location, length: min(run.length, length - run.location)))
        }
        // The end of the line is as big as what comes before it, so an empty one keeps its height.
        if length > 0, let last = line.rich.runs.last, last.location + last.length >= length { result.setAttributes(dress(last.marks), range: NSRange(location: length, length: 1)) }
        return result
    }
}

extension RichText {
    /// Each stretch of a text of `length` with one set of marks, whole: also the ones without any.
    func stretches(_ length: Int) -> [(range: NSRange, marks: TextMarks)] {
        var result: [(NSRange, TextMarks)] = []
        var at = 0
        for run in runs.sorted(by: { $0.location < $1.location }) {
            let start = max(run.location, at), end = min(run.location + run.length, length)
            guard end > start else { continue }
            if start > at { result.append((NSRange(location: at, length: start - at), [])) }
            result.append((NSRange(location: start, length: end - start), run.marks))
            at = end
        }
        if at < length { result.append((NSRange(location: at, length: length - at), [])) }
        return result
    }

    /// The marks of a part of a text changed one by one.
    func changing(_ range: Range<Int>, length: Int, _ change: (TextMarks) -> TextMarks) -> RichText {
        let range = range.clamped(to: 0..<max(length, 0))
        guard !range.isEmpty else { return self }
        var perUnit = [TextMarks](repeating: [], count: length)
        for (stretch, marks) in stretches(length) { for at in stretch.location..<NSMaxRange(stretch) { perUnit[at] = range.contains(at) ? change(marks) : marks } }
        return RichText(perUnit: perUnit)
    }
}
#endif
