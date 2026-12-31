import Foundation

// A document laid on paper, like Word's: what a page is once it has a `.paper` block, which holds
// how the paper is set up. Its words are the page's own blocks, one for each paragraph, so it
// syncs, merges word by word, is searched and is written by Jot and the agents as any page.
//
// `PaperDocument` is the same thing with nothing of the app in it, for reading and writing .docx.

// MARK: - The paper

public enum PaperSize: String, Codable, CaseIterable, Sendable {
    case a4, letter, legal, a5

    /// Upright, in points.
    public var points: (width: Double, height: Double) {
        switch self {
        case .a4: (595.3, 841.9)
        case .letter: (612, 792)
        case .legal: (612, 1008)
        case .a5: (419.5, 595.3)
        }
    }
}

/// Where the page's number goes.
public enum PaperNumber: String, Codable, CaseIterable, Sendable { case none, footerCenter, footerRight, headerRight }

public enum PaperAlign: String, Codable, CaseIterable, Sendable { case left, center, right, justify }

public struct PaperMargins: Codable, Hashable, Sendable {
    public var top, bottom, left, right: Double

    public init(top: Double = 72, bottom: Double = 72, left: Double = 72, right: Double = 72) {
        self.top = top; self.bottom = bottom; self.left = left; self.right = right
    }

    public static let normal = PaperMargins()
    public static let narrow = PaperMargins(top: 36, bottom: 36, left: 36, right: 36)
    public static let wide = PaperMargins(top: 72, bottom: 72, left: 108, right: 108)
}

public struct PaperSetup: Codable, Hashable, Sendable {
    public var size: PaperSize
    public var isLandscape: Bool
    public var margins: PaperMargins
    public var look: PaperLook
    /// The headings' color over the look's own, as 0xRRGGBB.
    public var accent: UInt32?
    /// The body's face and size over the look's own.
    public var face: PaperFace?
    public var bodySize: Double?
    /// Space between lines over the look's own: 1, 1.15, 1.5, 2.
    public var line: Double?
    public var header: String
    public var footer: String
    public var number: PaperNumber
    /// The first page goes without header, footer or number (a cover).
    public var skipsFirst: Bool

    public init(size: PaperSize = .a4, isLandscape: Bool = false, margins: PaperMargins = .normal, look: PaperLook = .modern, accent: UInt32? = nil,
                face: PaperFace? = nil, bodySize: Double? = nil, line: Double? = nil, header: String = "", footer: String = "",
                number: PaperNumber = .none, skipsFirst: Bool = false) {
        self.size = size; self.isLandscape = isLandscape; self.margins = margins; self.look = look; self.accent = accent
        self.face = face; self.bodySize = bodySize; self.line = line; self.header = header; self.footer = footer
        self.number = number; self.skipsFirst = skipsFirst
    }

    // Only what isn't usual is written; what's missing or unknown reads as usual.
    private enum CodingKeys: String, CodingKey { case size, isLandscape = "wide", margins, look, accent, face, bodySize = "pt", line, header, footer, number, skipsFirst = "cover" }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(size: (try? c.decodeIfPresent(PaperSize.self, forKey: .size)) ?? .a4,
                  isLandscape: (try? c.decodeIfPresent(Bool.self, forKey: .isLandscape)) ?? false,
                  margins: (try? c.decodeIfPresent(PaperMargins.self, forKey: .margins)) ?? .normal,
                  look: (try? c.decodeIfPresent(PaperLook.self, forKey: .look)) ?? .modern,
                  accent: try? c.decodeIfPresent(UInt32.self, forKey: .accent),
                  face: try? c.decodeIfPresent(PaperFace.self, forKey: .face),
                  bodySize: try? c.decodeIfPresent(Double.self, forKey: .bodySize),
                  line: try? c.decodeIfPresent(Double.self, forKey: .line),
                  header: (try? c.decodeIfPresent(String.self, forKey: .header)) ?? "",
                  footer: (try? c.decodeIfPresent(String.self, forKey: .footer)) ?? "",
                  number: (try? c.decodeIfPresent(PaperNumber.self, forKey: .number)) ?? .none,
                  skipsFirst: (try? c.decodeIfPresent(Bool.self, forKey: .skipsFirst)) ?? false)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(size, forKey: .size)
        try c.encode(look, forKey: .look)
        if isLandscape { try c.encode(true, forKey: .isLandscape) }
        if margins != .normal { try c.encode(margins, forKey: .margins) }
        try c.encodeIfPresent(accent, forKey: .accent)
        try c.encodeIfPresent(face, forKey: .face)
        try c.encodeIfPresent(bodySize, forKey: .bodySize)
        try c.encodeIfPresent(line, forKey: .line)
        if !header.isEmpty { try c.encode(header, forKey: .header) }
        if !footer.isEmpty { try c.encode(footer, forKey: .footer) }
        if number != .none { try c.encode(number, forKey: .number) }
        if skipsFirst { try c.encode(true, forKey: .skipsFirst) }
    }

    /// The sheet as it lies, in points.
    public var paper: (width: Double, height: Double) {
        let p = size.points
        return isLandscape ? (p.height, p.width) : p
    }

    /// What's left inside the margins, never less than a thumb.
    public var room: (width: Double, height: Double) {
        (max(72, paper.width - margins.left - margins.right), max(72, paper.height - margins.top - margins.bottom))
    }

    /// How a kind of paragraph looks here: the look's style, with what was chosen over it.
    public func style(_ role: PaperRole) -> PaperTextStyle {
        var style = look.style(role)
        if let accent, style.usesAccent { style.color = accent }
        if let face, role != .code { style.face = face }
        if let bodySize {
            // The rest keeps its proportion to the body.
            let scale = bodySize / look.style(.body).size
            style.size = (style.size * scale * 2).rounded() / 2
        }
        if let line, [.body, .quote, .callout].contains(role) { style.line = line }
        return style
    }
}

