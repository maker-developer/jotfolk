import SwiftUI

// An agent, seen: a pointer blown up like a gummy, with two eyes. It isn't a picture that plays:
// its body leans and stretches with the way it's really going, its eyes look at what it's
// really looking at, and one expression turns into another through every shape in between.

// MARK: - Shapes

/// The pointers an agent can be. All of them point up and to the left, as a cursor does.
public enum CursorShape: String, CaseIterable, Codable, Sendable, Identifiable {
    case arrow, drop, bubble, gem, leaf, pencil, spark

    public var id: String { rawValue }

    /// Where it points with, on a square of 100.
    public var tip: CGPoint {
        switch self {
        case .arrow: CGPoint(x: 13, y: 11)
        case .drop: CGPoint(x: 13, y: 12)
        case .bubble: CGPoint(x: 12, y: 12)
        case .spark: CGPoint(x: 11, y: 11)
        case .leaf: CGPoint(x: 11, y: 11)
        case .pencil: CGPoint(x: 11, y: 11)
        case .gem: CGPoint(x: 13, y: 13)
        }
    }

    /// Between its eyes.
    public var face: CGPoint {
        switch self {
        case .arrow: CGPoint(x: 46, y: 46)
        case .drop: CGPoint(x: 54, y: 55)
        case .bubble: CGPoint(x: 54, y: 54)
        case .spark: CGPoint(x: 50, y: 50)
        case .leaf: CGPoint(x: 50, y: 50)
        case .pencil: CGPoint(x: 54, y: 54)
        case .gem: CGPoint(x: 52, y: 52)
        }
    }

    /// How big its eyes can be: a thin body has less room.
    var faceScale: CGFloat {
        switch self {
        case .arrow: 1
        case .drop, .bubble: 1.06
        case .spark: 0.94
        case .leaf: 1
        case .pencil: 0.9
        case .gem: 1.04
        }
    }

    /// On a square of 100.
    public var outline: Path { Self.outlines[self]! }

    private static let outlines = Dictionary(uniqueKeysWithValues: allCases.map { ($0, draw($0)) })

    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    /// The skeleton, blown up: every corner that sticks out becomes round, every dent stays a dent.
    private static func inflate(_ path: Path, by air: CGFloat) -> Path {
        path.union(path.strokedPath(StrokeStyle(lineWidth: air * 2, lineCap: .round, lineJoin: .round)))
    }

    private static func draw(_ shape: CursorShape) -> Path {
        var path = Path()
        switch shape {
        case .arrow:
            path.move(to: p(25, 23))
            path.addCurve(to: p(80, 45), control1: p(45, 21), control2: p(76, 29))
            path.addQuadCurve(to: p(61, 60), control: p(78, 57))
            path.addQuadCurve(to: p(45, 80), control: p(58, 78))
            path.addCurve(to: p(25, 23), control1: p(29, 76), control2: p(22, 45))
            path.closeSubpath()
            return inflate(path, by: 12.5)
        case .drop:
            path.move(to: p(22, 21))
            path.addCurve(to: p(80, 56), control1: p(46, 18), control2: p(80, 28))
            path.addCurve(to: p(56, 80), control1: p(80, 71), control2: p(70, 80))
            path.addCurve(to: p(22, 21), control1: p(28, 80), control2: p(18, 46))
            path.closeSubpath()
            return inflate(path, by: 9.5)
        case .bubble:
            path.move(to: p(20, 20))
            path.addCurve(to: p(54, 22), control1: p(32, 19), control2: p(42, 24))
            path.addCurve(to: p(82, 53), control1: p(71, 21), control2: p(82, 36))
            path.addCurve(to: p(53, 82), control1: p(82, 70), control2: p(70, 82))
            path.addCurve(to: p(22, 54), control1: p(36, 82), control2: p(21, 71))
            path.addCurve(to: p(20, 20), control1: p(24, 42), control2: p(19, 32))
            path.closeSubpath()
            return inflate(path, by: 8)
        case .gem:
            path.move(to: p(25, 25))
            path.addQuadCurve(to: p(71, 31), control: p(50, 22))
            path.addQuadCurve(to: p(75, 75), control: p(80, 54))
            path.addQuadCurve(to: p(31, 71), control: p(54, 80))
            path.addQuadCurve(to: p(25, 25), control: p(22, 50))
            path.closeSubpath()
            return inflate(path, by: 13)
        case .leaf:
            path.move(to: p(22, 22))
            path.addCurve(to: p(76, 76), control1: p(60, 16), control2: p(86, 40))
            path.addCurve(to: p(22, 22), control1: p(40, 86), control2: p(16, 60))
            path.closeSubpath()
            return inflate(path, by: 12)
        case .pencil:
            path.move(to: p(22, 22))
            path.addQuadCurve(to: p(54, 31), control: p(42, 23))
            path.addLine(to: p(76, 53))
            path.addCurve(to: p(53, 76), control1: p(88, 68), control2: p(68, 88))
            path.addLine(to: p(31, 54))
            path.addQuadCurve(to: p(22, 22), control: p(23, 42))
            path.closeSubpath()
            return inflate(path, by: 11)
        case .spark:
            path.move(to: p(21, 21))
            path.addQuadCurve(to: p(72, 29), control: p(47, 36))
            path.addQuadCurve(to: p(74, 74), control: p(64, 50))
            path.addQuadCurve(to: p(29, 72), control: p(50, 64))
            path.addQuadCurve(to: p(21, 21), control: p(36, 47))
            path.closeSubpath()
            return inflate(path, by: 14)
        }
    }
}

