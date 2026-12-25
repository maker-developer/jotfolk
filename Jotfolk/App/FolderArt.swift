import ImageIO
import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// Folders, painted: a pocket of thick paper in two coats of gouache with what it holds standing
// in it. Each paper is a small picture of the page it is: a list with its boxes ticked, a table,
// a drawing, code. Large they're things to open; small, the same folder in fewer strokes.

// MARK: - The papers

/// A page as the paper that peeks out of its folder.
struct FolderPaper: Equatable, Identifiable {
    enum Kind { case doc, check, sheet, table, code, photo, draw, folder }

    var id = UUID()
    var kind: Kind
    var tint: Color
    var title = ""
    /// How long its first lines are, 0 to 1.
    var lines: [CGFloat] = [0.95, 0.8, 0.88, 0.5]
    /// Its first boxes, ticked or not.
    var ticks: [Bool] = []
    var image: UIImage?
}

enum PaperPainter {
    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    /// 46 wide and 58 tall, its top edge at 0 and its middle at 0.
    static let sheet = HandCut.tile(p(-23, 0), p(23, 0.4), p(22.8, 58), p(-22.8, 58), radius: 4.2, bow: 0.25)
    private static let cream = Color.dynamic(light: 0xFFFAEF, dark: 0xEFE8DA)
    private static let ink = Color(red: 0.067, green: 0.071, blue: 0.09)
    private static let night = Color(red: 0.169, green: 0.188, blue: 0.267)
    private static let codeInks: [Color] = [UInt32]([0xF29A7E, 0x9CC3FF, 0xA9E2B4, 0xF6D479]).map { Color.dynamic(light: $0, dark: $0) }