// MARK: - Faces

/// The faces text can be set in: ones Word has too, so a file looks the same there. The number is
/// what a mark keeps (four bits), so the order never changes.
public enum PaperFace: Int, Codable, CaseIterable, Sendable {
    case arial = 1, helvetica, times, georgia, palatino, baskerville, garamond, verdana, trebuchet, avenir, gillSans, courier, calibri, aptos, cambria

    /// As Word knows it.
    public var name: String {
        switch self {
        case .arial: "Arial"
        case .helvetica: "Helvetica Neue"
        case .times: "Times New Roman"
        case .georgia: "Georgia"
        case .palatino: "Palatino Linotype"
        case .baskerville: "Baskerville"
        case .garamond: "Garamond"
        case .verdana: "Verdana"
        case .trebuchet: "Trebuchet MS"
        case .avenir: "Avenir Next"
        case .gillSans: "Gill Sans MT"
        case .courier: "Courier New"
        case .calibri: "Calibri"
        case .aptos: "Aptos"
        case .cambria: "Cambria"
        }
    }

    /// The family iPhone and iPad draw it with: the nearest one, when they don't have it.
    public var family: String {
        switch self {
        case .palatino: "Palatino"
        case .garamond: "Hoefler Text"
        case .gillSans: "Gill Sans"
        case .calibri: "Gill Sans"
        case .aptos: "Helvetica Neue"
        case .cambria: "Georgia"
        default: name
        }
    }

    public var isSerif: Bool { [.times, .georgia, .palatino, .baskerville, .garamond, .cambria].contains(self) }

    /// Offered to choose from; the others only come in files.
    public static let offered: [PaperFace] = [.helvetica, .arial, .avenir, .gillSans, .verdana, .trebuchet, .georgia, .times, .palatino, .baskerville, .garamond, .courier]

    /// The face a file asks for by name, or the nearest there is.
    public init?(named text: String) {
        let name = text.lowercased().trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        if let known = Self.allCases.first(where: { $0.name.lowercased() == name || $0.family.lowercased() == name && $0.name == $0.family }) { self = known; return }
        let near: [(String, PaperFace)] = [
            ("courier", .courier), ("consolas", .courier), ("menlo", .courier), ("mono", .courier), ("times", .times), ("georgia", .georgia), ("palatino", .palatino),
            ("book antiqua", .palatino), ("baskerville", .baskerville), ("garamond", .garamond), ("cambria", .cambria), ("serif", .times), ("verdana", .verdana), ("tahoma", .verdana),
            ("trebuchet", .trebuchet), ("avenir", .avenir), ("montserrat", .avenir), ("century gothic", .avenir), ("gill", .gillSans), ("calibri", .calibri), ("carlito", .calibri),
            ("aptos", .aptos), ("segoe", .aptos), ("helvetica", .helvetica), ("arial", .arial), ("roboto", .arial), ("inter", .helvetica), ("sans", .arial),
        ]
        // "Open Sans" isn't a serif, whatever comes first.
        guard let found = near.first(where: { name.contains($0.0) && !($0.0 == "serif" && name.contains("sans")) }) else { return nil }
        self = found.1
    }
}

