#if canImport(PencilKit)
import Foundation
import CoreGraphics
import PencilKit
#if canImport(UIKit)
import UIKit
private typealias InkColor = UIColor
#else
import AppKit
private typealias InkColor = NSColor
#endif

/// Handwritten notes for the sample canvases, drawn in code as real PencilKit strokes so they
/// can be erased, moved with the lasso and written over like your own.
enum SampleSketch {
    /// An ECG with its waves labeled, on grid paper (768 x 440 canvas points).
    static func electrocardiogram() -> Data {
        var pad = Sketchpad(seed: 7)
        pad.write("ECG NORMAL", at: CGPoint(x: 28, y: 22), size: 22)
        pad.pen(.ink, width: 2.2, [CGPoint(x: 26, y: 54), CGPoint(x: 120, y: 52), CGPoint(x: 204, y: 55)])

        let base: CGFloat = 236
        let starts: [CGFloat] = [40, 340]
        var trace: [CGPoint] = [CGPoint(x: 20, y: base)]
        for x0 in starts {
            trace += Self.beat.map { CGPoint(x: x0 + $0.x, y: base + $0.y) }
        }
        trace.append(CGPoint(x: 744, y: base))
        pad.pen(.ink, width: 2.6, trace)

        // Wave names on the first beat.
        let x0 = starts[0]
        pad.write("P", at: CGPoint(x: x0 + 44, y: base - 52), size: 18, color: .accent)
        pad.write("R", at: CGPoint(x: x0 + 122, y: base - 132), size: 18, color: .accent)
        pad.write("Q", at: CGPoint(x: x0 + 76, y: base + 12), size: 18, color: .accent)
        pad.write("S", at: CGPoint(x: x0 + 134, y: base + 30), size: 18, color: .accent)
        pad.write("T", at: CGPoint(x: x0 + 188, y: base - 62), size: 18, color: .accent)

        // The QRS, bracketed and highlighted.
        let bracketY = base + 66
        pad.pen(.accent, width: 2, [
            CGPoint(x: x0 + 90, y: bracketY - 8), CGPoint(x: x0 + 90, y: bracketY),
            CGPoint(x: x0 + 134, y: bracketY), CGPoint(x: x0 + 134, y: bracketY - 8),
        ])
        pad.marker([CGPoint(x: x0 + 60, y: bracketY + 22), CGPoint(x: x0 + 206, y: bracketY + 22)])
        pad.write("QRS 0,08 S", at: CGPoint(x: x0 + 66, y: bracketY + 12), size: 16, color: .accent)

        // One beat to the next.
        let rrY: CGFloat = base - 146
        let r1 = x0 + 110, r2 = starts[1] + 110
        pad.pen(.accent, width: 2, [CGPoint(x: r1, y: rrY + 8), CGPoint(x: r1, y: rrY), CGPoint(x: r2, y: rrY), CGPoint(x: r2, y: rrY + 8)])
        pad.write("RR = 0,8 S", at: CGPoint(x: (r1 + r2) / 2 - 58, y: rrY - 28), size: 16, color: .accent)

        // What each wave means.
        pad.write("P = AURÍCULAS", at: CGPoint(x: 420, y: 314), size: 16)
        pad.write("QRS = VENTRÍCULOS", at: CGPoint(x: 420, y: 346), size: 16)
        pad.write("T = REPOLARIZACIÓN", at: CGPoint(x: 420, y: 378), size: 16)
        pad.pen(.accent, width: 2, Self.arc(center: CGPoint(x: 406, y: 360), radius: CGSize(width: 10, height: 60), from: 100, to: 260))
        return pad.data
    }