    /// - Parameters:
    ///   - at: the middle of its top edge.
    ///   - isLead: in front of the rest, so its name can be read.
    static func draw(_ context: inout GraphicsContext, _ paper: FolderPaper, at place: CGPoint, degrees: Double, isLead: Bool, isDark: Bool, titleLines: Int = 2) {
        context.drawLayer { layer in
            layer.translateBy(x: place.x, y: place.y)
            layer.rotate(by: .degrees(degrees))
            let base = paper.kind == .code ? night : paper.kind == .folder ? paper.tint : cream
            var cast = layer
            cast.addFilter(.shadow(color: .black.opacity(isDark ? 0.4 : 0.2), radius: 1.6, x: 0, y: 0.6))
            cast.fill(sheet, with: .color(base))
            layer.clip(to: sheet)
            func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Color) {
                layer.fill(Path(roundedRect: CGRect(x: x - 23, y: y, width: width, height: height), cornerRadius: height / 2), with: .color(color))
            }
            func band() { layer.fill(Path(CGRect(x: -23, y: 0, width: 46, height: 2.4)), with: .color(paper.tint)) }
            /// The name, whole or not at all: how far down it reaches.
            func title() -> CGFloat {
                guard isLead, !paper.title.isEmpty else { bar(4.4, 6.4, 20, 2.8, paper.tint); return 0 }
                for (size, rows) in [(5.4, 1), (4.7, titleLines)] as [(CGFloat, Int)] {
                    let words = layer.resolve(Text(verbatim: paper.title).font(.system(size: size, weight: .semibold)).foregroundStyle(ink))
                    let room = CGSize(width: 37.4, height: size * 1.34 * CGFloat(rows))
                    let needs = words.measure(in: CGSize(width: 37.4, height: 400))
                    let longest = paper.title.split(separator: " ").map(\.count).max() ?? 0
                    guard needs.height <= room.height, CGFloat(longest) * size * 0.56 <= 37.4 else { continue }
                    layer.draw(words, in: CGRect(x: -18.6, y: 4.8, width: 37.4, height: needs.height))
                    return needs.height - size * 1.2
                }
                bar(4.4, 6.4, 20, 2.8, paper.tint)
                return 0
            }
            switch paper.kind {
            case .doc:
                band()
                let low = max(0, title())
                for (index, length) in paper.lines.prefix(9).enumerated() { bar(4.4, 13.4 + low + CGFloat(index) * 4.4, 14 + 23 * length, 1.7, ink.opacity(0.17)) }
            case .check:
                band()
                let low = max(0, title())
                for (index, isDone) in (paper.ticks.isEmpty ? [true, false, false] : paper.ticks).prefix(6).enumerated() {
                    let y = 13 + low + CGFloat(index) * 6.4
                    let box = Path(roundedRect: CGRect(x: -18.6, y: y, width: 4.4, height: 4.4), cornerRadius: 1.4)
                    if isDone {
                        layer.fill(box, with: .color(paper.tint))
                        var tick = Path()
                        tick.addLines([p(-17.6, y + 2.3), p(-16.7, y + 3.2), p(-15.1, y + 1.3)])
                        layer.stroke(tick, with: .color(cream), style: StrokeStyle(lineWidth: 0.8, lineCap: .round, lineJoin: .round))
                    } else {
                        layer.stroke(box, with: .color(ink.opacity(0.35)), lineWidth: 0.8)
                    }
                    bar(11.4, y + 1.4, 11 + 16 * (paper.lines.indices.contains(index) ? paper.lines[index] : 0.6), 1.7, ink.opacity(isDone ? 0.1 : 0.2))
                }
            case .sheet, .table:
                layer.fill(Path(CGRect(x: -23, y: 0, width: 46, height: 7)), with: .color(paper.tint))
                let rule = GraphicsContext.Shading.color(ink.opacity(0.12))
                for index in 1..<4 {
                    let x = -23 + CGFloat(index) * 11.5
                    layer.stroke(Path { $0.move(to: p(x, 0)); $0.addLine(to: p(x, 58)) }, with: rule, lineWidth: 0.6)
                }
                for row in 0..<8 {
                    let y = 7 + CGFloat(row) * 6
                    layer.stroke(Path { $0.move(to: p(-23, y)); $0.addLine(to: p(23, y)) }, with: rule, lineWidth: 0.6)
                    for column in 0..<4 where (row * 3 + column) % 4 != 2 {
                        bar(2.4 + CGFloat(column) * 11.5, y + 2.2, [7, 5, 6, 4][(row + column) % 4], 1.6, ink.opacity(0.2))
                    }
                }
            case .code:
                let shape: [(CGFloat, CGFloat)] = [(4, 12), (8, 20), (8, 14), (12, 18), (8, 9), (4, 6), (4, 16), (8, 12), (8, 21)]
                for (index, line) in shape.enumerated() {
                    bar(line.0, 6 + CGFloat(index) * 4.6, line.1, 1.8, codeInks[index % 4])
                    if index % 2 == 1 { bar(line.0 + line.1 + 2, 6 + CGFloat(index) * 4.6, 8, 1.8, cream.opacity(0.35)) }
                }
            case .photo, .draw:
                if let image = paper.image, image.size.width > 0 {
                    // The top of a drawing, the middle of a photo.
                    let scale = max(46 / image.size.width, 58 / image.size.height)
                    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                    layer.draw(Image(uiImage: image), in: CGRect(x: -size.width / 2, y: paper.kind == .photo ? (58 - size.height) / 2 : 0, width: size.width, height: size.height))
                } else if paper.kind == .draw {
                    var stroke = Path()
                    stroke.move(to: p(-16, 22))
                    stroke.addCurve(to: p(-2, 12), control1: p(-12, 6), control2: p(-6, 8))
                    stroke.addCurve(to: p(16, 20), control1: p(4, 20), control2: p(8, 4))
                    layer.stroke(stroke, with: .color(paper.tint), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    layer.fill(Path(ellipseIn: CGRect(x: -14, y: 9, width: 6, height: 6)), with: .color(Gouache.honey.paint.opacity(0.75)))
                }
                if paper.kind == .draw { band() } else { layer.stroke(sheet, with: .color(cream), lineWidth: 4) }
            case .folder:
                bar(4.4, 5.4, isLead ? 37.2 : 15, 6, cream)
                if isLead {
                    // Smaller when it's long; when it's longer still, the label stays blank.
                    for size in [4.3, 3.7, 3.2] as [CGFloat] {
                        let words = layer.resolve(Text(verbatim: paper.title).font(.system(size: size, weight: .semibold)).foregroundStyle(ink.opacity(0.82)))
                        guard words.measure(in: CGSize(width: 300, height: 20)).width <= 33 else { continue }
                        layer.draw(words, at: p(-16.4, 8.4), anchor: .leading)
                        break
                    }
                }
            }
        }
    }
}

