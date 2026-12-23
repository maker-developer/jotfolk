import SwiftData
import SwiftUI
import JotfolkCore
import JotfolkDesign

/// The call over the app: Jot, big, who moves with its voice, and what's being said; or its face alone
/// at the edge, with the ring of the time that's left, while it works or the person looks at something.
struct CallLayer: View {
    @State private var call = JotCall.shared
    /// Where the small face was left.
    @State private var isLeft = false
    @State private var down: CGFloat = 0
    @State private var drag = CGSize.zero
    @Environment(AppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isMine: Bool { call.window == nil || call.window === appModel }

    var body: some View {
        ZStack {
            if isMine, call.phase != .none {
                if call.isSmall { small } else {
                    CallScreen(call: call).transition(AnyTransition.opacity.combined(with: .scale(scale: 1.03)).jfMotion())
                }
            }
        }
        .animation(Theme.Motion.lively, value: call.isSmall)
    }

    private static let side: CGFloat = 62

    private var small: some View {
        GeometryReader { proxy in
            let foot = proxy.size.height * 0.42
            Button { withAnimation(Theme.Motion.lively) { call.isSmall = false } } label: {
                ZStack {
                    Circle().stroke(Theme.line, lineWidth: 3)
                    TimelineView(.periodic(from: .now, by: 1)) { moment in
                        Circle().trim(from: 0, to: call.left(at: moment.date)).stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                    }
                    CallFace(call: call, size: 38)
                }
                .padding(5)
                .frame(width: Self.side, height: Self.side)
                .glassEffect(.regular.interactive(), in: .circle)
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Back to the Call"))
            .contextMenu {
                Button { call.toggleMute() } label: { Label(call.isMuted ? "Unmute" : "Mute", systemImage: call.isMuted ? "mic" : "mic.slash") }
                Button(role: .destructive) { call.hangUp() } label: { Label("Hang Up", systemImage: "phone.down") }
            }
            .position(x: (isLeft ? 14 + Self.side / 2 : proxy.size.width - 14 - Self.side / 2) + drag.width,
                      y: min(max(foot + down, Self.side), proxy.size.height - 150) + drag.height)
            .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { drag = $0.translation }.onEnded { end in
                withAnimation(Theme.Motion.lively) {
                    isLeft = (isLeft ? 14 : proxy.size.width - 14) + end.predictedEndTranslation.width < proxy.size.width / 2
                    down += end.translation.height
                    drag = .zero
                }
            })
        }
        .transition(AnyTransition.opacity.combined(with: .scale(scale: 0.6)).jfMotion())
    }
}

/// Jot's face on a call: it opens its eyes while one talks, looks up while it works, and grows with its voice.
private struct CallFace: View {
    let call: JotCall
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var mood: CursorMood {
        switch call.phase {
        case .connecting: .moving
        case .ended: .calm
        case .none: .calm
        case .live: call.isJotTalking ? .happy : call.isPersonTalking ? .asking : call.isWorking ? .thinking : .calm
        }
    }

