import SwiftUI
import JotfolkCore
import JotfolkDesign

// What an agent is doing, over the app: a drop of ink that rises from the bottom, opens into glass
// and says it in a line. Where the ink ends there's a light, like day breaking; it goes along as
// the work does, and shivers each time there's something new.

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

    private var wanted: AgentStage.Strip? { stage.strip.flatMap { stage.showsStrip(of: $0.agent) ? $0 : nil } }

    var body: some View {
        ZStack {
            if let shown, let actor = stage.actors.first(where: { $0.id == shown.agent }) {
                HStack(spacing: 7) {
                    drop(shown, actor)
                    // Its own small drop, come off the big one.
                    if isOpen, shown.state == .working {
                        stopper(shown).transition(isStill ? .opacity : .modifier(active: Parted(by: 1), identity: Parted(by: 0)))
                    }
                }
                    .transition(isStill ? .opacity : .asymmetric(
                        insertion: .modifier(active: Fallen(by: 1), identity: Fallen(by: 0)),
                        removal: .modifier(active: Fallen(by: 1), identity: Fallen(by: 0))))
            }
        }
        .frame(maxWidth: 440)
        .padding(.horizontal, Theme.Space.l)
        // Over the tab bar where there is one.
        .padding(.bottom, appModel.hasTabBar ? 62 : 10)
        .onChange(of: wanted, initial: true) { old, new in follow(old, new) }
    }

    private func drop(_ strip: AgentStage.Strip, _ actor: AgentActor) -> some View {
        let isWorking = strip.state == .working
        // At work it's over the app with its own cursor: here there's only its light.
        let hasFace = !(isWorking && actor.isOut) || !isOpen
        let plan = strip.agent == AgentStage.jot ? appModel.assistant.workPlan : nil
        let shape = DropShape(swell: swell, openness: isOpen ? 1 : 0)
        return HStack(spacing: 11) {
            if hasFace {
                AgentFace(actor.look, mood: isWorking ? .thinking : strip.state == .asking ? .asking : strip.state == .failed ? .sorry : .happy, size: 36)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
            if isOpen {
                VStack(alignment: .leading, spacing: 1) {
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
                .padding(.leading, hasFace ? 0 : 8)
                .padding(.trailing, 10)
            }
        }
        .padding(.horizontal, isOpen ? 16 : 20)
        .padding(.top, isOpen ? 30 : 18)
        .padding(.bottom, isOpen ? 12 : 16)
        .background {
            InkHorizon(level: isOpen ? 0.29 : 0.5, sun: sun(strip, plan), glow: actor.look.color.body, stirred: stirred, base: strip.state == .asking ? 0.42 : isWorking ? 0.2 : 0,
                       runs: isWorking || strip.state == .asking)
                .clipShape(shape)
        }
        .contentShape(shape)
        .onTapGesture { touch(strip) }
        .glassEffect(.clear.interactive(), in: shape)
        .shadow(color: .black.opacity(0.22), radius: 18, y: 9)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { stage.stripFrame = $0 }
        .animation(isStill ? nil : .spring(duration: 0.5, bounce: 0.28), value: strip)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text("Opens its thread")) { open(strip) }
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

    private func stopper(_ strip: AgentStage.Strip) -> some View {
        Button { stop(strip) } label: {
            RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(Theme.ink).frame(width: 12, height: 12)
                .frame(width: 44, height: 44).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(Text("Stop"))
    }

    /// Where the light is along the edge: as far as the work has got, or `nil` to wander.
    private func sun(_ strip: AgentStage.Strip, _ plan: JotPlan?) -> CGFloat? {
        guard strip.state == .working else { return 0.5 }
        guard let plan, !plan.steps.isEmpty else { return nil }
        let done = plan.steps.count { $0.status == .done || $0.status == .skipped }
        return 0.12 + 0.76 * (CGFloat(done) + 0.4) / CGFloat(plan.steps.count)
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

    /// While it works elsewhere, a tap goes with it; else, to what they've said.
    private func touch(_ strip: AgentStage.Strip) { strip.state == .working && !stage.isFollowing ? stage.follow() : open(strip) }

    private func open(_ strip: AgentStage.Strip) {
        strip.agent == AgentStage.jot ? appModel.openJot() : appModel.openAgent(strip.agent)
        if strip.state != .working { stage.dismissStrip() }
    }

    private func stop(_ strip: AgentStage.Strip) {
        if strip.agent == AgentStage.jot { appModel.assistant.stop() } else { Task { await AgentsStore.shared.stopWork(of: strip.agent) } }
        stage.halt(strip.agent)
    }
}

// MARK: - Shape

/// Neither a capsule nor a card: a drop held flat, fuller in the middle. Closed it's round.
struct DropShape: Shape {
    /// How much it's being pushed out from inside, 0 to 1.
    var swell: CGFloat
    var openness: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(swell, openness) }
        set { (swell, openness) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: swell * 2, dy: 3 - swell * 3), a = box.width / 2, b = box.height / 2
        guard a > 0, b > 0 else { return Path() }
        // Long ones need straighter sides, or the words would hang out of the corners.
        let open = min(max(openness, 0), 1.2), long = max(1, a / b), m = 2.35 + 0.25 * open, n = m + open * (long - 1) * 1.55
        var path = Path()
        let count = 96
        for index in 0..<count {
            let turn = CGFloat(index) / CGFloat(count) * 2 * .pi, c = cos(turn), s = sin(turn)
            let point = CGPoint(x: box.midX + a * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n), y: box.midY + b * (s < 0 ? -1 : 1) * pow(abs(s), 2 / m))
            index == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        path.closeSubpath()
        return path
    }
}

// MARK: - Light

/// Ink below, clear glass above, and between them a line of light that parts into colors at its ends.
struct InkHorizon: View, Animatable {
    /// Where the edge is, from the top.
    var level: CGFloat
    /// Where the light is brightest along it; `nil`, it wanders.
    var sun: CGFloat?
    let glow: Color
    let stirred: Date
    var base: CGFloat
    let runs: Bool
    @Environment(\.accessibilityReduceMotion) private var isStill
    @State private var isSettled = false
    /// Just stirred, it's drawn at full speed; calm, half of it is plenty.
    @State private var isQuick = true

    nonisolated var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(level, AnimatablePair(sun ?? 0.5, base)) }
        set {
            level = newValue.first
            if sun != nil { sun = newValue.second.first }
            base = newValue.second.second
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: isQuick ? 1 / 60 : 1 / 24, paused: isStill || isSettled)) { context in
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
        let level = self.level < 0.4 ? min(self.level, 25 / max(h, 1)) : self.level
        let bright = (sun ?? 0.5 + 0.3 * sin(time * 0.55)) * w

        /// The edge: an arch, with a swell that runs along it.
        func edge(_ shift: CGFloat) -> Path {
            var path = Path()
            for index in -4...44 {
                let u = CGFloat(index) / 40, x = u * w, near = exp(-pow((x - bright) / (w * 0.3), 2))
                let arch = pow(2 * u - 1, 2) * h * 0.07 - near * h * 0.05
                let wave = sin(u * 7.5 - time * 2.3) * 0.035 + sin(u * 13 + time * 3.4) * 0.018 + sin(u * 4 - since * 9) * 0.07 * kick
                let point = CGPoint(x: x, y: h * level + arch + wave * h * (0.35 + energy) + shift)
                index == -4 ? path.move(to: point) : path.addLine(to: point)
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

        // The shade the ink throws up into the glass, then the ink.
        canvas.drawLayer { layer in
            layer.addFilter(.blur(radius: 9))
            layer.fill(below(-6), with: .color(.black.opacity(0.34)))
        }
        canvas.drawLayer { layer in
            layer.addFilter(.blur(radius: 3.5))
            layer.fill(below(5), with: .linearGradient(Gradient(stops: [.init(color: .black.opacity(0.78), location: 0), .init(color: .black.opacity(0.97), location: 0.4), .init(color: .black, location: 1)]),
                                                       startPoint: CGPoint(x: 0, y: h * level), endPoint: CGPoint(x: 0, y: h * min(1, level + 0.3))))
        }

        let reach = w * (0.36 + 0.34 * energy)
        func along(_ color: Color, _ strength: CGFloat, _ lean: CGFloat = 0, _ wide: CGFloat = 1) -> GraphicsContext.Shading {
            let middle = CGPoint(x: bright + lean * reach, y: h * level)
            return .radialGradient(Gradient(stops: [.init(color: color.opacity(strength), location: 0), .init(color: color.opacity(strength * 0.55), location: 0.4), .init(color: color.opacity(0), location: 1)]),
                                   center: middle, startRadius: 0, endRadius: reach * wide)
        }
        canvas.blendMode = .plusLighter
        // The agent's own color, as the glow of what's about to come up.
        canvas.drawLayer { layer in
            layer.addFilter(.blur(radius: 11))
            layer.stroke(edge(5), with: along(glow, 0.5 + 0.4 * energy, 0, 0.9), lineWidth: 15)
        }
        // White light, parted: warm on one side, cold on the other.
        canvas.drawLayer { layer in
            layer.addFilter(.blur(radius: 1.8))
            layer.stroke(edge(-1.7), with: along(Color(red: 1, green: 0.52, blue: 0.2), 0.85, -0.45, 0.9), lineWidth: 2.4)
            layer.stroke(edge(1.9), with: along(Color(red: 0.25, green: 0.55, blue: 1), 0.95, 0.45, 0.95), lineWidth: 2.8)
        }
        canvas.drawLayer { layer in
            layer.addFilter(.blur(radius: 3))
            layer.stroke(edge(0), with: along(.white, 0.6 + 0.3 * energy, 0, 0.9), lineWidth: 4.5)
        }
        canvas.stroke(edge(0), with: along(.white, 0.95), lineWidth: 1.3)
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

/// Still part of the drop beside it.
private struct Parted: ViewModifier {
    let by: CGFloat
    func body(content: Content) -> some View { content.scaleEffect(1 - 0.55 * by).offset(x: -46 * by).opacity(1 - Double(by)) }
}

/// Words not dry yet.
private struct Inked: ViewModifier {
    let by: CGFloat
    func body(content: Content) -> some View { content.blur(radius: 5 * by).offset(y: 7 * by).opacity(1 - Double(by)) }
}
