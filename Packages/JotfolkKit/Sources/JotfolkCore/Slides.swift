import Foundation

// A presentation, like PowerPoint's. A page is one when it has a `.deck` block, which holds how it's
// set up; each `.slide` block after it is a slide, so two people can work on different ones, and
// moving one moves a block. A slide's photos and what's drawn on it by hand live in the block's
// canvas, as a drawing's do (`PageCanvas.pictures`, by key, and `PageCanvas.drawing`).
//
// Everything's measured in points on a canvas 960 wide (720 in the old 4:3 shape) and 540 tall:
// PowerPoint's own sizes, so a 24-point word is a 24-point word there too.

// MARK: - Setup

public enum DeckShape: String, Codable, CaseIterable, Sendable {
    case wide, classic
    public var width: Double { self == .wide ? 960 : 720 }
    public var height: Double { 540 }
}

/// How one slide gives way to the next.
public enum SlideTransition: String, Codable, CaseIterable, Sendable {
    case none, dissolve, push, cover, zoom
    /// What both slides have (the same id) travels from its place in one to its place in the other.
    case morph
}

public struct DeckSetup: Codable, Hashable, Sendable {
    public var theme: DeckTheme
    public var shape: DeckShape
    /// The accent over the theme's own, as 0xRRGGBB.
    public var accent: UInt32?
    public var transition: SlideTransition
    public var showsNumbers: Bool
    public var footer: String

    public init(theme: DeckTheme = .paper, shape: DeckShape = .wide, accent: UInt32? = nil, transition: SlideTransition = .dissolve, showsNumbers: Bool = false, footer: String = "") {
        self.theme = theme; self.shape = shape; self.accent = accent; self.transition = transition; self.showsNumbers = showsNumbers; self.footer = footer
    }

    private enum CodingKeys: String, CodingKey { case theme, shape, accent, transition, showsNumbers = "numbers", footer }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(theme: (try? c.decodeIfPresent(DeckTheme.self, forKey: .theme)) ?? .paper,
                  shape: (try? c.decodeIfPresent(DeckShape.self, forKey: .shape)) ?? .wide,
                  accent: try? c.decodeIfPresent(UInt32.self, forKey: .accent),
                  transition: (try? c.decodeIfPresent(SlideTransition.self, forKey: .transition)) ?? .dissolve,
                  showsNumbers: (try? c.decodeIfPresent(Bool.self, forKey: .showsNumbers)) ?? false,
                  footer: (try? c.decodeIfPresent(String.self, forKey: .footer)) ?? "")
    }

    /// The theme's colors with the deck's own accent.
    public func palette(_ layout: SlideLayout) -> DeckPalette {
        var palette = layout.isCover ? theme.cover : theme.palette
        guard let accent else { return palette }
        // A cover painted in the accent is painted in the new one.
        if palette.background == theme.palette.accent { palette.background = accent } else { palette.accent = accent }
        return palette
    }
}

// MARK: - Color

/// A theme's colors, each as 0xRRGGBB.
public struct DeckPalette: Hashable, Sendable {
    public var background: UInt32
    public var ink: UInt32
    /// Subtitles, captions, numbers.
    public var soft: UInt32
    /// Behind cards, tables and photos still to come.
    public var surface: UInt32
    public var accent: UInt32
    public var second: UInt32
    public var third: UInt32
    public var fourth: UInt32

    public subscript(slot: SlidePaint.Slot) -> UInt32 {
        switch slot {
        case .background: background
        case .ink: ink
        case .soft: soft
        case .surface: surface
        case .accent: accent
        case .second: second
        case .third: third
        case .fourth: fourth
        }
    }

    /// The colors of a chart's lines and bars, in order.
    public var series: [UInt32] { [accent, second, third, fourth, soft, ink] }
}

/// A color on a slide: one of the theme's, which changes with it, or one of its own. Kept as text:
/// "accent", or "#C2455A".
public enum SlidePaint: Hashable, Sendable, Codable {
    public enum Slot: String, CaseIterable, Sendable { case background, ink, soft, surface, accent, second, third, fourth }
    case theme(Slot)
    case hex(UInt32)

    public init?(_ text: String) {
        if let slot = Slot(rawValue: text) { self = .theme(slot); return }
        let digits = text.hasPrefix("#") ? String(text.dropFirst()) : text
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self = .hex(value)
    }

    public var text: String {
        switch self {
        case .theme(let slot): slot.rawValue
        case .hex(let value): "#" + OfficeXML.hex(value)
        }
    }

    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        self = SlidePaint(text) ?? .theme(.ink)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(text)
    }

    public func value(_ palette: DeckPalette) -> UInt32 {
        switch self {
        case .theme(let slot): palette[slot]
        case .hex(let value): value
        }
    }
}

