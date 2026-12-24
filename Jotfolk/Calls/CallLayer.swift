import SwiftData
import SwiftUI
import JotfolkCore
import JotfolkDesign

/// A call, seen: the bubble with the name of who's called, at the top of its thread, opens into the drop
/// of ink and light that says over the app what it's doing, and Jot or the agent turns into a telephone in it. The light moves
/// with whoever is talking. Elsewhere in the app the same drop goes down to the drop's own place, and
/// touched it opens, with everything a call needs. Thrown to a side of the screen it stands there, narrow
/// and upright, out of the way; thrown to the middle it's back. There's only one, and it's never a screen.
struct CallLayer: View {
    @State private var call = JotCall.shared
    /// The bubble has opened into the drop.
    @State private var isOpen = false
    /// What's seen, which outlives the call while it goes away.
    @State private var isSeen = false
    @State private var stirred = Date.distantPast
    @State private var swell: CGFloat = 0
    @State private var moving: Task<Void, Never>?
    /// In the person's hand.
    @State private var hold: Hold?
    @GestureState private var isTouched = false
    @State private var landings = 0
    @Environment(AppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var isStill

    /// What the drop is now. It's always the same one: its face and its way out travel from one to the next.
    private enum Form { case bubble, small, big, side }
    private var form: Form {
        guard isOpen else { return .bubble }
        guard call.isOn else { return .small }
        return call.side != nil ? .side : call.isExpanded ? .big : .small
    }

    /// Held by a finger: where it is, by what part of the drop, and where the drop's middle was.
    private struct Hold { var finger: CGPoint, grip: CGPoint, origin: CGPoint, side: JotCall.Side?, lean = 0.0 }

    private var isMine: Bool { call.window == nil || call.window === appModel }
    private var isWanted: Bool { isMine && call.phase != .none }
    /// In its thread it's its name's bubble; anywhere else, the drop over the bars.
    private var bubble: CGRect? { call.side == nil && appModel.stage.showsThread(of: call.who) && !isCovered ? call.bubble : nil }
    /// A web page is over it all, the way to hang up included.
    private var isCovered: Bool {
        #if os(iOS)
        JotBrowser.shared.size == .whole
        #else
        false
        #endif
    }
    private var partner: Partner { appModel.partner(call.who) }
    private var change: Animation { isStill ? .easeInOut(duration: 0.2) : .spring(duration: 0.56, bounce: 0.22) }

    var body: some View {
        GeometryReader { proxy in
            let screen = CGSize(width: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing, height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom)
            if isSeen {
                let size = size(in: screen)
                ZStack {
                    if form == .big {
                        // Touched anywhere else, it goes back to being small.
                        Color.clear.contentShape(.rect).onTapGesture { fold() }.accessibilityHidden(true)
                    }
                    drop(size)
                        .highPriorityGesture(carry(in: screen, proxy.safeAreaInsets))
                        .scaleEffect(hold == nil || isStill ? 1 : 1.03)
                        .position(middle(of: size, in: screen, proxy.safeAreaInsets))
                }
                .frame(width: screen.width, height: screen.height)
                .offset(x: -proxy.safeAreaInsets.leading, y: -proxy.safeAreaInsets.top)
                // It comes in as the bubble it takes the place of, so nothing blinks.
                .transition(.asymmetric(insertion: .identity, removal: .opacity.animation(.easeOut(duration: 0.12))))
            }
        }
        .animation(change, value: form)
        .animation(change, value: call.side)
        .animation(change, value: bubble == nil)
        .onChange(of: isWanted, initial: true) { _, isWanted in isWanted ? open() : close() }
        .onChange(of: call.phase) { stir() }
        .onChange(of: call.isJotTalking) { _, isTalking in if isTalking { stir() } }
        // The system took the finger away: it lands where it was.
        .onChange(of: isTouched) { _, isTouched in if !isTouched, hold != nil { withAnimation(change) { hold = nil } } }
        .sensoryFeedback(.impact(weight: .light), trigger: call.phase)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: landings)
    }

