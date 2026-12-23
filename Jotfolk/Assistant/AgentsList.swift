import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// Who's there: Jot, always, and the agents the person made, each with its cursor and what it's
// doing. And how a new one is made: a name, a shape and a color.

extension Agent {
    /// The task a new agent starts with until the person tells it what it's for (the server
    /// knows the same words: NEW_AGENT_TASK in supabase/functions/agents/prompt.ts).
    static let newTask = "(New agent: no task yet.)"

    var isNew: Bool { instructions.trimmingCharacters(in: .whitespacesAndNewlines) == Self.newTask }

    /// How it's seen: as the person dressed it, or as it was born.
    var look: CursorLook { CursorLook(mark: icon) ?? .of(id) }

    func mood(_ run: AgentRun?) -> CursorMood {
        switch run?.status {
        case .queued, .running: .writing
        case .waiting: .asking
        case .failed: .sorry
        case .done, .stopped, nil: .calm
        }
    }
}

extension AssistantModel {
    /// How Jot is now, wherever its face is.
    var mood: CursorMood {
        if openRequest != nil { return .asking }
        switch activity {
        case .thinking: return .thinking
        case .reading: return .reading
        case .creating, .writing: return .writing
        case nil: return .calm
        }
    }
}

// MARK: - The drawer

struct AssistantDrawer: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.drawerProgress) private var progress
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var store = AgentsStore.shared
    @State private var isMaking = false
    @State private var deleting: Agent?
    @State private var failure: String?

    static var rowHeight: CGFloat { 64 }

    var body: some View {
        Group {
            if appModel.usesTabs {
                NavigationStack { list.navigationTitle(Text("Agents")).navigationBarTitleDisplayMode(.inline) }
            } else {
                // Beside the app (iPad) a bar of its own would take the place of the screen's.
                list.safeAreaBar(edge: .top, spacing: 0) {
                    Text("Agents").font(.headline).foregroundStyle(Theme.ink).frame(maxWidth: .infinity).padding(.top, Theme.Space.l).padding(.bottom, Theme.Space.s).accessibilityAddTraits(.isHeader)
                }
            }
        }
        .task { await store.refresh() }
        .onChange(of: appModel.isAssistantDrawerOpen) { _, isOpen in if isOpen { Task { await store.refresh() } } }
        .sheet(isPresented: $isMaking) {
            AgentLookSheet { open($0) }
        }
        .alert("Delete this agent?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) {
                guard let agent = deleting else { return }
                if appModel.openAgentID == agent.id { appModel.openAgentID = nil }
                Task { do { try await store.delete(agent) } catch { failure = AgentsStore.message(error) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("What you've said to each other goes too. What it wrote stays in your pages.") }
        .alert("Agents", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(verbatim: failure ?? "") }
        #if DEBUG
        .onAppear { if ProcessInfo.processInfo.arguments.contains("-newAgent") { isMaking = true } }
        #endif
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 2) {
                row(look: .jot, name: "Jot", line: jotLine, mood: appModel.assistant.mood, isOpen: appModel.openAgentID == nil, order: 0) { open(nil) }
                ForEach(Array(store.agents.enumerated()), id: \.element.id) { place, agent in
                    let run = store.latest[agent.id]
                    row(look: agent.look, name: agent.name, line: line(agent, run), mood: agent.mood(run), isOpen: appModel.openAgentID == agent.id, isWaiting: run?.status == .waiting, order: place + 1) { open(agent.id) }
                        .contextMenu {
                            Button { Task { _ = try? await store.start(agent) } } label: { Label("Work Now", glyph: .play) }
                                .disabled(run?.status.isActive == true || agent.isNew)
                            Divider()
                            Button(role: .destructive) { deleting = agent } label: { Label("Delete", glyph: .trash) }
                        }
                }
            }
            .padding(.horizontal, Theme.Space.s)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.xxl)
            .animation(Theme.Motion.standard, value: store.agents.map(\.id))
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.paper)
        .safeAreaBar(edge: .bottom, spacing: 0) { newButton }
    }

    private func row(look: CursorLook, name: String, line: String, mood: CursorMood, isOpen: Bool, isWaiting: Bool = false, order: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                AgentFace(look, mood: mood, size: 42)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: name).font(.jfBody.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(verbatim: line).font(.jfSecondary).foregroundStyle(Theme.graphite).lineLimit(1).contentTransition(.opacity)
                }
                Spacer(minLength: 0)
                if isWaiting { Circle().fill(Theme.accent).frame(width: 8, height: 8).accessibilityLabel(Text("Waiting for your answer")) }
            }
            .padding(.horizontal, Theme.Space.m)
            .frame(minHeight: Self.rowHeight)
            .background { if isOpen { RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.ink.opacity(0.055)) } }
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.pressableRow)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        // They come in after the drawer, one behind another, as far as it's open.
        .offset(x: reduceMotion ? 0 : -CGFloat(min(order, 8)) * 9 * (1 - progress))
    }

    private var newButton: some View {
        HStack {
            Button { isMaking = true } label: {
                Label("New Agent", glyph: .plus).labelStyle(.titleAndIcon).font(.jfBody.weight(.semibold)).foregroundStyle(Theme.ink).padding(.horizontal, Theme.Space.xs)
            }
            .buttonStyle(.glass).buttonBorderShape(.capsule).controlSize(.large)
            Spacer(minLength: 0)
            #if os(iOS)
            Button {
                appModel.isAssistantDrawerOpen = false
                JotBrowser.shared.window = appModel
                JotBrowser.shared.open()
            } label: {
                Label("Browser", glyph: .globe).labelStyle(.iconOnly).foregroundStyle(Theme.ink)
            }
            .buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)
            #endif
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.s)
    }

    private var jotLine: String {
        let assistant = appModel.assistant
        if assistant.openRequest != nil { return String(localized: "Waiting for your answer") }
        if assistant.isThinking { return assistant.messages.last?.steps.last { !$0.isDone }?.title ?? String(localized: "Thinking") }
        let last = assistant.messages.last { $0.role == .jot && !$0.text.isEmpty }.map { OneLine.of(BackgroundAnswer.plainText(of: $0.text)) }
        return last ?? String(localized: "With you all over the app")
    }

    private func line(_ agent: Agent, _ run: AgentRun?) -> String {
        if agent.isNew && run == nil { return String(localized: "Tell it what to do") }
        if let run, !(run.status == .done && agent.schedule != nil) { return AgentText.status(run) }
        return AgentText.schedule(agent.schedule)
    }

    private func open(_ id: UUID?) {
        appModel.openAgentID = id
        appModel.isAssistantDrawerOpen = false
    }
}