    var body: some View {
        AgentFace(.jot, mood: mood, size: size)
            .scaleEffect(reduceMotion ? 1 : 1 + (call.isJotTalking ? call.voice * 0.14 : 0))
            .rotationEffect(.degrees(reduceMotion || !call.isJotTalking ? 0 : (call.voice - 0.4) * 5))
            .animation(.spring(duration: 0.22, bounce: 0.3), value: call.voice)
    }
}

private struct CallScreen: View {
    let call: JotCall

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if call.isOn {
                    round("chevron.down", label: "Make It Small") { withAnimation(Theme.Motion.lively) { call.isSmall = true } }
                }
                Spacer()
            }
            .frame(height: 48)
            .padding(.horizontal, Theme.Space.l)
            .padding(.top, Theme.Space.s)
            Spacer(minLength: 0)
            ZStack {
                // Whoever talks, seen: Jot's voice in its own blue, the person's in the grey of the page.
                ring(call.isJotTalking ? call.voice : 0, Theme.accent.opacity(0.16), 210)
                ring(call.isJotTalking ? 0 : call.person, Theme.graphite.opacity(0.13), 210)
                CallFace(call: call, size: 148)
            }
            .frame(height: 320)
            VStack(spacing: 5) {
                Text(verbatim: "Jot").font(.jfHeading2).foregroundStyle(Theme.ink)
                status.font(.jfSecondary).foregroundStyle(Theme.graphite).monospacedDigit().contentTransition(.numericText())
            }
            words
            Spacer(minLength: 0)
            controls.padding(.bottom, Theme.Space.xl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.page.ignoresSafeArea())
        .contentShape(.rect)
        .onTapGesture { call.dismissEnd() }
    }

    private func ring(_ level: Double, _ color: Color, _ size: CGFloat) -> some View {
        Circle().fill(color).frame(width: size, height: size).scaleEffect(0.82 + level * 0.55).opacity(level > 0.04 ? 1 : 0)
            .animation(.spring(duration: 0.3, bounce: 0.2), value: level)
    }

    @ViewBuilder
    private var status: some View {
        switch call.phase {
        case .connecting: Text("Calling…")
        case .ended(let why): Text(verbatim: why).multilineTextAlignment(.center).padding(.horizontal, Theme.Space.xxl)
        case .live, .none:
            TimelineView(.periodic(from: call.began ?? .now, by: 1)) { moment in
                let gone = Int(moment.date.timeIntervalSince(call.began ?? moment.date))
                Text(verbatim: String(format: "%d:%02d", max(gone, 0) / 60, max(gone, 0) % 60)) + Text(verbatim: " · ") + Text("\(max((call.remaining + 59) / 60, 0)) min left today")
            }
        }
    }

    /// The last thing each one said, as it's said.
    private var words: some View {
        VStack(spacing: Theme.Space.m) {
            ForEach(call.lines.suffix(2)) { line in
                Text(verbatim: line.text)
                    .font(line.isPerson ? .jfBody : .title3.weight(.medium))
                    .foregroundStyle(line.isPerson ? Theme.graphite : Theme.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(5)
                    .truncationMode(.head)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: 520, minHeight: 150, alignment: .top)
        .padding(.horizontal, Theme.Space.xl)
        .padding(.top, Theme.Space.xl)
        .animation(Theme.Motion.standard, value: call.lines.count)
        .opacity(call.isOn ? 1 : 0)
    }

    private var controls: some View {
        HStack(spacing: 34) {
            round(call.isMuted ? "mic.slash.fill" : "mic.fill", size: 62, isOn: call.isMuted, label: call.isMuted ? "Unmute" : "Mute") { call.toggleMute() }
            Button { call.hangUp() } label: {
                Image(systemName: "phone.down.fill").font(.system(size: 28)).foregroundStyle(.white).frame(width: 74, height: 74).background(Color(red: 0.86, green: 0.25, blue: 0.27), in: .circle)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text("Hang Up"))
            round(call.isOnSpeaker ? "speaker.wave.2.fill" : "speaker.fill", size: 62, isOn: call.isOnSpeaker, label: "Speaker") { call.toggleSpeaker() }
        }
        .opacity(call.isOn ? 1 : 0)
        .disabled(!call.isOn)
    }

    private func round(_ symbol: String, size: CGFloat = 44, isOn: Bool = false, label: LocalizedStringKey, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.36, weight: .medium)).foregroundStyle(isOn ? Theme.page : Theme.ink)
                .frame(width: size, height: size).background(isOn ? Theme.ink : Theme.paper, in: .circle)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(label))
    }
}

/// The way to a call, at the top of Jot's thread; only while there are calls to be had.
struct CallButton: View {
    @State private var call = JotCall.shared
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        if call.isAvailable {
            Button { call.start(in: appModel, context: modelContext) } label: { Label("Call Jot", systemImage: "phone") }
                .disabled(call.isOn || call.remaining <= 0)
                #if DEBUG
                .task { if ProcessInfo.processInfo.arguments.contains("-callDemo"), call.phase == .none { call.start(in: appModel, context: modelContext) } }
                #endif
                .transition(.opacity)
        }
    }
}

/// A call in the thread: how long it was, and what was said, a tap away.
struct CallRow: View {
    let note: CallNote
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Button { withAnimation(Theme.Motion.standard) { isOpen.toggle() } } label: {
                HStack(spacing: Theme.Space.s) {
                    Image(systemName: "phone").font(.system(size: 13, weight: .medium))
                    Text("A Call") + Text(verbatim: " · " + String(format: "%d:%02d", note.seconds / 60, note.seconds % 60))
                    ChatSymbol("chevron.down", size: 11, weight: .medium).rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            if isOpen {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    ForEach(note.lines) { line in
                        (Text(line.isPerson ? "You" : "Jot").fontWeight(.semibold) + Text(verbatim: "  " + line.text)).foregroundStyle(line.isPerson ? Theme.graphite : Theme.ink2)
                    }
                }
                .padding(.leading, 21)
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
