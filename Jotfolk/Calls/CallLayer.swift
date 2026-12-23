import SwiftData
import SwiftUI
import JotfolkCore
import JotfolkDesign

/// A call, seen: the bubble with the name of who's called, at the top of its thread, opens into the drop
/// of ink and light that says over the app what it's doing, and Jot or the agent turns into a telephone in it. The light moves
/// with whoever is talking. Elsewhere in the app the same drop goes down to the drop's own place, and
/// touched it opens, with everything a call needs. There's only one, and it's never a screen.
struct CallLayer: View {
    @State private var call = JotCall.shared
    /// The bubble has opened into the drop.
    @State private var isOpen = false
    /// What's seen, which outlives the call while it goes away.
    @State private var isSeen = false
    @State private var stirred = Date.distantPast
    @State private var swell: CGFloat = 0
    @State private var moving: Task<Void, Never>?
    @Environment(AppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var isStill

    private var isMine: Bool { call.window == nil || call.window === appModel }
    private var isWanted: Bool { isMine && call.phase != .none }
    /// In its thread it's its name's bubble; anywhere else, the drop over the bars.
    private var bubble: CGRect? { appModel.stage.showsThread(of: call.who) && !isCovered ? call.bubble : nil }
    /// A web page is over it all, the way to hang up included.
    private var isCovered: Bool {
        #if os(iOS)
        JotBrowser.shared.size == .whole
        #else
        false
        #endif
    }
    private var partner: Partner { appModel.partner(call.who) }
    private var isBig: Bool { isOpen && call.isExpanded && call.isOn }

    var body: some View {
        GeometryReader { proxy in
            let screen = CGSize(width: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing, height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom)
            if isSeen {
                let size = size(in: screen)
                ZStack {
                    if isBig {
                        // Touched anywhere else, it goes back to being small.
                        Color.clear.contentShape(.rect).onTapGesture { fold() }.accessibilityHidden(true)
                    }
                    drop
                        .frame(width: size.width, height: size.height)
                        .position(place(of: size, in: screen, proxy.safeAreaInsets))
                }
                .frame(width: screen.width, height: screen.height)
                .offset(x: -proxy.safeAreaInsets.leading, y: -proxy.safeAreaInsets.top)
                // It comes in as the bubble it takes the place of, so nothing blinks.
                .transition(.asymmetric(insertion: .identity, removal: .opacity.animation(.easeOut(duration: 0.12))))
            }
        }
        .animation(isStill ? .easeInOut(duration: 0.2) : .spring(duration: 0.58, bounce: 0.24), value: isOpen)
        .animation(isStill ? .easeInOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.2), value: call.isExpanded)
        .animation(isStill ? .easeInOut(duration: 0.2) : .spring(duration: 0.62, bounce: 0.18), value: bubble == nil)
        .onChange(of: isWanted, initial: true) { _, isWanted in isWanted ? open() : close() }
        .onChange(of: call.phase) { stir() }
        .onChange(of: call.isJotTalking) { _, isTalking in if isTalking { stir() } }
        .sensoryFeedback(.impact(weight: .light), trigger: call.phase)
    }

    // MARK: Where and how big

    private func size(in screen: CGSize) -> CGSize {
        guard isOpen else { return bubble?.size ?? CGSize(width: 64, height: 56) }
        let room = bubble == nil ? screen.width : call.room.map { $0 - 12 } ?? screen.width
        if isBig { return CGSize(width: min(room - 24, 384), height: bubble == nil ? 306 : 288) }
        // At the top it goes between the bar's buttons.
        let tall: CGFloat = call.isOn ? 0 : 12
        return bubble == nil ? CGSize(width: min(screen.width - 32, 340), height: 64 + tall) : CGSize(width: min(room - 144, 300), height: 60 + tall)
    }