/// A paper by itself: a page's face beside its words.
struct PaperIcon: View {
    let paper: FolderPaper
    var width: CGFloat = 34
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, _ in
            context.scaleBy(x: width / 50, y: width / 50)
            PaperPainter.draw(&context, paper, at: CGPoint(x: 25, y: 2), degrees: 0, isLead: false, isDark: scheme == .dark)
        }
        .frame(width: width, height: width * 1.26)
        .accessibilityHidden(true)
    }
}

// MARK: - The folder

/// A folder as a thing to open. `open` goes from 0 to 1: the front leans out and the papers rise.
struct FolderPicture: View, @MainActor Animatable {
    enum Part { case whole, back, front }

    let paint: Gouache
    var sign: String?
    var pattern: FolderPattern?
    var photo: UIImage?
    var papers: [FolderPaper] = []
    var open: CGFloat = 0
    /// The ribbon of a favorite, from 0 (none) to 1.
    var ribbon: CGFloat = 0
    /// One that fills itself wears a stitched lip.
    var fillsItself = false
    var part = Part.whole
    var width: CGFloat = 120
    /// The shadow it casts on the page under it.
    var hasGround = true
    /// A fine line around the back, for when it stands on its own color.
    var isOnItsPaint = false
    @Environment(\.colorScheme) private var scheme

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(open, ribbon) }
        set { open = newValue.first; ribbon = newValue.second }
    }

    /// Its height as laid out; papers can rise a little over it.
    static let ratio: CGFloat = 0.84
    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    // On a grid 120 wide.
    static let back: Path = {
        var path = Path()
        path.move(to: p(4.6, 20))
        path.addCurve(to: p(14, 9.8), control1: p(4.6, 13.2), control2: p(7.6, 9.8))
        path.addLine(to: p(38, 9.8))
        path.addCurve(to: p(53, 17.4), control1: p(46, 9.8), control2: p(46, 17.4))
        path.addLine(to: p(106, 17.4))
        path.addCurve(to: p(115.4, 27), control1: p(112.4, 17.4), control2: p(115.4, 20.6))
        path.addLine(to: p(114.6, 84))
        path.addLine(to: p(5.4, 84))
        path.closeSubpath()
        return path
    }()
    /// A pocket cut clean: level, its sides coming in a little, its lip sagging by a hair.
    static let front: Path = {
        var path = Path()
        path.move(to: p(2.8, 52.4))
        path.addCurve(to: p(12.8, 42.2), control1: p(2.4, 45.6), control2: p(5.6, 42.2))
        path.addQuadCurve(to: p(107.2, 42.2), control: p(60, 44))
        path.addCurve(to: p(117.2, 52.4), control1: p(114.4, 42.2), control2: p(117.6, 45.6))
        path.addLine(to: p(115.4, 81.6))
        path.addCurve(to: p(104.8, 92), control1: p(114.9, 88.8), control2: p(111.4, 92))
        path.addLine(to: p(15.2, 92))
        path.addCurve(to: p(4.6, 81.6), control1: p(8.6, 92), control2: p(5.1, 88.8))
        path.closeSubpath()
        return path
    }()
    private static let lip: Path = {
        var path = Path()
        path.move(to: p(11, 44.4))
        path.addQuadCurve(to: p(109, 44.4), control: p(60, 46.2))
        return path
    }()
    private static let ribbonShape: Path = {
        var path = Path()
        path.addLines([p(98, 39), p(108, 39.6), p(107.6, 62), p(102.8, 57.6), p(97.8, 61.6)])
        path.closeSubpath()
        return path
    }()
    private static let sticker = Path(roundedRect: CGRect(x: 45, y: 52, width: 30, height: 30), cornerRadius: 10.5, style: .continuous)
    /// Where each paper stands, the first page last and in front.
    private static let places: [[(CGFloat, CGFloat, Double)]] = [[], [(60, 13.4, 0)], [(40, 14.8, -2.4), (80, 16.8, 2.4)], [(31, 17, -3.4), (89, 18, 3.4), (60, 12.4, 0)]]
    private static let order = [[], [0], [1, 0], [1, 2, 0]]

    private var lean: CGAffineTransform {
        let squeeze = 1 - 0.16 * open
        return CGAffineTransform(translationX: 0, y: 92 * (1 - squeeze)).scaledBy(x: 1, y: squeeze)
    }

    var body: some View {
        Canvas { context, _ in
            context.scaleBy(x: width / 120, y: width / 120)
            context.translateBy(x: 0, y: 8)
            if part != .front { paintBack(&context) }
            if part == .whole { paintPapers(&context) }
            if part != .back { paintFront(context) }
        }
        .frame(width: width, height: width * 0.9)
        .frame(width: width, height: width * Self.ratio, alignment: .bottom)
        .accessibilityHidden(true)
    }

    private func paintBack(_ context: inout GraphicsContext) {
        if hasGround {
            var ground = context
            ground.addFilter(.blur(radius: 2.6))
            ground.fill(Path(ellipseIn: CGRect(x: 8, y: 85, width: 104, height: 10)), with: .color(scheme == .dark ? .black.opacity(0.55) : paint.under.opacity(0.34)))
        }
        context.fill(Self.back, with: .color(paint.under))
        context.fill(Self.back, with: .color(.black.opacity(0.2)))
        var coat = context
        coat.clip(to: Self.back)
        coat.translateBy(x: 0, y: -1.4)
        coat.fill(Self.back, with: .color(paint.under))
        if isOnItsPaint { context.stroke(Self.back, with: .color(paint.paint.opacity(0.55)), lineWidth: 1) }
    }

    private func paintPapers(_ context: inout GraphicsContext) {
        let count = min(papers.count, 3)
        if count == 0 {
            // Room for one, penciled in.
            var empty = context
            empty.clip(to: Self.back)
            empty.translateBy(x: 62, y: 21.5)
            empty.rotate(by: .degrees(-1.4))
            empty.stroke(PaperPainter.sheet, with: .color(PageFormat.cream.opacity(0.45)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round, dash: [3.2, 2.6]))
            var plus = Path()
            plus.addLines([Self.p(-4.5, 10), Self.p(4.5, 10)])
            plus.addLines([Self.p(0, 5.5), Self.p(0, 14.5)])
            empty.stroke(plus, with: .color(PageFormat.cream.opacity(0.7)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        }
        for index in 0..<count {
            let place = Self.places[count][index], isLead = index == count - 1
            let at = Self.p(place.0 + (place.0 - 60) * 0.08 * open, place.1 - open * (isLead ? 14 : 9))
            PaperPainter.draw(&context, papers[Self.order[count][index]], at: at, degrees: place.2 * (1 + 0.5 * Double(open)), isLead: isLead && width >= 110, isDark: scheme == .dark)
        }
        // The front's shadow on them.
        if count > 0 {
            var shade = context
            shade.clip(to: Self.back.union(Path(CGRect(x: 4, y: -8, width: 112, height: 88))))
            shade.concatenate(lean)
            shade.translateBy(x: 0, y: -1.2)
            for (line, dark) in [(10, 0.03), (8, 0.035), (6, 0.04), (4, 0.05), (2, 0.06)] as [(CGFloat, Double)] {
                shade.stroke(Self.lip, with: .color(.black.opacity(dark)), style: StrokeStyle(lineWidth: line, lineCap: .round))
            }
        }
    }

    private func paintFront(_ context: GraphicsContext) {
        var board = context
        board.concatenate(lean)
        board.fill(Self.front, with: .color(paint.under))
        var coat = board
        coat.clip(to: Self.front)
        coat.translateBy(x: 0, y: -2.6)
        coat.fill(Self.front, with: .color(paint.paint))
        coat.fill(Self.front, with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(0.1), location: 0), .init(color: .clear, location: 0.45), .init(color: paint.under.opacity(0.22), location: 1)]),
                                                   startPoint: Self.p(0, 41), endPoint: Self.p(0, 92)))
        coat.clip(to: Self.front)
        let picture = pattern == .photo ? photo : nil
        if let picture, picture.size.width > 0 {
            let scale = max(120 / picture.size.width, 54 / picture.size.height)
            let size = CGSize(width: picture.size.width * scale, height: picture.size.height * scale)
            coat.draw(Image(uiImage: picture), in: CGRect(x: 60 - size.width / 2, y: 67 - size.height / 2, width: size.width, height: size.height))
            coat.fill(Self.front, with: .linearGradient(Gradient(colors: [.clear, .black.opacity(0.14)]), startPoint: Self.p(0, 60), endPoint: Self.p(0, 92)))
        } else {
            FolderPrint.draw(pattern, in: &coat, under: paint.under)
        }
        if width >= 72 {
            board.stroke(Self.lip.applying(CGAffineTransform(translationX: 0, y: -1.2)), with: .color(.white.opacity(fillsItself ? 0.62 : 0.3)),
                         style: StrokeStyle(lineWidth: fillsItself ? 1.2 : 0.9, lineCap: .round, dash: fillsItself ? [2.6, 3] : []))
        }
        if ribbon > 0 {
            let onHoney = paint == .honey
            var strip = board
            strip.clip(to: Path(CGRect(x: 90, y: 36, width: 26, height: 27 * ribbon)))
            var cast = strip
            cast.addFilter(.shadow(color: .black.opacity(0.22), radius: 1, y: 0.7))
            cast.fill(Self.ribbonShape, with: .color(onHoney ? Gouache.coral.under : Gouache.honey.under))
            strip.clip(to: Self.ribbonShape)
            strip.translateBy(x: -0.4, y: -1.2)
            strip.fill(Self.ribbonShape, with: .color(onHoney ? Gouache.coral.paint : Color(red: 0.94, green: 0.71, blue: 0.27)))
        }
        guard let sign else { return }
        if picture != nil || (pattern != nil && pattern != .photo) {
            var label = board
            label.addFilter(.shadow(color: .black.opacity(0.22), radius: 1.4, y: 0.8))
            label.fill(Self.sticker, with: .color(PageFormat.cream))
            SignPainter.draw(sign, in: &board, center: Self.p(60, 66.4), side: 17.5, weight: 1.8, color: paint.under)
        } else {
            SignPainter.draw(sign, in: &board, center: Self.p(60, 66.4), side: 26, weight: max(2.3, 1.5 * 120 / width))
        }
    }
}