/// An agent's outline in any box.
public struct CursorOutline: Shape {
    let shape: CursorShape
    /// How much of a telephone it is, from 0 to 1 (see CursorPhone).
    var phone: CGFloat
    public init(_ shape: CursorShape, phone: CGFloat = 0) {
        self.shape = shape
        self.phone = phone
    }
    public var animatableData: CGFloat {
        get { phone }
        set { phone = newValue }
    }
    public func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height) / 100
        return CursorPhone.outline(of: shape, phone: phone).applying(CGAffineTransform(translationX: rect.midX - 50 * side, y: rect.midY - 50 * side).scaledBy(x: side, y: side))
    }
}

// MARK: - Colors

/// What it's made of: lit from inside, deeper towards its edge.
public enum CursorColor: String, CaseIterable, Codable, Sendable, Identifiable {
    case tangerine, blue, violet, pink, green, lime, red, aqua, night, pearl

    public var id: String { rawValue }

    /// All but the one Jot is born with: what an agent that never chose is given.
    public static let forAgents = allCases.filter { $0 != CursorLook.jot.color }

    private var hexes: (light: UInt32, body: UInt32, deep: UInt32) {
        switch self {
        case .tangerine: (0xFFD9A0, 0xFF8A4C, 0xE4572B)
        case .blue: (0xBFEBFF, 0x55AEEA, 0x2F7FD0)
        case .violet: (0xD5A6FF, 0x7B57E8, 0x4A2FC4)
        case .pink: (0xFFD0E6, 0xEE7DB6, 0xCB4B92)
        case .green: (0xBFF0AE, 0x5CC36E, 0x2E9652)
        case .lime: (0xF0F7A2, 0xB4CE3E, 0x7E9E22)
        case .red: (0xFFB3A6, 0xE85650, 0xB72F35)
        case .aqua: (0xB9F7EA, 0x3FC0B4, 0x1C8E8E)
        case .night: (0x7C85A8, 0x3B415C, 0x1D2136)
        // Deep enough at its edge to be seen on white, small as it is beside its name.
        case .pearl: (0xFFFFFF, 0xDFE3EE, 0x9BA4BC)
        }
    }

    private static func color(_ hex: UInt32) -> Color {
        Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }

    public var light: Color { Self.color(hexes.light) }
    public var body: Color { Self.color(hexes.body) }
    public var deep: Color { Self.color(hexes.deep) }
    /// Its color as light, turned a little around the wheel: what white light parts into near it.
    public func ray(_ turn: Double) -> Color {
        let red = Double(hexes.body >> 16 & 255) / 255, green = Double(hexes.body >> 8 & 255) / 255, blue = Double(hexes.body & 255) / 255
        let top = max(red, green, blue), span = top - min(red, green, blue)
        guard span > 0.001 else { return .white }
        let sector = top == red ? (green - blue) / span : top == green ? (blue - red) / span + 2 : (red - green) / span + 4
        let hue = (sector / 6 + turn + 1).truncatingRemainder(dividingBy: 1)
        return Color(hue: hue, saturation: min(1, span / top * 1.3), brightness: 1)
    }
    /// Its eyes: cream, but on the ones that are nearly white.
    public var eyes: Color { self == .pearl ? Color(red: 0.2, green: 0.21, blue: 0.28) : Color(red: 1, green: 0.985, blue: 0.95) }
    /// What reads on a tag of its color.
    public var onTag: Color { self == .pearl || self == .lime ? Color(red: 0.13, green: 0.14, blue: 0.2) : .white }
}

/// Who an agent is on screen.
public struct CursorLook: Codable, Equatable, Hashable, Sendable {
    public var shape: CursorShape
    public var color: CursorColor

    public init(_ shape: CursorShape, _ color: CursorColor) {
        self.shape = shape
        self.color = color
    }

    public static let jot = CursorLook(.arrow, .blue)

    /// "cursor/drop/blue", in the place an agent keeps its icon.
    public init?(mark: String?) {
        guard let parts = mark?.split(separator: "/"), parts.count == 3, parts[0] == "cursor",
              let shape = CursorShape(rawValue: String(parts[1])), let color = CursorColor(rawValue: String(parts[2])) else { return nil }
        self.init(shape, color)
    }

    public var mark: String { "cursor/\(shape.rawValue)/\(color.rawValue)" }

    /// One of its own for an agent that never chose, always the same.
    public static func of(_ id: UUID) -> CursorLook {
        let sum = id.uuidString.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFFF }
        let colors = CursorColor.forAgents
        return CursorLook(CursorShape.allCases[1 + sum % (CursorShape.allCases.count - 1)], colors[(sum / 7) % colors.count])
    }
}

// MARK: - Eyes

/// One eye as a stroke of a fat brush: where it starts, where it bends and where it ends. Every
/// expression is three points, so any of them turns into any other.
public struct CursorEye: VectorArithmetic, Sendable {
    var a: CGPoint, bend: CGPoint, b: CGPoint

    init(_ ax: CGFloat, _ ay: CGFloat, _ mx: CGFloat, _ my: CGFloat, _ bx: CGFloat, _ by: CGFloat) {
        a = CGPoint(x: ax, y: ay)
        bend = CGPoint(x: mx, y: my)
        b = CGPoint(x: bx, y: by)
    }

    public static var zero: CursorEye { CursorEye(0, 0, 0, 0, 0, 0) }
    private static func each(_ x: CursorEye, _ y: CursorEye, _ sign: CGFloat) -> CursorEye {
        CursorEye(x.a.x + sign * y.a.x, x.a.y + sign * y.a.y, x.bend.x + sign * y.bend.x, x.bend.y + sign * y.bend.y, x.b.x + sign * y.b.x, x.b.y + sign * y.b.y)
    }
    public static func + (x: CursorEye, y: CursorEye) -> CursorEye { each(x, y, 1) }
    public static func - (x: CursorEye, y: CursorEye) -> CursorEye { each(x, y, -1) }
    public mutating func scale(by k: Double) {
        self = CursorEye(a.x * k, a.y * k, bend.x * k, bend.y * k, b.x * k, b.y * k)
    }
    public var magnitudeSquared: Double {
        func square(_ point: CGPoint) -> CGFloat { point.x * point.x + point.y * point.y }
        return Double(square(a) + square(bend) + square(b))
    }

    // Around its own middle, on the square of 100.
    static let open = CursorEye(0, -7, 0, 0, 0, 7)
    static let wide = CursorEye(0, -8.6, 0, 0, 0, 8.6)
    static let small = CursorEye(0, -3.6, 0, 0, 0, 3.6)
    static let happy = CursorEye(-5.4, 3.2, 0, -10, 5.4, 3.2)
    static let asleep = CursorEye(-5.4, -1, 0, 6, 5.4, -1)
    static let sadLeft = CursorEye(4.6, -4.4, -1, -2, -4, 4)
    static let sadRight = CursorEye(-4.6, -4.4, 1, -2, 4, 4)
    static let pushLeft = CursorEye(-4.4, -5.6, 8.4, 0, -4.4, 5.6)
    static let pushRight = CursorEye(4.4, -5.6, -8.4, 0, 4.4, 5.6)
}