    private func place(of size: CGSize, in screen: CGSize, _ edges: EdgeInsets) -> CGPoint {
        if let bubble {
            let x = min(max(bubble.midX, size.width / 2 + 12), screen.width - size.width / 2 - 12)
            // Big, it hangs under the bar: the way out stays where it is, in sight.
            return CGPoint(x: x, y: isBig ? bubble.maxY + 10 + size.height / 2 : isOpen ? bubble.minY - 2 + size.height / 2 : bubble.midY)
        }
        #if os(iOS)
        let foot: CGFloat = JotBrowser.shared.size == .whole ? 66 : appModel.hasTabBar ? 62 : 10 + (appModel.stage.feet.values.max() ?? 0)
        #else
        let foot: CGFloat = 10
        #endif
        return CGPoint(x: screen.width / 2, y: screen.height - edges.bottom - foot - size.height / 2)
    }

    // MARK: The drop

    private var loud: CGFloat { CGFloat(max(call.voice, call.isPersonTalking ? call.person : call.person * 0.5)) }

    private var drop: some View {
        let shape = CallShape(swell: swell), isOn = call.isOn
        return ZStack {
            if isBig { big.transition(.opacity.animation(.easeOut(duration: 0.16))) } else { small }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            InkHorizon(level: isBig ? 0.27 : isOpen ? 0.2 : 0.62, spread: 0.34 + 0.66 * loud, color: partner.look.color, stirred: stirred,
                       base: isOn ? 0.22 + 0.78 * loud : 0.1, runs: isOn, voice: loud)
                .animation(.spring(duration: 0.26, bounce: 0.1), value: loud)
                .clipShape(shape)
                .opacity(isOpen ? 1 : 0)
        }
        .clipShape(shape)
        .contentShape(shape)
        .onTapGesture { touch() }
        .glassEffect(.clear.interactive(), in: shape)
        .shadow(color: .black.opacity(isOpen ? 0.16 : 0), radius: 16, y: 7)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("A Call"))
    }

    private var small: some View {
        HStack(spacing: isOpen ? 10 : 8) {
            CallFace(call: call, look: partner.look, isOut: isOpen, size: isOpen ? 42 : 26)
            if !isOpen, bubble != nil {
                Text(verbatim: partner.name).font(.jfSecondary.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1).frame(maxWidth: 200).fixedSize(horizontal: true, vertical: false).transition(.opacity.animation(.easeOut(duration: 0.14)))
            }
            if isOpen {
                VStack(alignment: .leading, spacing: 0) {
                    line
                    // Over, there's only why.
                    if call.isOn { CallClock(call: call, name: partner.name).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.62)).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
                .transition(.opacity)
                // In the thread it's in the bar, where the call began.
                if call.isOn, bubble == nil {
                    HangUp(size: 36) { call.hangUp() }.padding(.top, 6).transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
        }
        .padding(.leading, isOpen ? 13 : 0)
        .padding(.trailing, isOpen ? 13 : 0)
    }

    /// What's being said, as it's said; or what it's on.
    private var line: some View {
        let isWords = call.isJotTalking || call.isPersonTalking
        return Group {
            switch call.phase {
            case .connecting: Text("Calling…")
            case .ended(let why): Text(verbatim: why)
            default:
                if case .permission = partner.request { Text("It needs your yes") } else if isWords, let last = call.lines.last { Text(verbatim: last.text) } else if call.isWorking, let doing { Text(verbatim: doing) } else { Text(call.isMuted ? "Muted" : "I'm listening") }
            }
        }
        .font(call.isOn ? .subheadline.weight(.semibold) : .footnote.weight(.semibold))
        .foregroundStyle(.white)
        .lineLimit(call.isOn ? 1 : 3)
        .minimumScaleFactor(call.isOn ? 1 : 0.85)
        // The end of what's being said is what counts.
        .truncationMode(isWords ? .head : .tail)
        .id(isWords ? "words" : call.isWorking ? doing ?? "work" : "\(call.phase)")
        // One goes before the other comes: they're never read on top of each other.
        .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.08)), removal: .opacity.animation(.easeOut(duration: 0.07))))
        .animation(.default, value: isWords)
    }

    private var doing: String? { partner.doing }

    private var big: some View {
        VStack(spacing: 0) {
            CallFace(call: call, look: partner.look, isOut: true, size: 104).padding(.top, 24)
            VStack(spacing: 6) {
                ForEach(call.lines.suffix(2)) { line in
                    Text(verbatim: line.text)
                        .font(line.isPerson ? .footnote : .subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(line.isPerson ? 0.6 : 1))
                        .lineLimit(line.isPerson ? 1 : 2)
                        .truncationMode(.head)
                        .transition(.opacity)
                }
                if call.lines.isEmpty { Text("I'm listening").font(.subheadline.weight(.semibold)).foregroundStyle(.white) }
            }
            .multilineTextAlignment(.center)
            .frame(maxHeight: .infinity)
            .padding(.horizontal, 26)
            .animation(Theme.Motion.standard, value: call.lines.count)
            HStack(spacing: 26) {
                round(call.isMuted ? "mic.slash.fill" : "mic.fill", isOn: call.isMuted, label: call.isMuted ? "Unmute" : "Mute") { call.toggleMute() }
                if bubble == nil { HangUp(size: 58) { call.hangUp() } }
                round(call.isOnSpeaker ? "speaker.wave.2.fill" : "speaker.fill", isOn: call.isOnSpeaker, label: "Speaker") { call.toggleSpeaker() }
            }
            CallClock(call: call, name: partner.name).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.55)).padding(.top, 9).padding(.bottom, 15)
        }
    }

    private func round(_ symbol: String, isOn: Bool, label: LocalizedStringKey, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(isOn ? .black : .white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 48, height: 48).background(isOn ? Color.white : Color.white.opacity(0.17), in: .circle)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(label))
    }

    // MARK: Its life

    private func open() {
        moving?.cancel()
        isSeen = true
        call.holdsBubble = true
        moving = Task {
            // The bubble as it was, and from there.
            try? await Task.sleep(for: .milliseconds(30))
            guard !Task.isCancelled else { return }
            isOpen = true
            stir()
        }
    }

    private func close() {
        guard isSeen else { return }
        moving?.cancel()
        isOpen = false
        moving = Task {
            try? await Task.sleep(for: .milliseconds(isStill ? 180 : 420))
            guard !Task.isCancelled else { return }
            call.holdsBubble = false
            isSeen = false
        }
    }

    /// Something new: the light shivers and the glass gives.
    private func stir() {
        guard !isStill, isSeen else { return }
        stirred = .now
        withAnimation(.spring(duration: 0.16, bounce: 0)) { swell = 1 }
        withAnimation(.spring(duration: 0.75, bounce: 0.55).delay(0.13)) { swell = 0 }
    }

    private func fold() { call.isExpanded = false }

    private func touch() {
        guard call.isOn else { return call.dismissEnd() }
        if case .permission = partner.request { return partner.openThread() }
        call.isExpanded.toggle()
    }
}

