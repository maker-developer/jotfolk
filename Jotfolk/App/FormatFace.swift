import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The face of each thing Jotfolk makes, the way a Word or an Excel file has one, the same everywhere
// (the + menu, Home, Pages, the bar, search). All are one family: a clean sheet with its corner
// turned, in the color the whole world knows that kind of file by, and one white sign that says what
// is in it. What isn't a file (a to-do, a reminder) is a disc. Drawn on a 48-point grid, everything
// even about its middle: what has two sides is one side and its reflection.

enum PageFormat: String, CaseIterable, Identifiable {
    case document, checklist, drawing, paper, deck, sheet, database, meeting, project, todo, reminder

    var id: String { rawValue }

    /// The color its kind is known by anywhere: Word's blue, Excel's green, PowerPoint's orange. Never shared.
    var paint: Color {
        switch self {
        case .document: .dynamic(light: 0xF2A90F, dark: 0xF2A90F)
        case .checklist: .dynamic(light: 0x14A3A8, dark: 0x14A3A8)
        case .drawing: .dynamic(light: 0xE0458B, dark: 0xE0458B)
        case .paper: .dynamic(light: 0x2B7CD3, dark: 0x2B7CD3)
        case .deck: .dynamic(light: 0xEE6A3F, dark: 0xEE6A3F)
        case .sheet: .dynamic(light: 0x21A366, dark: 0x21A366)
        case .database: .dynamic(light: 0x8457E8, dark: 0x8457E8)
        case .meeting: .dynamic(light: 0xC22F55, dark: 0xD63F66)
        case .project: .dynamic(light: 0x465267, dark: 0x7A88A1)
        case .todo: .dynamic(light: 0x3D7BF4, dark: 0x3D7BF4)
        case .reminder: .dynamic(light: 0xF0444B, dark: 0xF0444B)
        }
    }

    /// The same, deeper: where the light goes at its foot.
    var under: Color {
        switch self {
        case .document: .dynamic(light: 0xD98A00, dark: 0xD98A00)
        case .checklist: .dynamic(light: 0x0B7F86, dark: 0x0B7F86)
        case .drawing: .dynamic(light: 0xB92A6C, dark: 0xB92A6C)
        case .paper: .dynamic(light: 0x185ABD, dark: 0x185ABD)
        case .deck: .dynamic(light: 0xC8421D, dark: 0xC8421D)
        case .sheet: .dynamic(light: 0x107C41, dark: 0x107C41)
        case .database: .dynamic(light: 0x6236C4, dark: 0x6236C4)
        case .meeting: .dynamic(light: 0x93183B, dark: 0xA3244A)
        case .project: .dynamic(light: 0x2A3344, dark: 0x56637B)
        case .todo: .dynamic(light: 0x2459D6, dark: 0x2459D6)
        case .reminder: .dynamic(light: 0xCB2530, dark: 0xCB2530)
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .document: "Page"
        case .checklist: "Checklist"
        case .drawing: "Drawing"
        case .paper: "Document"
        case .deck: "Presentation"
        case .sheet: "Spreadsheet"
        case .database: "Database"
        case .meeting: "Meeting"
        case .project: "Code Project"
        case .todo: "To-do"
        case .reminder: "Reminder"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .document: "Blank, for anything"
        case .checklist: "Starts with boxes to tick"
        case .drawing: "A canvas to draw by hand"
        case .paper: "On paper, like Word"
        case .deck: "Slides, like PowerPoint"
        case .sheet: "Cells and formulas, like Excel"
        case .database: "A table with views and filters"
        case .meeting: "Recorded and written down, with its notes"
        case .project: "An app, a website or a script, with its files"
        case .todo: "With a date if you like"
        case .reminder: "Rings at the time you choose"
        }
    }

    static let cream = Color.dynamic(light: 0xFFFAEF, dark: 0xFFF7E8)
}

// MARK: - The face

struct FormatFace: View {
    let format: PageFormat
    var size: CGFloat = 32
    /// How much of its sign is painted, 0 to 1: the brush writes it as the face arrives.
    var painted: CGFloat = 1

    /// A sheet of paper and its turned corner, for the faces of files.
    static let sheet = FaceArt.file
    static let fold = FaceArt.fold