    // MARK: Where and how big

    private static let upright = CGSize(width: 64, height: 148)

    private func size(in screen: CGSize) -> CGSize {
        let room = bubble == nil ? screen.width : call.room.map { $0 - 12 } ?? screen.width
        switch form {
        case .bubble: return bubble?.size ?? CGSize(width: call.side == nil ? 64 : 56, height: 56)
        case .side: return Self.upright
        case .big: return CGSize(width: min(room - 24, 384), height: 316)
        case .small:
            // At the top it goes between the bar's buttons.
            let tall: CGFloat = call.isOn ? 0 : 12
            return bubble == nil ? CGSize(width: min(screen.width - 32, 340), height: 64 + tall) : CGSize(width: min(room - 144, 300), height: 60 + tall)
        }
    }

    private func middle(of size: CGSize, in screen: CGSize, _ edges: EdgeInsets) -> CGPoint {
        guard let hold else { return place(of: size, in: screen, edges) }
        // Whatever it turns into, the finger has it by the same part.
        return CGPoint(x: hold.finger.x - hold.grip.x * size.width, y: hold.finger.y - hold.grip.y * size.height)
    }

    private func place(of size: CGSize, in screen: CGSize, _ edges: EdgeInsets) -> CGPoint {
        if let bubble {
            let x = min(max(bubble.midX, size.width / 2 + 12), screen.width - size.width / 2 - 12)
            // Big, it hangs under the bar: the way out stays where it is, in sight.
            return CGPoint(x: x, y: form == .big ? bubble.maxY + 10 + size.height / 2 : isOpen ? bubble.minY - 2 + size.height / 2 : bubble.midY)
        }
        if let side = call.side {
            let span = span(in: screen, edges), half = Self.upright.width / 2 + 8
            return CGPoint(x: side == .left ? edges.leading + half : screen.width - edges.trailing - half, y: span.lowerBound + (span.upperBound - span.lowerBound) * call.sideHeight)
        }
        return CGPoint(x: screen.width / 2, y: screen.height - edges.bottom - foot - size.height / 2)
    }

    private var foot: CGFloat {
        #if os(iOS)
        JotBrowser.shared.size == .whole ? 66 : appModel.hasTabBar ? 62 : 10 + (appModel.stage.feet.values.max() ?? 0)
        #else
        10
        #endif
    }

    /// From where to where it can stand at a side: under the bar, and over the field and the drop.
    private func span(in screen: CGSize, _ edges: EdgeInsets) -> ClosedRange<CGFloat> {
        let top = edges.top + 56 + Self.upright.height / 2
        return top...max(top, screen.height - edges.bottom - foot - 78 - Self.upright.height / 2)
    }

    // MARK: In the hand

