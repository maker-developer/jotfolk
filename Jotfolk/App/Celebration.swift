import SwiftUI
import JotfolkDesign

/// Shown for a few seconds when the last task of the day is done: confetti falls and the
/// assistant's bulb lights up over a glass capsule. It lets touches through and goes away on its own.
struct DayDoneCelebration: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now
    @State private var isShown = false

    var body: some View {
        ZStack {
            if !reduceMotion {
                Confetti(start: start)
                    .allowsHitTesting(false)
            }
            VStack(spacing: 0) {
                CelebrationBulb(size: 84, start: start)
                    .padding(.bottom, Theme.Space.m)
                VStack(spacing: 2) {
                    Text("All Done for Today")
                        .jfText(.heading3)
                        .foregroundStyle(Theme.ink)
                    Text("Every task is checked off. Well done!")
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                }
                .padding(.horizontal, Theme.Space.xl)
                .padding(.vertical, Theme.Space.m)
                .frame(minWidth: 220)
                .glassEffect(.regular, in: .capsule)
            }
            .scaleEffect(isShown ? 1 : 0.85)
            .opacity(isShown ? 1 : 0)
            .offset(y: -40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .onAppear {
            start = .now
            withAnimation(Theme.Motion.lively) { isShown = true }
        }
        .jfFeedback(.jfSuccess, trigger: isShown) { _, shown in shown }
    }
}

/// The assistant's bulb, lit and hopping, with soft rings of color leaving it one after another
/// (sage, sky, sand, rose: quiet tones, never bright), growing and fading as they go.
private struct CelebrationBulb: View {
    let size: CGFloat
    let start: Date

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hops = 0

    /// The ripples' colors, from the assistant's watercolors.
    private static let ripples: [Color] = [4, 0, 3, 2].map { AssistantRing.paintColors[$0] }

    var body: some View {
        ZStack {
            if !reduceMotion {
                TimelineView(.animation) { timeline in
                    Canvas { context, canvas in
                        let time = timeline.date.timeIntervalSince(start)
                        let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
                        for (index, color) in Self.ripples.enumerated() {
                            // One every 0.32 s, each 1.5 s long, again after a short pause.
                            let local = (time - Double(index) * 0.32).truncatingRemainder(dividingBy: 2.6)
                            guard local > 0, local < 1.5 else { continue }
                            let t = local / 1.5
                            let eased = 1 - pow(1 - t, 3)
                            let radius = size * (0.34 + 0.5 * eased)
                            let ring = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                                             width: radius * 2, height: radius * 2))
                            context.opacity = 0.55 * (1 - t)
                            context.stroke(ring, with: .color(color), lineWidth: 2.2 * (1 - t) + 0.6)
                        }
                    }
                }
                .frame(width: size * 2, height: size * 2)
                .allowsHitTesting(false)
            }
            Image(systemName: AssistantMark.litSymbol)
                .font(.system(size: size * 0.66, weight: .light))
                .foregroundStyle(AssistantMark.paint)
                .symbolEffect(.bounce.up, value: hops)
                .symbolEffect(.variableColor.iterative, options: .repeat(.periodic(2, delay: 0.4)), isActive: !reduceMotion)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else { return }
            try? await Task.sleep(for: .seconds(0.25))
            hops += 1
        }
    }
}

/// Paper confetti in the app's colors, bursting up from the bottom and fluttering down.
private struct Confetti: View {
    let start: Date

    private struct Piece {
        let x: CGFloat, drift: CGFloat, speed: CGFloat, spin: CGFloat, size: CGFloat
        let color: Color, delay: CGFloat, wobble: CGFloat, round: Bool
    }

    private let pieces: [Piece] = {
        var generator = SystemRandomNumberGenerator()
        let colors: [Color] = [Theme.accent, Color(red: 0.98, green: 0.78, blue: 0.36), Color(red: 0.55, green: 0.73, blue: 0.94),
                               Color(red: 0.62, green: 0.84, blue: 0.66), Color(red: 0.95, green: 0.58, blue: 0.62)]
        return (0..<70).map { _ in
            Piece(x: .random(in: 0.05...0.95, using: &generator),
                  drift: .random(in: -0.25...0.25, using: &generator),
                  speed: .random(in: 0.9...1.35, using: &generator),
                  spin: .random(in: -9...9, using: &generator),
                  size: .random(in: 5...9, using: &generator),
                  color: colors.randomElement(using: &generator)!,
                  delay: .random(in: 0...0.25, using: &generator),
                  wobble: .random(in: 0...(2 * .pi), using: &generator),
                  round: Bool.random(using: &generator))
        }
    }()

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let elapsed = CGFloat(timeline.date.timeIntervalSince(start))
                for piece in pieces {
                    let t = elapsed - piece.delay
                    guard t > 0 else { continue }
                    // Up fast from below the screen, then down slowly under gravity and air.
                    let launch = size.height * 1.15 * piece.speed
                    let y = size.height + 20 - launch * t + 0.5 * 1100 * t * t * 0.55
                    let x = size.width * (piece.x + piece.drift * t) + 14 * sin(t * 6 + piece.wobble)
                    let fade = max(0, min(1, (3.2 - t) / 0.8))
                    guard fade > 0, y < size.height + 30 else { continue }
                    var layer = context
                    layer.opacity = Double(fade)
                    layer.translateBy(x: x, y: y)
                    layer.rotate(by: .radians(Double(piece.spin * t)))
                    // Flipping paper: the piece narrows and widens as it turns.
                    let flip = abs(cos(t * 7 + piece.wobble))
                    let rect = CGRect(x: -piece.size / 2, y: -piece.size * 0.3, width: piece.size * max(0.2, flip), height: piece.size * 0.6)
                    let shape = piece.round ? Path(ellipseIn: rect.insetBy(dx: 0, dy: -rect.height * 0.3)) : Path(rect)
                    layer.fill(shape, with: .color(piece.color))
                }
            }
        }
    }
}