// MARK: - Its parts

/// Jot on a call. It rings as a telephone, listens as one, and when it has something to say or to do
/// it's itself again; and left alone, it turns into one and the other now and then.
private struct CallFace: View {
    let call: JotCall
    let look: CursorLook
    /// Out of its bubble.
    let isOut: Bool
    let size: CGFloat
    @State private var isPhone = false
    @Environment(\.accessibilityReduceMotion) private var isStill

    private struct Squash { var wide = 1.0, tall = 1.0, turn = 0.0 }

    private var mood: CursorMood {
        guard call.isOn else { return .calm }
        return call.phase == .connecting ? .moving : call.isJotTalking ? .happy : call.isWorking ? .thinking : call.isPersonTalking ? .asking : .calm
    }

    private var isRinging: Bool { call.phase == .connecting && isOut && !isStill }
    private enum Part { case bubble, ringing, listening, talking, working }
    private var part: Part { !isOut || !call.isOn ? .bubble : call.phase == .connecting ? .ringing : call.isJotTalking ? .talking : call.isWorking && !call.isPersonTalking ? .working : .listening }

    var body: some View {
        AgentFace(look, mood: mood, size: size, isPhone: isPhone)
            // Its voice swells it, a little to each side.
            .scaleEffect(isStill || !call.isJotTalking ? 1 : 1 + call.voice * 0.1)
            .rotationEffect(.degrees(isStill || !call.isJotTalking ? 0 : (call.voice - 0.4) * 7))
            .animation(.spring(duration: 0.2, bounce: 0.35), value: call.voice)
            // As it changes it gathers itself and lets go.
            .keyframeAnimator(initialValue: Squash(), trigger: isPhone) { face, squash in
                face.scaleEffect(x: isStill ? 1 : squash.wide, y: isStill ? 1 : squash.tall).rotationEffect(.degrees(isStill ? 0 : squash.turn))
            } keyframes: { _ in
                KeyframeTrack(\.wide) { CubicKeyframe(1.13, duration: 0.11); CubicKeyframe(0.93, duration: 0.17); SpringKeyframe(1, duration: 0.42, spring: .bouncy) }
                KeyframeTrack(\.tall) { CubicKeyframe(0.84, duration: 0.11); CubicKeyframe(1.12, duration: 0.17); SpringKeyframe(1, duration: 0.42, spring: .bouncy) }
                KeyframeTrack(\.turn) { CubicKeyframe(isPhone ? -13 : 11, duration: 0.14); SpringKeyframe(0, duration: 0.5, spring: .bouncy) }
            }
            .modifier(Ringing(isOn: isRinging))
            .task(id: part) { await live() }
    }