// MARK: - Themes

/// A way for a whole presentation to look: colors for its slides and for its covers, two faces, and
/// what's painted behind.
public enum DeckTheme: String, Codable, CaseIterable, Sendable {
    case paper, swiss, night, ocean, chalk, clay, mint, berry

    public var palette: DeckPalette {
        switch self {
        case .paper: DeckPalette(background: 0xFBF8F2, ink: 0x24211C, soft: 0x7B7469, surface: 0xF0EADF, accent: 0x2F5FB3, second: 0xD2603F, third: 0xE2A63B, fourth: 0x5B8F6C)
        case .swiss: DeckPalette(background: 0xFFFFFF, ink: 0x0E0E10, soft: 0x71747B, surface: 0xF2F2F3, accent: 0xE1251B, second: 0x0E0E10, third: 0x8C9099, fourth: 0xF0B323)
        case .night: DeckPalette(background: 0x0F1218, ink: 0xF1F3F7, soft: 0x98A1B0, surface: 0x1C212B, accent: 0x6FA6FF, second: 0xFF8E6B, third: 0xFFD166, fourth: 0x62D3A8)
        case .ocean: DeckPalette(background: 0xF6F9FC, ink: 0x10263F, soft: 0x5F7389, surface: 0xE5EDF5, accent: 0x0F4C81, second: 0x2A9DB5, third: 0xF2A541, fourth: 0xDB5461)
        case .chalk: DeckPalette(background: 0x21392F, ink: 0xF4F1E6, soft: 0xA9BDB1, surface: 0x2C4A3E, accent: 0xF3C650, second: 0xF08A7B, third: 0x8FD0E8, fourth: 0xC8E08C)
        case .clay: DeckPalette(background: 0xF7EEE5, ink: 0x35241C, soft: 0x8B7265, surface: 0xECDDCF, accent: 0xB0502C, second: 0x3D6B63, third: 0xD99A3D, fourth: 0x7A4B66)
        case .mint: DeckPalette(background: 0xF3FAF7, ink: 0x12332B, soft: 0x5D7B72, surface: 0xDFF0E9, accent: 0x16876A, second: 0xF0874E, third: 0x3E7CB1, fourth: 0xF2C14E)
        case .berry: DeckPalette(background: 0xFDF6F8, ink: 0x331422, soft: 0x886674, surface: 0xF6E3EA, accent: 0xA3275B, second: 0x54428E, third: 0xE98A4F, fourth: 0x3E8E8B)
        }
    }

    /// The colors of the first slide, of a section's and of the last.
    public var cover: DeckPalette {
        var p = palette
        switch self {
        case .paper: p.surface = 0xEBE3D4
        case .swiss: p.background = 0xE1251B; p.ink = 0xFFFFFF; p.soft = 0xFFD9D6; p.surface = 0xC41C13; p.accent = 0x0E0E10
        case .night: p.background = 0x0B0D12; p.surface = 0x171B24
        case .ocean: p.background = 0x0F4C81; p.ink = 0xFFFFFF; p.soft = 0xC4D9EC; p.surface = 0x0B3D69; p.accent = 0xF2A541
        case .chalk: p.background = 0x1A2E26
        case .clay: p.background = 0xB0502C; p.ink = 0xFFF6EE; p.soft = 0xF5D3C2; p.surface = 0x98431F; p.accent = 0xF3C98B
        case .mint: p.background = 0x12332B; p.ink = 0xF1FBF7; p.soft = 0xA5CCBF; p.surface = 0x1C463C; p.accent = 0x4FD1A5
        case .berry: p.background = 0x5A1636; p.ink = 0xFFF3F7; p.soft = 0xE3B3C6; p.surface = 0x701F46; p.accent = 0xF59AB8
        }
        return p
    }

    public var headFace: PaperFace {
        switch self {
        case .paper: .georgia
        case .swiss: .helvetica
        case .night, .ocean, .mint: .avenir
        case .chalk: .trebuchet
        case .clay: .baskerville
        case .berry: .palatino
        }
    }

    public var bodyFace: PaperFace {
        switch self {
        case .paper, .swiss, .berry: .helvetica
        case .night, .ocean, .mint, .clay: .avenir
        case .chalk: .trebuchet
        }
    }

    public var hasBoldHeads: Bool { [.swiss, .night, .ocean, .mint, .chalk].contains(self) }