/// How it feels, from what's really going on.
public enum CursorMood: String, CaseIterable, Sendable {
    /// With nothing to do.
    case calm
    /// Working something out: it looks up.
    case thinking
    /// Going over what's written.
    case reading
    /// Writing, its eyes on its tip.
    case writing
    /// Going somewhere.
    case moving
    /// It needs an answer.
    case asking
    /// Just finished something.
    case happy
    /// Something went wrong.
    case sorry
    /// Off until its hour.
    case asleep
    /// A piece of work that takes strength: many changes at once.
    case pushing

    var eyes: (left: CursorEye, right: CursorEye) {
        switch self {
        case .calm, .moving: (.open, .open)
        case .thinking: (.open, .small)
        case .reading: (.small, .small)
        case .writing: (.small, .small)
        case .asking: (.wide, .open)
        case .happy: (.happy, .happy)
        case .sorry: (.sadLeft, .sadRight)
        case .asleep: (.asleep, .asleep)
        case .pushing: (.pushLeft, .pushRight)
        }
    }

    /// Where the eyes rest when there's nothing in particular to look at, from -1 to 1.
    var gaze: CGPoint {
        switch self {
        case .thinking: CGPoint(x: 0.5, y: -0.9)
        case .writing: CGPoint(x: -0.75, y: -0.6)
        case .asleep: CGPoint(x: 0, y: 0.5)
        case .sorry: CGPoint(x: 0, y: 0.45)
        default: .zero
        }
    }
}

// MARK: - The body

/// The agent, still or moved by whoever holds it. Everything in it can be animated.
public struct AgentCursor: View {
    let look: CursorLook
    let mood: CursorMood
    let size: CGFloat
    /// Where it looks, from -1 to 1 each way; without it, where its mood does.
    let gaze: CGPoint?
    /// Its lids, from 1 (open) to 0.
    let lids: CGFloat
    let hasShadow: Bool
    /// How much of a telephone it is, from 0 to 1: on a call.
    let phone: CGFloat

    public init(_ look: CursorLook, mood: CursorMood = .calm, size: CGFloat = 48, gaze: CGPoint? = nil, lids: CGFloat = 1, hasShadow: Bool = true, phone: CGFloat = 0) {
        self.look = look
        self.mood = mood
        self.size = size
        self.gaze = gaze
        self.lids = lids
        self.hasShadow = hasShadow
        self.phone = phone
    }