    private func live() async {
        switch part {
        case .bubble: isPhone = false
        case .ringing:
            try? await Task.sleep(for: .milliseconds(170))
            if !Task.isCancelled { isPhone = true }
        case .talking, .working:
            // A word is nothing to change for.
            try? await Task.sleep(for: .milliseconds(260))
            if !Task.isCancelled { isPhone = false }
        case .listening:
            try? await Task.sleep(for: .milliseconds(700))
            while !Task.isCancelled {
                isPhone = true
                try? await Task.sleep(for: .seconds(Double.random(in: 6...10)))
                guard !Task.isCancelled, !isStill else { return }
                isPhone = false
                try? await Task.sleep(for: .seconds(1.7))
            }
        }
    }
}

/// Two rings and a rest, as they've always been: it shakes on its hook and hops a little.
private struct Ringing: ViewModifier {
    let isOn: Bool
    @State private var since = Date.now

    func body(content: Content) -> some View {
        TimelineView(.animation(paused: !isOn)) { moment in
            let shake = isOn ? Self.shake(moment.date.timeIntervalSince(since) - 0.45) : 0
            content
                .rotationEffect(.degrees(shake * 15), anchor: UnitPoint(x: 0.45, y: 0.6))
                .offset(y: -abs(shake) * 1.6)
        }
        .onChange(of: isOn) { since = .now }
    }

    /// From -1 to 1: each ring grows and dies, so it never starts or stops dead.
    private static func shake(_ time: Double) -> Double {
        guard time > 0 else { return 0 }
        let beat = time.truncatingRemainder(dividingBy: 1.9)
        for start in [0, 0.55] where beat >= start && beat < start + 0.46 {
            let part = (beat - start) / 0.46
            return sin(part * .pi) * sin(part * .pi * 2 * 5)
        }
        return 0
    }
}

private struct CallClock: View {
    let call: JotCall
    let name: String

    var body: some View {
        switch call.phase {
        case .connecting, .ended, .none: Text(verbatim: name).lineLimit(1).transition(.opacity.animation(.easeOut(duration: 0.07)))
        case .live:
            TimelineView(.periodic(from: call.began ?? .now, by: 1)) { moment in
                let gone = max(Int(moment.date.timeIntervalSince(call.began ?? moment.date)), 0)
                (Text(verbatim: String(format: "%d:%02d", gone / 60, gone % 60)) + Text(verbatim: " · ") + Text("\(max((call.remaining + 59) / 60, 0)) min left today")).monospacedDigit()
            }
        }
    }
}

