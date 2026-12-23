import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The face of each thing Jotfolk makes, the way a Word or an Excel file has one: its own cut-out
// shape and its own color, the same everywhere (the + menu, Home, Pages, the bar, search). All
// are made alike, in gouache: a flat coat of paint, a second, darker one showing under its lower
// edge, a dry brush over the top, and one sign in cream. Drawn on a 48-point grid.

enum PageFormat: String, CaseIterable, Identifiable {
    case document, checklist, drawing, paper, deck, sheet, database, project, todo, reminder

    var id: String { rawValue }

    /// Its color: solid in both modes, never shared with another format.
    var paint: Color {
        switch self {
        case .document: .dynamic(light: 0x4A7BD4, dark: 0x5C8BE2)
        case .checklist: .dynamic(light: 0xCF8E22, dark: 0xD79A34)
        case .drawing: .dynamic(light: 0xDB6389, dark: 0xE0769A)
        case .paper: .dynamic(light: 0x8C6244, dark: 0xA0744F)
        case .deck: .dynamic(light: 0xBF3F58, dark: 0xCB5069)
        case .sheet: .dynamic(light: 0x3B9767, dark: 0x46A776)
        case .database: .dynamic(light: 0x7C64CC, dark: 0x8D77DB)
        case .project: .dynamic(light: 0x3F4A5E, dark: 0x66758F)
        case .todo: .dynamic(light: 0x25959A, dark: 0x33A5AA)
        case .reminder: .dynamic(light: 0xDC5F40, dark: 0xE5714F)
        }
    }