// MARK: - What it's like

/// A name, a shape, a color and a voice: of a new one, or of one there is. It's there from the first
/// moment: it comes to the finger, looks at what's being chosen and changes under the hand.
struct AgentLookSheet: View {
    private let agent: Agent?
    private let made: (UUID) -> Void
    @State private var name = ""
    @State private var look: CursorLook
    @State private var voice: CallVoice
    @State private var samples = VoiceSamples.shared
    @State private var motion = CursorMotion()
    @State private var pad = CGSize.zero
    @State private var finger: CGPoint?
    /// Where it looks: at the part of the sheet in use.
    @State private var gaze = CGPoint(x: 0, y: 0.7)
    @State private var mood = CursorMood.calm
    @State private var isMaking = false
    @State private var failure: String?
    @FocusState private var isNaming: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let size: CGFloat = 124

    init(made: @escaping (UUID) -> Void) {
        self.made = made
        agent = nil
        // One nobody has yet, when there is.
        let taken = Set(AgentsStore.shared.agents.map(\.look.color)), free = CursorColor.forAgents.filter { !taken.contains($0) }
        _look = State(initialValue: CursorLook(.drop, free.first ?? .violet))
        // A voice nobody has either.
        let heard = Set(AgentsStore.shared.agents.map { $0.voice ?? .of($0.id, inSpanish: CallVoice.isSpanish) } + [.jot(inSpanish: CallVoice.isSpanish)])
        let all = CallVoice.offered(inSpanish: CallVoice.isSpanish).filter { ($0.accent != .english) == CallVoice.isSpanish }
        _voice = State(initialValue: all.first { !heard.contains($0) } ?? .of(UUID(), inSpanish: CallVoice.isSpanish))
    }

    /// To change one there is.
    init(changing agent: Agent) {
        self.agent = agent
        made = { _ in }
        _name = State(initialValue: agent.name)
        _look = State(initialValue: agent.look)
        _voice = State(initialValue: agent.voice ?? .of(agent.id, inSpanish: CallVoice.isSpanish))
    }

    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isReady: Bool { !cleanName.isEmpty && !isMaking }

