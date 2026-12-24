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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var store = AgentsStore.shared
    @State private var isMaking = false
    @State private var deleting: UUID?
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

    private var list: some View {
        ScrollView {
            VStack(spacing: 2) {
                if Crew.shared.hasJot {
                    row(look: Crew.shared.jotLook, name: Crew.shared.jotName, line: jotLine, mood: appModel.assistant.mood, isOpen: appModel.openAgentID == nil, order: 0) { open(nil) }
                        .contextMenu { Button(role: .destructive) { deleting = AgentStage.jot } label: { Label("Delete", glyph: .trash) } }
                        .transition(.opacity)
                }
                ForEach(Array(store.agents.enumerated()), id: \.element.id) { place, agent in
                    let run = store.latest[agent.id]
                    row(look: agent.look, name: agent.name, line: line(agent, run), mood: agent.mood(run), isOpen: appModel.openAgentID == agent.id, isWaiting: run?.status == .waiting, order: place + 1) { open(agent.id) }
                        .contextMenu {
                            Button { Task { _ = try? await store.start(agent) } } label: { Label("Work Now", glyph: .play) }
                                .disabled(run?.status.isActive == true || agent.isNew)
                            Divider()
                            Button(role: .destructive) { deleting = agent.id } label: { Label("Delete", glyph: .trash) }
                        }
                }
            }
            .padding(.horizontal, Theme.Space.s)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.xxl)
            .animation(Theme.Motion.standard, value: store.agents.map(\.id))
            .animation(Theme.Motion.standard, value: Crew.shared.hasJot)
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
    var mark: Color { self == .pearl || self == .night ? Theme.graphite : body }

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