    /// The cardiac cycle with its two heart sounds, on dotted paper (768 x 340 canvas points).
    static func heartSounds() -> Data {
        var pad = Sketchpad(seed: 11)
        pad.write("CICLO CARDÍACO", at: CGPoint(x: 28, y: 22), size: 20)

        let left = CGRect(x: 70, y: 112, width: 220, height: 64)
        let right = CGRect(x: 478, y: 112, width: 220, height: 64)
        pad.pen(.ink, width: 2.2, Self.box(left))
        pad.pen(.ink, width: 2.2, Self.box(right))
        pad.write("SÍSTOLE", at: CGPoint(x: left.minX + 52, y: left.minY + 22), size: 20)
        pad.write("DIÁSTOLE", at: CGPoint(x: right.minX + 44, y: right.minY + 22), size: 20)

        // Systole to diastole over the top: the semilunar valves close (S2).
        let top = Self.arc(center: CGPoint(x: 384, y: 112), radius: CGSize(width: 130, height: 60), from: 190, to: 350)
        pad.pen(.accent, width: 2.2, top)
        pad.pen(.accent, width: 2.2, Self.arrowHead(at: top[top.count - 1], from: top[top.count - 4]))
        pad.write("R2", at: CGPoint(x: 372, y: 22), size: 18, color: .accent)

        // Diastole back to systole underneath: the AV valves close (S1).
        let bottom = Self.arc(center: CGPoint(x: 384, y: 176), radius: CGSize(width: 130, height: 60), from: 10, to: 170)
        pad.pen(.accent, width: 2.2, bottom)
        pad.pen(.accent, width: 2.2, Self.arrowHead(at: bottom[bottom.count - 1], from: bottom[bottom.count - 4]))
        pad.write("R1", at: CGPoint(x: 372, y: 244), size: 18, color: .accent)

        pad.write("R1 = CIERRE MITRAL Y TRICÚSPIDE", at: CGPoint(x: 70, y: 276), size: 14)
        pad.write("R2 = CIERRE AÓRTICA Y PULMONAR", at: CGPoint(x: 70, y: 302), size: 14)
        pad.marker([CGPoint(x: 64, y: 283), CGPoint(x: 94, y: 283)])
        pad.marker([CGPoint(x: 64, y: 309), CGPoint(x: 94, y: 309)])
        return pad.data
    }

    // MARK: - Shapes

    /// One heartbeat on the baseline, from P wave to the end of T.
    private static let beat: [CGPoint] = [
        CGPoint(x: 0, y: 0), CGPoint(x: 30, y: 0),
        CGPoint(x: 38, y: -5), CGPoint(x: 48, y: -14), CGPoint(x: 58, y: -12), CGPoint(x: 68, y: 0),
        CGPoint(x: 88, y: 0), CGPoint(x: 95, y: 9), CGPoint(x: 110, y: -122), CGPoint(x: 123, y: 26),
        CGPoint(x: 131, y: 0), CGPoint(x: 166, y: -1),
        CGPoint(x: 180, y: -10), CGPoint(x: 196, y: -26), CGPoint(x: 212, y: -14), CGPoint(x: 228, y: 0),
        CGPoint(x: 300, y: 0),
    ]

    private static func box(_ rect: CGRect) -> [CGPoint] {
        let r: CGFloat = 12
        var points: [CGPoint] = []
        points += arc(center: CGPoint(x: rect.minX + r, y: rect.minY + r), radius: CGSize(width: r, height: r), from: 180, to: 270)
        points += arc(center: CGPoint(x: rect.maxX - r, y: rect.minY + r), radius: CGSize(width: r, height: r), from: 270, to: 360)
        points += arc(center: CGPoint(x: rect.maxX - r, y: rect.maxY - r), radius: CGSize(width: r, height: r), from: 0, to: 90)
        points += arc(center: CGPoint(x: rect.minX + r, y: rect.maxY - r), radius: CGSize(width: r, height: r), from: 90, to: 180)
        points.append(points[0])
        return points
    }

    /// Points on an ellipse, angles in degrees (0 = right, 90 = down).
    static func arc(center: CGPoint, radius: CGSize, from start: Double, to end: Double, steps: Int = 24) -> [CGPoint] {
        (0...steps).map { index in
            let angle = (start + (end - start) * Double(index) / Double(steps)) * .pi / 180
            return CGPoint(x: center.x + radius.width * cos(angle), y: center.y + radius.height * sin(angle))
        }
    }

    private static func arrowHead(at tip: CGPoint, from tail: CGPoint) -> [CGPoint] {
        let angle = atan2(tip.y - tail.y, tip.x - tail.x)
        let length: CGFloat = 12
        func wing(_ turn: CGFloat) -> CGPoint {
            CGPoint(x: tip.x - length * cos(angle + turn), y: tip.y - length * sin(angle + turn))
        }
        return [wing(0.5), tip, wing(-0.5)]
    }
}