// MARK: - Looks

/// What a paragraph is for, which says how it looks.
public enum PaperRole: String, Codable, CaseIterable, Sendable {
    case title, subtitle, heading1, heading2, heading3, body, quote, caption, code, callout
}

/// One kind of paragraph: sizes and spaces in points.
public struct PaperTextStyle: Hashable, Sendable {
    public var face: PaperFace
    public var size: Double
    public var isBold = false
    public var isItalic = false
    public var color: UInt32 = 0x1A1A1A
    /// The color changes with the document's accent.
    public var usesAccent = false
    public var before: Double = 0
    public var after: Double = 0
    /// How many times the face's own line height.
    public var line: Double = 1.15
    public var align: PaperAlign = .left
    /// How far in the first line starts.
    public var firstLine: Double = 0
    /// How far in the whole paragraph is.
    public var inset: Double = 0
    /// Never the last thing on a sheet.
    public var keepsNext = false
    /// Letters a little apart (or together), in points.
    public var tracking: Double = 0
}

/// Ready-made ways for a whole document to look.
public enum PaperLook: String, Codable, CaseIterable, Sendable {
    /// Clean, for work.
    case modern
    /// A serif page, as printed.
    case classic
    /// Big light titles over small text, like a magazine.
    case editorial
    /// Times 12 with double spacing (APA).
    case academic
    /// Everything the same size, nothing in color.
    case plain

