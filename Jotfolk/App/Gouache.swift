import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// Jotfolk's own icons. Whatever a page is, it wears a face in a color of gouache, of one family
// with the formats' (`FormatFace`): a folder is a folder, with the papers it holds
// peeking out; a file is a sheet in its language's color; and an icon the person chose is that
// sign, in cream, on a straight tile. The paint is the page's own, the same on every
// screen and device, until another is chosen for it (`PageMark`).

// MARK: - Paint

/// The jars of gouache: solid in both modes, each with the darker coat that shows under it.
enum Gouache: String, CaseIterable, Identifiable {
    case sky, sea, leaf, honey, coral, rose, plum, slate, mint, brick, cocoa, night

    /// The ones a page can be born with. Never changed, or every page would change its color.
    static let born: [Gouache] = [.sky, .sea, .leaf, .honey, .coral, .rose, .plum, .slate]

    var id: String { rawValue }

    init?(named name: String?) {
        guard let name, let paint = Gouache(rawValue: name) else { return nil }
        self = paint
    }

    var paint: Color {
        switch self {
        case .sky: .dynamic(light: 0x5B8DE0, dark: 0x5F8FDF)
        case .sea: .dynamic(light: 0x2B9BA0, dark: 0x329FA4)
        case .leaf: .dynamic(light: 0x5AA365, dark: 0x5BA268)
        case .honey: .dynamic(light: 0xDDA035, dark: 0xD39A38)
        case .coral: .dynamic(light: 0xE2714F, dark: 0xDE7352)
        case .rose: .dynamic(light: 0xDD7093, dark: 0xD96F92)
        case .plum: .dynamic(light: 0x8A70D0, dark: 0x8D75D3)
        case .slate: .dynamic(light: 0x5A6A82, dark: 0x6B7B94)
        case .mint: .dynamic(light: 0x3FA98A, dark: 0x43A588)
        case .brick: .dynamic(light: 0xB9483F, dark: 0xBC5048)
        case .cocoa: .dynamic(light: 0x8A6550, dark: 0x92705C)
        case .night: .dynamic(light: 0x2B3044, dark: 0x3A4059)
        }
    }

    var under: Color {
        switch self {
        case .sky: .dynamic(light: 0x3C69B6, dark: 0x3C66AD)
        case .sea: .dynamic(light: 0x1A7478, dark: 0x1D7377)
        case .leaf: .dynamic(light: 0x3E7D49, dark: 0x3D7848)
        case .honey: .dynamic(light: 0xB0781A, dark: 0xA2701D)
        case .coral: .dynamic(light: 0xB54E30, dark: 0xAC4D32)
        case .rose: .dynamic(light: 0xB54D70, dark: 0xAB4B6B)
        case .plum: .dynamic(light: 0x664DAA, dark: 0x664FA8)
        case .slate: .dynamic(light: 0x3F4C61, dark: 0x4B586D)
        case .mint: .dynamic(light: 0x26795F, dark: 0x2A755E)
        case .brick: .dynamic(light: 0x872E27, dark: 0x85342D)
        case .cocoa: .dynamic(light: 0x634535, dark: 0x674B3B)
        case .night: .dynamic(light: 0x171A28, dark: 0x23283B)
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .sky: "Sky"
        case .sea: "Sea"
        case .leaf: "Leaf"
        case .honey: "Honey"
        case .coral: "Coral"
        case .rose: "Rose"
        case .plum: "Plum"
        case .slate: "Slate"
        case .mint: "Mint"
        case .brick: "Brick"
        case .cocoa: "Cocoa"
        case .night: "Night"
        }
    }

    /// The same for the same page, on every launch and device.
    static func of(_ id: UUID) -> Gouache {
        let sum = id.uuidString.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFFF }
        return born[sum % born.count]
    }
}

// MARK: - What a page wears

extension Page {
    var mark: PageMark { PageMark(icon) }

    /// The page's own paint: the one chosen for it, or the one it was born with.
    var gouache: Gouache { Gouache(named: mark.paint) ?? .of(uuid) }

    /// Whether other pages live in it.
    var holdsPages: Bool {
        (children ?? []).contains { $0.trashedAt == nil && $0.kind != .row }
    }

    /// Code projects have a face, and a screen, of their own.
    var isCodeProject: Bool {
        guard kind == .document, let modelContext, mark.isFolder || holdsPages else { return false }
        return PageRepository(context: modelContext).isProjectRoot(self)
    }

    /// A place to keep pages in: made as a folder, or a page with others inside.
    var isFolder: Bool {
        kind == .document && (mark.isFolder || holdsPages) && !isCodeProject
    }

    /// The format whose face this page wears: its own while its icon hasn't been changed for
    /// another, else none (the icon the person chose always wins).
    var format: PageFormat? {
        if kind == .database { return icon == nil || icon == Glyph.layoutList.rawValue ? .database : nil }
        switch icon {
        case nil, "", Glyph.fileText.rawValue: return isCodeProject ? .project : fileType == nil ? .document : nil
        case Glyph.spreadsheet.rawValue: return .sheet
        case Glyph.paperSheet.rawValue: return .paper
        case Glyph.slides.rawValue: return .deck
        case Glyph.waveform.rawValue: return .meeting
        case Glyph.listTodo.rawValue: return .checklist
        case Glyph.penNib.rawValue: return .drawing
        case "folder": return isCodeProject ? .project : nil
        default: return nil
        }
    }
}