    /// The first coat, showing under the lower edge.
    var under: Color {
        switch self {
        case .document: .dynamic(light: 0x335CA8, dark: 0x3C64B0)
        case .checklist: .dynamic(light: 0xA26A10, dark: 0xA6731F)
        case .drawing: .dynamic(light: 0xB24468, dark: 0xB25272)
        case .paper: .dynamic(light: 0x68452D, dark: 0x755239)
        case .deck: .dynamic(light: 0x932B41, dark: 0x9A364C)
        case .sheet: .dynamic(light: 0x28744D, dark: 0x2E7C55)
        case .database: .dynamic(light: 0x5B46A5, dark: 0x6552B0)
        case .project: .dynamic(light: 0x283142, dark: 0x47546B)
        case .todo: .dynamic(light: 0x166F74, dark: 0x1F7C81)
        case .reminder: .dynamic(light: 0xB04327, dark: 0xB55034)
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
    static let sheet = FaceArt.of(.document).body
    static let fold = FaceArt.of(.document).fold ?? Path()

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
            let isSmall = size.width < 25
            context.scaleBy(x: unit, y: unit)
            let art = FaceArt.of(format)

            HandCut.coat(&context, body: art.body, paint: format.paint, under: format.under, isSmall: isSmall)
            if let fold = art.fold {
                context.fill(fold, with: .color(PageFormat.cream.opacity(0.62)))
            }
            for (path, color) in art.spots {
                context.fill(path, with: .color(color.opacity(min(1, painted * 1.6))))
            }
            let sign = painted >= 1 ? art.sign : art.sign.trimmedPath(from: 0, to: max(0.001, painted))
            if painted > 0.01 {
                context.stroke(sign, with: .color(PageFormat.cream),
                               style: StrokeStyle(lineWidth: art.weight * (isSmall ? 1.22 : 1), lineCap: .round, lineJoin: .round))
            }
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

/// One face's shapes: its cut-out body, a folded corner, its sign in line and its spots of paint.
private struct FaceArt {
    var body: Path
    var fold: Path?
    var sign = Path()
    var weight: CGFloat = 3.2
    var spots: [(Path, Color)] = []

    static func of(_ format: PageFormat) -> FaceArt { all[format]! }
    private static let all = Dictionary(uniqueKeysWithValues: PageFormat.allCases.map { ($0, make($0)) })

    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    private static func line(_ path: inout Path, _ points: CGPoint...) {
        path.move(to: points[0])
        for point in points.dropFirst() { path.addLine(to: point) }
    }

    private static func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }

    private static func make(_ format: PageFormat) -> FaceArt {
        var art: FaceArt
        switch format {
        case .document:
            // A sheet of paper with its corner turned.
            var body = Path()
            body.move(to: p(14.5, 3.6))
            body.addLine(to: p(28.6, 3.2))
            body.addLine(to: p(40.4, 14.8))
            body.addLine(to: p(40.7, 38))
            body.addCurve(to: p(34, 45), control1: p(40.8, 43), control2: p(38.6, 44.8))
            body.addLine(to: p(14, 45.2))
            body.addCurve(to: p(7.4, 38.4), control1: p(9.4, 45.2), control2: p(7.4, 43))
            body.addLine(to: p(7.7, 10.4))
            body.addCurve(to: p(14.5, 3.6), control1: p(7.8, 5.8), control2: p(10, 3.8))
            body.closeSubpath()
            art = FaceArt(body: body)
            var fold = Path()
            fold.move(to: p(28.6, 3.2))
            fold.addLine(to: p(40.4, 14.8))
            fold.addLine(to: p(32.6, 15))
            fold.addCurve(to: p(28.4, 10.8), control1: p(29.8, 15), control2: p(28.4, 13.6))
            fold.closeSubpath()
            art.fold = fold
            line(&art.sign, p(15.5, 22.6), p(32.5, 22.2))
            line(&art.sign, p(15.5, 29.6), p(32.4, 29.8))
            line(&art.sign, p(15.6, 36.6), p(25.6, 36.4))

        case .checklist:
            // A card with one thing done and one to go.
            art = FaceArt(body: HandCut.tile(p(5.5, 4), p(43, 5), p(42, 44), p(4.6, 43.4), radius: 14))
            line(&art.sign, p(11.8, 17), p(15.4, 20.8), p(21.4, 12.8))
            line(&art.sign, p(27.4, 17), p(36, 16.8))
            art.sign.addEllipse(in: CGRect(x: 12.6, y: 27, width: 7.6, height: 7.6))
            line(&art.sign, p(27.4, 30.8), p(36, 31))

        case .drawing:
            // A painter's palette, with four wet colors.
            var body = Path()
            body.move(to: p(23.4, 4))
            body.addCurve(to: p(45, 21.4), control1: p(36, 3.4), control2: p(45.2, 11))
            body.addCurve(to: p(35.2, 30.4), control1: p(44.8, 28), control2: p(41, 30.4))
            body.addCurve(to: p(29.6, 36), control1: p(31, 30.4), control2: p(28.6, 32.4))
            body.addCurve(to: p(23.4, 44.6), control1: p(30.8, 40.8), control2: p(29, 44.4))
            body.addCurve(to: p(3.2, 24.8), control1: p(12, 45), control2: p(3.4, 36.6))
            body.addCurve(to: p(23.4, 4), control1: p(3, 12.4), control2: p(11.4, 4.6))
            body.closeSubpath()
            art = FaceArt(body: body)
            art.spots = [
                (dot(12.6, 23.4, 3.8), Color(red: 1, green: 0.84, blue: 0.45)),
                (dot(18.6, 34.4, 3.8), Color(red: 0.74, green: 0.93, blue: 0.76)),
                (dot(20.4, 12.8, 3.8), PageFormat.cream),
                (dot(32.8, 16.6, 3.8), Color(red: 0.72, green: 0.86, blue: 1)),
            ]
        case .paper:
            // A printed sheet over another: its title, and its text lined up on both sides.
            var body = HandCut.tile(p(12.4, 2.8), p(42.6, 3.4), p(42.2, 40), p(12, 40.4), radius: 5, bow: 0.4)
            body.addPath(HandCut.tile(p(5.4, 7.6), p(36.6, 7.2), p(36.8, 45), p(5.8, 45.2), radius: 5, bow: 0.4))
            art = FaceArt(body: body)
            art.spots = [(HandCut.tile(p(11.2, 13.6), p(24.4, 13.4), p(24.4, 18.6), p(11.2, 18.8), radius: 1.6, bow: 0), PageFormat.cream)]
            for y in [24.6, 30.8, 37] as [CGFloat] { line(&art.sign, p(12.6, y), p(y > 36 ? 23.4 : 30.2, y - 0.2)) }
            art.weight = 2.9

        case .deck:
            // A screen on its stand, with a chart going up.
            var body = HandCut.tile(p(2.8, 5), p(45, 4.2), p(45.2, 33.6), p(3.4, 34.2), radius: 7, bow: 0.5)
            body.addPath(HandCut.tile(p(21.4, 30), p(26.8, 30), p(27, 42), p(21.2, 42), radius: 1.4, bow: 0))
            body.addPath(HandCut.tile(p(13.6, 39.8), p(34.6, 39.4), p(34.8, 45), p(13.4, 45.4), radius: 2.6, bow: 0))
            art = FaceArt(body: body)
            line(&art.sign, p(13.4, 26.4), p(13.4, 21))
            line(&art.sign, p(24, 26.4), p(24, 16.4))
            line(&art.sign, p(34.6, 26.2), p(34.6, 11.4))
            art.weight = 4.2

        case .sheet:
            // A block of cells: the headings pale, the cells bright.
            art = FaceArt(body: HandCut.tile(p(3.6, 5), p(44, 4), p(44.4, 43.4), p(4.2, 44.2), radius: 11))
            for (row, y) in [10.2, 20, 29.8].enumerated() {
                let pale = PageFormat.cream.opacity(0.55)
                art.spots.append((HandCut.tile(p(10, y), p(18.6, y), p(18.6, y + 6.8), p(10, y + 6.8), radius: 2.2, bow: 0), pale))
                art.spots.append((HandCut.tile(p(22, y), p(38.4, y), p(38.4, y + 6.8), p(22, y + 6.8), radius: 2.2, bow: 0), row == 0 ? pale : PageFormat.cream))
            }

        case .database:
            // Three records, stacked by hand.
            var body = HandCut.tile(p(4.6, 3.6), p(42.4, 4), p(42.2, 16), p(4.4, 15.8), radius: 5, bow: 0.4)
            body.addPath(HandCut.tile(p(6.4, 18.4), p(44.4, 18), p(44.6, 30.2), p(6.2, 30.4), radius: 5, bow: 0.4))
            body.addPath(HandCut.tile(p(3.6, 32.8), p(41.4, 33), p(41.6, 45.2), p(3.8, 45), radius: 5, bow: 0.4))
            art = FaceArt(body: body)
            art.spots = [(dot(11.4, 8.8, 2.3), PageFormat.cream), (dot(13.4, 23.3, 2.3), PageFormat.cream), (dot(10.6, 37.9, 2.3), PageFormat.cream)]
            line(&art.sign, p(19, 8.8), p(35, 8.8))
            line(&art.sign, p(21, 23.4), p(33, 23.2))
            line(&art.sign, p(18.2, 37.9), p(34, 38))
            art.weight = 2.9

        case .project:
            // A window with code in it.
            art = FaceArt(body: HandCut.tile(p(2.6, 8), p(45, 7), p(45.6, 41), p(3.2, 41.8), radius: 11))
            line(&art.sign, p(16.4, 17), p(10.4, 23.6), p(16.6, 30.2))
            line(&art.sign, p(26.6, 14.6), p(21.6, 32.6))
            line(&art.sign, p(31.8, 17), p(37.8, 23.6), p(31.6, 30.2))

        case .todo:
            // A pebble with its tick.
            var body = Path()
            body.move(to: p(25, 3))
            body.addCurve(to: p(45, 22), control1: p(37, 2.8), control2: p(44.6, 11))
            body.addCurve(to: p(25.6, 45), control1: p(45.6, 35), control2: p(37.6, 44.4))
            body.addCurve(to: p(3, 25.4), control1: p(13, 45.6), control2: p(3.4, 37.6))
            body.addCurve(to: p(25, 3), control1: p(2.6, 12.4), control2: p(12, 3.2))
            body.closeSubpath()
            art = FaceArt(body: body)
            line(&art.sign, p(14.4, 23.8), p(21.4, 30.8), p(34, 15.6))
            art.weight = 4.4

        case .reminder:
            // A bell, its clapper swinging.
            var body = Path()
            body.move(to: p(24.2, 2.8))
            body.addCurve(to: p(38.2, 18.4), control1: p(33.4, 2.6), control2: p(38, 9))
            body.addCurve(to: p(44.4, 34), control1: p(38.4, 27), control2: p(41, 29.6))
            body.addCurve(to: p(41, 38.6), control1: p(46, 36.4), control2: p(44.2, 38.4))
            body.addLine(to: p(7, 38.8))
            body.addCurve(to: p(3.8, 34.2), control1: p(3.8, 38.8), control2: p(2.2, 36.6))
            body.addCurve(to: p(10, 18.6), control1: p(7, 29.8), control2: p(9.8, 27))
            body.addCurve(to: p(24.2, 2.8), control1: p(10.2, 9.2), control2: p(15, 3))
            body.closeSubpath()
            body.addEllipse(in: CGRect(x: 18.6, y: 40, width: 11.6, height: 6.4))
            art = FaceArt(body: body)
            art.sign.move(to: p(16.8, 19.4))
            art.sign.addCurve(to: p(23.6, 10), control1: p(16.8, 14), control2: p(19.4, 10.6))
            line(&art.sign, p(13, 30.4), p(35.4, 30.2))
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