    public func style(_ role: PaperRole) -> PaperTextStyle {
        switch self {
        case .modern:
            let face = PaperFace.helvetica, accent: UInt32 = 0x2552A5
            return switch role {
            case .title: PaperTextStyle(face: face, size: 28, isBold: true, color: 0x111217, after: 4, line: 1.05, keepsNext: true, tracking: -0.4)
            case .subtitle: PaperTextStyle(face: face, size: 14, color: 0x676A71, after: 18, keepsNext: true)
            case .heading1: PaperTextStyle(face: face, size: 18, isBold: true, color: accent, usesAccent: true, before: 20, after: 6, line: 1.1, keepsNext: true)
            case .heading2: PaperTextStyle(face: face, size: 14, isBold: true, color: 0x1A1A1A, before: 14, after: 4, line: 1.1, keepsNext: true)
            case .heading3: PaperTextStyle(face: face, size: 11.5, isBold: true, color: 0x55585F, before: 10, after: 3, keepsNext: true)
            case .body: PaperTextStyle(face: face, size: 11, after: 8, line: 1.25)
            case .quote: PaperTextStyle(face: face, size: 11, isItalic: true, color: 0x55585F, before: 4, after: 10, line: 1.25, inset: 22)
            case .caption: PaperTextStyle(face: face, size: 9, color: 0x676A71, before: 2, after: 10, align: .center)
            case .code: PaperTextStyle(face: .courier, size: 9.5, before: 4, after: 8, line: 1.1, inset: 10)
            case .callout: PaperTextStyle(face: face, size: 11, before: 4, after: 10, line: 1.25, inset: 12)
            }
        case .classic:
            let face = PaperFace.georgia, accent: UInt32 = 0x7A2E2E
            return switch role {
            case .title: PaperTextStyle(face: face, size: 26, color: 0x1A1A1A, after: 6, line: 1.05, align: .center, keepsNext: true)
            case .subtitle: PaperTextStyle(face: face, size: 13, isItalic: true, color: 0x5A5A5A, after: 22, align: .center, keepsNext: true)
            case .heading1: PaperTextStyle(face: face, size: 17, color: accent, usesAccent: true, before: 20, after: 6, line: 1.1, keepsNext: true)
            case .heading2: PaperTextStyle(face: face, size: 13.5, isBold: true, before: 14, after: 4, line: 1.1, keepsNext: true)
            case .heading3: PaperTextStyle(face: face, size: 11.5, isItalic: true, before: 10, after: 3, keepsNext: true)
            case .body: PaperTextStyle(face: face, size: 11, after: 7, line: 1.25, align: .justify)
            case .quote: PaperTextStyle(face: face, size: 10.5, isItalic: true, color: 0x4A4A4A, before: 4, after: 10, line: 1.25, inset: 28)
            case .caption: PaperTextStyle(face: face, size: 9, isItalic: true, color: 0x5A5A5A, before: 2, after: 10, align: .center)
            case .code: PaperTextStyle(face: .courier, size: 9.5, before: 4, after: 8, line: 1.1, inset: 10)
            case .callout: PaperTextStyle(face: face, size: 11, before: 4, after: 10, line: 1.25, inset: 12)
            }
        case .editorial:
            let accent: UInt32 = 0xB0482B
            return switch role {
            case .title: PaperTextStyle(face: .baskerville, size: 40, color: 0x141414, after: 6, line: 0.98, keepsNext: true, tracking: -0.6)
            case .subtitle: PaperTextStyle(face: .avenir, size: 13, color: 0x6C6C6C, after: 26, line: 1.2, keepsNext: true)
            case .heading1: PaperTextStyle(face: .baskerville, size: 23, color: 0x141414, before: 24, after: 6, line: 1.05, keepsNext: true)
            case .heading2: PaperTextStyle(face: .avenir, size: 11, isBold: true, color: accent, usesAccent: true, before: 16, after: 4, keepsNext: true, tracking: 0.4)
            case .heading3: PaperTextStyle(face: .avenir, size: 10.5, isBold: true, before: 10, after: 2, keepsNext: true)
            case .body: PaperTextStyle(face: .avenir, size: 10.5, color: 0x2A2A2A, after: 8, line: 1.3)
            case .quote: PaperTextStyle(face: .baskerville, size: 17, isItalic: true, color: accent, usesAccent: true, before: 10, after: 14, line: 1.15, inset: 20)
            case .caption: PaperTextStyle(face: .avenir, size: 8.5, color: 0x6C6C6C, before: 2, after: 10)
            case .code: PaperTextStyle(face: .courier, size: 9, before: 4, after: 8, line: 1.1, inset: 10)
            case .callout: PaperTextStyle(face: .avenir, size: 10.5, color: 0x2A2A2A, before: 4, after: 10, line: 1.3, inset: 12)
            }
        case .academic:
            let face = PaperFace.times
            return switch role {
            case .title: PaperTextStyle(face: face, size: 12, isBold: true, color: 0, after: 0, line: 2, align: .center, keepsNext: true)
            case .subtitle: PaperTextStyle(face: face, size: 12, color: 0, after: 0, line: 2, align: .center, keepsNext: true)
            case .heading1: PaperTextStyle(face: face, size: 12, isBold: true, color: 0, usesAccent: true, line: 2, align: .center, keepsNext: true)
            case .heading2: PaperTextStyle(face: face, size: 12, isBold: true, color: 0, usesAccent: true, line: 2, keepsNext: true)
            case .heading3: PaperTextStyle(face: face, size: 12, isBold: true, isItalic: true, color: 0, usesAccent: true, line: 2, keepsNext: true)
            case .body: PaperTextStyle(face: face, size: 12, color: 0, line: 2, firstLine: 36)
            case .quote: PaperTextStyle(face: face, size: 12, color: 0, line: 2, inset: 36)
            case .caption: PaperTextStyle(face: face, size: 12, isItalic: true, color: 0, line: 1.5)
            case .code: PaperTextStyle(face: .courier, size: 10, color: 0, before: 6, after: 6, line: 1.1, inset: 12)
            case .callout: PaperTextStyle(face: face, size: 12, color: 0, line: 2, inset: 12)
            }
        case .plain:
            let face = PaperFace.arial
            return switch role {
            case .title: PaperTextStyle(face: face, size: 16, isBold: true, after: 6, keepsNext: true)
            case .subtitle: PaperTextStyle(face: face, size: 12, color: 0x55585F, after: 12, keepsNext: true)
            case .heading1: PaperTextStyle(face: face, size: 13, isBold: true, usesAccent: true, before: 14, after: 4, keepsNext: true)
            case .heading2: PaperTextStyle(face: face, size: 11, isBold: true, usesAccent: true, before: 10, after: 3, keepsNext: true)
            case .heading3: PaperTextStyle(face: face, size: 11, isItalic: true, before: 8, after: 2, keepsNext: true)
            case .body: PaperTextStyle(face: face, size: 11, after: 6)
            case .quote: PaperTextStyle(face: face, size: 11, isItalic: true, after: 6, inset: 24)
            case .caption: PaperTextStyle(face: face, size: 9, color: 0x55585F, after: 8)
            case .code: PaperTextStyle(face: .courier, size: 10, after: 6, line: 1.1)
            case .callout: PaperTextStyle(face: face, size: 11, before: 2, after: 8, inset: 12)
            }
        }
    }
}

// MARK: - Paragraphs

