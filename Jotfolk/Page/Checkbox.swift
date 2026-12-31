import SwiftUI
import JotfolkData
import JotfolkDesign

/// The to-do checkbox: a rounded square that fills with ink, and a check drawn into it
/// with a pen stroke when the task is done.
struct Checkbox: View {
    let isChecked: Bool

    @State private var progress: CGFloat
    /// A ring of ink that spreads out and fades when the task is checked.
    @State private var ripple: CGFloat = 1
    /// A splash of watercolor that spreads behind the box and dries away.
    @State private var splash: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(isChecked: Bool) {
        self.isChecked = isChecked
        _progress = State(initialValue: isChecked ? 1 : 0)
    }

    var body: some View {
        let fill = min(1, progress * 2.2)
        ZStack {
            RoundedRectangle(cornerRadius: Theme.Radius.small)
                .stroke(Theme.ink, lineWidth: 1.5)
                .scaleEffect(1 + ripple * 0.9)
                .opacity(0.4 * (1 - ripple))
                .allowsHitTesting(false)
            RoundedRectangle(cornerRadius: Theme.Radius.small)
                .fill(Theme.ink)
                .scaleEffect(0.55 + 0.45 * fill)
                .opacity(fill)
            RoundedRectangle(cornerRadius: Theme.Radius.small)
                .strokeBorder(isChecked ? Theme.ink : Theme.ink2, lineWidth: 1.5)
            // The check, laid with a brush: a broad soft stroke and a crisp one inside it.
            HandCheck()
                .trim(from: 0, to: max(0, (progress - 0.25) / 0.75))
                .stroke(Theme.page.opacity(0.45), style: StrokeStyle(lineWidth: 3.4, lineCap: .round, lineJoin: .round))
                .padding(3.5)
            HandCheck()
                .trim(from: 0, to: max(0, (progress - 0.25) / 0.75))
                .stroke(Theme.page, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .padding(3.5)
        }
        .frame(width: 18, height: 18)
        // Behind, not among them: larger than the box, it would stretch it to its own size.
        .background {
            InkBlob(variant: 2)
                .fill(InkPaint.sage.fill.opacity(0.75))
                .frame(width: 30, height: 26)
                .scaleEffect(0.4 + splash * 0.9)
                .rotationEffect(.degrees(Double(splash) * 25))
                .blur(radius: 0.6 + splash * 2.5)
                .opacity(splash < 1 ? Double(1 - splash) : 0)
                .allowsHitTesting(false)
        }
        .onChange(of: isChecked) { _, checked in
            if reduceMotion {
                progress = checked ? 1 : 0
            } else if checked {
                withAnimation(Theme.Motion.standard) { progress = 1 }
                ripple = 0
                withAnimation(Theme.Motion.gentle.delay(0.12)) { ripple = 1 }
                splash = 0
                withAnimation(Theme.Motion.gentle.delay(0.05)) { splash = 1 }
            } else {
                withAnimation(Theme.Motion.quick) { progress = 0 }
            }
        }
        .jfFeedback(trigger: isChecked) { _, checked in checked ? .jfDone : .jfSelect }
        .accessibilityElement()
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isChecked ? Text("Done") : Text("Not done"))
    }
}

/// A check mark the way a pen draws it: a short dip, then a long stroke up with a slight curve.
struct HandCheck: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + w * 0.04, y: rect.minY + h * 0.55))
        path.addQuadCurve(to: CGPoint(x: rect.minX + w * 0.38, y: rect.minY + h * 0.9),
                          control: CGPoint(x: rect.minX + w * 0.2, y: rect.minY + h * 0.7))
        path.addQuadCurve(to: CGPoint(x: rect.minX + w * 0.98, y: rect.minY + h * 0.1),
                          control: CGPoint(x: rect.minX + w * 0.58, y: rect.minY + h * 0.45))
        return path
    }
}

/// Draws a line through the text, left to right and line by line, as `progress` goes from 0 to
/// 1: crossing a task out like on paper.
struct StrikeThroughRenderer: TextRenderer, Animatable {
    var progress: Double
    var color: Color

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout { context.draw(line) }
        guard progress > 0 else { return }
        let lines = Array(layout)
        let total = lines.reduce(0) { $0 + $1.typographicBounds.width }
        var remaining = total * progress
        for line in lines {
            let bounds = line.typographicBounds
            let length = min(bounds.width, remaining)
            guard length > 0 else { break }
            remaining -= length
            let y = bounds.rect.minY + bounds.ascent * 0.68
            var stroke = Path()
            stroke.move(to: CGPoint(x: bounds.rect.minX, y: y))
            stroke.addLine(to: CGPoint(x: bounds.rect.minX + length, y: y))
            context.stroke(stroke, with: .color(color), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        }
    }
}

extension View {
    /// Crosses the text out with a drawn line when `isOn` becomes true.
    func animatedStrikethrough(_ isOn: Bool, color: Color = Theme.graphite) -> some View {
        modifier(AnimatedStrike(isOn: isOn, color: color))
    }
}

private struct AnimatedStrike: ViewModifier {
    let isOn: Bool
    let color: Color
    @State private var progress: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(isOn: Bool, color: Color) {
        self.isOn = isOn
        self.color = color
        _progress = State(initialValue: isOn ? 1 : 0)
    }

    func body(content: Content) -> some View {
        content
            .textRenderer(StrikeThroughRenderer(progress: progress, color: color))
            .onChange(of: isOn) { _, on in
                if reduceMotion || !on {
                    progress = on ? 1 : 0
                } else {
                    withAnimation(Theme.Motion.standard.delay(0.08)) { progress = 1 }
                }
            }
    }
}