    var body: some View {
        VStack(spacing: 20) {
            stage
            TextField("Name", text: $name)
                .font(.system(.title2, weight: .semibold))
                .multilineTextAlignment(.center)
                .submitLabel(.done)
                .focused($isNaming)
                .onSubmit { if isReady, agent == nil { make() } }
                .onChange(of: name) { if name.count > 40 { name = String(name.prefix(40)) } }
                .padding(.horizontal, Theme.Space.l)
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(CursorShape.allCases) { shape in
                        let isOn = shape == look.shape
                        Button { pick(CursorLook(shape, look.color)) } label: {
                            AgentCursor(CursorLook(shape, look.color), size: 44, hasShadow: false)
                                .saturation(isOn ? 1 : 0.55).opacity(isOn ? 1 : 0.6)
                                .scaleEffect(isOn ? 1.08 : 0.9)
                                .frame(width: 62, height: 62)
                                .background { if isOn { RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.ink.opacity(0.06)) } }
                                .contentShape(.rect)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(Text(shape.title))
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .padding(.horizontal, Theme.Space.l)
            }
            .scrollIndicators(.hidden)
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(CursorColor.forAgents) { color in
                        let isOn = color == look.color
                        Button { pick(CursorLook(look.shape, color)) } label: {
                            Circle().fill(RadialGradient(colors: [color.light, color.body], center: .center, startRadius: 0, endRadius: 20))
                                .overlay { Circle().strokeBorder(Theme.ink.opacity(color == .pearl ? 0.14 : 0), lineWidth: 1) }
                                .frame(width: 34, height: 34)
                                .padding(5)
                                .overlay { if isOn { Circle().strokeBorder(color == .pearl ? Theme.graphite : color.body, lineWidth: 2.5) } }
                                .contentShape(.circle)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(Text(color.title))
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .padding(.horizontal, Theme.Space.l)
            }
            .scrollIndicators(.hidden)
            VoicePicker(voice: $voice, color: look.color)
            Button(action: make) {
                Text(agent == nil ? "Create" : "Save").font(.body.weight(.semibold)).foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Theme.accent.opacity(isReady ? 1 : 0.35), in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.pressable)
            .disabled(!isReady)
            .padding(.horizontal, Theme.Space.l)
        }
        .padding(.top, Theme.Space.xl)
        .padding(.bottom, Theme.Space.l)
        .animation(Theme.Motion.lively, value: look)
        .jfFeedback(.jfSelect, trigger: look)
        .presentationDetents([.height(612)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.page)
        .onChange(of: isNaming) { gaze = isNaming ? CGPoint(x: 0, y: 0.95) : .zero }
        // It's the one talking, while a voice is heard.
        .onChange(of: samples.playing) { _, playing in
            gaze = playing == nil ? CGPoint(x: 0, y: 0.7) : .zero
            mood = playing == nil ? .calm : .happy
        }
        .alert("Agents", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(verbatim: failure ?? "") }
    }

    /// Where it lives while it's being made. It goes to the finger as it will go to its work.
    private var stage: some View {
        let tip = look.shape.tip
        let home = CGPoint(x: pad.width / 2 - Self.size * (0.5 - tip.x / 100), y: pad.height / 2 - Self.size * (0.5 - tip.y / 100))
        return TimelineView(.animation) { context in
            let pose = motion.step(to: context.date)
            ZStack(alignment: .topLeading) {
                Color.clear
                if pad != .zero {
                    AgentFace(look, mood: mood, size: Self.size, gaze: pose.gaze ?? gaze)
                        .id(look.shape)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                        .scaleEffect(samples.playing == nil || reduceMotion ? 1 : 1 + samples.level * 0.09)
                        .animation(.spring(duration: 0.2, bounce: 0.35), value: samples.level)
                        .posed(reduceMotion ? CursorMotion.Pose(point: home) : pose, size: Self.size, tip: tip)
                }
            }
        }
        .frame(height: 190)
        .contentShape(.rect)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { pad = $0 }
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { finger = $0.location }
            .onEnded { _ in finger = nil })
        .onChange(of: finger, initial: true) { aim(home) }
        .onChange(of: pad) { aim(home) }
        .onChange(of: look.shape) { aim(home) }
        .accessibilityHidden(true)
    }

    private func aim(_ home: CGPoint) {
        let goal = finger ?? home
        motion.aim = { goal }
    }

    private func pick(_ new: CursorLook) {
        guard new != look else { return }
        // It looks at what was touched, and likes it.
        gaze = CGPoint(x: 0, y: new.shape == look.shape ? 0.95 : 0.8)
        withAnimation(Theme.Motion.lively) { look = new }
        mood = .happy
        Task {
            try? await Task.sleep(for: .milliseconds(620))
            if look == new { mood = .calm }
        }
    }

    private func make() {
        guard isReady else { return }
        isMaking = true
        isNaming = false
        Task {
            do {
                let store = AgentsStore.shared
                if let agent {
                    // As it is now: it may have changed its own task since this opened.
                    var changed = store.agents.first { $0.id == agent.id } ?? agent
                    changed.name = cleanName
                    changed.icon = look.mark
                    if changed.name != agent.name || look != agent.look {
                        try await store.save(changed, isNew: false)
                        // On stage it's seen as it is now.
                        if !store.isBusy(agent.id) { store.stage?.forget(agent.id) }
                    }
                    if voice != agent.voice { try await store.setVoice(voice, of: agent.id) }
                    dismiss()
                    return
                }
                let new = try await store.make(name: cleanName, look: look, voice: voice)
                Sounds.play(.create)
                mood = .happy
                try? await Task.sleep(for: .milliseconds(320))
                dismiss()
                made(new.id)
            } catch {
                mood = .sorry
                failure = AgentsStore.message(error)
                isMaking = false
            }
        }
    }
}

extension CursorShape {
    var title: LocalizedStringResource {
        switch self {
        case .arrow: "Arrow"
        case .drop: "Drop"
        case .bubble: "Bubble"
        case .gem: "Gem"
        case .leaf: "Leaf"
        case .pencil: "Pencil"
        case .spark: "Spark"
        }
    }
}

extension CursorColor {
    var title: LocalizedStringResource {
        switch self {
        case .tangerine: "Tangerine"
        case .blue: "Blue"
        case .violet: "Violet"
        case .pink: "Pink"
        case .green: "Green"
        case .lime: "Lime"
        case .red: "Red"
        case .aqua: "Aqua"
        case .night: "Night"
        case .pearl: "Pearl"
        }
    }
}