/// What one paragraph has over its style, kept in its block's payload. Nothing, usually.
public struct ParagraphLook: Codable, Hashable, Sendable {
    /// `title`, `subtitle` or `caption`: paragraphs that aren't a type of block of their own.
    public var role: PaperRole?
    public var align: PaperAlign?
    public var line: Double?
    public var before: Double?
    public var after: Double?
    public var firstLine: Double?
    /// Starts on a new sheet.
    public var breaksPage: Bool?
    /// How much of the text's width a picture takes, 0 to 1.
    public var width: Double?

    public init(role: PaperRole? = nil, align: PaperAlign? = nil, line: Double? = nil, before: Double? = nil, after: Double? = nil,
                firstLine: Double? = nil, breaksPage: Bool? = nil, width: Double? = nil) {
        self.role = role; self.align = align; self.line = line; self.before = before; self.after = after
        self.firstLine = firstLine; self.breaksPage = breaksPage; self.width = width
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        role = try? c.decodeIfPresent(PaperRole.self, forKey: .role)
        align = try? c.decodeIfPresent(PaperAlign.self, forKey: .align)
        line = try? c.decodeIfPresent(Double.self, forKey: .line)
        before = try? c.decodeIfPresent(Double.self, forKey: .before)
        after = try? c.decodeIfPresent(Double.self, forKey: .after)
        firstLine = try? c.decodeIfPresent(Double.self, forKey: .firstLine)
        breaksPage = try? c.decodeIfPresent(Bool.self, forKey: .breaksPage)
        width = try? c.decodeIfPresent(Double.self, forKey: .width)
    }

    private enum CodingKeys: String, CodingKey { case role, align, line, before, after, firstLine = "first", breaksPage = "break", width }

    public var isEmpty: Bool { self == ParagraphLook() }

    /// `style` with what this paragraph has of its own.
    public func applied(to style: PaperTextStyle) -> PaperTextStyle {
        var style = style
        if let align { style.align = align }
        if let line { style.line = line }
        if let before { style.before = before }
        if let after { style.after = after }
        if let firstLine { style.firstLine = firstLine }
        return style
    }
}

extension PaperRole {
    /// The role of a block's type; what's written in the paragraph itself (`ParagraphLook.role`) wins.
    public init(_ type: BlockType) {
        self = switch type {
        case .heading1: .heading1
        case .heading2: .heading2
        case .heading3: .heading3
        case .quote: .quote
        case .code: .code
        case .callout: .callout
        default: .body
        }
    }
}

// MARK: - The document, on its own

public struct PaperParagraph: Hashable, Sendable {
    /// `.paragraph`, a heading, `.bulleted`, `.numbered`, `.todo`, `.toggle`, `.quote`, `.callout` or `.code`.
    public var type: BlockType
    public var text: String
    public var rich: RichText
    /// 0 to 6.
    public var indent: Int
    public var isChecked: Bool
    public var look: ParagraphLook

    public init(_ type: BlockType = .paragraph, _ text: String, rich: RichText = .empty, indent: Int = 0, isChecked: Bool = false, look: ParagraphLook = ParagraphLook()) {
        self.type = type; self.text = text; self.rich = rich; self.indent = indent; self.isChecked = isChecked; self.look = look
    }

    public var role: PaperRole { look.role ?? PaperRole(type) }
}

public struct PaperPicture: Hashable, Sendable {
    public var data: Data
    /// `image/png`, `image/jpeg`…
    public var mime: String
    /// In pixels, to keep its shape.
    public var width: Double
    public var height: Double
    /// How much of the text's width it takes, 0 to 1; `nil`, its own size up to all of it.
    public var share: Double?
    public var align: PaperAlign
    /// What it shows, for whoever can't see it.
    public var words: String

    public init(data: Data, mime: String, width: Double, height: Double, share: Double? = nil, align: PaperAlign = .center, words: String = "") {
        self.data = data; self.mime = mime; self.width = width; self.height = height; self.share = share; self.align = align; self.words = words
    }
}

public enum PaperPart: Hashable, Sendable {
    case paragraph(PaperParagraph)
    case table(TableContent)
    case picture(PaperPicture)
    /// A line across the page.
    case rule
    /// The list of headings.
    case contents
    /// A formula, in LaTeX, and how it looks for whoever can't set it.
    case equation(String, PaperPicture?)
}

public struct PaperDocument: Hashable, Sendable {
    /// The file's name inside it (its properties), not a paragraph.
    public var title: String
    public var setup: PaperSetup
    public var parts: [PaperPart]

    public init(title: String = "", setup: PaperSetup = PaperSetup(), parts: [PaperPart] = []) {
        self.title = title; self.setup = setup; self.parts = parts
    }

    public enum FileProblem: Error, Equatable { case notADocument }
}
