import SwiftUI
import JotfolkCore
import JotfolkDesign

/// The voices there are for a call, on a wheel that turns under the finger: each is a round drop of
/// light in the agent's color. The one on top is the one it has; left there it says a sentence, and
/// what it says moves the light inside it. The wheel has no end: after the last comes the first.
struct VoiceDial: View {
    @Binding var voice: CallVoice
    var color = CursorColor.blue
    @State private var samples = VoiceSamples.shared
    /// The place on top. The voices go round several times, and it always comes to rest in the middle turn.
    @State private var top: Int?
    @State private var breath = VoiceBreath()
    @State private var width: CGFloat = 0
    private let voices = CallVoice.offered(inSpanish: CallVoice.isSpanish)

    private static let turns = 5
    private static let step: CGFloat = 80, orb: CGFloat = 92, height: CGFloat = 128

    var body: some View {
        VStack(spacing: 2) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(0..<voices.count * Self.turns, id: \.self) { place in
                        let one = at(place), isOnTop = place == top
                        Button { touch(place) } label: {
                            VoiceOrb(voice: one, color: color, size: Self.orb, breath: breath, isOnTop: isOnTop, isLoading: isOnTop && samples.loading == one,
                                     isHeard: isOnTop && samples.playing == one, level: samples.level)
                                .frame(width: Self.step, height: Self.height)
                                .contentShape(.circle.inset(by: -6))
                        }
                        .buttonStyle(.plain)
                        .visualEffect { content, proxy in
                            // How many places from the top, seen from the voice itself.
                            let away = (proxy.size.width / 2 - (proxy.bounds(of: .scrollView(axis: .horizontal))?.midX ?? 0)) / Self.step
                            return content
                                .scaleEffect(Self.scale(away))
                                .offset(x: Self.slide(away), y: Self.drop(away))
                                .opacity(max(0, 1 - max(abs(away) - 0.6, 0) * 0.3))
                        }
                        .zIndex(isOnTop ? 1 : 0)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, max(0, (width - Self.step) / 2), for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            .scrollPosition(id: $top, anchor: .center)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .onScrollPhaseChange { _, phase in if phase == .idle { settle() } }
            .frame(height: Self.height)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { new in
                let isFirst = width == 0
                width = new
                if isFirst { Task { top = home(voice) } }
            }
            words
        }
        .jfFeedback(.jfSelect, trigger: shown)
        .onDisappear { samples.stop() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Voice"))
        .accessibilityValue(Text(verbatim: "\(shown.name), \(shown.toneWord), \(shown.accentWord)"))
        .accessibilityAdjustableAction { way in
            if let top { turn(to: way == .increment ? top + 1 : top - 1) }
        }
        .accessibilityAction { if let top { touch(top) } }
    }

    private func at(_ place: Int) -> CallVoice { voices[place % voices.count] }
    /// Its place in the middle turn.
    private func home(_ one: CallVoice) -> Int { (voices.firstIndex(of: one) ?? 0) + voices.count * (Self.turns / 2) }
    private var shown: CallVoice { top.map(at) ?? voice }

    /// Who it is, under the one on top.
    private var words: some View {
        VStack(spacing: 1) {
            Text(verbatim: shown.name).font(.system(.title3, weight: .semibold)).foregroundStyle(Theme.ink)
            Text(verbatim: "\(shown.toneWord) · \(shown.accentWord)").font(.jfSecondary).foregroundStyle(Theme.graphite)
        }
        .id(shown)
        .transition(.blurReplace)
        .animation(Theme.Motion.quick, value: shown)
        .frame(maxWidth: .infinity)
    }

    // MARK: The wheel

    // The one on top is the largest; the others go down the wheel to each side, smaller, and make room for it.
    nonisolated private static func scale(_ away: CGFloat) -> CGFloat { 0.5 + 0.5 * exp(-away * away * 1.5) }
    nonisolated private static func slide(_ away: CGFloat) -> CGFloat { 15 * tanh(away * 1.6) }
    nonisolated private static func drop(_ away: CGFloat) -> CGFloat { 150 * (1 - cos(min(abs(away), 4) * 0.27)) }

    // MARK: Choosing

    private func turn(to place: Int) { withAnimation(Theme.Motion.lively) { top = place } }

    private func touch(_ place: Int) {
        guard place == top else { return turn(to: place) }
        let one = at(place)
        // Touched again while it's talking, it's quiet.
        if samples.playing == one || samples.loading == one { samples.stop() } else { samples.play(one) }
    }

    /// The wheel has stopped: the one on top is the one, and it's heard.
    private func settle() {
        guard top != nil else { return }
        let one = shown
        // The same place in the middle turn, where there's as much to each side: nothing is seen to move.
        if top != home(one) { top = home(one) }
        guard one != voice else { return }
        voice = one
        samples.play(one)
    }
}

// MARK: - A voice

/// A voice as a round drop of light. On top it's alive: its light drifts, and as it talks it swells
/// with each word and leaves rings around it.
private struct VoiceOrb: View {
    let voice: CallVoice
    let color: CursorColor
    let size: CGFloat
    /// The same for all of them, so that one is as the other was when the wheel comes round.
    let breath: VoiceBreath
    let isOnTop: Bool
    let isLoading: Bool
    let isHeard: Bool
    let level: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Its own place in the light, always the same.
    private var seed: Double { Double(voice.rawValue.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % 628) / 100 }