// MARK: - Sketchpad

/// Collects strokes with a slight, repeatable hand wobble.
private struct Sketchpad {
    enum Ink {
        case ink, accent

        var color: InkColor {
            switch self {
            case .ink: InkColor(red: 0.11, green: 0.11, blue: 0.10, alpha: 1)
            case .accent: InkColor(red: 0.169, green: 0.231, blue: 1, alpha: 1)
            }
        }
    }

    private(set) var strokes: [PKStroke] = []
    private var random: UInt64
    private var clock: TimeInterval = 0

    init(seed: UInt64) {
        random = seed &* 0x9E37_79B9_7F4A_7C15 | 1
    }

    var data: Data { PKDrawing(strokes: strokes).dataRepresentation() }

    /// A pen line through `points`, filled in so it keeps its corners.
    mutating func pen(_ ink: Ink, width: CGFloat, _ points: [CGPoint]) {
        add(points, tool: PKInk(.pen, color: ink.color), width: width, wobble: 0.6)
    }

    /// A highlighter swipe.
    mutating func marker(_ points: [CGPoint]) {
        let yellow = InkColor(red: 0.965, green: 0.890, blue: 0.420, alpha: 1)
        add(points, tool: PKInk(.marker, color: yellow), width: 20, wobble: 0.4)
    }

    /// Capital letters, digits and a little punctuation, `size` points tall.
    mutating func write(_ text: String, at origin: CGPoint, size: CGFloat, color: Ink = .ink) {
        var x = origin.x
        for character in text.uppercased() {
            guard let glyph = StrokeFont.glyph(for: character) else {
                x += size * 0.4
                continue
            }
            let lift = (next() - 0.5) * size * 0.06
            for line in glyph.strokes {
                let points = line.map { CGPoint(x: x + $0.x * size, y: origin.y + lift + $0.y * size) }
                add(points, tool: PKInk(.pen, color: color.color), width: max(1.6, size * 0.1), wobble: size * 0.018)
            }
            x += (glyph.width + 0.24) * size
        }
    }

    private mutating func add(_ points: [CGPoint], tool: PKInk, width: CGFloat, wobble: CGFloat) {
        guard let first = points.first else { return }
        // Points every ~2.5 pt so PencilKit's smoothing follows the line closely.
        var dense: [CGPoint] = [first]
        for (a, b) in zip(points, points.dropFirst()) {
            let distance = hypot(b.x - a.x, b.y - a.y)
            let steps = max(1, Int(distance / 2.5))
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps)
                dense.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        if dense.count == 1 { dense.append(CGPoint(x: first.x + 0.5, y: first.y + 0.5)) }

        let drift = CGPoint(x: (next() - 0.5) * wobble * 2, y: (next() - 0.5) * wobble * 2)
        var controlPoints: [PKStrokePoint] = []
        for (index, point) in dense.enumerated() {
            let t = Double(index) / Double(max(1, dense.count - 1))
            let jitter = CGPoint(x: (next() - 0.5) * wobble * 0.5, y: (next() - 0.5) * wobble * 0.5)
            let location = CGPoint(x: point.x + drift.x * t + jitter.x, y: point.y + drift.y * t + jitter.y)
            // A touch thinner at the ends, like a real pen stroke.
            let taper = 0.75 + 0.25 * sin(.pi * t)
            controlPoints.append(PKStrokePoint(
                location: location,
                timeOffset: clock + Double(index) * 0.008,
                size: CGSize(width: width * taper, height: width * taper),
                opacity: 1,
                force: 1,
                azimuth: 0,
                altitude: .pi / 2))
        }
        clock += Double(dense.count) * 0.008 + 0.12
        let path = PKStrokePath(controlPoints: controlPoints, creationDate: Date(timeIntervalSince1970: 1_765_500_000))
        strokes.append(PKStroke(ink: tool, path: path, transform: .identity, mask: nil))
    }

    /// A number in 0..<1 from a small, seeded generator, so the samples look the same on every
    /// device.
    private mutating func next() -> CGFloat {
        random ^= random << 13
        random ^= random >> 7
        random ^= random << 17
        return CGFloat(random % 10_000) / 10_000
    }
}

// MARK: - Stroke font