    public var body: some View {
        let shape = CursorOutline(look.shape, phone: phone), color = look.color, unit = size / 100
        let own = look.shape.face, face = CGPoint(x: own.x + (CursorPhone.face.x - own.x) * phone, y: own.y + (CursorPhone.face.y - own.y) * phone), middle = UnitPoint(x: (face.x + 2) / 100, y: (face.y - 4) / 100)
        let eyes = mood.eyes, at = gaze ?? mood.gaze
        ZStack {
            shape.fill(RadialGradient(stops: [.init(color: color.light, location: 0), .init(color: color.body, location: 0.6), .init(color: color.body.mix(with: color.deep, by: 0.7), location: 1)],
                                      center: middle, startRadius: 0, endRadius: size * 0.6))
            if size >= 22 {
                // Its edge catches the light above and loses it below.
                shape.stroke(LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0.12), color.deep.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 9 * unit)
                    .blur(radius: 3.2 * unit)
                    .clipShape(shape)
            }
            CursorEyes(left: eyes.left, right: eyes.right, gaze: at, lids: lids, center: face, spread: look.shape.faceScale + (CursorPhone.faceScale - look.shape.faceScale) * phone, lean: CursorPhone.lean * phone)
                .fill(color.eyes)
                .shadow(color: color.deep.opacity(size >= 22 ? 0.35 : 0), radius: 1.4 * unit, y: 0.9 * unit)
        }
        .frame(width: size, height: size)
        .background {
            if hasShadow {
                shape.fill(color.deep.opacity(0.42)).blur(radius: 6 * unit).offset(y: 5 * unit)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Both eyes, brushed.
private struct CursorEyes: Shape {
    var left: CursorEye
    var right: CursorEye
    var gaze: CGPoint
    var lids: CGFloat
    var center: CGPoint
    var spread: CGFloat
    /// How much the head leans, in radians.
    var lean: CGFloat

    typealias Look = AnimatablePair<CGPoint.AnimatableData, CGFloat>
    var animatableData: AnimatablePair<AnimatablePair<CursorEye, CursorEye>, AnimatablePair<Look, AnimatablePair<Look, CGFloat>>> {
        get { AnimatablePair(AnimatablePair(left, right), AnimatablePair(AnimatablePair(gaze.animatableData, lids), AnimatablePair(AnimatablePair(center.animatableData, spread), lean))) }
        set {
            left = newValue.first.first
            right = newValue.first.second
            gaze.animatableData = newValue.second.first.first
            lids = newValue.second.first.second
            center.animatableData = newValue.second.second.first.first
            spread = newValue.second.second.first.second
            lean = newValue.second.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 100
        var line = Path()
        for (eye, side) in [(left, CGFloat(-1)), (right, 1)] {
            // Turned to a side, the far eye comes nearer to the other, as on something round.
            let turn = 1 - 0.16 * gaze.x * side
            let x = center.x + side * 12 * spread * turn + gaze.x * 6.2, y = center.y + gaze.y * 5.6
            func place(_ point: CGPoint) -> CGPoint {
                let dx = x + point.x * spread - center.x, dy = y + point.y * spread * lids - center.y
                return CGPoint(x: (center.x + dx * cos(lean) - dy * sin(lean)) * unit, y: (center.y + dx * sin(lean) + dy * cos(lean)) * unit)
            }
            line.move(to: place(eye.a))
            line.addQuadCurve(to: place(eye.b), control: place(eye.bend))
        }
        return line.strokedPath(StrokeStyle(lineWidth: 8.6 * spread * unit * (0.55 + 0.45 * lids), lineCap: .round, lineJoin: .round))
    }
}

/// The agent where it only has to be seen: in a list, in a bar. It blinks now and then, each time
/// after a different wait, and turns into each mood as it changes.
public struct AgentFace: View {
    let look: CursorLook
    let mood: CursorMood
    let size: CGFloat
    let gaze: CGPoint?
    /// It's a telephone: on a call.
    let isPhone: Bool
    @State private var lids: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ look: CursorLook, mood: CursorMood = .calm, size: CGFloat = 40, gaze: CGPoint? = nil, isPhone: Bool = false) {
        self.look = look
        self.mood = mood
        self.size = size
        self.gaze = gaze
        self.isPhone = isPhone
    }

    public var body: some View {
        AgentCursor(look, mood: mood, size: size, gaze: gaze, lids: lids, hasShadow: size >= 30, phone: isPhone ? 1 : 0)
            .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.62, bounce: 0.34), value: isPhone)
            .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.28), value: mood)
            .animation(reduceMotion ? nil : .spring(duration: 0.38, bounce: 0.15), value: gaze)
            .task(id: mood) {
                guard !reduceMotion, mood != .asleep, mood != .happy, size >= 22 else { lids = 1; return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(Int.random(in: 2200...6400)))
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeIn(duration: 0.07)) { lids = 0.08 }
                    try? await Task.sleep(for: .milliseconds(90))
                    withAnimation(.easeOut(duration: 0.13)) { lids = 1 }
                }
            }
    }
}

#Preview("Cursors") {
    ScrollView {
        VStack(spacing: 24) {
            HStack { ForEach(CursorShape.allCases) { AgentCursor(CursorLook($0, .tangerine), size: 84) } }
            HStack { ForEach(CursorColor.allCases) { AgentCursor(CursorLook(.arrow, $0), size: 64) } }
            HStack { ForEach(CursorMood.allCases, id: \.self) { AgentCursor(.jot, mood: $0, size: 64) } }
            HStack { ForEach([18, 24, 32, 48] as [CGFloat], id: \.self) { AgentCursor(.jot, size: $0) } }
        }
        .padding()
    }
}