    /// It follows the finger and turns into what it would be there. Let go, it lands where it was thrown.
    private func carry(in screen: CGSize, _ edges: EdgeInsets) -> some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($isTouched) { _, isTouched, _ in isTouched = true }
            .onChanged { touch in
                guard isOpen, call.isOn else { return hold = nil }
                var now = hold ?? {
                    let size = size(in: screen), at = place(of: size, in: screen, edges)
                    return Hold(finger: touch.startLocation, grip: CGPoint(x: (touch.startLocation.x - at.x) / size.width, y: (touch.startLocation.y - at.y) / size.height), origin: at, side: call.side)
                }()
                now.finger = touch.location
                now.lean = isStill ? 0 : min(max(touch.velocity.width / 70, -20), 20)
                let side = side(at: now.origin.x + touch.translation.width, moved: touch.translation.width, in: screen.width)
                guard side == call.side else {
                    landings += 1
                    return withAnimation(change) {
                        call.side = side
                        hold = now
                    }
                }
                withAnimation(.interactiveSpring(duration: 0.14)) { hold = now }
            }
            .onEnded { touch in
                guard let held = hold else { return }
                let thrown = touch.predictedEndTranslation, side = landing(of: held, thrown.width, touch.translation.width, in: screen.width), span = span(in: screen, edges)
                withAnimation(isStill ? change : .spring(duration: 0.6, bounce: 0.3)) {
                    if side != nil { call.sideHeight = (min(max(held.origin.y + thrown.height, span.lowerBound), span.upperBound) - span.lowerBound) / max(span.upperBound - span.lowerBound, 1) }
                    call.side = side
                    hold = nil
                }
                guard side != held.side else { return }
                landings += 1
                Task {
                    try? await Task.sleep(for: .milliseconds(190))
                    stir()
                }
            }
    }

    /// The side its middle has been taken to. It takes less to stay in one than to get there.
    private func side(at middle: CGFloat, moved: CGFloat, in width: CGFloat) -> JotCall.Side? {
        let edge = call.side == nil ? min(width * 0.24, 100) : min(width * 0.33, 132)
        if middle < edge, call.side != nil || moved < -40 { return .left }
        if middle > width - edge, call.side != nil || moved > 40 { return .right }
        return nil
    }

    private func landing(of held: Hold, _ thrown: CGFloat, _ moved: CGFloat, in width: CGFloat) -> JotCall.Side? {
        guard let from = held.side else {
            let end = held.origin.x + thrown
            return thrown < -60 && end < width * 0.27 ? .left : thrown > 60 && end > width * 0.73 ? .right : nil
        }
        // From a side, a throw takes it to the middle however hard it is; the other side, only by hand.
        let edge = min(width * 0.33, 132), at = held.origin.x + moved, end = held.origin.x + thrown
        if from == .left { return end < edge ? .left : at > width - edge ? .right : nil }
        return end > width - edge ? .right : at < edge ? .left : nil
    }

    // MARK: The drop

    private func drop(_ size: CGSize) -> some View {
        let shape = CallShape(swell: swell), isJot = call.who == AgentStage.jot
        return ZStack {
            switch form {
            case .bubble:
                if bubble != nil {
                    Text(verbatim: partner.name).font(.jfSecondary.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, isJot ? 50 : 47).padding(.trailing, Theme.Space.l)
                        .transition(.opacity.animation(.easeOut(duration: 0.14)))
                }
            case .small: small.transition(Self.words)
            case .big: big(size).transition(Self.words)
            case .side: CallCount(call: call).position(x: size.width / 2, y: 77).transition(Self.words)
            }
            CallFace(call: call, look: partner.look, isOut: isOpen, size: face(isJot))
                .overlay(alignment: .bottomTrailing) {
                    // At a side there's no other way to know.
                    if form == .side, call.isMuted {
                        Image(systemName: "mic.slash.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.black).frame(width: 18, height: 18).background(.white, in: .circle).transition(.scale.combined(with: .opacity))
                    }
                }
                // It leans with the way it's carried. Only it: glass can't be turned, it grows into a frame around the ink.
                .rotationEffect(.degrees(hold?.lean ?? 0))
                .position(facePlace(in: size, isJot))
            if hasWayOut {
                HangUp(size: form == .big ? 56 : form == .side ? 40 : 38) { call.hangUp() }
                    .position(wayOut(in: size))
                    .transition(.asymmetric(insertion: .scale(scale: 0.3).combined(with: .opacity), removal: .opacity.animation(.easeOut(duration: 0.08))))
            }
        }
        .frame(width: size.width, height: size.height)
        .background {
            CallLight(call: call, level: form == .big ? 0.25 : form == .side ? 0.17 : isOpen ? 0.2 : 0.62, color: partner.look.color, stirred: stirred)
                .clipShape(shape)
                .opacity(isOpen ? 1 : 0)
        }
        .clipShape(shape)
        .contentShape(shape)
        .onTapGesture { touch() }
        .glassEffect(.clear, in: shape)
        .shadow(color: .black.opacity(isOpen ? 0.16 : 0), radius: 16, y: 7)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("A Call"))
        .accessibilityAction(named: call.side == nil ? Text("To One Side") : Text("Back to the Middle")) { call.side == nil ? putAside() : bringBack() }
    }

    /// One goes before the other comes: they're never read on top of each other.
    private static let words = AnyTransition.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.14)), removal: .opacity.animation(.easeOut(duration: 0.08)))

    private func face(_ isJot: Bool) -> CGFloat {
        switch form {
        case .bubble: isJot || bubble == nil ? 26 : 24
        case .small: 42
        case .big: 100
        case .side: 40
        }
    }

    private func facePlace(in size: CGSize, _ isJot: Bool) -> CGPoint {
        switch form {
        case .bubble: CGPoint(x: bubble == nil ? size.width / 2 : Theme.Space.l + face(isJot) / 2, y: size.height / 2)
        case .small: CGPoint(x: 34, y: size.height / 2)
        case .big: CGPoint(x: size.width / 2, y: 73)
        case .side: CGPoint(x: size.width / 2, y: 37)
        }
    }

    /// In the thread it's in the bar, where the call began; at a side it always has its own.
    private var hasWayOut: Bool { call.isOn && isOpen && bubble == nil }

    private func wayOut(in size: CGSize) -> CGPoint {
        switch form {
        case .big: CGPoint(x: size.width / 2, y: size.height - 82)
        case .side: CGPoint(x: size.width / 2, y: size.height - 32)
        default: CGPoint(x: size.width - 34, y: size.height / 2 + 2)
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            line
            // Over, there's only why.
            if call.isOn { CallClock(call: call, name: partner.name).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.62)).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
        .padding(.leading, 65)
        .padding(.trailing, hasWayOut ? 62 : 15)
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
        .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.08)), removal: .opacity.animation(.easeOut(duration: 0.07))))
        .animation(.default, value: isWords)
    }

    private var doing: String? { partner.doing }

    private func big(_ size: CGSize) -> some View {
        ZStack {
            VStack(spacing: 6) {
                ForEach(call.lines.suffix(2)) { line in
                    Text(verbatim: line.text)
                        .font(line.isPerson ? .footnote : .subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(line.isPerson ? 0.6 : 1))
                        .lineLimit(line.isPerson ? 1 : 2)
                        .truncationMode(.head)
                        .transition(isStill ? AnyTransition.opacity : .asymmetric(insertion: AnyTransition(.blurReplace), removal: AnyTransition.opacity.animation(.easeOut(duration: 0.1))))
                }
                if call.lines.isEmpty { Text("I'm listening").font(.subheadline.weight(.semibold)).foregroundStyle(.white) }
            }
            .multilineTextAlignment(.center)
            .frame(width: size.width - 52, height: 80)
            .position(x: size.width / 2, y: 167)
            .animation(Theme.Motion.standard, value: call.lines.count)
            CallControls(call: call, hasWayOut: hasWayOut, onWrite: write, onAside: putAside).position(x: size.width / 2, y: size.height - 72)
            CallClock(call: call, name: partner.name).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.55)).position(x: size.width / 2, y: size.height - 19)
        }
    }

    // MARK: Its life

    private func open() {
        moving?.cancel()
        isSeen = true
        call.isDropOut = true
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
        hold = nil
        isOpen = false
        moving = Task {
            try? await Task.sleep(for: .milliseconds(isStill ? 180 : 420))
            guard !Task.isCancelled else { return }
            call.isDropOut = false
            isSeen = false
            call.side = nil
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

    private func putAside() {
        landings += 1
        call.side = .right
    }

    private func bringBack() {
        landings += 1
        call.side = nil
    }

    /// What's better written than said, in its thread: a name, an address.
    private func write() {
        let isThere = appModel.stage.showsThread(of: call.who)
        call.isExpanded = false
        partner.openThread()
        Task {
            if !isThere { try? await Task.sleep(for: .milliseconds(300)) }
            appModel.composerFocusRequest += 1
        }
    }

    private func touch() {
        guard call.isOn else { return call.dismissEnd() }
        if case .permission = partner.request { return partner.openThread() }
        if call.side != nil { return bringBack() }
        call.isExpanded.toggle()
    }
}

// MARK: - Its parts

/// The ink and its light, which move with the voices: on its own, so nothing else is made again with them.
private struct CallLight: View {
    let call: JotCall
    let level: CGFloat
    let color: CursorColor
    let stirred: Date

    var body: some View {
        let loud = CGFloat(max(call.voice, call.isPersonTalking ? call.person : call.person * 0.5))
        InkHorizon(level: level, spread: 0.34 + 0.66 * loud, color: color, stirred: stirred, base: call.isOn ? 0.22 + 0.78 * loud : 0.1, runs: call.isOn, voice: loud)
            .animation(.spring(duration: 0.26, bounce: 0.1), value: loud)
    }
}

/// What can be done on a call, each on its own glass. They come in one after another, from the middle out.
private struct CallControls: View {
    let call: JotCall
    /// The way out goes between them.
    let hasWayOut: Bool
    let onWrite: () -> Void
    let onAside: () -> Void
    @State private var isIn = false
    @State private var writes = 0
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        HStack(spacing: 0) {
            control(call.isMuted ? "mic.slash.fill" : "mic.fill", isOn: call.isMuted, "Mute", said: call.isMuted ? "Unmute" : "Mute", 1) { call.toggleMute() }
            control(call.isOnSpeaker ? "speaker.wave.2.fill" : "speaker.fill", isOn: call.isOnSpeaker, "Speaker", said: "Speaker", 0) { call.toggleSpeaker() }
            if hasWayOut { Color.clear.frame(width: 76, height: 1) }
            control("keyboard", isOn: false, "Write", said: "Write", 0, onWrite)
            control("sidebar.right", isOn: false, "To One Side", said: "To One Side", 1, onAside)
        }
        .onAppear { isIn = true }
    }

    private func control(_ symbol: String, isOn: Bool, _ name: LocalizedStringKey, said: LocalizedStringKey, _ order: Int, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(isOn ? .black : .white)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 50, height: 50)
                    .background { Circle().fill(.white).scaleEffect(isOn ? 1 : 0.4).opacity(isOn ? 1 : 0) }
                    .background { Color.clear.glassEffect(.clear.tint(.white.opacity(0.14)).interactive(), in: .circle) }
                Text(name).font(.caption2.weight(.medium)).foregroundStyle(.white.opacity(0.6)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(width: hasWayOut ? 66 : 78)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .animation(isStill ? nil : .spring(duration: 0.4, bounce: 0.35), value: isOn)
        .scaleEffect(isIn || isStill ? 1 : 0.5)
        .opacity(isIn ? 1 : 0)
        .animation(isStill ? .easeOut(duration: 0.2) : .spring(duration: 0.46, bounce: 0.34).delay(0.1 + Double(order) * 0.06), value: isIn)
        .accessibilityLabel(Text(said))
    }
}