/// A single-line handwriting font: each character is a few strokes in a box one unit tall
/// (y grows downward), `width` units wide.
private enum StrokeFont {
    struct Glyph {
        var width: CGFloat
        var strokes: [[CGPoint]]
    }

    static func glyph(for character: Character) -> Glyph? {
        switch character {
        case "Á": accented(base("A"))
        case "É": accented(base("E"))
        case "Í": accented(base("I"))
        case "Ó": accented(base("O"))
        case "Ú": accented(base("U"))
        case "Ñ": base("N").map { glyph in
            var glyph = glyph
            glyph.strokes.append(line([(0.05, -0.12), (0.18, -0.2), (0.36, -0.12), (0.5, -0.2)]))
            return glyph
        }
        default: base(character)
        }
    }

    private static func accented(_ glyph: Glyph?) -> Glyph? {
        guard var glyph else { return nil }
        let middle = glyph.width / 2
        glyph.strokes.append(line([(middle - 0.04, -0.1), (middle + 0.1, -0.26)]))
        return glyph
    }

    private static func line(_ points: [(CGFloat, CGFloat)]) -> [CGPoint] {
        points.map { CGPoint(x: $0.0, y: $0.1) }
    }

    private static func g(_ width: CGFloat, _ strokes: [(CGFloat, CGFloat)]...) -> Glyph {
        Glyph(width: width, strokes: strokes.map(line))
    }

    private static func oval(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat, from: Double = -90, to: Double = 270) -> [CGPoint] {
        SampleSketch.arc(center: CGPoint(x: cx, y: cy), radius: CGSize(width: rx, height: ry), from: from, to: to, steps: 20)
    }