private struct HangUp: View {
    static let red = Color(red: 0.9, green: 0.27, blue: 0.29)
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "phone.down.fill").font(.system(size: size * 0.38)).foregroundStyle(.white)
                .frame(width: size, height: size).background(Self.red, in: .circle)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("Hang Up"))
    }
}

/// The drop's capsule, which open has the corners of a card and not of a pill.
private struct CallShape: Shape {
    var swell: CGFloat
    var animatableData: CGFloat { get { swell } set { swell = newValue } }
    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: 2 - swell * 2, dy: 2 - swell * 2)
        return RoundedRectangle(cornerRadius: min(rect.height / 2, 44), style: .continuous).path(in: rect)
    }
}

// MARK: - In the thread

/// The bubble with the name of whose thread it is, which gives its place to the drop while there's a
/// call with it.
struct CallBubble: ViewModifier {
    var id = AgentStage.jot
    @State private var call = JotCall.shared

    func body(content: Content) -> some View {
        content
            .opacity(call.holdsBubble && call.who == id ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { if $0.width > 40 { call.bubbles[id] = $0 } }
    }
}

/// The way to a call and the way out of it, in the same place at the top of each thread: the handset
/// turns face down and red while there's a call with it to end.
struct CallButton: View {
    var id = AgentStage.jot
    @State private var call = JotCall.shared
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var isStill

    private var isOn: Bool { call.isOn(with: id) }

    var body: some View {
        if call.isAvailable || isOn {
            Button { isOn ? call.hangUp() : call.start(with: id, in: appModel, context: modelContext) } label: {
                Image(systemName: isOn ? "phone.fill" : "phone")
                    .contentTransition(.symbolEffect(.replace.offUp))
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(isOn ? .white : call.remaining > 0 ? Theme.ink : Theme.graphite)
                    .rotationEffect(.degrees(isOn ? 135 : 0))
                    .frame(width: BarTitleCapsule.height, height: BarTitleCapsule.height)
                    .background { Circle().fill(HangUp.red).padding(1).scaleEffect(isOn ? 1 : 0.3).opacity(isOn ? 1 : 0) }
                    .contentShape(.circle)
                    .background { Color.clear.glassEffect(.regular.interactive(), in: .circle) }
            }
            .buttonStyle(.plain)
            .animation(isStill ? .easeInOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.36), value: isOn)
            .disabled(!isOn && call.remaining <= 0)
            .accessibilityLabel(isOn ? Text("Hang Up") : Text("Call \(appModel.partner(id).name)"))
            .transition(.opacity)
            #if DEBUG
            .task {
                guard ProcessInfo.processInfo.arguments.contains("-callDemo"), call.phase == .none, call.lines.isEmpty, id != AgentStage.jot || !ProcessInfo.processInfo.arguments.contains("agents") else { return }
                try? await Task.sleep(for: .seconds(1.5))
                call.start(with: id, in: appModel, context: modelContext)
            }
            #endif
        }
    }
}

/// A call in the thread: how long it was, and what was said, a tap away.
struct CallRow: View {
    let note: CallNote
    var name = "Jot"
    var look = CursorLook.jot
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Button { withAnimation(Theme.Motion.standard) { isOpen.toggle() } } label: {
                HStack(spacing: Theme.Space.s) {
                    // Jot, as it was on it.
                    AgentCursor(look, size: 20, hasShadow: false, phone: 1)
                    Text("A Call") + Text(verbatim: " · " + String(format: "%d:%02d", note.seconds / 60, note.seconds % 60))
                    ChatSymbol("chevron.down", size: 11, weight: .medium).rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            if isOpen {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    ForEach(note.lines) { line in
                        ((line.isPerson ? Text("You") : Text(verbatim: name)).fontWeight(.semibold) + Text(verbatim: "  " + line.text)).foregroundStyle(line.isPerson ? Theme.graphite : Theme.ink2)
                    }
                }
                .padding(.leading, 28)
                .textSelection(.enabled)
                .transition(.opacity)
            }
        }
        .font(.jfSecondary)
        .foregroundStyle(Theme.graphite)
        .frame(maxWidth: ChatInk.readingWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
    }
}