    /// What's painted behind everything on a layout's slides, back to front. It isn't on the slide:
    /// it can't be touched, and in PowerPoint it's in the layout.
    public func decor(_ layout: SlideLayout, _ shape: DeckShape) -> [SlideItem] {
        let w = shape.width, h = shape.height
        func paint(_ shape: BoardShape, _ x: Double, _ y: Double, _ width: Double, _ height: Double, _ fill: SlidePaint, angle: Double = 0, opacity: Double = 1) -> SlideItem {
            var item = SlideItem(.shape, frame: BoardRect(x: x, y: y, width: width, height: height))
            item.shape = shape
            item.fill = fill
            item.angle = angle
            item.opacity = opacity
            return item
        }
        guard layout.isCover else { return [] }
        let isOpening = layout != .section
        switch self {
        case .paper:
            // Three cut papers resting on the corner.
            return isOpening
                ? [paint(.ellipse, w - 330, h - 250, 420, 420, .theme(.accent)), paint(.ellipse, w - 150, h - 380, 230, 230, .theme(.third)), paint(.rectangle, w - 420, h - 96, 190, 150, .theme(.second), angle: -0.14)]
                : [paint(.ellipse, w - 210, h - 190, 300, 300, .theme(.surface))]
        case .swiss:
            return isOpening ? [paint(.rectangle, w - 116, 0, 116, 116, .theme(.accent))] : [paint(.rectangle, w - 58, 0, 58, 58, .theme(.accent))]
        case .night:
            return [paint(.ellipse, w - 300, -170, 470, 470, .theme(.accent), opacity: 0.20), paint(.ellipse, w - 190, 60, 260, 260, .theme(.second), opacity: isOpening ? 0.22 : 0.12)]
        case .ocean:
            return [paint(.ellipse, -180, h - 120, w + 360, 460, .theme(.surface)), paint(.ellipse, w * 0.42, h - 74, w, 420, .theme(.second), opacity: isOpening ? 0.75 : 0.4)]
        case .chalk:
            return isOpening ? [paint(.ellipse, w - 210, h - 210, 130, 130, .theme(.accent)), paint(.triangle, w - 300, h - 160, 110, 100, .theme(.second)), paint(.rectangle, w - 130, h - 300, 84, 84, .theme(.third), angle: 0.2)] : []
        case .clay:
            return [paint(.ellipse, w - 260, -120, 380, 380, .theme(.surface)), paint(.ellipse, w - 150, h - 140, 250, 250, .theme(.accent), opacity: isOpening ? 1 : 0.35)]
        case .mint:
            return [paint(.pill, w - 230, -90, 130, 420, .theme(.accent), angle: 0.5, opacity: isOpening ? 0.9 : 0.35), paint(.pill, w - 90, 30, 110, 420, .theme(.second), angle: 0.5, opacity: isOpening ? 0.9 : 0.25)]
        case .berry:
            return [paint(.ellipse, w - 280, h - 300, 440, 440, .theme(.surface)), paint(.ellipse, w - 170, h - 190, 230, 230, .theme(.accent), opacity: isOpening ? 0.9 : 0.35)]
        }
    }
}

// MARK: - Layouts

/// What a slide is for. Its places (`SlideRole`) come from it and from the theme.
public enum SlideLayout: String, Codable, CaseIterable, Sendable {
    case title, section, content, twoColumns, comparison, pictureRight, pictureLeft, pictureFull
    case number, quote, table, chart, titleOnly, closing, blank

    /// Wears the theme's cover colors.
    public var isCover: Bool { [.title, .section, .closing].contains(self) }

    /// The places it has, in reading order.
    public var roles: [SlideRole] {
        switch self {
        case .title, .closing: [.title, .subtitle]
        case .section: [.title, .subtitle]
        case .content: [.title, .body]
        case .twoColumns: [.title, .left, .right]
        case .comparison: [.title, .leftTitle, .left, .rightTitle, .right]
        case .pictureRight, .pictureLeft: [.title, .body, .picture]
        case .pictureFull: [.picture, .title]
        case .number: [.number, .caption, .title]
        case .quote: [.quote, .author]
        case .table: [.title, .table]
        case .chart: [.title, .chart]
        case .titleOnly: [.title]
        case .blank: []
        }
    }