    /// How often it's drawn: with every frame as it's heard or waited for. At rest its light goes so slowly
    /// that fewer look the same, and cost a fraction of it.
    private var pace: Double? { isLoading || isHeard ? nil : isOnTop ? 1 / 30 : 1 / 15 }

    var body: some View {
        TimelineView(.animation(minimumInterval: pace, paused: reduceMotion && !isLoading && !isHeard)) { context in
            let now = isOnTop ? breath.step(to: context.date, level: isHeard ? level : 0, isHeard: isHeard, isLoading: isLoading, isStill: reduceMotion) : breath.aside
            ZStack {
                if now.heard > 0.004 { rings(now) }
                Circle().fill(color.body).blur(radius: 13).opacity(isOnTop ? 0.3 + 0.35 * now.level : 0).offset(y: 7)
                light(now)
                    .clipShape(VoiceOutline(phase: now.phase + seed, swell: now.level * 0.05))
                    .overlay { shine }
                    .scaleEffect(1 + now.level * 0.07)
                if now.waiting > 0.004 { comet(now) }
            }
            .frame(width: size, height: size)
            .animation(Theme.Motion.standard, value: isOnTop)
        }
    }

    /// The light inside: its color and those beside it, turning slowly round each other.
    private func light(_ now: VoiceBreath.Now) -> some View {
        let t = now.phase + seed, wide = Float(0.13 + now.level * 0.13)
        func way(_ speed: Double, _ turn: Double) -> Float { Float(sin(t * speed + turn)) * wide }
        let around = [color.light, color.ray(-0.055), color.body, color.deep, color.ray(0.06), color.body, color.light, color.deep]
        let first = Int(seed * 100) % around.count
        func tone(_ place: Int) -> Color { around[(first + place) % around.count] }
        return MeshGradient(
            width: 3, height: 3,
            points: [
                [0, 0], [0.5 + way(0.7, 0), 0], [1, 0],
                [0, 0.5 + way(0.6, 2)], [0.5 + way(0.9, 1), 0.5 + way(0.8, 4)], [1, 0.5 + way(0.75, 5)],
                [0, 1], [0.5 + way(0.65, 3), 1], [1, 1],
            ],
            colors: [tone(0), tone(1), tone(2), tone(7), color.light, tone(3), tone(6), tone(5), tone(4)]
        )
        .overlay { Circle().fill(RadialGradient(colors: [.white.opacity(0.18 + 0.5 * now.level), .white.opacity(0)], center: .center, startRadius: 0, endRadius: size * 0.42)) }
        // Wider than the drop, so that its corners never show as it turns.
        .scaleEffect(1.42)
        .rotationEffect(.radians(t * 0.32))
    }