/// What a folder's front is printed with, by hand.
enum FolderPrint {
    private static let dots: Path = {
        var path = Path()
        for row in 0..<6 {
            for column in 0..<13 {
                let x = CGFloat(column) * 10 + (row.isMultiple(of: 2) ? 0 : 5) + 2, y = 48 + CGFloat(row) * 8.4
                path.addEllipse(in: CGRect(x: x - 1.7, y: y - 1.7 + CGFloat((column * 7 + row * 3) % 3) * 0.3, width: 3.4, height: 3.2))
            }
        }
        return path
    }()
    private static let stripes: Path = {
        var path = Path()
        for column in 0..<14 {
            let x = CGFloat(column) * 12 - 34
            path.move(to: CGPoint(x: x, y: 96))
            path.addQuadCurve(to: CGPoint(x: x + 34, y: 38), control: CGPoint(x: x + 16 + CGFloat(column % 3), y: 68))
        }
        return path
    }()
    private static let waves: Path = {
        var path = Path()
        for row in 0..<6 {
            let y = 50 + CGFloat(row) * 8
            path.move(to: CGPoint(x: -2, y: y))
            for column in 0..<8 {
                let x = CGFloat(column) * 16
                path.addQuadCurve(to: CGPoint(x: x + 14, y: y), control: CGPoint(x: x + 6, y: y + (column.isMultiple(of: 2) ? -5 : 5)))
            }
        }
        return path
    }()

