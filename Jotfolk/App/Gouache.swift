import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// Jotfolk's own icons. Whatever a page is, it wears a face cut out of paper and painted in
// gouache, like the formats' (`FormatFace`): a folder is a folder, with the papers it holds
// peeking out; a file is a sheet in its language's color; and an icon the person chose is that
// sign, in cream, on a painted piece of paper. The paint is the page's own, the same on every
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
        case Glyph.listTodo.rawValue: return .checklist
        case Glyph.penNib.rawValue: return .drawing
        case "folder": return isCodeProject ? .project : nil
        default: return nil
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

/// An icon the person chose, in cream on a piece of paper painted in the page's color.
struct SignFace: View {
    let sign: String?
    let paint: Gouache
    var size: CGFloat = 32

    private static let piece = HandCut.tile(CGPoint(x: 4.2, y: 3.6), CGPoint(x: 43.4, y: 4.6), CGPoint(x: 44.2, y: 43.6), CGPoint(x: 3.8, y: 44.4), radius: 15.5, bow: 1.5)

    var body: some View {
        Canvas { context, size in
            let isSmall = size.width < 25
            context.scaleBy(x: size.width / 48, y: size.width / 48)
            HandCut.coat(&context, body: Self.piece, paint: paint.paint, under: paint.under, isSmall: isSmall)
            SignPainter.draw(sign, in: &context, center: CGPoint(x: 24, y: 23), side: isSmall ? 30 : 28, weight: isSmall ? 3.7 : 3.1)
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

// MARK: - A folder

/// A folder with a sheet peeking out of it and, if it has one, its sign on the front.
struct FolderFace: View {
    let paint: Gouache
    var sign: String?
    var size: CGFloat = 32

    static let back: Path = {
        var path = Path()
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        path.move(to: p(3.4, 13))
        path.addCurve(to: p(8.8, 6.4), control1: p(3.4, 8.6), control2: p(4.8, 6.6))
        path.addLine(to: p(17.4, 6.2))
        path.addCurve(to: p(24.4, 10.6), control1: p(21.4, 6), control2: p(21.6, 10.4))
        path.addLine(to: p(39, 10.8))
        path.addCurve(to: p(44.6, 16.6), control1: p(43, 10.8), control2: p(44.6, 12.4))
        path.addLine(to: p(44.2, 38))
        path.addLine(to: p(3.8, 38))
        path.closeSubpath()
        return path
    }()
    static let sheet = HandCut.tile(CGPoint(x: 8.2, y: 12.8), CGPoint(x: 39.8, y: 13.6), CGPoint(x: 39.6, y: 34), CGPoint(x: 8.4, y: 34), radius: 3.4, bow: 0.2)
    static let front = HandCut.tile(CGPoint(x: 2.4, y: 18.4), CGPoint(x: 45.4, y: 17.6), CGPoint(x: 44, y: 43.2), CGPoint(x: 4, y: 43.8), radius: 7, bow: 0.6)
    private static let streaks: [Path] = [(22.4, 7, 27), (24.8, 10, 19), (37.6, 25, 41), (39.8, 31, 39)].map { y, from, to in
        var path = Path()
        path.move(to: CGPoint(x: from, y: y + 0.6))
        path.addQuadCurve(to: CGPoint(x: to, y: y - 0.7), control: CGPoint(x: (from + to) / 2, y: y - 0.9))
        return path
    }

    var body: some View {
        Canvas { context, size in
            let isSmall = size.width < 25
            context.scaleBy(x: size.width / 48, y: size.width / 48)
            context.fill(Self.back, with: .color(paint.under))
            context.fill(Self.sheet, with: .color(PageFormat.cream))
            HandCut.coat(&context, body: Self.front, paint: paint.paint, under: paint.under, isSmall: isSmall, streaks: Self.streaks, lift: isSmall ? 1.4 : 1.8)
            if sign != nil, size.width >= 17 {
                SignPainter.draw(sign, in: &context, center: CGPoint(x: 24, y: 29.8), side: isSmall ? 19.5 : 17.5, weight: isSmall ? 3.1 : 2.4)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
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
            HandCut.coat(&context, body: FormatFace.sheet, paint: shade(0.8), under: shade(0.56), isSmall: isSmall)
            context.fill(FormatFace.fold, with: .color(PageFormat.cream.opacity(0.62)))
            if let glyph = Glyph(chatSymbol: type.symbol) {
                SignPainter.draw(glyph.rawValue, in: &context, center: CGPoint(x: 24, y: 29), side: 23, weight: isSmall ? 3.3 : 2.7)
            } else {
                var sign = context.resolve(Image(systemName: type.symbol))
                sign.shading = .color(PageFormat.cream)
                let ratio = min(22 / max(sign.size.width, 1), 20 / max(sign.size.height, 1))
                let box = CGSize(width: sign.size.width * ratio, height: sign.size.height * ratio)
                context.draw(sign, in: CGRect(x: 24 - box.width / 2, y: 29 - box.height / 2, width: box.width, height: box.height))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - A folder, large

/// A folder as a thing to open: the papers it holds stand in it, each with the color of what it
/// is, and the front leans out when it's opened or something is dropped on it.
struct FolderPicture: View {
    let paint: Gouache
    var sign: String?
    /// The colors of the first few things inside.
    var papers: [Color] = []
    var isOpen = false
    var width: CGFloat = 120

    static let ratio: CGFloat = 0.78
    private var unit: CGFloat { width / 100 }
    private static let back: Path = {
        var path = Path()
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        path.move(to: p(3, 22))
        path.addCurve(to: p(12, 11.4), control1: p(3, 14.4), control2: p(6, 11.6))
        path.addLine(to: p(32, 11))
        path.addCurve(to: p(45, 18.4), control1: p(39, 10.8), control2: p(39.6, 18))
        path.addLine(to: p(88, 18.8))
        path.addCurve(to: p(97, 28), control1: p(94.4, 18.8), control2: p(97, 21.6))
        path.addLine(to: p(96.4, 70))
        path.addLine(to: p(3.6, 70))
        path.closeSubpath()
        return path
    }()
    private static let front = HandCut.tile(CGPoint(x: 1.4, y: 33), CGPoint(x: 98.8, y: 32), CGPoint(x: 97, y: 75.6), CGPoint(x: 3.2, y: 76.4), radius: 10.5, bow: 0.9)
    private static let streaks: [Path] = [(39.4, 9, 62), (42.6, 14, 40), (45.4, 10, 27), (66, 58, 92), (69.6, 70, 88)].map { y, from, to in
        var path = Path()
        path.move(to: CGPoint(x: from, y: y + 0.8))
        path.addQuadCurve(to: CGPoint(x: to, y: y - 1), control: CGPoint(x: (from + to) / 2, y: y - 1.2))
        return path
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                context.scaleBy(x: unit, y: unit)
                context.fill(Self.back, with: .color(paint.under))
            }
            ForEach(Array(papers.prefix(3).enumerated()), id: \.offset) { index, color in
                paper(color, index)
            }
            Canvas { context, _ in
                context.scaleBy(x: unit, y: unit)
                HandCut.coat(&context, body: Self.front, paint: paint.paint, under: paint.under, isSmall: false, streaks: Self.streaks, lift: 2.6)
                if let sign {
                    SignPainter.draw(sign, in: &context, center: CGPoint(x: 50, y: 53.4), side: 27, weight: 3)
                }
            }
            .rotation3DEffect(.degrees(isOpen ? -24 : 0), axis: (1, 0, 0), anchor: .bottom, perspective: 0.45)
        }
        .frame(width: width, height: width * Self.ratio)
        .animation(Theme.Motion.lively, value: isOpen)
        .accessibilityHidden(true)
    }

    private func paper(_ color: Color, _ index: Int) -> some View {
        let count = min(papers.count, 3)
        let spread = CGFloat(index) - CGFloat(count - 1) / 2
        let shape = RoundedRectangle(cornerRadius: 3.4 * unit, style: .continuous)
        return shape
            .fill(PageFormat.cream)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 3.4 * unit) {
                    Capsule().fill(color).frame(width: 13 * unit, height: 3.4 * unit)
                    Capsule().fill(Color.black.opacity(0.13)).frame(width: 21 * unit, height: 2 * unit)
                }
                .padding(4.4 * unit)
            }
            .overlay { shape.strokeBorder(.black.opacity(0.07), lineWidth: 0.6) }
            .frame(width: 40 * unit, height: 46 * unit)
            .rotationEffect(.degrees(Double(spread) * 5))
            .offset(x: (30 + spread * (count == 3 ? 24 : 27)) * unit, y: (10 + abs(spread) * 3 - (isOpen ? 8 : 0)) * unit)
    }
}

extension Page {
    /// The color of what a page is, for the paper that peeks out of its folder.
    var faceColor: Color {
        if isFolder { return gouache.paint }
        if let type = fileType { return type.color }
        return format?.paint ?? gouache.paint
    }

    /// Itself as a folder to open.
    func folderPicture(width: CGFloat, isOpen: Bool = false) -> FolderPicture {
        let sign = mark.sign == Glyph.fileText.rawValue ? nil : mark.sign
        return FolderPicture(paint: gouache, sign: sign, papers: visibleChildren.filter { $0.kind != .row }.prefix(3).map(\.faceColor), isOpen: isOpen, width: width)
    }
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
        FolderPicture(paint: .coral, sign: "leaf", papers: [.blue, .green, .orange])
    }
    .padding()
}