    /// Where each of its places is.
    public func frame(_ role: SlideRole, _ shape: DeckShape) -> BoardRect? {
        guard roles.contains(role) else { return nil }
        let w = shape.width, side = shape == .wide ? 60.0 : 44.0, gap = 28.0
        let text = w - side * 2, half = (text - gap) / 2
        func rect(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> BoardRect { BoardRect(x: x, y: y, width: width, height: height) }
        // The picture layouts give it the whole edge of the slide.
        let picture = (w * 0.44).rounded()
        switch (self, role) {
        case (.title, .title), (.closing, .title): return rect(side, 132, w * 0.70 - side, 190)
        case (.title, .subtitle), (.closing, .subtitle): return rect(side, 334, w * 0.60 - side, 72)
        case (.section, .title): return rect(side, 172, w * 0.72 - side, 130)
        case (.section, .subtitle): return rect(side, 312, w * 0.62 - side, 64)
        case (.pictureFull, .picture): return rect(0, 0, w, 540)
        case (.pictureFull, .title): return rect(side, 392, text, 92)
        case (.pictureRight, .picture): return rect(w - picture, 0, picture, 540)
        case (.pictureLeft, .picture): return rect(0, 0, picture, 540)
        case (.pictureRight, .title): return rect(side, 44, w - picture - side - 36, 96)
        case (.pictureRight, .body): return rect(side, 156, w - picture - side - 36, 330)
        case (.pictureLeft, .title): return rect(picture + 36, 44, w - picture - side - 36, 96)
        case (.pictureLeft, .body): return rect(picture + 36, 156, w - picture - side - 36, 330)
        case (.number, .title): return rect(side, 44, text, 44)
        case (.number, .number): return rect(side, 136, text, 196)
        case (.number, .caption): return rect(side, 346, min(text, 640), 110)
        case (.quote, .quote): return rect(side + 24, 116, text - 48, 240)
        case (.quote, .author): return rect(side + 24, 376, text - 48, 44)
        case (_, .title): return rect(side, 38, text, 78)
        case (_, .body), (_, .table), (_, .chart): return rect(side, 134, text, 350)
        case (.comparison, .leftTitle): return rect(side, 130, half, 38)
        case (.comparison, .rightTitle): return rect(side + half + gap, 130, half, 38)
        case (.comparison, .left): return rect(side, 174, half, 310)
        case (.comparison, .right): return rect(side + half + gap, 174, half, 310)
        case (_, .left): return rect(side, 134, half, 350)
        case (_, .right): return rect(side + half + gap, 134, half, 350)
        default: return nil
        }
    }

    /// Where the number and the footer go, when they're shown.
    public static func numberFrame(_ shape: DeckShape) -> BoardRect { BoardRect(x: shape.width - 104, y: 500, width: 60, height: 22) }
    public static func footerFrame(_ shape: DeckShape) -> BoardRect { BoardRect(x: shape == .wide ? 60 : 44, y: 500, width: shape.width * 0.6, height: 22) }
}

/// One of a layout's places. What fills it follows the layout and the theme until it's moved.
public enum SlideRole: String, Codable, CaseIterable, Sendable {
    case title, subtitle, body, left, right, leftTitle, rightTitle, picture, number, caption, quote, author, table, chart
}

/// How the words of a place look, before anything of their own.
public struct SlideTextStyle: Hashable, Sendable {
    public var face: PaperFace
    public var size: Double
    public var isBold = false
    public var isItalic = false
    public var paint: SlidePaint = .theme(.ink)
    public var align: PaperAlign = .left
    public var anchor: SlideAnchor = .top
    /// How many times the face's own line height.
    public var line: Double = 1.1
    /// Space after each paragraph, in points.
    public var after: Double = 0
    public var tracking: Double = 0
}

/// Where words sit in their box.
public enum SlideAnchor: String, Codable, CaseIterable, Sendable { case top, middle, bottom }

extension DeckSetup {
    /// The style of a place in a layout; `nil` is a text box of its own.
    public func style(_ role: SlideRole?, in layout: SlideLayout) -> SlideTextStyle {
        let head = theme.headFace, body = theme.bodyFace, bold = theme.hasBoldHeads
        switch (role, layout) {
        case (.title, .title), (.title, .closing):
            return SlideTextStyle(face: head, size: 54, isBold: bold, anchor: .bottom, line: 1.0, tracking: -0.8)
        case (.title, .section): return SlideTextStyle(face: head, size: 44, isBold: bold, anchor: .bottom, line: 1.0, tracking: -0.6)
        case (.title, .pictureFull): return SlideTextStyle(face: head, size: 38, isBold: bold, paint: .hex(0xFFFFFF), anchor: .bottom, line: 1.0, tracking: -0.4)
        case (.title, .number): return SlideTextStyle(face: body, size: 20, isBold: true, paint: .theme(.soft))
        case (.title, _): return SlideTextStyle(face: head, size: 34, isBold: bold, anchor: .bottom, line: 1.0, tracking: -0.4)
        case (.subtitle, _): return SlideTextStyle(face: body, size: 22, paint: .theme(.soft), line: 1.2)
        case (.leftTitle, _), (.rightTitle, _): return SlideTextStyle(face: body, size: 21, isBold: true, paint: .theme(.accent), anchor: .bottom)
        case (.number, _): return SlideTextStyle(face: head, size: 150, isBold: bold, paint: .theme(.accent), anchor: .bottom, line: 0.95, tracking: -4)
        case (.caption, _): return SlideTextStyle(face: body, size: 26, line: 1.2)
        case (.quote, _): return SlideTextStyle(face: head, size: 38, isItalic: head.isSerif, anchor: .bottom, line: 1.15, tracking: -0.2)
        case (.author, _): return SlideTextStyle(face: body, size: 20, paint: .theme(.soft))
        case (.left, _), (.right, _): return SlideTextStyle(face: body, size: 21, line: 1.2, after: 9)
        case (.body, .pictureLeft), (.body, .pictureRight): return SlideTextStyle(face: body, size: 21, line: 1.2, after: 9)
        case (.body, _): return SlideTextStyle(face: body, size: 24, line: 1.2, after: 11)
        case (.table, _): return SlideTextStyle(face: body, size: 17, anchor: .middle, line: 1.15)
        case (.chart, _): return SlideTextStyle(face: body, size: 14, paint: .theme(.soft))
        case (.picture, _), (nil, _): return SlideTextStyle(face: body, size: 22, line: 1.15)
        }
    }