    // Wobble is added later, so these stay simple.
    private static func base(_ character: Character) -> Glyph? {
        switch character {
        case "A": g(0.6, [(0, 1), (0.3, 0), (0.6, 1)], [(0.13, 0.6), (0.47, 0.6)])
        case "B": g(0.55, [(0, 1), (0, 0), (0.33, 0), (0.48, 0.1), (0.48, 0.36), (0.33, 0.47), (0, 0.47)],
                    [(0.33, 0.47), (0.53, 0.6), (0.53, 0.88), (0.36, 1), (0, 1)])
        case "C": Glyph(width: 0.58, strokes: [oval(0.31, 0.5, 0.31, 0.5, from: -40, to: -320)])
        case "D": g(0.56, [(0, 0), (0, 1)], [(0, 0), (0.28, 0.04), (0.5, 0.24), (0.56, 0.5), (0.5, 0.76), (0.28, 0.96), (0, 1)])
        case "E": g(0.48, [(0.48, 0), (0, 0), (0, 1), (0.48, 1)], [(0, 0.5), (0.38, 0.5)])
        case "F": g(0.46, [(0.46, 0), (0, 0), (0, 1)], [(0, 0.5), (0.36, 0.5)])
        case "G": Glyph(width: 0.6, strokes: [oval(0.31, 0.5, 0.31, 0.5, from: -40, to: -340) + line([(0.6, 0.56), (0.36, 0.56)])])
        case "H": g(0.55, [(0, 0), (0, 1)], [(0.55, 0), (0.55, 1)], [(0, 0.5), (0.55, 0.5)])
        case "I": g(0.06, [(0.03, 0), (0.03, 1)])
        case "J": g(0.4, [(0.4, 0), (0.4, 0.75), (0.3, 0.95), (0.15, 1), (0, 0.86)])
        case "K": g(0.5, [(0, 0), (0, 1)], [(0.5, 0), (0, 0.56)], [(0.16, 0.42), (0.52, 1)])
        case "L": g(0.44, [(0, 0), (0, 1), (0.44, 1)])
        case "M": g(0.7, [(0, 1), (0, 0), (0.35, 0.62), (0.7, 0), (0.7, 1)])
        case "N": g(0.56, [(0, 1), (0, 0), (0.56, 1), (0.56, 0)])
        case "O": Glyph(width: 0.64, strokes: [oval(0.32, 0.5, 0.32, 0.5)])
        case "P": g(0.5, [(0, 1), (0, 0), (0.34, 0), (0.5, 0.12), (0.5, 0.36), (0.34, 0.5), (0, 0.5)])
        case "Q": Glyph(width: 0.66, strokes: [oval(0.32, 0.5, 0.32, 0.5), line([(0.38, 0.68), (0.68, 1.04)])])
        case "R": g(0.52, [(0, 1), (0, 0), (0.34, 0), (0.5, 0.12), (0.5, 0.36), (0.34, 0.5), (0, 0.5)], [(0.22, 0.5), (0.52, 1)])
        case "S": g(0.52, [(0.5, 0.12), (0.35, 0), (0.15, 0), (0.02, 0.12), (0.05, 0.34), (0.46, 0.6), (0.52, 0.82), (0.38, 1), (0.15, 1), (0, 0.88)])
        case "T": g(0.58, [(0, 0), (0.58, 0)], [(0.29, 0), (0.29, 1)])
        case "U": g(0.55, [(0, 0), (0, 0.74), (0.12, 0.95), (0.27, 1), (0.43, 0.95), (0.55, 0.74), (0.55, 0)])
        case "V": g(0.6, [(0, 0), (0.3, 1), (0.6, 0)])
        case "W": g(0.82, [(0, 0), (0.2, 1), (0.41, 0.34), (0.62, 1), (0.82, 0)])
        case "X": g(0.52, [(0, 0), (0.52, 1)], [(0.52, 0), (0, 1)])
        case "Y": g(0.58, [(0, 0), (0.29, 0.5), (0.58, 0)], [(0.29, 0.5), (0.29, 1)])
        case "Z": g(0.52, [(0, 0), (0.52, 0), (0, 1), (0.54, 1)])
        case "0": Glyph(width: 0.5, strokes: [oval(0.25, 0.5, 0.25, 0.5)])
        case "1": g(0.28, [(0.04, 0.2), (0.24, 0), (0.24, 1)])
        case "2": g(0.5, [(0.02, 0.2), (0.12, 0.04), (0.3, 0), (0.45, 0.1), (0.47, 0.3), (0, 1), (0.5, 1)])
        case "3": g(0.5, [(0.02, 0.1), (0.2, 0), (0.4, 0.05), (0.45, 0.25), (0.2, 0.47)],
                    [(0.2, 0.47), (0.45, 0.6), (0.48, 0.85), (0.3, 1), (0.1, 1), (0, 0.9)])
        case "4": g(0.52, [(0.38, 1), (0.38, 0), (0, 0.68), (0.52, 0.68)])
        case "5": g(0.5, [(0.45, 0), (0.06, 0), (0.03, 0.45), (0.25, 0.4), (0.45, 0.5), (0.5, 0.75), (0.35, 0.97), (0.12, 1), (0, 0.9)])
        case "6": g(0.5, [(0.42, 0.05), (0.25, 0), (0.08, 0.15), (0, 0.5), (0.03, 0.85), (0.22, 1), (0.42, 0.92), (0.48, 0.7), (0.35, 0.52), (0.15, 0.52), (0.02, 0.65)])
        case "7": g(0.5, [(0, 0), (0.5, 0), (0.18, 1)])
        case "8": Glyph(width: 0.5, strokes: [oval(0.25, 0.24, 0.2, 0.24), oval(0.25, 0.73, 0.25, 0.27)])
        case "9": g(0.5, [(0.46, 0.35), (0.3, 0.5), (0.12, 0.48), (0.02, 0.3), (0.08, 0.08), (0.25, 0), (0.43, 0.08), (0.48, 0.35), (0.42, 0.75), (0.25, 1), (0.05, 0.95)])
        case ",": g(0.1, [(0.07, 0.88), (0.02, 1.12)])
        case ".": g(0.08, [(0.04, 0.96), (0.05, 1)])
        case "=": g(0.44, [(0, 0.38), (0.44, 0.38)], [(0, 0.66), (0.44, 0.66)])
        case "-": g(0.34, [(0, 0.56), (0.34, 0.56)])
        case "+": g(0.42, [(0, 0.56), (0.42, 0.56)], [(0.21, 0.35), (0.21, 0.77)])
        case "<": g(0.38, [(0.38, 0.28), (0, 0.56), (0.38, 0.84)])
        case ">": g(0.38, [(0, 0.28), (0.38, 0.56), (0, 0.84)])
        default: nil
        }
    }
}
#endif