/// How long it's been, and nothing else.
private struct CallCount: View {
    let call: JotCall

    var body: some View {
        TimelineView(.periodic(from: call.began ?? .now, by: 1)) { moment in
            let gone = max(Int(moment.date.timeIntervalSince(call.began ?? moment.date)), 0)
            Text(verbatim: String(format: "%d:%02d", gone / 60, gone % 60))
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.25), value: gone)
        }
        .font(.footnote.weight(.semibold).monospacedDigit())
        .foregroundStyle(.white)
        .fixedSize()
    }
}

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

/// Red glass, with the handset laid on it.
private struct HangUp: View {
    static let red = Color(red: 0.93, green: 0.23, blue: 0.25)
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Handset(isDown: true, size: size)
                .frame(width: size, height: size)
                .background { Color.clear.glassEffect(.regular.tint(Self.red).interactive(), in: .circle) }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Hang Up"))
    }
}

/// The handset, upright to call and laid down to hang up: it turns from one to the other, and laid down
/// it's the same to each side.
private struct Handset: View {
    let isDown: Bool
    /// The button's.
    let size: CGFloat
    var ink = Theme.ink

    var body: some View {
        ZStack {
            Image(systemName: "phone").font(.system(size: 18, weight: .medium)).foregroundStyle(ink).rotationEffect(.degrees(isDown ? 135 : 0)).opacity(isDown ? 0 : 1)
            Image(systemName: "phone.down.fill").resizable().scaledToFit().frame(width: size * 0.5).foregroundStyle(.white).rotationEffect(.degrees(isDown ? 0 : -135)).opacity(isDown ? 1 : 0)
        }
    }
}