    /// The style an item's words have in the end: its place's, with its own changes over it.
    public func style(of item: SlideItem, in layout: SlideLayout) -> SlideTextStyle {
        var style = style(item.role, in: layout)
        // In a shape, words go in the middle and in a color that's read on it.
        if item.kind == .shape {
            style.align = .center
            style.anchor = .middle
            style.paint = item.fill.map { .hex(SlideInk.over($0.value(palette(layout)))) } ?? .theme(.ink)
        }
        if let size = item.size { style.size = size }
        if let face = item.face { style.face = face }
        if let bold = item.isBold { style.isBold = bold }
        if let paint = item.paint { style.paint = paint }
        if let align = item.align { style.align = align }
        if let anchor = item.anchor { style.anchor = anchor }
        return style
    }

    /// Where an item is: its own place once it's been moved, else its layout's.
    public func frame(of item: SlideItem, in layout: SlideLayout) -> BoardRect {
        item.frame ?? item.role.flatMap { layout.frame($0, shape) } ?? BoardRect(x: shape.width / 2 - 140, y: 230, width: 280, height: 80)
    }
}

public enum SlideInk {
    /// Black or white, whichever is read better on a color.
    public static func over(_ color: UInt32) -> UInt32 {
        func part(_ shift: UInt32) -> Double {
            let c = Double((color >> shift) & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let light = 0.2126 * part(16) + 0.7152 * part(8) + 0.0722 * part(0)
        return light > 0.36 ? 0x15161A : 0xFFFFFF
    }
}

// MARK: - What's on a slide

public struct SlideParagraph: Codable, Hashable, Sendable {
    public enum Marker: String, Codable, Sendable { case none, bullet, number }
    public var text: String
    public var rich: RichText
    /// How deep in the list, 0 to 4.
    public var level: Int
    public var marker: Marker

    public init(_ text: String, rich: RichText = .empty, level: Int = 0, marker: Marker = .none) {
        self.text = text; self.rich = rich; self.level = level; self.marker = marker
    }

    private enum CodingKeys: String, CodingKey { case text = "t", rich = "r", level = "l", marker = "m" }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init((try? c.decodeIfPresent(String.self, forKey: .text)) ?? "", rich: (try? c.decodeIfPresent(RichText.self, forKey: .rich)) ?? .empty,
                  level: min(max((try? c.decodeIfPresent(Int.self, forKey: .level)) ?? 0, 0), 4), marker: (try? c.decodeIfPresent(Marker.self, forKey: .marker)) ?? .none)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(text, forKey: .text)
        if !rich.isEmpty { try c.encode(rich, forKey: .rich) }
        if level != 0 { try c.encode(level, forKey: .level) }
        if marker != .none { try c.encode(marker, forKey: .marker) }
    }
}

/// A chart with its own numbers. It's written as a real chart in PowerPoint, whose numbers open in Excel.
public struct SlideChart: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case columns, bars, line, area, pie, donut }
    public struct Series: Codable, Hashable, Sendable {
        public var name: String
        public var values: [Double?]
        public init(name: String, values: [Double?]) { self.name = name; self.values = values }
    }
    public var kind: Kind
    public var labels: [String]
    public var series: [Series]
    public var showsValues: Bool

