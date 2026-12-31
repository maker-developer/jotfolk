#if os(iOS)
import JotfolkCore
import JotfolkDesign
import PencilKit
import SwiftUI
import UIKit

// The instruments of the board and how each one is held: its paint, its size, its strength.

enum BoardInstrument: String, CaseIterable, Identifiable, Codable {
    case ink, pencil, gouache, watercolor, crayon, marker, reed

    var id: String { rawValue }

    var type: PKInkingTool.InkType {
        switch self {
        case .ink: .fountainPen
        case .pencil: .pencil
        case .gouache: .monoline
        case .watercolor: .watercolor
        case .crayon: .crayon
        case .marker: .marker
        case .reed: .reed
        }
    }

    var name: LocalizedStringKey {
        switch self {
        case .ink: "Ink Pen"
        case .pencil: "Pencil"
        case .gouache: "Gouache"
        case .watercolor: "Watercolor"
        case .crayon: "Crayon"
        case .marker: "Highlighter"
        case .reed: "Reed Pen"
        }
    }

    /// Five sizes, thin to thick, in board points.
    var widths: [CGFloat] {
        switch self {
        case .ink: [2.5, 4, 6.5, 10, 16]
        case .pencil: [2, 3.5, 6, 10, 16]
        case .gouache: [5, 9, 16, 28, 46]
        case .watercolor: [12, 22, 36, 56, 84]
        case .crayon: [8, 14, 22, 34, 50]
        case .marker: [8, 14, 22, 32, 44]
        case .reed: [4, 7, 11, 17, 26]
        }
    }

    var start: BoardInk {
        switch self {
        case .ink: BoardInk(color: 0x2A2D36, size: 1, strength: 1)
        case .pencil: BoardInk(color: 0x3A3D47, size: 1, strength: 1)
        case .gouache: BoardInk(color: 0xDC5F40, size: 2, strength: 1)
        case .watercolor: BoardInk(color: 0x4A7BD4, size: 2, strength: 0.8)
        case .crayon: BoardInk(color: 0xDB6389, size: 1, strength: 1)
        case .marker: BoardInk(color: 0xF2C22E, size: 2, strength: 0.7)
        case .reed: BoardInk(color: 0x7C64CC, size: 1, strength: 1)
        }
    }
}

/// How an instrument is loaded.
struct BoardInk: Codable, Equatable {
    var color: UInt32
    var size: Int
    var strength: Double

    var ui: UIColor { BoardPaint.hex(color) }
}

enum BoardTool: Equatable {
    case select, instrument(BoardInstrument), eraser, lasso
}

/// The paints on the palette, from the app's own faces, darkest to lightest.
enum BoardPalette {
    static let colors: [UInt32] = [
        0x2A2D36, 0x6B6F7A, 0xFFFFFF, 0x8A5A3B,
        0xC23B32, 0xDC5F40, 0xE9912F, 0xF2C22E,
        0x3B9767, 0x8DB84A, 0x25959A, 0x67B7DC,
        0x4A7BD4, 0x7C64CC, 0xDB6389, 0xF4B3C6,
    ]
    /// The ones always at hand on iPad.
    static let quick: [UInt32] = [0x2A2D36, 0xDC5F40, 0xF2C22E, 0x3B9767, 0x4A7BD4, 0x7C64CC, 0xDB6389]
}

/// What the hand holds, kept between drawings.
struct BoardKit: Codable, Equatable {
    var inks: [String: BoardInk] = [:]
    var last: BoardInstrument = .ink
    var erasesWhole = true
    var eraserSize = 1
    /// On iPad, once a Pencil has drawn, a finger moves the board instead.
    var drawsWithFinger = true

    subscript(instrument: BoardInstrument) -> BoardInk {
        get { inks[instrument.rawValue] ?? instrument.start }
        set { inks[instrument.rawValue] = newValue }
    }

    private static let key = "board.kit"
    static func load() -> BoardKit {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(BoardKit.self, from: $0) } ?? BoardKit()
    }

    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key) }
}

// MARK: - The instruments, painted

