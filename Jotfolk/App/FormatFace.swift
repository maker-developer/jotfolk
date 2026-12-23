import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The face of each thing Jotfolk makes, the way a Word or an Excel file has one, the same everywhere
// (the + menu, Home, Pages, the bar, search). All are one family: a clean sheet with its corner
// turned, in the color the whole world knows that kind of file by, and one white sign that says what
// is in it. What isn't a file (a to-do, a reminder) is a disc. Drawn on a 48-point grid.

enum PageFormat: String, CaseIterable, Identifiable {
    case document, checklist, drawing, paper, deck, sheet, database, project, todo, reminder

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
            // Small faces lose the brushwork and get a bolder sign, so they still read.
            // Small faces get a bolder sign, so they still read.
            let isSmall = size.width < 25
            context.scaleBy(x: unit, y: unit)
            let art = FaceArt.of(format)
            FaceArt.lay(&context, body: art.body, paint: format.paint, under: format.under, hasFold: art.isFile)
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

    /// A sheet with its corner cut, and the corner itself, turned.
    static let file: Path = {
        var path = Path()
        path.move(to: p(27.5, 2.5))
        path.addLine(to: p(40.5, 15.5))
        path.addArc(tangent1End: p(40.5, 45.5), tangent2End: p(7.5, 45.5), radius: 5.5)
        path.addArc(tangent1End: p(7.5, 45.5), tangent2End: p(7.5, 2.5), radius: 5.5)
        path.addArc(tangent1End: p(7.5, 2.5), tangent2End: p(27.5, 2.5), radius: 5.5)
        path.closeSubpath()
        return path
    }()
    static let fold: Path = {
        var path = Path()
        path.move(to: p(27.5, 2.5))
        path.addLine(to: p(40.5, 15.5))
        path.addArc(tangent1End: p(27.5, 15.5), tangent2End: p(27.5, 2.5), radius: 3.5)
        path.closeSubpath()
        return path
    }()

    /// The body in its color, a touch deeper at the foot, and its corner in a paler tint.
    static func lay(_ context: inout GraphicsContext, body: Path, paint: Color, under: Color, hasFold: Bool) {
        context.fill(body, with: .linearGradient(Gradient(colors: [paint, under]), startPoint: p(16, 2), endPoint: p(32, 46)))
        guard hasFold else { return }
        context.fill(fold, with: .color(paint))
        context.fill(fold, with: .color(.white.opacity(0.5)))
    }

    private static func make(_ format: PageFormat) -> FaceArt {
        var art = FaceArt()
        switch format {
        case .document:
            // A note: a few loose lines.
            line(&art.sign, p(15, 23.5), p(33, 23.5))
            line(&art.sign, p(15, 30.5), p(33, 30.5))
            line(&art.sign, p(15, 37.5), p(25, 37.5))
        case .paper:
            // A printed page: its title, and its text lined up on both sides.
            art.plate = box(14, 20.5, 12, 5, 1.4)
            for y in [30, 34.5, 39] as [CGFloat] { line(&art.sign, p(15, y), p(33, y)) }
            art.weight = 2.1
        case .sheet:
            // Cells.
            art.plate = box(13, 21, 22, 18.5, 2.4)
            line(&art.cut, p(13, 27.2), p(35, 27.2))
            line(&art.cut, p(13, 33.4), p(35, 33.4))
            line(&art.cut, p(21, 21), p(21, 39.5))
        case .deck:
            // A slide, with bars going up.
            art.plate = box(12.5, 21, 23, 17.5, 2.4)
            line(&art.cut, p(18.4, 34.9), p(18.4, 31))
            line(&art.cut, p(24, 34.9), p(24, 28))
            line(&art.cut, p(29.6, 34.9), p(29.6, 24.8))
            art.cutWeight = 3
        case .database:
            // The cylinder every diagram draws.
            art.plate.addRect(CGRect(x: 14.5, y: 23.5, width: 19, height: 13))
            art.plate.addEllipse(in: CGRect(x: 14.5, y: 32.7, width: 19, height: 7.6))
            art.plate.addEllipse(in: CGRect(x: 14.5, y: 19.7, width: 19, height: 7.6))
            for y in [23.5, 30] as [CGFloat] {
                art.cut.move(to: p(14.5, y))
                art.cut.addCurve(to: p(33.5, y), control1: p(15.5, y + 5), control2: p(32.5, y + 5))
            }
            art.cutWeight = 1.9
        case .drawing:
            // A pencil and its stroke.
            art.plate.move(to: p(16, 36.6))
            for point in [p(17.4, 30.6), p(28.4, 19.6), p(33, 24.2), p(22, 35.2)] { art.plate.addLine(to: point) }
            art.plate.closeSubpath()
            line(&art.cut, p(25.2, 22.2), p(30.4, 27.4))
            art.cutWeight = 1.8
            line(&art.sign, p(24.5, 39), p(33.5, 39))
            art.weight = 2.6
        case .checklist:
            for y in [24, 34.5] as [CGFloat] {
                line(&art.sign, p(14, y), p(16.8, y + 2.8), p(21.4, y - 2.6))
                line(&art.sign, p(26.4, y), p(34, y))
            }
            art.weight = 2.8
        case .project:
            line(&art.sign, p(18.4, 23.4), p(12.8, 30), p(18.4, 36.6))
            line(&art.sign, p(29.6, 23.4), p(35.2, 30), p(29.6, 36.6))
            line(&art.sign, p(26, 21.6), p(22, 38.4))
            art.weight = 2.8
        case .todo:
            art.body = Path(ellipseIn: CGRect(x: 3.5, y: 3.5, width: 41, height: 41))
            art.isFile = false
            line(&art.sign, p(15, 24.8), p(21.4, 31.2), p(33.4, 17.6))
            art.weight = 4.2
        case .reminder:
            art.body = Path(ellipseIn: CGRect(x: 3.5, y: 3.5, width: 41, height: 41))
            art.isFile = false
            var bell = Path()
            bell.move(to: p(24, 11.5))
            bell.addCurve(to: p(32.4, 20.5), control1: p(29, 11.5), control2: p(32.4, 15.2))
            bell.addCurve(to: p(35.6, 29.6), control1: p(32.4, 25.6), control2: p(33.4, 27.6))
            bell.addCurve(to: p(34.4, 32), control1: p(36.6, 30.6), control2: p(36, 32))
            bell.addLine(to: p(13.6, 32))
            bell.addCurve(to: p(12.4, 29.6), control1: p(12, 32), control2: p(11.4, 30.6))
            bell.addCurve(to: p(15.6, 20.5), control1: p(14.6, 27.6), control2: p(15.6, 25.6))
            bell.addCurve(to: p(24, 11.5), control1: p(15.6, 15.2), control2: p(19, 11.5))
            bell.closeSubpath()
            art.plate = bell
            art.plate.addPath(Path { $0.move(to: p(19.8, 34)); $0.addLine(to: p(28.2, 34)); $0.addCurve(to: p(19.8, 34), control1: p(27.4, 39.2), control2: p(20.6, 39.2)) })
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