    public init(kind: Kind = .columns, labels: [String] = [], series: [Series] = [], showsValues: Bool = true) {
        self.kind = kind; self.labels = labels; self.series = series; self.showsValues = showsValues
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(kind: (try? c.decodeIfPresent(Kind.self, forKey: .kind)) ?? .columns, labels: (try? c.decodeIfPresent([String].self, forKey: .labels)) ?? [],
                  series: (try? c.decodeIfPresent([Series].self, forKey: .series)) ?? [], showsValues: (try? c.decodeIfPresent(Bool.self, forKey: .showsValues)) ?? true)
    }

    public var isEmpty: Bool { labels.isEmpty || series.allSatisfy { $0.values.allSatisfy { $0 == nil } } }
}

public enum SlideItemKind: String, Codable, CaseIterable, Sendable { case text, shape, line, picture, table, chart }

public struct SlideItem: Codable, Hashable, Identifiable, Sendable {
    /// Unique in its slide. A copied slide keeps them, which is what `morph` follows.
    public var id: UUID
    public var kindRaw: String
    /// The place it fills in its slide's layout.
    public var role: SlideRole?
    /// `nil` while it stays where its layout puts it.
    public var frame: BoardRect?
    /// Radians, clockwise, around its center.
    public var angle = 0.0
    public var opacity = 1.0

    // Words: in a text, in a shape, and what a picture shows.
    public var paragraphs: [SlideParagraph] = []
    public var size: Double?
    public var face: PaperFace?
    public var isBold: Bool?
    public var paint: SlidePaint?
    public var align: PaperAlign?
    public var anchor: SlideAnchor?

    // Shapes, lines and the back of a text.
    public var shape: BoardShape = .rectangle
    public var fill: SlidePaint?
    public var stroke: SlidePaint?
    public var strokeWidth = 0.0
    public var isDashed = false
    /// How round a rectangle's corners are, in points; a picture's too.
    public var corner = 0.0
    /// A line goes from its frame's top left to its bottom right, or from bottom left to top right.
    public var isRising = false
    public var hasHead = false

    /// The key of its photo in the slide's canvas.
    public var picture: String?
    /// The whole photo is seen, instead of it filling its frame.
    public var fits = false
    public var table: TableContent?
    public var chart: SlideChart?

    /// When it comes in, once the slide is there: 1 with the first touch… `nil`, with the slide.
    public var step: Int?
    /// Its paragraphs come one by one, each with a touch, from `step` on.
    public var stepsLines = false

    public var kind: SlideItemKind { SlideItemKind(rawValue: kindRaw) ?? .text }

    public init(id: UUID = UUID(), _ kind: SlideItemKind, role: SlideRole? = nil, frame: BoardRect? = nil, paragraphs: [SlideParagraph] = []) {
        self.id = id
        kindRaw = kind.rawValue
        self.role = role
        self.frame = frame
        self.paragraphs = paragraphs
    }

    /// Its words, a line per paragraph.
    public var text: String { paragraphs.map(\.text).joined(separator: "\n") }

