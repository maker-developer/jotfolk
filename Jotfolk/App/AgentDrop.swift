import SwiftUI
import JotfolkCore
import JotfolkDesign

// What an agent is doing, over the app: a drop of ink that rises from the bottom, opens into glass
// and says it in a line. Where the ink ends there's a light, like day breaking: it opens from the
// middle to both sides as the work goes on, and shivers each time there's something new. It has no
// buttons: touched, it opens the thread, and there it's stopped. Both halves are always the same.

struct AgentStrip: View {
    let stage: AgentStage
    @Environment(AppModel.self) private var appModel
    /// What's seen, which outlives the stage's own while it goes away.
    @State private var shown: AgentStage.Strip?
    @State private var isOpen = false
    /// Pulls the drop's sides, for a moment.
    @State private var swell: CGFloat = 0
    @State private var stirred = Date.distantPast
    @State private var moving: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var isStill

    private var wanted: AgentStage.Strip? {
        // On a call with it, its drop is the call's, and it says it there.
        if JotCall.shared.holdsBubble, stage.strip?.agent == JotCall.shared.who { return nil }
        return stage.strip.flatMap { stage.showsStrip(of: $0.agent) ? $0 : nil }
    }

    var body: some View {
        ZStack {
            if let shown, let actor = stage.actors.first(where: { $0.id == shown.agent }) {
                drop(shown, actor)
                    .transition(isStill ? .opacity : .asymmetric(
                        insertion: .modifier(active: Fallen(by: 1), identity: Fallen(by: 0)),
                        removal: .modifier(active: Fallen(by: 1), identity: Fallen(by: 0))))
            }
        }
        .frame(maxWidth: 440)
        .padding(.horizontal, Theme.Space.l)
        // Over the tab bar where there is one.
        .padding(.bottom, appModel.hasTabBar ? 62 : 10 + (stage.feet.values.max() ?? 0))
        .onChange(of: wanted, initial: true) { old, new in follow(old, new) }
    }

    private func drop(_ strip: AgentStage.Strip, _ actor: AgentActor) -> some View {
        let isWorking = strip.state == .working
        let plan = strip.agent == AgentStage.jot ? appModel.assistant.workPlan : nil
        let shape = DropShape(swell: swell)
        return ZStack {
            // Its face is what comes up; open, there's only its light and its words.
            AgentFace(actor.look, mood: isWorking ? .thinking : strip.state == .asking ? .asking : strip.state == .failed ? .sorry : .happy, size: 36)
                .scaleEffect(isOpen ? 0.4 : 1)
                .opacity(isOpen ? 0 : 1)
            if isOpen {
                VStack(spacing: 1) {
                    Text(verbatim: strip.line)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(isWorking ? 1 : 2)
                        .id(strip.line)
                        .transition(isStill ? .opacity : .asymmetric(insertion: .modifier(active: Inked(by: 1), identity: Inked(by: 0)), removal: .opacity))
                    detail(strip, actor, plan)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                }
                .multilineTextAlignment(.center)
                .transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.09))))
            }
        }
        .padding(.horizontal, isOpen ? 34 : 20)
        .padding(.top, isOpen ? 30 : 18)
        .padding(.bottom, isOpen ? 12 : 16)
        .background {
            InkHorizon(level: isOpen ? 0.29 : 0.5, spread: spread(strip, plan), color: actor.look.color, stirred: stirred, base: strip.state == .asking ? 0.42 : isWorking ? 0.2 : 0,
                       runs: isWorking || strip.state == .asking)
                .clipShape(shape)
        }
        .clipShape(shape)
        .contentShape(shape)
        .onTapGesture { touch(strip) }
        .glassEffect(.clear.interactive(), in: shape)
        .shadow(color: .black.opacity(0.14), radius: 14, y: 6)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { stage.stripFrame = $0 }
        .animation(isStill ? nil : .spring(duration: 0.5, bounce: 0.28), value: strip)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text("Opens its thread")) { open(strip) }
        .accessibilityAction(named: Text("Stop")) { if isWorking { stop(strip) } }
    }

    private func detail(_ strip: AgentStage.Strip, _ actor: AgentActor, _ plan: JotPlan?) -> Text {
        switch strip.state {
        case .asking: return Text("\(actor.name) · Tap to answer")
        case .done, .failed: return Text("\(actor.name) · Tap to see")
        case .working:
            guard let plan, let now = plan.steps.firstIndex(where: { $0.status == .doing || $0.status == .pending }) else { return Text(verbatim: actor.name) }
            return Text("\(actor.name) · Step \(now + 1) of \(plan.steps.count)")
        }
    }

    /// How far to each side the light reaches: as far as the work has got, or `nil` to breathe.
    private func spread(_ strip: AgentStage.Strip, _ plan: JotPlan?) -> CGFloat? {
        guard strip.state == .working else { return 0.8 }
        guard let plan, !plan.steps.isEmpty else { return nil }
        let done = plan.steps.count { $0.status == .done || $0.status == .skipped }
        return 0.3 + 0.7 * CGFloat(done) / CGFloat(plan.steps.count)
    }

    // MARK: Its life

    private func follow(_ old: AgentStage.Strip?, _ new: AgentStage.Strip?) {
        moving?.cancel()
        guard let new else {
            guard shown != nil else { return }
            // It closes into a drop, and the drop falls.
            moving = Task {
                withAnimation(.spring(duration: 0.34, bounce: 0.12)) { isOpen = false }
                if !isStill { try? await Task.sleep(for: .milliseconds(230)) }
                guard !Task.isCancelled else { return }
                withAnimation(.easeIn(duration: 0.24)) { shown = nil }
            }
            return
        }
        guard shown != nil else {
            withAnimation(.spring(duration: 0.5, bounce: 0.36)) { shown = new }
            moving = Task {
                if !isStill { try? await Task.sleep(for: .milliseconds(330)) }
                guard !Task.isCancelled else { return }
                stir()
                withAnimation(.spring(duration: 0.55, bounce: 0.3)) { isOpen = true }
            }
            return
        }
        withAnimation(.spring(duration: 0.5, bounce: 0.28)) {
            shown = new
            isOpen = true
        }
        if old?.line != new.line || old?.state != new.state { stir() }
    }

    /// Something new: the light shivers and the glass gives.
    private func stir() {
        guard !isStill else { return }
        stirred = .now
        withAnimation(.spring(duration: 0.16, bounce: 0)) { swell = 1 }
        withAnimation(.spring(duration: 0.75, bounce: 0.55).delay(0.13)) { swell = 0 }
    }

    // MARK: What it does

    private func touch(_ strip: AgentStage.Strip) { open(strip) }

    private func open(_ strip: AgentStage.Strip) {
        // They've come to see or to stop it: it works on, but doesn't take them away.
        stage.stay()
        strip.agent == AgentStage.jot ? appModel.openJot() : appModel.openAgent(strip.agent)
        if strip.state != .working { stage.dismissStrip() }
    }

    private func stop(_ strip: AgentStage.Strip) {
        if strip.agent == AgentStage.jot { appModel.assistant.stop() } else { Task { await AgentsStore.shared.stopWork(of: strip.agent) } }
        stage.halt(strip.agent)
    }
}