/// One instrument standing in its place on the dock, its tip up and loaded with its paint. In
/// gouache, like everything in Jotfolk: a flat coat, a darker one down its side, a dry brush.
struct InstrumentArt: View {
    let kind: Kind
    /// The paint on its tip.
    let load: Color

    enum Kind: Hashable { case instrument(BoardInstrument), eraser, lasso }

    static let size = CGSize(width: 34, height: 92)

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / Self.size.width, y: size.height / Self.size.height)
            draw(in: context)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityHidden(true)
    }

    private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    private func shape(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        return path
    }

    /// The handle: from `top` down past the dock's edge.
    private func handle(_ context: GraphicsContext, top: CGFloat, half: CGFloat, waist: CGFloat = 0, _ light: UInt32, _ dark: UInt32) {
        var body = Path()
        body.move(to: p(17 - half + waist, top))
        body.addLine(to: p(17 + half - waist, top))
        body.addQuadCurve(to: p(17 + half, 96), control: p(17 + half, top + 16))
        body.addLine(to: p(17 - half, 96))
        body.addQuadCurve(to: p(17 - half + waist, top), control: p(17 - half, top + 16))
        body.closeSubpath()
        coat(context, body, light, dark)
    }

    private func coat(_ context: GraphicsContext, _ body: Path, _ light: UInt32, _ dark: UInt32) {
        context.fill(body, with: .color(Color(uiColor: BoardPaint.hex(dark))))
        var inner = context
        inner.clip(to: body)
        inner.translateBy(x: -3.4, y: 0)
        inner.fill(body, with: .color(Color(uiColor: BoardPaint.hex(light))))
        inner.clip(to: body)
        for (x, width, strength) in [(9.5, 1.6, 0.34), (13.2, 0.8, 0.2)] as [(CGFloat, CGFloat, Double)] {
            var streak = Path()
            streak.move(to: p(x + 3.4, 34))
            streak.addCurve(to: p(x + 3.4, 92), control1: p(x + 4, 52), control2: p(x + 2.6, 74))
            inner.stroke(streak, with: .color(.white.opacity(strength)), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
    }

    private func band(_ context: GraphicsContext, _ top: CGFloat, _ height: CGFloat, half: CGFloat, _ light: UInt32, _ dark: UInt32) {
        coat(context, Path(roundedRect: CGRect(x: 17 - half, y: top, width: half * 2, height: height), cornerRadius: 1.6), light, dark)
    }

    private func draw(in context: GraphicsContext) {
        let edge = GraphicsContext.Shading.color(.black.opacity(0.16))
        switch kind {
        case .instrument(.ink):
            // A gold nib, split, its point dipped.
            handle(context, top: 36, half: 9, waist: 2, 0x35507F, 0x22365A)
            band(context, 33, 5, half: 7.6, 0xE9C46A, 0xB98F35)
            var nib = Path()
            nib.move(to: p(17, 4))
            nib.addCurve(to: p(24, 26), control1: p(18.4, 12), control2: p(24.4, 17))
            nib.addLine(to: p(22.4, 34))
            nib.addLine(to: p(11.6, 34))
            nib.addLine(to: p(10, 26))
            nib.addCurve(to: p(17, 4), control1: p(9.6, 17), control2: p(15.6, 12))
            coat(context, nib, 0xF3D58A, 0xCFA64E)
            var dipped = context
            dipped.clip(to: nib)
            dipped.fill(Path(CGRect(x: 0, y: 0, width: 34, height: 17)), with: .color(load))
            var slit = Path()
            slit.move(to: p(17, 9))
            slit.addLine(to: p(17, 24))
            context.stroke(slit, with: .color(.black.opacity(0.45)), lineWidth: 1)
            context.fill(Path(ellipseIn: CGRect(x: 15.2, y: 23, width: 3.6, height: 3.6)), with: .color(.black.opacity(0.5)))

        case .instrument(.pencil):
            // Six sides, sharpened wood, a lead of its color.
            handle(context, top: 30, half: 8.4, 0xF0B93C, 0xC98B1C)
            var ridge = Path()
            ridge.move(to: p(20.6, 31))
            ridge.addLine(to: p(20.6, 94))
            context.stroke(ridge, with: .color(.black.opacity(0.12)), lineWidth: 1)
            var wood = Path()
            wood.move(to: p(17, 4))
            wood.addLine(to: p(25.4, 31))
            wood.addQuadCurve(to: p(19.8, 31), control: p(22.6, 27))
            wood.addQuadCurve(to: p(14.2, 31), control: p(17, 27))
            wood.addQuadCurve(to: p(8.6, 31), control: p(11.4, 27))
            wood.closeSubpath()
            coat(context, wood, 0xF1D7AE, 0xD3AE79)
            context.fill(shape([p(17, 3.4), p(20.6, 15), p(13.4, 15)]), with: .color(load))

        case .instrument(.gouache):
            // A flat brush, loaded to the ferrule.
            handle(context, top: 40, half: 6.8, waist: 0.6, 0xDC5F40, 0xA83F24)
            var hair = Path()
            hair.move(to: p(7.4, 7))
            hair.addCurve(to: p(26.8, 5.6), control1: p(12, 4), control2: p(21, 8.4))
            hair.addLine(to: p(26, 28))
            hair.addLine(to: p(8, 28))
            hair.closeSubpath()
            context.fill(hair, with: .color(load))
            context.stroke(hair, with: edge, lineWidth: 0.6)
            for x in [11.4, 15.2, 19.4, 23] as [CGFloat] {
                var line = Path()
                line.move(to: p(x, 10))
                line.addLine(to: p(x + 0.3, 27))
                context.stroke(line, with: .color(.white.opacity(0.24)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
            }
            coat(context, shape([p(7.4, 27), p(26.6, 27), p(24, 41), p(10, 41)]), 0xD8DBE0, 0x9DA3AE)

        case .instrument(.watercolor):
            // A round brush that comes to a point, full of water.
            handle(context, top: 42, half: 6.4, waist: 0.8, 0x3E9DA2, 0x226A6E)
            var hair = Path()
            hair.move(to: p(17.6, 2.4))
            hair.addCurve(to: p(25, 22), control1: p(19, 9), control2: p(25.8, 14))
            hair.addCurve(to: p(21.6, 31), control1: p(24.6, 27), control2: p(22.4, 29))
            hair.addLine(to: p(12.4, 31))
            hair.addCurve(to: p(9, 22), control1: p(11.6, 29), control2: p(9.4, 27))
            hair.addCurve(to: p(17.6, 2.4), control1: p(8.4, 13), control2: p(16.4, 10))
            context.fill(hair, with: .color(load.opacity(0.62)))
            var wet = context
            wet.clip(to: hair)
            wet.fill(Path(ellipseIn: CGRect(x: 8, y: 1, width: 18, height: 20)), with: .color(load.opacity(0.75)))
            var shine = Path()
            shine.move(to: p(13, 24))
            shine.addQuadCurve(to: p(15.4, 12), control: p(12, 17))
            context.stroke(shine, with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            context.stroke(hair, with: edge, lineWidth: 0.6)
            coat(context, shape([p(11.4, 30), p(22.6, 30), p(23.4, 43), p(10.6, 43)]), 0xEBCB7A, 0xBC9440)

        case .instrument(.crayon):
            // Wax in its paper sleeve.
            var wax = Path()
            wax.move(to: p(13, 8))
            wax.addQuadCurve(to: p(21, 8), control: p(17, 3.4))
            wax.addLine(to: p(25.6, 27))
            wax.addLine(to: p(25.6, 96))
            wax.addLine(to: p(8.4, 96))
            wax.addLine(to: p(8.4, 27))
            wax.closeSubpath()
            context.fill(wax, with: .color(load))
            var side = context
            side.clip(to: wax)
            side.fill(Path(CGRect(x: 21.6, y: 0, width: 8, height: 96)), with: .color(.black.opacity(0.16)))
            side.fill(Path(CGRect(x: 6, y: 36, width: 22, height: 60)), with: .color(.white.opacity(0.3)))
            for y in [40, 45] as [CGFloat] {
                var line = Path()
                line.move(to: p(8.4, y))
                line.addQuadCurve(to: p(25.6, y), control: p(17, y + 2.4))
                context.stroke(line, with: .color(.black.opacity(0.32)), lineWidth: 1.6)
            }
            context.stroke(wax, with: edge, lineWidth: 0.6)

        case .instrument(.marker):
            // A chisel tip.
            handle(context, top: 38, half: 9.6, waist: 0.4, 0xF6F4EE, 0xCFCBBF)
            var tip = shape([p(11.6, 11), p(22.6, 5), p(22.6, 26), p(11.6, 26)])
            context.fill(tip, with: .color(load))
            context.stroke(tip, with: edge, lineWidth: 0.6)
            tip = shape([p(10.4, 25), p(23.6, 25), p(26, 39), p(8, 39)])
            coat(context, tip, 0x4A4E5A, 0x2E313B)
            context.fill(Path(CGRect(x: 7.4, y: 54, width: 19.2, height: 13)), with: .color(load))

        case .instrument(.reed):
            // A reed cut on the slant, with its knots.
            var reed = Path()
            reed.move(to: p(13, 9))
            reed.addLine(to: p(20.4, 4))
            reed.addCurve(to: p(24, 30), control1: p(21.4, 14), control2: p(24, 20))
            reed.addLine(to: p(24, 96))
            reed.addLine(to: p(10, 96))
            reed.addLine(to: p(10, 30))
            reed.addCurve(to: p(13, 9), control1: p(10, 20), control2: p(12.6, 16))
            coat(context, reed, 0xD9B679, 0xAF8748)
            var dipped = context
            dipped.clip(to: reed)
            dipped.fill(Path(CGRect(x: 0, y: 0, width: 34, height: 17)), with: .color(load))
            for y in [44, 74] as [CGFloat] {
                var knot = Path()
                knot.move(to: p(9.6, y))
                knot.addQuadCurve(to: p(24.4, y), control: p(17, y + 3))
                context.stroke(knot, with: .color(Color(uiColor: BoardPaint.hex(0x8A6732))), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }

        case .eraser:
            // A worn pink rubber in a blue sleeve.
            var rubber = Path()
            rubber.move(to: p(7.4, 34))
            rubber.addLine(to: p(7.4, 15))
            rubber.addCurve(to: p(17, 7.6), control1: p(7.6, 9), control2: p(12, 7.8))
            rubber.addCurve(to: p(26.6, 12), control1: p(22, 7), control2: p(26.4, 7.4))
            rubber.addLine(to: p(26.6, 34))
            rubber.closeSubpath()
            coat(context, rubber, 0xF4A9B8, 0xD67F92)
            coat(context, Path(CGRect(x: 6.6, y: 32, width: 20.8, height: 64)), 0x5C8BE2, 0x3A62B0)
            context.fill(Path(CGRect(x: 6.6, y: 42, width: 20.8, height: 6)), with: .color(Color(uiColor: BoardPaint.hex(0xFFFAEF)).opacity(0.9)))

        case .lasso:
            // A pen that ties a loop.
            handle(context, top: 38, half: 8.4, waist: 1.4, 0x8E93A0, 0x656A78)
            band(context, 34, 6, half: 6.4, 0xE6E4DD, 0xB9B6AB)
            var loop = Path()
            loop.addEllipse(in: CGRect(x: 6.6, y: 5, width: 20.8, height: 16))
            context.stroke(loop, with: .color(Color(uiColor: BoardPaint.hex(0x7C64CC))), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, dash: [4.2, 3.6]))
            var tail = Path()
            tail.move(to: p(17, 21.4))
            tail.addCurve(to: p(17, 35), control1: p(12.6, 25), control2: p(21, 30))
            context.stroke(tail, with: .color(Color(uiColor: BoardPaint.hex(0x7C64CC))), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
        }
    }
}

#Preview("Instruments") {
    HStack(spacing: 2) {
        ForEach(BoardInstrument.allCases) { InstrumentArt(kind: .instrument($0), load: Color(uiColor: $0.start.ui)) }
        InstrumentArt(kind: .eraser, load: .clear)
        InstrumentArt(kind: .lasso, load: .clear)
    }
}
#endif