extension Page {
    /// What it was made as, whatever paint it was given since.
    var madeAs: PageFormat? {
        guard kind == .document, !mark.isFolder else { return format }
        switch mark.sign {
        case Glyph.spreadsheet.rawValue: return .sheet
        case Glyph.paperSheet.rawValue: return .paper
        case Glyph.slides.rawValue: return .deck
        case Glyph.waveform.rawValue: return .meeting
        case Glyph.listTodo.rawValue: return .checklist
        case Glyph.penNib.rawValue: return .drawing
        default: return format
        }
    }
}

/// A page's icon wherever it shows, drawn as what it is.
struct PageGlyph: View {
    let page: Page
    var size: CGFloat = 20
    /// Kept for callers: faces are painted, not drawn in line.
    var weight: CGFloat = GlyphStroke.weight

    var body: some View {
        let mark = page.mark
        if page.isFolder {
            // The page's own sign goes on the folder; the plain sheet of a page doesn't.
            FolderFace(paint: page.gouache, sign: mark.sign == Glyph.fileText.rawValue ? nil : mark.sign, size: size)
        } else if let type = page.fileType, mark.sign == nil || mark.sign == Glyph.fileText.rawValue {
            FileFace(type: type, size: size)
        } else if let format = page.format {
            FormatFace(format: format, size: size)
        } else {
            SignFace(sign: mark.sign, paint: page.gouache, size: size)
        }
    }
}

// MARK: - A sign on painted paper

/// An icon the person chose, in cream on a tile of the page's color: straight, even about its
/// middle and lit like the formats' faces, so all of them are one family.
struct SignFace: View {
    let sign: String?
    let paint: Gouache
    var size: CGFloat = 32

    private static let tile = Path(roundedRect: CGRect(x: 3.5, y: 3.5, width: 41, height: 41), cornerRadius: 12.5, style: .continuous)

    var body: some View {
        Canvas { context, size in
            let isSmall = size.width < 25
            context.scaleBy(x: size.width / 48, y: size.width / 48)
            FaceArt.lay(&context, body: Self.tile, paint: paint.paint, under: paint.under, hasFold: false, isSmall: isSmall)
            SignPainter.draw(sign, in: &context, center: CGPoint(x: 24, y: 24), side: isSmall ? 30 : 27, weight: isSmall ? 3.7 : 3)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A sign brushed in cream, or an emoji as it is.
enum SignPainter {
    static func outline(_ sign: String?) -> Path? {
        if let icon = GlyphCatalog.icon(named: sign) { return icon.outline }
        if let glyph = Glyph(named: sign) { return GlyphShape(glyph).path(in: CGRect(x: 0, y: 0, width: 24, height: 24)) }
        return sign == nil || sign?.isEmpty == true ? GlyphShape(.fileText).path(in: CGRect(x: 0, y: 0, width: 24, height: 24)) : nil
    }

    static func draw(_ sign: String?, in context: inout GraphicsContext, center: CGPoint, side: CGFloat, weight: CGFloat, color: Color = PageFormat.cream) {
        if let outline = outline(sign) {
            let unit = side / 24
            let place = CGAffineTransform(translationX: center.x - side / 2, y: center.y - side / 2).scaledBy(x: unit, y: unit)
            context.stroke(outline.applying(place), with: .color(color), style: StrokeStyle(lineWidth: weight, lineCap: .round, lineJoin: .round))
        } else if let sign {
            context.draw(Text(verbatim: sign).font(.system(size: side * 0.86)), at: center, anchor: .center)
        }
    }
}

// MARK: - A file

/// A file of a project: a sheet in its language's color, with the language's sign.
struct FileFace: View {
    let type: FileType
    var size: CGFloat = 32

    /// The language bar's soft color, taken down to a solid coat.
    private func shade(_ amount: Double) -> Color {
        func channel(_ shift: UInt32) -> UInt32 { UInt32(Double((type.tint >> shift) & 0xFF) * amount) }
        let hex = channel(16) << 16 | channel(8) << 8 | channel(0)
        return .dynamic(light: hex, dark: hex)
    }

    var body: some View {
        Canvas { context, size in
            let isSmall = size.width < 25
            context.scaleBy(x: size.width / 48, y: size.width / 48)
            FaceArt.lay(&context, body: FormatFace.sheet, paint: shade(0.86), under: shade(0.62), hasFold: true, isSmall: isSmall)
            if let glyph = Glyph(chatSymbol: type.symbol) {
                SignPainter.draw(glyph.rawValue, in: &context, center: CGPoint(x: 24, y: 30), side: 22, weight: isSmall ? 3.3 : 2.7)
            } else {
                var sign = context.resolve(Image(systemName: type.symbol))
                sign.shading = .color(PageFormat.cream)
                let ratio = min(22 / max(sign.size.width, 1), 20 / max(sign.size.height, 1))
                let box = CGSize(width: sign.size.width * ratio, height: sign.size.height * ratio)
                context.draw(sign, in: CGRect(x: 24 - box.width / 2, y: 30 - box.height / 2, width: box.width, height: box.height))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension Page {
}

#Preview("Faces of pages") {
    VStack(spacing: 18) {
        ForEach([64, 36, 27, 20] as [CGFloat], id: \.self) { size in
            HStack(spacing: 10) {
                ForEach(Array(zip(Gouache.allCases, ["leaf", "book", "🐈", "brain", "star", "flag", "heart", "target"])), id: \.0) { paint, sign in
                    VStack { SignFace(sign: sign, paint: paint, size: size); FolderFace(paint: paint, sign: sign, size: size) }
                }
            }
        }
    }
    .padding()
}