/// The drop's capsule, which open has the corners of a card and not of a pill.
private struct CallShape: Shape {
    var swell: CGFloat
    var animatableData: CGFloat { get { swell } set { swell = newValue } }
    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: 2 - swell * 2, dy: 2 - swell * 2)
        return RoundedRectangle(cornerRadius: min(rect.height / 2, rect.width / 2, 44), style: .continuous).path(in: rect)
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
            // With the drop at a side the name is back, and goes again when it returns.
            .animation(.easeOut(duration: 0.2), value: call.side == nil)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { if $0.width > 40 { call.bubbles[id] = $0 } }
    }
}

/// The way to a call and the way out of it, in the same place at the top of each thread: the handset
/// lies down and its glass turns red while there's a call with it to end. A drop thrown to a side takes
/// the way out with it, so there's never one here and another there; back at the top, it's back.
struct CallButton: View {
    var id = AgentStage.jot
    @State private var call = JotCall.shared
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var isStill

    private var isOn: Bool { call.isOn(with: id) }
    /// Gone with the drop, which stands at a side of this same window.
    private var isTaken: Bool { isOn && call.side != nil && (call.window == nil || call.window === appModel) }

    var body: some View {
        if call.isAvailable || isOn {
            // Its place stays, so the name beside it doesn't move.
            ZStack {
                if !isTaken { button.transition(isStill ? .opacity : .scale(scale: 0.4).combined(with: .opacity)) }
            }
            .frame(width: BarTitleCapsule.height, height: BarTitleCapsule.height)
            .animation(isStill ? .easeInOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.2), value: isTaken)
            .transition(.opacity)
        }
    }

    private var button: some View {
            Button { isOn ? call.hangUp() : call.start(with: id, in: appModel, context: modelContext) } label: {
                Handset(isDown: isOn, size: BarTitleCapsule.height, ink: call.remaining > 0 ? Theme.ink : Theme.graphite)
                    .frame(width: BarTitleCapsule.height, height: BarTitleCapsule.height)
                    .contentShape(.circle)
                    .background { Color.clear.glassEffect(isOn ? .regular.tint(HangUp.red).interactive() : .regular.interactive(), in: .circle) }
            }
            .buttonStyle(.plain)
            .animation(isStill ? .easeInOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.36), value: isOn)
            .disabled(!isOn && call.remaining <= 0)
            .accessibilityLabel(isOn ? Text("Hang Up") : Text("Call \(appModel.partner(id).name)"))
            #if DEBUG
            .task {
                guard ProcessInfo.processInfo.arguments.contains("-callDemo"), call.phase == .none, call.lines.isEmpty, id != AgentStage.jot || !ProcessInfo.processInfo.arguments.contains("agents") else { return }
                try? await Task.sleep(for: .seconds(1.5))
                call.start(with: id, in: appModel, context: modelContext)
            }
            #endif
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