    /// A place still waiting for something.
    public var isEmpty: Bool {
        switch kind {
        case .text: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .picture: picture == nil
        case .table: table?.isEmpty ?? true
        case .chart: chart?.isEmpty ?? true
        case .shape, .line: false
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id, kindRaw = "k", role, frame = "f", angle = "a", opacity = "o", paragraphs = "p", size = "z", face = "face", isBold = "b", paint = "ink", align, anchor
        case shape = "s", fill, stroke, strokeWidth = "sw", isDashed = "d", corner = "c", isRising = "up", hasHead = "h", picture = "img", fits = "fit", table, chart
        case step, stepsLines = "lines"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys) -> T? { (try? c.decodeIfPresent(T.self, forKey: key)) ?? nil }
        self.init(id: read(.id) ?? UUID(), .text)
        kindRaw = read(.kindRaw) ?? kindRaw
        role = read(.role); frame = read(.frame); angle = read(.angle) ?? 0; opacity = read(.opacity) ?? 1
        paragraphs = read(.paragraphs) ?? []; size = read(.size); face = read(.face); isBold = read(.isBold); paint = read(.paint); align = read(.align); anchor = read(.anchor)
        shape = read(.shape) ?? .rectangle; fill = read(.fill); stroke = read(.stroke); strokeWidth = read(.strokeWidth) ?? 0; isDashed = read(.isDashed) ?? false
        corner = read(.corner) ?? 0; isRising = read(.isRising) ?? false; hasHead = read(.hasHead) ?? false
        picture = read(.picture); fits = read(.fits) ?? false; table = read(.table); chart = read(.chart)
        step = read(.step); stepsLines = read(.stepsLines) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kindRaw, forKey: .kindRaw)
        try c.encodeIfPresent(role, forKey: .role)
        try c.encodeIfPresent(frame, forKey: .frame)
        if angle != 0 { try c.encode(angle, forKey: .angle) }
        if opacity != 1 { try c.encode(opacity, forKey: .opacity) }
        if !paragraphs.isEmpty { try c.encode(paragraphs, forKey: .paragraphs) }
        try c.encodeIfPresent(size, forKey: .size)
        try c.encodeIfPresent(face, forKey: .face)
        try c.encodeIfPresent(isBold, forKey: .isBold)
        try c.encodeIfPresent(paint, forKey: .paint)
        try c.encodeIfPresent(align, forKey: .align)
        try c.encodeIfPresent(anchor, forKey: .anchor)
        if kind == .shape { try c.encode(shape, forKey: .shape) }
        try c.encodeIfPresent(fill, forKey: .fill)
        try c.encodeIfPresent(stroke, forKey: .stroke)
        if strokeWidth != 0 { try c.encode(strokeWidth, forKey: .strokeWidth) }
        if isDashed { try c.encode(true, forKey: .isDashed) }
        if corner != 0 { try c.encode(corner, forKey: .corner) }
        if isRising { try c.encode(true, forKey: .isRising) }
        if hasHead { try c.encode(true, forKey: .hasHead) }
        try c.encodeIfPresent(picture, forKey: .picture)
        if fits { try c.encode(true, forKey: .fits) }
        try c.encodeIfPresent(table, forKey: .table)
        try c.encodeIfPresent(chart, forKey: .chart)
        try c.encodeIfPresent(step, forKey: .step)
        if stepsLines { try c.encode(true, forKey: .stepsLines) }
    }
}

public struct Slide: Codable, Hashable, Sendable {
    public var layout: SlideLayout
    /// Back to front.
    public var items: [SlideItem]
    /// What to say, for whoever presents.
    public var notes: String
    /// Over the theme's own.
    public var background: SlidePaint?
    /// Skipped when presenting.
    public var isHidden: Bool
    /// How it comes in, over the deck's own.
    public var transition: SlideTransition?

    public init(layout: SlideLayout = .content, items: [SlideItem]? = nil, notes: String = "", background: SlidePaint? = nil, isHidden: Bool = false, transition: SlideTransition? = nil) {
        self.layout = layout
        self.items = items ?? layout.roles.map { SlideItem.place($0) }
        self.notes = notes; self.background = background; self.isHidden = isHidden; self.transition = transition
    }