// MARK: - Shape

/// A capsule, like the app's own bars, that can swell a little: the same on every side.
struct DropShape: Shape {
    /// How much it's being pushed out from inside, 0 to 1.
    var swell: CGFloat

    var animatableData: CGFloat {
        get { swell }
        set { swell = newValue }
    }

    func path(in rect: CGRect) -> Path { Capsule(style: .continuous).path(in: rect.insetBy(dx: 2 - swell * 2, dy: 2 - swell * 2)) }
}

// MARK: - Light

/// Ink below, clear glass above, and between them a line of light that parts into the agent's own tones.
struct InkHorizon: View, Animatable {
    /// Where the edge is, from the top.
    var level: CGFloat
    /// How far from the middle the light reaches, 0 to 1; `nil`, it breathes.
    var spread: CGFloat?
    let color: CursorColor
    let stirred: Date
    var base: CGFloat
    let runs: Bool
    /// How loud someone is talking, 0 to 1: the edge moves with it. `nil` when nobody talks here.
    var voice: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var isStill
    @State private var isSettled = false
    /// Just stirred, it's drawn at full speed; calm, half of it is plenty.
    @State private var isQuick = true

    nonisolated var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(level, voice ?? 0), AnimatablePair(spread ?? 0.5, base)) }
        set {
            level = newValue.first.first
            if voice != nil { voice = newValue.first.second }
            if spread != nil { spread = newValue.second.first }
            base = newValue.second.second
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: isQuick || voice != nil && runs ? 1 / 60 : 1 / 24, paused: isStill || isSettled)) { context in
            Canvas(opaque: false, rendersAsynchronously: false) { canvas, size in
                draw(&canvas, size, context.date)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // At rest nothing is drawn again.
        .task(id: [stirred.timeIntervalSinceReferenceDate, runs ? 1 : 0]) {
            isSettled = false
            isQuick = true
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            isQuick = false
            guard !runs else { return }
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { isSettled = true }
        }
    }

    private func draw(_ canvas: inout GraphicsContext, _ size: CGSize, _ date: Date) {
        let time = CGFloat(date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000)), since = CGFloat(date.timeIntervalSince(stirred))
        let kick = isStill || since < 0 ? 0 : exp(-since * 2.1), energy = min(1, base + kick)
        let w = size.width, h = size.height
        // Open, it stays over the words however big they are.
        let level = self.level < 0.4 && h < 120 ? min(self.level, 25 / max(h, 1)) : self.level
        let middle = w / 2, reach = w * (0.24 + 0.4 * (spread ?? 0.42 + 0.12 * sin(time * 1.4)) + 0.12 * kick)

        // Upright and narrow, its waves are as low as it's wide.
        let tall = min(h, w * 1.2)
        /// Two waves that cross from the middle out, dying at the sides: a voice, not a tremor.
        func talk(_ side: CGFloat) -> CGFloat {
            guard let voice, voice > 0.01, !isStill else { return 0 }
            let calm = max(0, 1 - side * side)
            // Rounded at the middle, where the two meet: with the bare distance it's a peak.
            let out = (side * side + 0.03).squareRoot()
            return (sin(out * 9 - time * 7.5) * 0.6 + sin(side * 5 + time * 4.3) * 0.4) * calm * voice * min((tall > 120 ? 13 : 5.5) / max(tall, 1), 0.09)
        }

        /// The edge: a low arch that breathes from the middle, the same to each side.
        func edge(_ shift: CGFloat) -> Path {
            var path = Path()
            for index in -6...66 {
                let u = CGFloat(index) / 60, side = 2 * u - 1
                let wave = cos(side * 5.5) * sin(time * 2.1) * 0.012 + cos(side * 8) * sin(since * 11) * 0.055 * kick + talk(side)
                let point = CGPoint(x: u * w, y: h * level + tall * (side * side * 0.09 + wave) + shift)
                index == -6 ? path.move(to: point) : path.addLine(to: point)
            }
            return path
        }
        func below(_ shift: CGFloat) -> Path {
            var path = edge(shift)
            path.addLine(to: CGPoint(x: w * 1.1, y: h + 30))
            path.addLine(to: CGPoint(x: -w * 0.1, y: h + 30))
            path.closeSubpath()
            return path
        }

        canvas.drawLayer { layer in
            layer.addFilter(.blur(radius: 1.6))
            layer.fill(below(1.5), with: .linearGradient(Gradient(colors: [.black.opacity(0.88), .black]), startPoint: CGPoint(x: 0, y: h * level), endPoint: CGPoint(x: 0, y: h * min(1, level + 0.22))))
        }

        func along(_ color: Color, _ strength: CGFloat, _ wide: CGFloat = 1) -> GraphicsContext.Shading {
            .radialGradient(Gradient(stops: [.init(color: color.opacity(strength), location: 0), .init(color: color.opacity(strength * 0.6), location: 0.45), .init(color: color.opacity(0), location: 1)]),
                            center: CGPoint(x: middle, y: h * level), startRadius: 0, endRadius: reach * wide)
        }
        canvas.blendMode = .plusLighter
        // The agent's own color, kept inside the ink: over the glass it would only stain what's behind.
        canvas.drawLayer { layer in
            layer.clip(to: below(0))
            layer.addFilter(.blur(radius: 9))
            layer.stroke(edge(4), with: along(color.ray(0), 0.5 + 0.35 * energy), lineWidth: 13)
        }
        // White light, parted into the tones above and below its color.
        canvas.drawLayer { layer in
            layer.addFilter(.blur(radius: 1.4))
            layer.stroke(edge(-1.3), with: along(color.ray(-0.05), 0.9, 1.15), lineWidth: 2)
            layer.stroke(edge(1.7), with: along(color.ray(0.05), 0.95, 1.15), lineWidth: 2.6)
        }
        canvas.stroke(edge(0), with: along(.white, 0.98, 0.95), lineWidth: 1.4)
    }
}

// MARK: - Coming and going

/// Below the edge of the screen, small and out of focus.
private struct Fallen: ViewModifier {
    let by: CGFloat
    func body(content: Content) -> some View {
        content.scaleEffect(x: 1 - 0.62 * by, y: 1 - 0.4 * by, anchor: .bottom).blur(radius: 7 * by).offset(y: 96 * by).opacity(1 - Double(by) * 0.9)
    }
}

/// Words not dry yet.
private struct Inked: ViewModifier {
    let by: CGFloat
    func body(content: Content) -> some View { content.blur(radius: 5 * by).offset(y: 7 * by).opacity(1 - Double(by)) }
}
