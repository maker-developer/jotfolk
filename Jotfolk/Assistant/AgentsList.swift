import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// Who's there: Jot, unless they've deleted it, and the agents the person made, each with its cursor
// and what it's doing.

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
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var store = AgentsStore.shared
    @State private var isMaking = false
    @State private var deleting: UUID?
    @State private var failure: String?
    /// Words said with any of them, to go back to.
    @State private var words = ""
    private var sought: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }

    static var rowHeight: CGFloat { 64 }

    var body: some View {
        Group {
            if appModel.usesTabs {
                NavigationStack { list.safeAreaBar(edge: .top, spacing: 0) { search }.navigationTitle(Text("Agents")).navigationBarTitleDisplayMode(.inline) }
            } else {
                // Beside the app (iPad) a bar of its own would take the place of the screen's.
                list.safeAreaBar(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        Text("Agents").font(.headline).foregroundStyle(Theme.ink).frame(maxWidth: .infinity).padding(.top, Theme.Space.l).padding(.bottom, Theme.Space.s).accessibilityAddTraits(.isHeader)
                        search
                    }
                }
            }
        }
        .task { await store.refresh() }
        .onChange(of: appModel.isAssistantDrawerOpen) { _, isOpen in
            if isOpen { Task { await store.refresh() } } else { Task { try? await Task.sleep(for: .milliseconds(350)); words = "" } }
        }
        .sheet(isPresented: $isMaking) {
            AgentSheet(.new) { open($0) }
        }
        .modifier(DeletingAgent(id: $deleting) { failure = $0 })
        .alert("Agents", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(verbatim: failure ?? "") }
        #if DEBUG
        .onAppear { if ProcessInfo.processInfo.arguments.contains("-newAgent") { isMaking = true } }
        #endif
    }

    /// Over the list, which passes under its glass.
    private var search: some View {
        SidebarSearchField(text: $words, isGlass: true, isAway: !appModel.isAssistantDrawerOpen)
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.s)
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 2) {
                if !sought.isEmpty { SaidResults(words: sought, onOpen: open) } else { everyone }
            }
            .padding(.horizontal, Theme.Space.s)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.xxl)
            .animation(Theme.Motion.standard, value: store.agents.map(\.id))
            .animation(Theme.Motion.standard, value: Crew.shared.hasJot)
            .animation(Theme.Motion.quick, value: sought.isEmpty)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.immediately)
        .scrollEdgeEffectStyle(.soft, for: .all)
        // Under the keyboard too, whose corners are round.
        .background { Theme.paper.ignoresSafeArea() }
        .safeAreaBar(edge: .bottom, spacing: 0) { if sought.isEmpty { newButton.transition(.opacity) } }
        #if DEBUG
        .onAppear {
            // Screenshots: `-drawer -said <text>`.
            let arguments = ProcessInfo.processInfo.arguments
            if let at = arguments.firstIndex(of: "-said"), at + 1 < arguments.count { words = arguments[at + 1] }
        }
        #endif
    }

    @ViewBuilder
    private var everyone: some View {
                if Crew.shared.hasJot {
                    row(look: Crew.shared.jotLook, name: Crew.shared.jotName, line: jotLine, mood: appModel.assistant.mood, isOpen: appModel.openAgentID == nil, isWaiting: appModel.assistant.openRequest != nil,
                        isUnread: ThreadsRead.shared.isUnread(AgentStage.jot, appModel.assistant.lastWord), order: 0) { open(nil) }
                        .contextMenu { Button(role: .destructive) { deleting = AgentStage.jot } label: { Label("Delete", glyph: .trash) } }
                        .transition(.opacity)
                }
                ForEach(Array(store.agents.enumerated()), id: \.element.id) { place, agent in
                    let run = store.latest[agent.id]
                    row(look: agent.look, name: agent.name, line: line(agent, run), mood: agent.mood(run), isOpen: appModel.openAgentID == agent.id, isWaiting: run.map(store.asksPerson) ?? false, isUnread: store.isUnread(agent.id), order: place + 1) { open(agent.id) }
                        .contextMenu { Button(role: .destructive) { deleting = agent.id } label: { Label("Delete", glyph: .trash) } }
                }
    }

    private func row(look: CursorLook, name: String, line: String, mood: CursorMood, isOpen: Bool, isWaiting: Bool = false, isUnread: Bool = false, order: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                AgentFace(look, mood: mood, size: 42)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: name).font(.jfBody.weight(isUnread ? .semibold : .medium)).foregroundStyle(Theme.ink).lineLimit(typeSize.isAccessibilitySize ? 2 : 1).multilineTextAlignment(.leading)
                    // What they haven't read is in ink: nothing else marks it.
                    Text(verbatim: line).font(.jfSecondary).foregroundStyle(isUnread || isWaiting ? Theme.ink : Theme.graphite).lineLimit(typeSize.isAccessibilitySize ? 2 : 1).multilineTextAlignment(.leading).contentTransition(.opacity)
                        .animation(Theme.Motion.quick, value: line)
                }
                Spacer(minLength: 0)
                if isWaiting { Circle().fill(Theme.accent).frame(width: 8, height: 8).accessibilityLabel(Text("Waiting for your answer")) }
            }
            .padding(.horizontal, Theme.Space.m)
            .frame(minHeight: Self.rowHeight)
            .background { if isOpen { RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous).fill(Theme.ink.opacity(0.055)) } }
            .contentShape(.rect(cornerRadius: Theme.Radius.panel))
        }
        .buttonStyle(.pressableRow)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        // They come in after the drawer, one behind another, as far as it's open.
        .offset(x: reduceMotion ? 0 : -CGFloat(min(order, 8)) * 9 * (1 - progress))
    }

    private var newButton: some View {
        HStack {
            Button { isMaking = true } label: {
                Label("New Agent", glyph: .plus).labelStyle(.titleAndIcon).font(.jfBody.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, Theme.Space.xs)
            }
            .buttonStyle(.glassProminent).tint(Theme.accent).buttonBorderShape(.capsule).controlSize(.large)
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
        // As it happens, while it's followed from here.
        if let doing = store.doing[agent.id], store.isBusy(agent.id) { return doing }
        if agent.isNew && run == nil { return String(localized: "Tell it what to do") }
        if let run, !(run.status == .done && agent.schedule != nil) { return AgentText.status(run) }
        return AgentText.schedule(agent.schedule)
    }

    /// The thread it was said in, there.
    private func open(_ result: SaidResult) {
        open(result.agent == AgentStage.jot ? nil : result.agent)
        appModel.threadSpot = result.spot
    }

    private func open(_ id: UUID?) {
        appModel.openAgentID = id
        appModel.isAssistantDrawerOpen = false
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
    /// Its color as a line or a bar, or gray when it's one that wouldn't be seen on the page.
    var mark: Color { isFaint ? Theme.graphite : body }
    /// Its light on words it's working on: ink, when its own would leave them unread.
    var glow: (edge: Color, heart: Color) { isFaint ? (Theme.ink, Theme.ink) : (body, deep) }
    private var isFaint: Bool { self == .pearl || self == .night }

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

/// A swipe across the name goes to the agent beside, in the order of their list.
struct AgentSwipe: ViewModifier {
    @Environment(AppModel.self) private var appModel
    @State private var pull: CGFloat = 0

    private var everyone: [UUID?] { (Crew.shared.hasJot ? [nil] : []) + AgentsStore.shared.agents.map(\.id) }

    /// The one on a side of the thread that's open.
    private func beside(_ side: CGFloat) -> UUID?? {
        let everyone = everyone
        guard let at = everyone.firstIndex(of: appModel.openAgentID) else { return nil }
        let next = at + (side > 0 ? 1 : -1)
        return everyone.indices.contains(next) ? .some(everyone[next]) : nil
    }

    func body(content: Content) -> some View {
        content
            .offset(x: pull)
            .highPriorityGesture(DragGesture(minimumDistance: 12)
                .onChanged { value in
                    let side: CGFloat = value.translation.width < 0 ? 1 : -1
                    // Told before it changes, for the thread that goes to know where to.
                    if appModel.threadSide != side { appModel.threadSide = side }
                    // With nobody there it gives a little, and that's all.
                    pull = value.translation.width * (beside(side) == nil ? 0.12 : 0.35)
                }
                .onEnded { value in
                    let side: CGFloat = value.translation.width < 0 ? 1 : -1
                    withAnimation(Theme.Motion.lively) { pull = 0 }
                    if abs(value.predictedEndTranslation.width) > 70, let next = beside(side) { appModel.openAgentID = next }
                    Task {
                        try? await Task.sleep(for: .milliseconds(500))
                        appModel.threadSide = 0
                    }
                })
    }
}

extension AnyTransition {
    /// From one thread to another: beside each other when they went with a swipe on the name.
    static func thread(from side: CGFloat) -> AnyTransition {
        guard side != 0 else { return .opacity }
        return .asymmetric(insertion: .move(edge: side > 0 ? .trailing : .leading), removal: .move(edge: side > 0 ? .leading : .trailing)).combined(with: .opacity).jfMotion()
    }
}