    private enum CodingKeys: String, CodingKey { case layout, items, notes, background = "bg", isHidden = "hidden", transition }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(layout: (try? c.decodeIfPresent(SlideLayout.self, forKey: .layout)) ?? .content, items: (try? c.decodeIfPresent([SlideItem].self, forKey: .items)) ?? [],
                  notes: (try? c.decodeIfPresent(String.self, forKey: .notes)) ?? "", background: try? c.decodeIfPresent(SlidePaint.self, forKey: .background),
                  isHidden: (try? c.decodeIfPresent(Bool.self, forKey: .isHidden)) ?? false, transition: try? c.decodeIfPresent(SlideTransition.self, forKey: .transition))
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(layout, forKey: .layout)
        try c.encode(items, forKey: .items)
        if !notes.isEmpty { try c.encode(notes, forKey: .notes) }
        try c.encodeIfPresent(background, forKey: .background)
        if isHidden { try c.encode(true, forKey: .isHidden) }
        try c.encodeIfPresent(transition, forKey: .transition)
    }

    public subscript(id: UUID) -> SlideItem? {
        get { items.first { $0.id == id } }
        set {
            guard let index = items.firstIndex(where: { $0.id == id }) else { return }
            if let newValue { items[index] = newValue } else { items.remove(at: index) }
        }
    }

    public subscript(role: SlideRole) -> SlideItem? { items.first { $0.role == role } }

    /// Its title, or its first words.
    public var name: String {
        let all = [self[.title], self[.quote], self[.number]].compactMap { $0?.text } + items.map(\.text)
        return all.lazy.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ") }.first { !$0.isEmpty } ?? ""
    }

    /// Everything said on it and about it, for search.
    public var plainText: String {
        let words = items.flatMap { [$0.text, $0.table?.plainText ?? "", $0.chart.map { $0.labels.joined(separator: " ") } ?? ""] }
        return (words + [notes]).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// How many touches it takes before the next slide.
    public var steps: Int {
        items.map { item in
            guard let step = item.step else { return 0 }
            return item.stepsLines ? step + max(item.paragraphs.count - 1, 0) : step
        }.max() ?? 0
    }

    /// Another layout, with what was written in the place that's most like the one it had. What has
    /// no place in the new one stays on the slide where it was, unless it's empty.
    public mutating func relayout(_ new: SlideLayout, _ shape: DeckShape) {
        guard new != layout else { return }
        let old = layout
        var free = new.roles
        var kept: [SlideItem] = []
        func take(_ item: SlideItem, _ roles: [SlideRole]) -> SlideItem? {
            guard let role = roles.first(where: { free.contains($0) && SlideItem.place($0).kind == item.kind }) else { return nil }
            free.removeAll { $0 == role }
            var item = item
            item.role = role
            item.frame = nil
            return item
        }
        for item in items {
            guard let role = item.role else { kept.append(item); continue }
            let near: [SlideRole] = switch role {
            case .title: [.title, .quote, .number]
            case .quote: [.quote, .title, .body, .left]
            case .number: [.number, .title]
            case .subtitle: [.subtitle, .caption, .author, .body, .left]
            case .caption, .author: [.caption, .author, .subtitle, .body, .left]
            case .body, .left: [.body, .left, .caption, .subtitle, .author]
            case .right: [.right, .body]
            case .leftTitle, .rightTitle: [role]
            case .picture, .table, .chart: [role]
            }
            if let moved = take(item, [role] + near) { kept.append(moved) } else if !item.isEmpty {
                var item = item
                item.frame = item.frame ?? old.frame(role, shape)
                item.role = nil
                kept.append(item)
            }
        }
        items = kept + free.map { SlideItem.place($0) }
        layout = new
    }
}

extension SlideItem {
    /// An empty place of a layout.
    public static func place(_ role: SlideRole) -> SlideItem {
        let kind: SlideItemKind = switch role {
        case .picture: .picture
        case .table: .table
        case .chart: .chart
        default: .text
        }
        return SlideItem(kind, role: role)
    }

    /// The marker a new line in this place starts with.
    public static func marker(_ role: SlideRole?) -> SlideParagraph.Marker {
        [.body, .left, .right].contains(role) ? .bullet : .none
    }
}

// MARK: - The presentation, on its own

/// A whole presentation with nothing of the app in it, for reading and writing .pptx.
public struct Presentation: Hashable, Sendable {
    public struct Page: Hashable, Sendable {
        public var slide: Slide
        /// Its photos, by the key its items have.
        public var pictures: [String: Data]
        /// What was drawn on it by hand, as a picture the size of the slide.
        public var ink: Data?

        public init(_ slide: Slide, pictures: [String: Data] = [:], ink: Data? = nil) { self.slide = slide; self.pictures = pictures; self.ink = ink }
    }

    public var title: String
    public var setup: DeckSetup
    public var pages: [Page]

    public init(title: String = "", setup: DeckSetup = DeckSetup(), pages: [Page] = []) { self.title = title; self.setup = setup; self.pages = pages }

    public enum FileProblem: Error, Equatable { case notAPresentation }
}

extension Slide {
    /// Its words as Markdown, for Jot to read and to take elsewhere.
    public var markdown: String {
        var lines: [String] = ["---"]
        for item in items {
            if let table = item.table, !table.isEmpty { lines += ["", table.markdown, ""]; continue }
            if let chart = item.chart, !chart.isEmpty {
                let rows = [[""] + chart.series.map(\.name)] + chart.labels.enumerated().map { index, label in
                    [label] + chart.series.map { $0.values.indices.contains(index) ? $0.values[index].map { $0.formatted(.number.grouping(.never).locale(Locale(identifier: "en_US"))) } ?? "" : "" }
                }
                lines += ["", TableContent(rows: rows).markdown, ""]
                continue
            }
            for paragraph in item.paragraphs where !paragraph.text.isEmpty {
                let pad = String(repeating: "  ", count: paragraph.level)
                switch paragraph.marker {
                case .none: lines.append((item.role == .title ? "## " : "") + paragraph.text)
                case .bullet: lines.append("\(pad)- \(paragraph.text)")
                case .number: lines.append("\(pad)1. \(paragraph.text)")
                }
            }
        }
        if !notes.isEmpty { lines += ["", "> " + notes.replacingOccurrences(of: "\n", with: "\n> ")] }
        return lines.joined(separator: "\n")
    }
}