    /// What makes it glass: the light from above, and its edge.
    private var shine: some View {
        ZStack {
            Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.85), .white.opacity(0.12), .white.opacity(0.4)], startPoint: .top, endPoint: .bottom), lineWidth: 1.4)
            Ellipse().fill(LinearGradient(colors: [.white.opacity(0.62), .white.opacity(0)], startPoint: .top, endPoint: .bottom))
                .frame(width: size * 0.62, height: size * 0.34).blur(radius: 2.5).offset(y: -size * 0.27)
        }
    }

    /// They leave it one behind another while it talks.
    private func rings(_ now: VoiceBreath.Now) -> some View {
        ForEach(0..<3, id: \.self) { place in
            let gone = (now.phase * 0.3 + Double(place) / 3).truncatingRemainder(dividingBy: 1)
            Circle()
                .strokeBorder(color.mark, lineWidth: 2.2 * (1 - gone) + 0.4)
                .scaleEffect(1 + gone * 0.52)
                .opacity((1 - gone) * (1 - gone) * now.heard * 0.7)
        }
    }

    /// On its way: a point of light going round it.
    private func comet(_ now: VoiceBreath.Now) -> some View {
        Circle().trim(from: 0.04, to: 0.34)
            .stroke(AngularGradient(colors: [color.body.opacity(0), color.mark], center: .center, startAngle: .degrees(14), endAngle: .degrees(122)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .padding(-8)
            .rotationEffect(.radians(now.turn))
            .opacity(now.waiting)
    }
}

/// How a voice's drop is at each moment, following what's heard without a jump.
@MainActor
private final class VoiceBreath {
    struct Now {
        /// How far its light has gone: faster the louder it is.
        var phase = 0.0
        var level = 0.0
        /// From 0 to 1 as it starts to be heard, and as it's waited for.
        var heard = 0.0, waiting = 0.0
        var turn = 0.0
    }
    private var now = Now()
    private var last: Date?
    /// How it is for the ones that aren't on top: their light drifts too, and that's all.
    var aside: Now { Now(phase: now.phase) }

    func step(to date: Date, level: Double, isHeard: Bool, isLoading: Bool, isStill: Bool) -> Now {
        let time = min(max(last.map { date.timeIntervalSince($0) } ?? 0, 0), 0.05)
        last = date
        func follow(_ value: inout Double, _ goal: Double, _ speed: Double) { value += (goal - value) * (1 - exp(-time * speed)) }
        // It rises with the word and falls more slowly than it.
        follow(&now.level, isStill ? 0 : level, level > now.level ? 20 : 7)
        follow(&now.heard, isHeard ? 1 : 0, 6)
        follow(&now.waiting, isLoading ? 1 : 0, 9)
        now.turn += time * 5
        if !isStill { now.phase += time * (0.55 + 2.6 * now.level + 0.7 * now.heard) }
        return now
    }
}

/// A circle that gives a little with the voice.
private struct VoiceOutline: Shape {
    var phase: Double
    var swell: Double

    func path(in rect: CGRect) -> Path {
        guard swell > 0.001 else { return Path(ellipseIn: rect) }
        let middle = CGPoint(x: rect.midX, y: rect.midY), radius = min(rect.width, rect.height) / 2
        return Path { path in
            for step in 0..<72 {
                let angle = Double(step) / 72 * 2 * .pi
                let wave = sin(angle * 3 + phase * 2.1) * 0.5 + sin(angle * 2 - phase * 1.6) * 0.32 + sin(angle * 5 + phase * 2.9) * 0.18
                let reach = radius * (1 + swell * wave)
                let point = CGPoint(x: middle.x + cos(angle) * reach, y: middle.y + sin(angle) * reach)
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
        }
    }
}

// MARK: - In words

extension CallVoice {
    /// How it sounds, said of the voice.
    var toneWord: String {
        switch tone {
        case .bright: String(localized: "Bright")
        case .soft: String(localized: "Soft")
        case .serious: String(localized: "Serious")
        case .deep: String(localized: "Deep")
        case .calm: String(localized: "Calm")
        case .sunny: String(localized: "Sunny")
        case .friendly: String(localized: "Friendly")
        case .warm: String(localized: "Warm")
        case .easygoing: String(localized: "Easygoing")
        case .smooth: String(localized: "Velvety")
        case .cheerful: String(localized: "Cheerful")
        case .light: String(localized: "Airy")
        case .rich: String(localized: "Full")
        }
    }

    var accentWord: String {
        switch accent {
        case .mexico: String(localized: "Mexico")
        case .spain: String(localized: "Spain")
        case .english: String(localized: "English")
        }
    }
}