    var body: some View {
        FaceCanvas(format: format, painted: painted)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

private struct FaceCanvas: View, @MainActor Animatable {
    let format: PageFormat
    var painted: CGFloat

    var animatableData: CGFloat {
        get { painted }
        set { painted = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let unit = size.width / 48
            // Small faces get a bolder sign and none of the fine light, so they still read.
            let isSmall = size.width < 25
            context.scaleBy(x: unit, y: unit)
            let art = FaceArt.of(format)
            FaceArt.lay(&context, body: art.body, paint: format.paint, under: format.under, hasFold: art.isFile, isSmall: isSmall)
            guard painted > 0.01 else { return }
            var ink = context
            ink.opacity = min(1, painted * 1.6)
            ink.fill(art.plate, with: .color(.white))
            ink.stroke(art.cut, with: .color(format.under), style: StrokeStyle(lineWidth: art.cutWeight * (isSmall ? 1.2 : 1), lineCap: art.cutCap, lineJoin: .round))
            let sign = painted >= 1 ? art.sign : art.sign.trimmedPath(from: 0, to: max(0.001, painted))
            context.stroke(sign, with: .color(.white), style: StrokeStyle(lineWidth: art.weight * (isSmall ? 1.2 : 1), lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - By hand

/// What every face is made with: paper cut by hand and two coats of gouache.
enum HandCut {
    static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    /// Rounded and cut by hand: no side is quite straight and no corner quite like the next.
    static func tile(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, radius: CGFloat, bow: CGFloat = 0.8) -> Path {
        var path = Path()
        let corners = [a, b, c, d]
        let radii = [radius, radius * 1.12, radius * 0.94, radius * 1.06]
        func toward(_ from: CGPoint, _ to: CGPoint, _ distance: CGFloat) -> CGPoint {
            let length = max(1, hypot(to.x - from.x, to.y - from.y))
            return p(from.x + (to.x - from.x) * distance / length, from.y + (to.y - from.y) * distance / length)
        }
        for index in 0..<4 {
            let corner = corners[index], next = corners[(index + 1) % 4], previous = corners[(index + 3) % 4]
            let start = toward(corner, previous, radii[index]), end = toward(corner, next, radii[index])
            if index == 0 { path.move(to: start) }
            path.addCurve(to: end, control1: toward(corner, previous, radii[index] * 0.36), control2: toward(corner, next, radii[index] * 0.36))
            let stop = toward(next, corner, radii[(index + 1) % 4])
            // Outward, by a hair.
            let nx = (next.y - corner.y), ny = -(next.x - corner.x), n = max(1, hypot(nx, ny))
            path.addQuadCurve(to: stop, control: p((end.x + stop.x) / 2 + nx / n * bow, (end.y + stop.y) / 2 + ny / n * bow))
        }
        path.closeSubpath()
        return path
    }

    static let streaks: [Path] = [(9.5, 6, 30), (12, 9, 22), (15.2, 5, 17), (37, 24, 42), (39.6, 29, 40)].map { y, from, to in
        var path = Path()
        path.move(to: p(from, y + 0.7))
        path.addQuadCurve(to: p(to, y - 0.9), control: p((from + to) / 2, y - 1.1))
        return path
    }

    /// The first coat, the second a hair higher, and the dry brush over it.
    static func coat(_ context: inout GraphicsContext, body: Path, paint: Color, under: Color, isSmall: Bool, streaks: [Path] = HandCut.streaks, lift: CGFloat = 2) {
        context.fill(body, with: .color(under))
        var coat = context
        coat.clip(to: body)
        coat.translateBy(x: isSmall ? 0 : -0.35 * lift, y: -lift)
        coat.fill(body, with: .color(paint))
        guard !isSmall else { return }
        // The dry brush: a few thin streaks where the paint ran out.
        coat.clip(to: body)
        for (index, streak) in streaks.enumerated() {
            coat.stroke(streak, with: .color(.white.opacity(index.isMultiple(of: 2) ? 0.17 : 0.11)),
                        style: StrokeStyle(lineWidth: index.isMultiple(of: 2) ? 1.5 : 0.8, lineCap: .round))
        }
    }
}

// MARK: - The drawings

/// One face's shapes: its body, what's white in it, what's cut out of the white, and its sign in line.
struct FaceArt {
    var body: Path = FaceArt.file
    var isFile = true
    var plate = Path()
    var cut = Path()
    var cutWeight: CGFloat = 2.2
    var cutCap: CGLineCap = .butt
    var sign = Path()
    var weight: CGFloat = 3

    static func of(_ format: PageFormat) -> FaceArt { all[format]! }
    private static let all = Dictionary(uniqueKeysWithValues: PageFormat.allCases.map { ($0, make($0)) })

    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    private static func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: radius, style: .continuous)
    }
    private static func line(_ path: inout Path, _ points: CGPoint...) {
        path.move(to: points[0])
        for point in points.dropFirst() { path.addLine(to: point) }
    }

    /// A sheet 33 wide and 43 tall, its middle at 24, with its corner cut at 45 degrees.
    static let file: Path = {
        var path = Path()
        path.move(to: p(24, 2.5))
        path.addArc(tangent1End: p(28.5, 2.5), tangent2End: p(40.5, 14.5), radius: 2)
        path.addArc(tangent1End: p(40.5, 14.5), tangent2End: p(40.5, 45.5), radius: 2)
        path.addArc(tangent1End: p(40.5, 45.5), tangent2End: p(7.5, 45.5), radius: 6)
        path.addArc(tangent1End: p(7.5, 45.5), tangent2End: p(7.5, 2.5), radius: 6)
        path.addArc(tangent1End: p(7.5, 2.5), tangent2End: p(24, 2.5), radius: 6)
        path.closeSubpath()
        return path
    }()
    /// The corner itself, turned: the same triangle on the other side of the cut.
    static let fold: Path = {
        var path = Path()
        path.move(to: p(28.5, 2.5))
        path.addLine(to: p(40.5, 14.5))
        path.addArc(tangent1End: p(28.5, 14.5), tangent2End: p(28.5, 2.5), radius: 3.6)
        path.closeSubpath()
        return path
    }()
    static let disc = Path(ellipseIn: CGRect(x: 3.5, y: 3.5, width: 41, height: 41))

    /// The body in its color, lit from right above so both its sides are the same, a thread of light
    /// along its top edge, and its corner in a paler tint with its shadow under it.
    static func lay(_ context: inout GraphicsContext, body: Path, paint: Color, under: Color, hasFold: Bool, isSmall: Bool = false) {
        context.fill(body, with: .linearGradient(Gradient(colors: [paint, under]), startPoint: p(24, 2.5), endPoint: p(24, 45.5)))
        var inside = context
        inside.clip(to: body)
        if !isSmall {
            inside.stroke(body, with: .linearGradient(Gradient(colors: [.white.opacity(0.34), .white.opacity(0)]), startPoint: p(24, 2.5), endPoint: p(24, 20)), lineWidth: 1.5)
        }
        guard hasFold else { return }
        if !isSmall {
            inside.fill(fold.applying(CGAffineTransform(translationX: -1.3, y: 1.3)), with: .color(under.opacity(0.55)))
        }
        inside.fill(fold, with: .color(paint))
        inside.fill(fold, with: .linearGradient(Gradient(colors: [.white.opacity(0.42), .white.opacity(0.68)]), startPoint: p(34.5, 8.5), endPoint: p(28.5, 14.5)))
    }

    /// A shape and its reflection across the middle.
    private static func mirrored(_ half: Path) -> Path {
        var path = half
        path.addPath(half.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 48, ty: 0)))
        return path
    }

    private static func make(_ format: PageFormat) -> FaceArt {
        // Every sign of a file sits in the same box, 20 by 17 around (24, 30), and is even about its middle.
        var art = FaceArt()
        switch format {
        case .document:
            // A note: a few loose lines.
            line(&art.sign, p(15.4, 23.5), p(32.6, 23.5))
            line(&art.sign, p(15.4, 30), p(32.6, 30))
            line(&art.sign, p(15.4, 36.5), p(25, 36.5))
            art.weight = 2.8
        case .paper:
            // A printed page: its title in the middle, and its text lined up on both sides.
            art.plate = box(18, 20.6, 12, 4.4, 1.6)
            for y in [29.8, 34.3, 38.8] as [CGFloat] { line(&art.sign, p(15, y), p(33, y)) }
            art.weight = 2
        case .sheet:
            // Cells: two columns and three rows, all the same.
            art.plate = box(14, 21, 20, 18, 2.8)
            line(&art.cut, p(14, 27), p(34, 27))
            line(&art.cut, p(14, 33), p(34, 33))
            line(&art.cut, p(24, 21), p(24, 39))
            art.cutWeight = 1.9
        case .deck:
            // A slide, with bars going up, as far from each other as from its edges.
            art.plate = box(13, 21.5, 22, 17, 2.8)
            line(&art.cut, p(18.5, 35), p(18.5, 31.4))
            line(&art.cut, p(24, 35), p(24, 28.2))
            line(&art.cut, p(29.5, 35), p(29.5, 25))
            art.cutWeight = 2.9
        case .database:
            // The cylinder every diagram draws: its lid and two bands of one height.
            let wide: CGFloat = 19, lid: CGFloat = 6.4
            art.plate.addEllipse(in: CGRect(x: 14.5, y: 20.2, width: wide, height: lid))
            art.plate.addRect(CGRect(x: 14.5, y: 23.4, width: wide, height: 13.2))
            art.plate.addEllipse(in: CGRect(x: 14.5, y: 33.4, width: wide, height: lid))
            for y in [23.4, 30] as [CGFloat] {
                // The lower half of the lid, over again.
                art.cut.move(to: p(14.5, y))
                art.cut.addCurve(to: p(24, y + lid / 2), control1: p(14.5, y + lid * 0.276), control2: p(18.75, y + lid / 2))
                art.cut.addCurve(to: p(33.5, y), control1: p(29.25, y + lid / 2), control2: p(33.5, y + lid * 0.276))
            }
            art.cutWeight = 1.7
        case .drawing:
            // A pencil at 45 degrees, even about its own length, over the line it drew.
            var pencil = Path()
            pencil.move(to: p(0, 11))
            pencil.addLine(to: p(-3.1, 5))
            pencil.addArc(tangent1End: p(-3.1, -9.4), tangent2End: p(3.1, -9.4), radius: 1.5)
            pencil.addArc(tangent1End: p(3.1, -9.4), tangent2End: p(3.1, 5), radius: 1.5)
            pencil.addLine(to: p(3.1, 5))
            pencil.closeSubpath()
            var ring = Path()
            line(&ring, p(-3.4, -4.6), p(3.4, -4.6))
            let place = CGAffineTransform(translationX: 24.4, y: 27.4).rotated(by: .pi / 4)
            art.plate = pencil.applying(place)
            art.cut = ring.applying(place)
            art.cutWeight = 1.6
            line(&art.sign, p(15.2, 39.4), p(32.8, 39.4))
            art.weight = 2.4
        case .meeting:
            // A voice: five bars, the tallest in the middle.
            for (x, half) in [(24, 9), (19, 5.6), (29, 5.6), (14, 2.2), (34, 2.2)] as [(CGFloat, CGFloat)] { line(&art.sign, p(x, 30 - half), p(x, 30 + half)) }
            art.weight = 2.8
        case .checklist:
            for y in [24.8, 35.2] as [CGFloat] {
                line(&art.sign, p(13.8, y), p(16.4, y + 2.6), p(21.6, y - 2.6))
                line(&art.sign, p(26.6, y), p(34.2, y))
            }
            art.weight = 2.6
        case .project:
            var bracket = Path()
            line(&bracket, p(18.8, 24.2), p(13, 30), p(18.8, 35.8))
            art.sign = mirrored(bracket)
            line(&art.sign, p(26, 22), p(22, 38))
            art.weight = 2.6
        case .todo:
            art.body = disc
            art.isFile = false
            line(&art.sign, p(15.2, 24.6), p(21.2, 30.6), p(32.8, 19))
            art.weight = 4
        case .reminder:
            art.body = disc
            art.isFile = false
            // Half a bell and its clapper, and the same again.
            var bell = Path()
            bell.move(to: p(24, 11.2))
            bell.addCurve(to: p(32.4, 20.2), control1: p(28.9, 11.2), control2: p(32.4, 15))
            bell.addCurve(to: p(35.6, 28.8), control1: p(32.4, 24.9), control2: p(33.6, 26.9))
            bell.addCurve(to: p(34.6, 31.6), control1: p(36.8, 30), control2: p(36.2, 31.6))
            bell.addLine(to: p(24, 31.6))
            bell.closeSubpath()
            bell.move(to: p(24, 33.8))
            bell.addLine(to: p(28.4, 33.8))
            bell.addCurve(to: p(24, 37.6), control1: p(28, 36.2), control2: p(26.2, 37.6))
            bell.closeSubpath()
            art.plate = mirrored(bell)
        }
        return art
    }
}

#Preview("Faces") {
    VStack(spacing: 20) {
        ForEach([72, 40, 30, 20, 14] as [CGFloat], id: \.self) { size in
            HStack(spacing: 12) { ForEach(PageFormat.allCases) { FormatFace(format: $0, size: size) } }
        }
    }
    .padding()
}