    static func draw(_ pattern: FolderPattern?, in context: inout GraphicsContext, under: Color) {
        switch pattern {
        case .dots: context.fill(dots, with: .color(PageFormat.cream.opacity(0.24)))
        case .stripes: context.stroke(stripes, with: .color(under.opacity(0.42)), style: StrokeStyle(lineWidth: 4.2, lineCap: .round))
        case .waves: context.stroke(waves, with: .color(PageFormat.cream.opacity(0.22)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        case .checks:
            for column in 0..<9 { context.fill(Path(CGRect(x: CGFloat(column) * 14 - 1, y: 36, width: 6, height: 62)), with: .color(under.opacity(0.22))) }
            for row in 0..<5 { context.fill(Path(CGRect(x: -2, y: 40 + CGFloat(row) * 12, width: 126, height: 5.4)), with: .color(under.opacity(0.22))) }
        case .photo, nil: break
        }
    }
}

// MARK: - The folder, small

/// The same folder in fewer strokes, with a sheet peeking out and its sign on the front.
struct FolderFace: View {
    let paint: Gouache
    var sign: String?
    var size: CGFloat = 32

    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    private static let back: Path = {
        var path = Path()
        path.move(to: p(3.2, 14))
        path.addCurve(to: p(9, 7.4), control1: p(3.2, 9.6), control2: p(5, 7.4))
        path.addLine(to: p(17.2, 7.4))
        path.addCurve(to: p(24.6, 11.2), control1: p(21.4, 7.4), control2: p(21, 11.2))
        path.addLine(to: p(39.2, 11.2))
        path.addCurve(to: p(44.8, 17), control1: p(43, 11.2), control2: p(44.8, 13.2))
        path.addLine(to: p(44.3, 38))
        path.addLine(to: p(3.7, 38))
        path.closeSubpath()
        return path
    }()
    private static let sheet = Path(roundedRect: CGRect(x: 7.8, y: 13, width: 32.4, height: 22), cornerRadius: 3, style: .continuous)
    private static let front: Path = {
        var path = Path()
        path.move(to: p(2.2, 25))
        path.addCurve(to: p(8, 19), control1: p(2, 21), control2: p(4, 19))
        path.addQuadCurve(to: p(40, 19), control: p(24, 19.8))
        path.addCurve(to: p(45.8, 25), control1: p(44, 19), control2: p(46, 21))
        path.addLine(to: p(44.8, 37.8))
        path.addCurve(to: p(38.6, 43.8), control1: p(44.5, 41.8), control2: p(42.4, 43.8))
        path.addLine(to: p(9.4, 43.8))
        path.addCurve(to: p(3.2, 37.8), control1: p(5.6, 43.8), control2: p(3.5, 41.8))
        path.closeSubpath()
        return path
    }()

    var body: some View {
        Canvas { context, size in
            let isSmall = size.width < 25
            context.scaleBy(x: size.width / 48, y: size.width / 48)
            context.fill(Self.back, with: .color(paint.under))
            context.fill(Self.sheet, with: .color(PageFormat.cream))
            if !isSmall { context.fill(Path(roundedRect: CGRect(x: 11, y: 14.8, width: 11, height: 2.2), cornerRadius: 1.1), with: .color(paint.paint.opacity(0.7))) }
            HandCut.coat(&context, body: Self.front, paint: paint.paint, under: paint.under, isSmall: isSmall, streaks: [], lift: isSmall ? 1.4 : 1.6)
            if sign != nil, size.width >= 17 {
                SignPainter.draw(sign, in: &context, center: CGPoint(x: 24, y: 31), side: isSmall ? 18.5 : 17, weight: isSmall ? 3 : 2.4)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - From pages

/// The papers of folders, kept while their pages don't change.
@MainActor
final class FolderPapers {
    static let shared = FolderPapers()
    /// All that changes how it's drawn: being painted isn't being edited.
    private struct Stamp: Equatable {
        let at: Date, icon: String?, holds: Bool
        init(_ page: Page) { at = page.updatedAt; icon = page.icon; holds = page.holdsPages }
    }
    private var kept: [UUID: (stamp: Stamp, paper: FolderPaper)] = [:]

    /// Pages as papers, without their pictures when those aren't read yet.
    func papers(_ pages: [Page]) -> [FolderPaper] { pages.map(paper) }

    func paper(_ page: Page) -> FolderPaper {
        let stamp = Stamp(page)
        if let kept = kept[page.uuid], kept.stamp == stamp { return kept.paper }
        let paper = Self.make(page)
        kept[page.uuid] = (stamp, paper)
        return paper
    }

    /// Reads the pictures those pages need; whether there was any.
    func readPictures(_ pages: [Page]) async -> Bool {
        var isNew = false
        for page in pages {
            guard var paper = kept[page.uuid]?.paper, paper.image == nil, paper.kind == .draw || paper.kind == .photo else { continue }
            let data: Data?
            if paper.kind == .draw {
                // The first photo on it, if it has any.
                let block = page.orderedBlocks.first { $0.type == .canvas }, photos = block?.canvas?.pictures ?? [:]
                data = photos.isEmpty ? nil : block?.board.items.lazy.compactMap { $0.picture.flatMap { photos[$0] } }.first
            } else {
                data = page.modelContext.flatMap { PageRepository(context: $0).cover(of: page) }.flatMap { $0.thumbnail ?? $0.data }
            }
            guard let data, !data.isEmpty, let image = await Self.shrink(data, to: 240) else { continue }
            paper.image = image
            kept[page.uuid] = (Stamp(page), paper)
            isNew = true
        }
        return isNew
    }

    /// A small copy of a picture, made off the main thread.
    nonisolated static func shrink(_ data: Data, to side: Int) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side,
                  ] as CFDictionary) else { return nil }
            return UIImage(cgImage: image)
        }.value
    }

    private static func make(_ page: Page) -> FolderPaper {
        let title = page.displayTitle
        if page.isFolder { return FolderPaper(id: page.uuid, kind: .folder, tint: page.gouache.paint, title: title) }
        if page.fileType != nil || page.isCodeProject { return FolderPaper(id: page.uuid, kind: .code, tint: .white, title: title) }
        if page.kind == .database { return FolderPaper(id: page.uuid, kind: .table, tint: PageFormat.database.paint, title: title) }
        // Its first lines, as long as they are on the page.
        let lines = page.plainTextCache.prefix(500).split(whereSeparator: \.isNewline).prefix(7).map { min(1, CGFloat($0.count) / 44) }
        var paper = FolderPaper(id: page.uuid, kind: .doc, tint: page.format?.paint ?? page.gouache.paint, title: title)
        if !lines.isEmpty { paper.lines = Array(lines) }
        switch page.madeAs {
        case .sheet: paper.kind = .sheet
        case .drawing: paper.kind = .draw
        case .checklist:
            paper.kind = .check
            paper.ticks = page.orderedBlocks.lazy.filter { $0.type == .todo }.prefix(6).map(\.isChecked)
        default:
            let boxes = page.orderedBlocks.lazy.filter { $0.type == .todo }.prefix(6).map(\.isChecked)
            if Array(boxes).count > 2 {
                paper.kind = .check
                paper.ticks = Array(boxes)
            } else if page.coverAssetUUID != nil, let context = page.modelContext, let cover = PageRepository(context: context).cover(of: page), PageRepository.coverPreset(of: cover) == nil {
                paper.kind = .photo
            }
        }
        return paper
    }
}

/// The photo on a folder's front, kept small.
@MainActor
enum FolderPhotos {
    private static let cache = NSCache<NSString, UIImage>()
    static func kept(_ folder: Page) -> UIImage? { folder.coverAssetUUID.flatMap { cache.object(forKey: $0.uuidString as NSString) } }

    static func read(_ folder: Page) async -> UIImage? {
        if let image = kept(folder) { return image }
        guard let id = folder.coverAssetUUID, let context = folder.modelContext, let asset = PageRepository(context: context).cover(of: folder),
              PageRepository.coverPreset(of: asset) == nil, !asset.data.isEmpty, let image = await FolderPapers.shrink(asset.data, to: 900) else { return nil }
        cache.setObject(image, forKey: id.uuidString as NSString)
        return image
    }
}

/// A folder of the person's, with its own papers, its print and its photo.
struct FolderStanding: View {
    let folder: Page
    var width: CGFloat = 120
    var open: CGFloat = 0
    var part = FolderPicture.Part.whole
    var showsRibbon = false
    var hasGround = true
    var isOnItsPaint = false
    /// The pages in it, when they're known already.
    var inside: [Page]?
    @State private var photo: UIImage?
    @State private var pictures = 0

    var body: some View {
        let mark = folder.mark
        let pages = Array((inside ?? folder.visibleChildren.filter { $0.kind != .row }).prefix(3))
        let _ = pictures
        FolderPicture(paint: folder.gouache, sign: mark.sign == Glyph.fileText.rawValue ? nil : mark.sign, pattern: mark.pattern, photo: photo ?? FolderPhotos.kept(folder),
                      papers: FolderPapers.shared.papers(pages), open: open, ribbon: showsRibbon && folder.isFavorite ? 1 : 0, part: part, width: width, hasGround: hasGround, isOnItsPaint: isOnItsPaint)
            .animation(Theme.Motion.lively, value: folder.isFavorite)
            .task(id: pages.map(\.updatedAt)) { if await FolderPapers.shared.readPictures(pages) { pictures += 1 } }
            .task(id: mark.pattern == .photo ? folder.coverAssetUUID : nil) { photo = mark.pattern == .photo ? await FolderPhotos.read(folder) : nil }
    }
}

extension Page {
    /// Itself as a folder to open.
    func folderPicture(width: CGFloat, isOpen: Bool = false) -> FolderStanding {
        FolderStanding(folder: self, width: width, open: isOpen ? 1 : 0, hasGround: false)
    }
}

#Preview("Folders") {
    let papers = [FolderPaper(kind: .doc, tint: PageFormat.document.paint, title: "Fisiología"), FolderPaper(kind: .sheet, tint: PageFormat.sheet.paint), FolderPaper(kind: .check, tint: PageFormat.checklist.paint, ticks: [true, true, false])]
    ScrollView {
        VStack(spacing: 24) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], spacing: 20) {
                ForEach(Array(Gouache.allCases.enumerated()), id: \.offset) { index, paint in
                    FolderPicture(paint: paint, sign: "leaf", pattern: index < 5 ? FolderPattern.allCases[index] : nil, papers: Array(papers.prefix(index % 4)), open: index == 7 ? 1 : 0, ribbon: index.isMultiple(of: 3) ? 1 : 0, width: 150)
                }
            }
            ForEach([84, 64, 36, 27, 20] as [CGFloat], id: \.self) { size in
                HStack(spacing: 10) { ForEach(Gouache.allCases.prefix(5)) { FolderFace(paint: $0, sign: "star", size: size) } }
            }
        }
        .padding()
    }
}
