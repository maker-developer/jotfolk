import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The agents, where the conversations are: a section on top of the drawer's list, each agent
// opening to its task, its runs and what each run did, step by step, as it works.

/// The drawer's Agents section: each agent with how its last run went, and New Agent. An agent
/// opens over everything, zooming out of its row into its whole conversation, and shrinks back
/// into the row when it closes.
struct AgentsSection: View {
    @State private var store = AgentsStore.shared
    @Environment(AppModel.self) private var appModel
    @State private var opened: OpenedAgent?
    @Namespace private var zoom

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !store.agents.isEmpty {
            Text("Agents")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .padding(.horizontal, Theme.Space.m)
                .padding(.top, Theme.Space.l)
                .padding(.bottom, Theme.Space.xs)
            }
            ForEach(store.agents) { agent in
                Button { open(agent.id) } label: {
                    AgentRow(agent: agent, run: store.latest[agent.id])
                }
                .buttonStyle(.pressableRow)
                .matchedTransitionSource(id: agent.id, in: zoom) { source in
                    source.clipShape(.rect(cornerRadius: 14, style: .continuous)).background(Theme.paper)
                }
            }

        }
        .fullScreenCover(item: $opened) { open in
            NavigationStack {
                AgentDetailView(id: open.id, isCover: true)
            }
            .navigationTransition(.zoom(sourceID: open.id, in: zoom))
        }
        .task {
            await store.refresh()
        }
    }
}

extension AgentsSection {
    /// On the phone the agent's chat takes the Assistant tab's place, under the same tab bar
    /// and drawer; elsewhere it opens over everything, zooming from its row.
    func open(_ id: UUID) {
        if appModel.usesTabs {
            appModel.openAgentID = id
            appModel.isAssistantDrawerOpen = false
        } else {
            opened = OpenedAgent(id: id)
        }
    }
}

struct OpenedAgent: Identifiable, Hashable {
    let id: UUID
}

enum AgentRoute: Hashable {
    case agent(UUID)
    case run(agent: UUID, run: UUID)
}

/// An agent's icon in a quiet round well.
/// An agent's icon on a patch of its watercolor; with no agent, a quiet round well.
struct AgentMark: View {
    let icon: String?
    var glyph: Glyph = .sparkle
    var size: CGFloat = 34
    var paint: InkPaint?
    var variant = 0

    var body: some View {
        Group {
            if icon == nil {
                GlyphIcon(glyph, size: size * 0.5)
            } else {
                AgentIcon(icon: icon, size: size * 0.48)
            }
        }
        .foregroundStyle(paint?.deep ?? Theme.ink)
        .frame(width: size, height: size)
        .background {
            if let paint {
                InkPatch(paint: paint, variant: variant, pooled: false)
            } else {
                Circle().fill(Theme.ink.opacity(0.06))
            }
        }
    }
}

private struct AgentRow: View {
    let agent: Agent
    let run: AgentRun?

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            AgentMark(icon: agent.icon ?? "", paint: agent.paint, variant: agent.variant)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: agent.name)
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text(verbatim: line)
                    .font(.jfSecondary)
                    .foregroundStyle(run?.status == .waiting || run?.status == .failed ? Theme.ink2 : Theme.graphite)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if run?.status.isActive == true {
                InkThinkingCube(size: 14)
                    .foregroundStyle(Theme.ink2)
            } else if run?.status == .waiting {
                Circle().fill(Theme.accent).frame(width: 8, height: 8)
            }
        }
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, Theme.Space.xs)
        .frame(minHeight: AssistantDrawer.rowHeight)
        .contentShape(.rect(cornerRadius: 14))
    }

    private var line: String {
        if !agent.enabled { return String(localized: "Paused") }
        if let run, !(run.status == .done && agent.schedule != nil) { return AgentText.status(run) }
        return AgentText.schedule(agent.schedule)
    }
}

// MARK: - Paint

extension Agent {
    /// The agent's own watercolor, the same each time: its portrait, its avatar beside each
    /// reply and its row in the drawer.
    var paint: InkPaint {
        let sum = withUnsafeBytes(of: id.uuid) { $0.reduce(0) { $0 + Int($1) } }
        return [InkPaint.peach, .sky, .sage, .honey][sum % 4]
    }

    var variant: Int {
        withUnsafeBytes(of: id.uuid) { Int($0[3]) } % 3
    }
}

/// The agent's portrait: its icon drawn in deep paint on a patch of its watercolor, in a halo
/// of the ring's colors. It blooms in when it first shows. While the agent works the halo glows
/// and turns, the patch breathes, and three drops of paint circle it like thoughts in motion; when
/// a run finishes it gives one lift and a ripple of paint. Reduce Motion: at rest.
struct AgentPortrait: View {
    let agent: Agent
    var size: CGFloat = 76
    var isWorking = false
    /// Changes when a run finishes while watched: the portrait celebrates once.
    var finishes = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bloom: CGFloat = 0
    @State private var hops = 0
    @State private var ripple: CGFloat = 1

    private static let drops: [InkPaint] = [.sky, .peach, .sage]

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || !isWorking)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let moving = isWorking && !reduceMotion
            let breath = moving ? sin(t * 2.2) * 0.035 : 0
            ZStack {
                Circle()
                    .fill(AngularGradient(colors: AssistantRing.paintColors, center: .center))
                    .frame(width: size * 1.25, height: size * 1.25)
                    .blur(radius: size * 0.28)
                    .opacity(isWorking ? 0.6 : 0.22)
                    .scaleEffect(moving ? 1 + sin(t * 1.3) * 0.06 : 1)
                    .rotationEffect(.degrees(moving ? t * 40 : 0))
                // The ripple when a run finishes.
                InkBlob(variant: agent.variant)
                    .stroke(agent.paint.rim, lineWidth: 2)
                    .frame(width: size, height: size)
                    .scaleEffect(ripple)
                    .opacity(Double(max(0, 1.6 - ripple)) * 0.9)
                InkPatch(paint: agent.paint, variant: agent.variant)
                    .frame(width: size, height: size)
                    .rotationEffect(.degrees(moving ? sin(t * 0.9) * 6 : 0))
                    .scaleEffect(1 + breath)
                AgentIcon(icon: agent.icon, size: size * 0.44)
                    .foregroundStyle(agent.paint.deep)
                    .symbolEffect(.bounce, value: hops)
                    .offset(y: moving ? sin(t * 2.2 + 1) * 1.2 : 0)
                if isWorking {
                    ForEach(0..<3, id: \.self) { index in
                        let angle = (reduceMotion ? 0 : t * 1.4) + Double(index) * 2 * .pi / 3
                        let radius = size * (0.66 + 0.04 * sin(t * 2 + Double(index)))
                        InkPatch(paint: Self.drops[index], variant: index, pooled: false)
                            .frame(width: size * 0.15, height: size * 0.15)
                            .offset(x: cos(angle) * radius, y: sin(angle) * radius * 0.92)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            }
        }
        .frame(width: size * 1.6, height: size * 1.6)
        .scaleEffect(0.35 + 0.65 * bloom)
        .opacity(Double(min(1, bloom * 1.6)))
        .animation(Theme.Motion.gentle, value: isWorking)
        .onAppear {
            if reduceMotion { bloom = 1 } else { withAnimation(Theme.Motion.lively.delay(0.12)) { bloom = 1 } }
        }
        .onChange(of: finishes) {
            guard !reduceMotion else { return }
            hops += 1
            ripple = 1
            withAnimation(.easeOut(duration: 1.1)) { ripple = 1.7 }
        }
        .onTapGesture { hops += 1 }
        .accessibilityHidden(true)
    }
}

/// An agent's icon as chosen: a Glyphfolk icon, a Glyph, an emoji, or the sparkle.
struct AgentIcon: View {
    let icon: String?
    var size: CGFloat

    var body: some View {
        if let icon, GlyphCatalog.icon(named: icon) != nil || Glyph(named: icon) != nil || icon.unicodeScalars.contains(where: \.properties.isEmojiPresentation) {
            PageIconView(icon, size: size)
        } else if let icon, let named = Glyph.allCases.first(where: { "\($0)" == icon }) {
            GlyphIcon(named, size: size)
        } else {
            GlyphIcon(.sparkle, size: size)
        }
    }
}

// MARK: - Agent

/// An agent is a conversation: its portrait and task on top, then each run as a turn (what the
/// person said, or the hour it woke, and the agent's reply), and a field at the bottom to talk to
/// it. While it works its steps unfold on their own, one by one, as they happen, so it can be
/// watched without a touch; when it finishes, its reply writes itself in and what it made blooms.
struct AgentDetailView: View {
    let id: UUID
    /// Opened over everything from the drawer: it has its own close button.
    var isCover = false
    /// In the Assistant tab, in Jot's place: ☰ opens the drawer, like the chat's.
    var showsMenu = false
    @State private var store = AgentsStore.shared
    @State private var runs: [AgentRun] = []
    @State private var steps: [UUID: [AgentStep]] = [:]
    /// Finished runs opened by hand, and live runs closed by hand.
    @State private var open: Set<UUID> = []
    @State private var collapsed: Set<UUID> = []
    /// The last step each run had when first seen: later ones arrive with their animation.
    @State private var baseline: [UUID: Int] = [:]
    /// Runs that finished while watched: their reply writes itself in.
    @State private var justFinished: Set<UUID> = []
    @State private var finishes = 0
    @State private var draft = ""
    @State private var isEditing = false
    @State private var confirmDelete = false
    @State private var undoing: AgentRun?
    @State private var failure: String?
    @State private var isBusy = false
    @State private var isLoaded = false
    @State private var isPickingPage = false
    @State private var dictation = Dictation()
    /// The answers given so far in a quiz the agent set.
    @State private var quizAnswers: [StudyAnswer] = []
    @FocusState private var isFocused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    private var agent: Agent? { store.agents.first { $0.id == id } }
    private var latest: AgentRun? { runs.last }
    private var isWorking: Bool { latest?.status.isActive == true }
    private var isWaiting: Bool { latest?.status == .waiting }

    var body: some View {
        Group {
            if let agent {
                thread(agent)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.paper)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        #endif
        .toolbar { toolbar }
        .sheet(isPresented: $isEditing) {
            if let agent { AgentEditor(agent: agent) }
        }
        .alert("Delete this agent?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                guard let agent else { return }
                perform {
                    try await store.delete(agent)
                    if showsMenu { appModel.openAgentID = nil } else { dismiss() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its runs go too. What it wrote stays in your pages.")
        }
        .alert("Undo this run?", isPresented: Binding(get: { undoing != nil }, set: { if !$0 { undoing = nil } })) {
            Button("Undo", role: .destructive) {
                guard let run = undoing else { return }
                perform {
                    try await store.undo(run.id)
                    await loadSteps(run.id, fresh: true)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The pages it made go to the trash, and what it changed goes back as it was.")
        }
        .alert("Agents", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: failure ?? "")
        }
        .sensoryFeedback(.jfSuccess, trigger: finishes)
        .sensoryFeedback(.jfSelect, trigger: latest.flatMap { steps[$0.id]?.count } ?? 0) { old, new in
            isWorking && new > old && old > 0
        }
        .task { await follow() }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if isCover {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: { Label("Close", glyph: .chevronDown) }
            }
        }
        if showsMenu {
            ToolbarItem(placement: .topBarLeading) {
                Button { appModel.isAssistantDrawerOpen.toggle() } label: {
                    Label("Conversations", glyph: .menu)
                }
                .accessibilityLabel(Text("Conversations"))
            }
        }
        if let agent {
            // Its icon and name on glass, like a chat's name, level with the buttons beside it.
            ToolbarItem(placement: .principal) {
                Button { isEditing = true } label: {
                    HStack(spacing: 7) {
                        AgentIcon(icon: agent.icon, size: 17)
                            .foregroundStyle(Theme.ink)
                        Text(verbatim: agent.name)
                            .font(.jfSecondary.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                            .frame(maxWidth: 200)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .modifier(BarTitleCapsule())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(Text("Edit"))
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { send(agent, text: "") } label: { Label("Run Now", glyph: .play) }
                        .disabled(isWorking || isWaiting || isBusy)
                    Button { isEditing = true } label: { Label("Edit", glyph: .pencil) }
                    Button {
                        var changed = agent
                        changed.enabled.toggle()
                        perform { _ = try await store.save(changed, isNew: false) }
                    } label: {
                        Label(agent.enabled ? "Pause" : "Resume", glyph: agent.enabled ? .clock : .play)
                    }
                    Divider()
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", glyph: .trash) }
                } label: {
                    Label("More", glyph: .moreHorizontal)
                }
            }
        }
    }

    private func isOpen(_ run: AgentRun) -> Bool {
        run.status.isActive ? !collapsed.contains(run.id) : open.contains(run.id)
    }

    private func thread(_ agent: Agent) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    AgentIntro(agent: agent, run: latest, finishes: finishes, onEdit: { isEditing = true })
                        .padding(.bottom, Theme.Space.s)
                    ForEach(runs) { run in
                        AgentTurn(
                            agent: agent,
                            run: run,
                            steps: steps[run.id],
                            freshAfter: baseline[run.id] ?? Int.max,
                            isOpen: isOpen(run),
                            isFresh: justFinished.contains(run.id),
                            onToggle: { toggle(run) },
                            onUndo: { undoing = run }
                        )
                        .id(run.id)
                        .transition(AnyTransition.opacity.combined(with: .offset(y: 16)).combined(with: .scale(scale: 0.98, anchor: .bottom)).jfMotion())
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: ChatInk.readingWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Theme.Space.l)
                .padding(.vertical, Theme.Space.l)
                .animation(Theme.Motion.standard, value: runs.map(\.id))
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: runs.last?.id) { old, _ in
                // The first load lands at the newest turn; later turns glide in.
                if old == nil {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(60))
                        proxy.scrollTo("end", anchor: .bottom)
                    }
                } else {
                    withAnimation(Theme.Motion.standard) { proxy.scrollTo("end", anchor: .bottom) }
                }
            }
            // While it works, the view follows each new step down, like a camera on the work.
            .onChange(of: latest.flatMap { steps[$0.id]?.count }) {
                guard let latest, isOpen(latest) || latest.status.isOver else { return }
                withAnimation(Theme.Motion.gentle) { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: latest?.status) {
                withAnimation(Theme.Motion.gentle) { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if let request = pendingRequest {
                // Options or a quiz the agent set, as the chat shows them: they bring their own
                // way to answer, so they take the field's place.
                RequestPanel(request: request, quizAnswers: quizAnswers, onQuizAnswer: { quizAnswers.append($0) }) { reply in
                    answer(request, with: reply)
                }
                .padding(.horizontal, Theme.Space.l)
                .padding(.bottom, Theme.Space.s)
                .transition(AnyTransition.opacity.combined(with: .offset(y: 16)).jfMotion())
            } else {
                composer(agent)
            }
        }
        .animation(Theme.Motion.standard, value: pendingRequest)
        // The words soften under the bars, the system's own way, as in a chat: no band.
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectStyle(.soft, for: .bottom)
    }

    // MARK: Composer

    /// The field, the same as the chat's: one capsule of Liquid Glass floating over the
    /// conversation (+, the words, the ink circle), the words softening as they pass under it.
    /// Writing opens it into a card; the circle is the microphone at rest, the arrow once there
    /// are words, and stop while the agent works.
    private func composer(_ agent: Agent) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            addMenu
                .padding(.leading, Self.inset)
                .padding(.bottom, Self.inset)
            TextField(dictation.state == .listening ? String(localized: "Listening…") : placeholder(agent), text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.jfBody)
                .lineLimit(isComposing ? 1...6 : 1...1)
                .focused($isFocused)
                .onSubmit { send(agent, text: draft) }
                .padding(.horizontal, Theme.Space.xs)
                .padding(.vertical, isComposing ? 15 : 0)
                .frame(minHeight: Self.restHeight)
            primary(agent)
                .padding(.trailing, Self.inset)
                .padding(.bottom, Self.inset)
        }
        .glassEffect(.regular.tint(Theme.page.opacity(0.35)).interactive(),
                     in: .rect(cornerRadius: Self.restHeight / 2, style: .continuous))
        .padding(.horizontal, 20)
        .padding(.top, Theme.Space.s)
        .padding(.bottom, Theme.Space.s)
        .frame(maxWidth: ChatInk.readingWidth + 40)
        .frame(maxWidth: .infinity)
        .animation(Theme.Motion.standard, value: isComposing)
        .sheet(isPresented: $isPickingPage) {
            JotPagePicker(current: nil) { id in mention(id) }
        }
    }

    private static let inset: CGFloat = 6
    private static let restHeight: CGFloat = 40 + 6 * 2

    private var hasDraft: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var isComposing: Bool { isFocused || !draft.isEmpty }

    private func placeholder(_ agent: Agent) -> String {
        if isWorking { return String(localized: "\(agent.name) is working…") }
        return isWaiting ? String(localized: "Answer \(agent.name)…") : String(localized: "Message \(agent.name)…")
    }

    /// + : a page for the agent to look at, named in the message with its id.
    private var addMenu: some View {
        Menu {
            Button { isPickingPage = true } label: { Label("Choose a Page", glyph: .fileText) }
        } label: {
            ChatSymbol("plus", size: 22.5, weight: .regular)
                .foregroundStyle(Theme.ink2)
                .frame(width: 40, height: 40)
                .contentShape(.circle)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("Add"))
    }

    private func mention(_ id: UUID) {
        guard let page = PageRepository(context: modelContext).page(with: id) else { return }
        let named = "“\(page.displayTitle)” (page \(id.uuidString.lowercased()))"
        draft = draft.isEmpty ? named + " " : draft.trimmingCharacters(in: .whitespaces) + " " + named + " "
        isFocused = true
    }

    private enum Primary: Equatable { case dictate, listening, send, stop }

    private var primaryKind: Primary {
        if isWorking { return .stop }
        if dictation.state == .listening || dictation.state == .starting { return .listening }
        return hasDraft ? .send : .dictate
    }

    /// The chat's ink circle: the microphone on paper at rest, the arrow once there are words,
    /// the voice's bars while listening, and stop while the agent works.
    private func primary(_ agent: Agent) -> some View {
        let kind = primaryKind
        return Button {
            switch kind {
            case .stop:
                if let latest { perform { try await store.stop(latest.id); await refresh() } }
            case .listening:
                dictation.stop()
            case .send:
                dictation.stop()
                send(agent, text: draft)
            case .dictate:
                let base = draft
                Task { await dictation.start(after: base) { draft = $0 } }
            }
        } label: {
            ZStack {
                switch kind {
                case .stop:
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Theme.onAccent)
                        .frame(width: 12, height: 12)
                        .transition(AnyTransition.scale(scale: 0.5).combined(with: .opacity).jfMotion())
                case .send:
                    GlyphIcon(.arrowUp, size: 22, weight: GlyphStroke.control + 0.6)
                        .foregroundStyle(Theme.onAccent)
                        .transition(AnyTransition.scale(scale: 0.5).combined(with: .opacity).jfMotion())
                case .listening:
                    VoiceBars(level: dictation.level)
                        .foregroundStyle(Theme.onAccent)
                        .transition(AnyTransition.scale(scale: 0.5).combined(with: .opacity).jfMotion())
                case .dictate:
                    GlyphIcon(.mic, size: 24, weight: GlyphStroke.control)
                        .foregroundStyle(Theme.ink)
                        .transition(AnyTransition.scale(scale: 0.5).combined(with: .opacity).jfMotion())
                }
            }
            .frame(width: 40, height: 40)
            .background(kind == .dictate ? Theme.paper : Theme.accent, in: .circle)
            .contentShape(.circle)
            .animation(Theme.Motion.pop, value: kind)
        }
        .buttonStyle(.pressable)
        .disabled(isBusy && kind != .listening)
        .sensoryFeedback(.jfSend, trigger: runs.count) { old, new in new > old && old > 0 }
        .accessibilityLabel(kind == .stop ? Text("Stop") : kind == .send ? Text("Send") : kind == .listening ? Text("Stop Dictation") : Text("Dictate"))
    }

    /// What the waiting run asks, when it's options to pick or a quiz to take.
    private var pendingRequest: AssistantRequest? {
        guard isWaiting, let latest, let step = steps[latest.id]?.last(where: { $0.kind == .question }) else { return nil }
        return AgentAsk.request(step)
    }

    /// Sends the pick, the words written instead, or the quiz's results, as the answer.
    private func answer(_ request: AssistantRequest, with reply: AssistantModel.RequestReply) {
        guard let latest else { return }
        let words: String
        switch (request, reply) {
        case (_, .answer(.selected(let picked))): words = picked.joined(separator: "; ")
        case (_, .answer(.typed(let text))), (_, .typed(let text)): words = text
        case (_, .answer(.values(let values))): words = values.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "; ")
        case (.quiz(let quiz), .quizFinished(let result)): words = AgentAsk.results(result, of: quiz)
        default: words = String(localized: "(Skipped)")
        }
        quizAnswers = []
        perform {
            try await store.answer(latest.id, words)
            await refresh()
        }
    }

    private func send(_ agent: Agent, text: String) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = ""
        isFocused = false
        if isWaiting, let latest {
            guard !words.isEmpty else { return }
            perform {
                try await store.answer(latest.id, words)
                await refresh()
            }
        } else {
            perform {
                _ = try await store.start(agent, request: words)
                await refresh()
            }
        }
    }

    // MARK: Loading

    private func toggle(_ run: AgentRun) {
        withAnimation(Theme.Motion.standard) {
            if run.status.isActive {
                if collapsed.contains(run.id) { collapsed.remove(run.id) } else { collapsed.insert(run.id) }
            } else {
                if open.contains(run.id) { open.remove(run.id) } else { open.insert(run.id) }
            }
        }
        if steps[run.id] == nil { Task { await loadSteps(run.id) } }
    }

    private func refresh() async {
        guard let agent, let found = try? await store.runs(of: agent) else { return }
        let before = Dictionary(runs.map { ($0.id, $0.status) }, uniquingKeysWith: { a, _ in a })
        let fresh = Array(found.reversed())
        // A run that was working a moment ago and is over now: its reply writes itself in.
        let ended = fresh.filter { run in run.status.isOver && before[run.id].map { $0.isActive || $0 == .waiting } == true }
        withAnimation(Theme.Motion.standard) { runs = fresh }
        for run in runs.suffix(3) where steps[run.id] == nil || run.status.isActive || run.status == .waiting || ended.contains(where: { $0.id == run.id }) {
            await loadSteps(run.id)
        }
        // A run started while watched animates every step from its first.
        for run in fresh where before[run.id] == nil && isLoaded { baseline[run.id] = 0 }
        if !ended.isEmpty {
            justFinished.formUnion(ended.map(\.id))
            finishes += 1
        }
        isLoaded = true
    }

    private func loadSteps(_ run: UUID, fresh: Bool = false) async {
        let have = fresh ? [] : (steps[run] ?? [])
        guard let more = try? await store.steps(of: run, after: have.last?.id ?? 0) else { return }
        if baseline[run] == nil { baseline[run] = (have + more).last?.id ?? 0 }
        if more.isEmpty, steps[run] != nil, !fresh { return }
        withAnimation(Theme.Motion.standard) { steps[run] = have + more }
    }

    /// Keeps the conversation fresh: quickly while the agent works, slower while it waits for an
    /// answer, every half minute otherwise (a scheduled run may start).
    private func follow() async {
        while !Task.isCancelled {
            await refresh()
            if AgentsStore.isSample {
                await playSample()
                return
            }
            let pause: Double = isWorking ? 1.5 : isWaiting ? 6 : 30
            try? await Task.sleep(for: .seconds(pause))
        }
    }

    /// For screenshots: the working sample shows its steps arriving one by one.
    private func playSample() async {
        guard ProcessInfo.processInfo.arguments.contains("-agentLive"), let latest, latest.status.isActive,
              let all = steps[latest.id], all.count > 1 else { return }
        baseline[latest.id] = 0
        steps[latest.id] = []
        for step in all {
            try? await Task.sleep(for: .seconds(1.4))
            withAnimation(Theme.Motion.standard) { steps[latest.id, default: []].append(step) }
        }
    }

    private func perform(_ work: @escaping () async throws -> Void) {
        isBusy = true
        Task {
            do { try await work() } catch { failure = AgentsStore.message(error) }
            isBusy = false
        }
    }
}

/// The top of the conversation: the portrait, the name, what it's doing (or when it works), its
/// task as a note, and what it can use as small painted marks.
private struct AgentIntro: View {
    let agent: Agent
    let run: AgentRun?
    let finishes: Int
    let onEdit: () -> Void

    private var isWorking: Bool { run?.status.isActive == true }

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            AgentPortrait(agent: agent, size: 76, isWorking: isWorking, finishes: finishes)
                .padding(.bottom, -Theme.Space.s)
            VStack(spacing: 4) {
                Text(verbatim: agent.name)
                    .font(.jfHeading2)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                Group {
                    if isWorking, let run {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(agent.paint.rim)
                                .frame(width: 7, height: 7)
                                .phaseAnimator([0.35, 1]) { dot, phase in dot.opacity(phase) } animation: { _ in .easeInOut(duration: 0.8) }
                            Text("Working")
                            ElapsedTime(since: run.createdAt ?? .now)
                        }
                        .foregroundStyle(agent.paint.deep)
                    } else {
                        HStack(spacing: 5) {
                            GlyphIcon(agent.schedule == nil ? .play : .clock, size: 12)
                            Text(verbatim: agent.enabled ? AgentText.schedule(agent.schedule) : String(localized: "Paused"))
                        }
                        .foregroundStyle(Theme.graphite)
                    }
                }
                .font(.jfSecondary)
                .contentTransition(.opacity)
                .animation(Theme.Motion.standard, value: isWorking)
            }
            Button(action: onEdit) {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    Text(verbatim: agent.instructions)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: Theme.Space.s) {
                        ability(.sky, .fileText, agent.canWrite ? "Writes" : "Reads", 0)
                        if agent.web { ability(.peach, .globe, "Web", 1) }
                        ability(.honey, .code, "Code", 2)
                        if !agent.memory.isEmpty { ability(.sage, .bookmark, "\(agent.memory.count)", 3) }
                        Spacer(minLength: 0)
                    }
                }
                .padding(Theme.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.card))
                .contentShape(.rect(cornerRadius: Theme.Radius.card))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text("Edit"))
        }
        .frame(maxWidth: .infinity)
    }

    private func ability(_ paint: InkPaint, _ glyph: Glyph, _ text: LocalizedStringKey, _ index: Int) -> some View {
        HStack(spacing: 5) {
            InkBadge(paint: paint, glyph: glyph, size: 20, variant: index, isFresh: true)
            Text(text)
                .font(.jfLabel.weight(.medium))
                .foregroundStyle(Theme.graphite)
        }
    }
}

// MARK: - A turn

/// One run in the conversation: what started it, and the agent's reply beside its small
/// portrait. Working, the reply is the live line over the steps as they happen; done, its words
/// (written in when it just finished), the pages it made as cards, and a quiet footer.
private struct AgentTurn: View {
    let agent: Agent
    let run: AgentRun
    let steps: [AgentStep]?
    /// Steps after this id arrived while watched.
    let freshAfter: Int
    let isOpen: Bool
    /// It finished while watched.
    let isFresh: Bool
    let onToggle: () -> Void
    let onUndo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            opening
            HStack(alignment: .top, spacing: Theme.Space.s) {
                AgentAvatar(agent: agent, isWorking: run.status.isActive)
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    reply
                    if isOpen, let steps, !steps.isEmpty {
                        StepTrail(steps: steps, freshAfter: freshAfter, isLive: run.status.isActive)
                            .transition(AnyTransition.opacity.combined(with: .offset(y: -6)).jfMotion())
                    }
                    if !run.status.isActive {
                        footer
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 3)
                .animation(Theme.Motion.standard, value: run.status)
            }
        }
    }

    @ViewBuilder
    private var opening: some View {
        if !run.request.isEmpty {
            PersonBubble(text: run.request)
        } else {
            HStack(spacing: 6) {
                GlyphIcon(run.trigger == "schedule" ? .clock : .play, size: 11)
                Text(verbatim: run.trigger == "schedule"
                     ? String(localized: "Its scheduled time · \(when)")
                     : String(localized: "You asked it to do its task · \(when)"))
            }
            .font(.jfLabel)
            .foregroundStyle(Theme.graphite)
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, 6)
            .background(Capsule().fill(Theme.ink.opacity(0.04)))
            .frame(maxWidth: .infinity)
        }
    }

    private var when: String {
        let date = run.createdAt ?? .now
        return Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }

    @ViewBuilder
    private var reply: some View {
        switch run.status {
        case .queued, .running:
            LiveLine(
                step: steps?.last(where: { $0.kind == .tool || $0.kind == .thinking }),
                count: steps?.filter { $0.kind == .tool }.count ?? 0,
                since: run.createdAt ?? .now,
                isOpen: isOpen,
                onToggle: onToggle
            )
        case .waiting:
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                WrittenText(text: steps?.last(where: { $0.kind == .question }).map(AgentAsk.words) ?? String(localized: "Waiting for your answer"), isFresh: isFresh || freshAfter == 0)
                Label { Text("Waiting for your answer") } icon: { GlyphIcon(.reply, size: 12) }
                    .font(.jfLabel.weight(.medium))
                    .foregroundStyle(InkPaint.honey.deep)
                    .padding(.horizontal, Theme.Space.s + 2)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(InkPaint.honey.fill.opacity(0.35)))
                    .phaseAnimator([1, 0.6]) { label, phase in label.opacity(phase) } animation: { _ in .easeInOut(duration: 1.2) }
            }
        case .done:
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                WrittenText(text: run.summary ?? String(localized: "Done"), isFresh: isFresh)
                pictures
                made
            }
        case .failed:
            HStack(alignment: .top, spacing: Theme.Space.s) {
                GlyphIcon(.info, size: 15).foregroundStyle(Theme.graphite)
                Text(verbatim: run.error ?? String(localized: "Couldn't finish"))
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.ink2)
            }
        case .stopped:
            Text("Stopped")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
        }
    }

    /// The pictures it made, as the chat shows them: to add to a page, make a cover or share.
    @ViewBuilder
    private var pictures: some View {
        let made = (steps ?? []).filter { $0.kind == .tool && !$0.failed && $0.tool == "create_image" }
        ForEach(made) { step in AgentPicture(step: step) }
    }

    /// The pages it made or changed, as small painted cards that bloom in one after another.
    @ViewBuilder
    private var made: some View {
        let cards = (steps ?? []).filter { $0.kind == .tool && !$0.failed && ["create_page", "append_to_page", "replace_page_content", "rename_page", "add_task", "update_task", "move_page", "trash_page", "create_agent", "message_agent"].contains($0.tool ?? "") }
        let isUndone = (steps ?? []).contains { $0.kind == .undone }
        if !cards.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(cards.prefix(6).enumerated()), id: \.element.id) { index, step in
                    MadeCard(step: step, index: index, isUndone: isUndone, isFresh: isFresh)
                }
            }
        }
    }

    private var footer: some View {
        let changed = (steps ?? []).contains(where: \.changesPages) && !(steps ?? []).contains { $0.kind == .undone }
        return HStack(spacing: Theme.Space.m) {
            Button(action: onToggle) {
                HStack(spacing: 4) {
                    Text(run.steps == 1 ? LocalizedStringKey("1 step") : LocalizedStringKey("\(run.steps) steps"))
                    GlyphIcon(.chevronDown, size: 11)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
            }
            .buttonStyle(.plain)
            if changed {
                Button(action: onUndo) {
                    HStack(spacing: 4) {
                        GlyphIcon(.undo, size: 12)
                        Text("Undo")
                    }
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
            if let finished = run.finishedAt {
                Text(finished.formatted(date: .omitted, time: .shortened))
            }
        }
        .font(.jfLabel)
        .foregroundStyle(Theme.graphite)
    }
}

/// A page the agent made or changed: its painted badge and what it did. Just made while watched,
/// it rises in after the reply, one card after another, and the badge blooms and draws its icon.
private struct MadeCard: View {
    let step: AgentStep
    let index: Int
    let isUndone: Bool
    let isFresh: Bool
    @State private var shown: Bool

    init(step: AgentStep, index: Int, isUndone: Bool, isFresh: Bool) {
        self.step = step
        self.index = index
        self.isUndone = isUndone
        self.isFresh = isFresh
        _shown = State(initialValue: !isFresh)
    }

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            if shown {
                InkBadge(paint: paint, glyph: glyph, size: 30, variant: index, isFaded: isUndone, isFresh: isFresh)
            } else {
                Color.clear.frame(width: 30, height: 30)
            }
            Text(verbatim: AgentText.tool(step))
                .font(.jfSecondary.weight(.medium))
                .foregroundStyle(isUndone ? Theme.graphite : Theme.ink)
                .strikethrough(isUndone, color: Theme.graphite)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.leading, 4)
        .padding(.trailing, Theme.Space.m)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
        .opacity(shown ? 1 : 0)
        .offset(y: shown ? 0 : 10)
        .task {
            guard !shown else { return }
            try? await Task.sleep(for: .seconds(0.9 + Double(index) * 0.18))
            withAnimation(Theme.Motion.lively) { shown = true }
        }
    }

    private var paint: InkPaint {
        switch step.tool ?? "" {
        case "add_task", "update_task": .sage
        case "create_page", "move_page": .sky
        case "trash_page", "create_agent", "message_agent": .honey
        default: .peach
        }
    }

    private var glyph: Glyph {
        switch step.tool ?? "" {
        case "add_task": .listTodo
        case "create_page": .filePlus
        case "move_page": .folder
        case "trash_page": .trash
        case "create_agent": .users
        case "message_agent": .send
        default: .pencil
        }
    }
}

/// Words that write themselves in when they just arrived, a few at a time like a pen keeping
/// pace, in Jot's answer style; already there, they simply show.
private struct WrittenText: View {
    /// Without the citation marks web search leaves in replies (private-use characters around
    /// "cite" and result ids), which would show as junk.
    static func clean(_ text: String) -> String {
        var out = text.replacingOccurrences(of: "\u{E200}[^\u{E201}]*\u{E201}", with: "", options: .regularExpression)
        out = out.replacingOccurrences(of: "[\u{E200}-\u{E2FF}]", with: "", options: .regularExpression)
        return out.replacingOccurrences(of: " {2,}", with: " ", options: .regularExpression)
    }

    let text: String
    let isFresh: Bool
    @State private var count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(text: String, isFresh: Bool) {
        self.text = Self.clean(text)
        self.isFresh = isFresh
        _count = State(initialValue: isFresh ? 0 : Int.max)
    }

    var body: some View {
        let words = text.split(separator: " ", omittingEmptySubsequences: false)
        let shown = count >= words.count ? text : words.prefix(count).joined(separator: " ")
        JotText(text: shown, isLive: count < words.count)
            .task(id: text) {
                guard count < words.count else { return }
                if reduceMotion { count = Int.max; return }
                // Never longer than about two seconds, however long the reply.
                let pause = max(0.012, min(0.045, 2.2 / Double(max(words.count, 1))))
                while count < words.count {
                    try? await Task.sleep(for: .seconds(pause))
                    count += 1
                }
            }
    }
}

/// The agent's small portrait beside its reply: its patch and icon; a ring of the ring's paint
/// runs round it while it works.
private struct AgentAvatar: View {
    let agent: Agent
    let isWorking: Bool

    var body: some View {
        ZStack {
            InkPatch(paint: agent.paint, variant: agent.variant, pooled: false)
                .frame(width: 28, height: 28)
                .phaseAnimator([1, 1.07], trigger: isWorking) { patch, phase in
                    patch.scaleEffect(isWorking ? phase : 1)
                } animation: { _ in .easeInOut(duration: 0.9) }
            AgentIcon(icon: agent.icon, size: 13)
                .foregroundStyle(agent.paint.deep)
            if isWorking {
                AssistantRing(.thinking, size: 38)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .frame(width: 34, height: 34)
        .animation(Theme.Motion.lively, value: isWorking)
        .accessibilityHidden(true)
    }
}

/// While it works: what it's doing right now, its icon drawn as it changes, in words a band of
/// watercolor drifts through, how many things it has done and how long it has been at it.
/// A tap folds the steps under it, or opens them again.
private struct LiveLine: View {
    let step: AgentStep?
    let count: Int
    let since: Date
    let isOpen: Bool
    let onToggle: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: Theme.Space.s) {
                InkThinkingCube(size: 15)
                    .foregroundStyle(Theme.ink2)
                TimelineView(.animation(paused: reduceMotion)) { context in
                    let cycle = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
                    let x = reduceMotion ? 0.5 : CGFloat(cycle) * 2.4 - 0.7
                    Text(verbatim: words)
                        .font(.jfSecondary.weight(.medium))
                        .lineLimit(1)
                        .foregroundStyle(LinearGradient(
                            stops: [
                                .init(color: Theme.graphite, location: 0),
                                .init(color: AssistantRing.paintColors[0], location: 0.38),
                                .init(color: AssistantRing.paintColors[2], location: 0.5),
                                .init(color: AssistantRing.paintColors[3], location: 0.62),
                                .init(color: Theme.graphite, location: 1),
                            ],
                            startPoint: UnitPoint(x: x - 0.6, y: 0.5),
                            endPoint: UnitPoint(x: x + 0.6, y: 0.5)
                        ))
                }
                .id(words)
                .transition(.asymmetric(insertion: .offset(y: 10).combined(with: .opacity), removal: .offset(y: -10).combined(with: .opacity)))
                Spacer(minLength: 0)
                ElapsedTime(since: since)
                GlyphIcon(.chevronDown, size: 11)
                    .foregroundStyle(Theme.graphite)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .frame(minHeight: 28)
            .clipped()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .animation(Theme.Motion.standard, value: words)
    }

    private var words: String {
        guard let step else { return String(localized: "Getting started…") }
        return step.kind == .thinking ? String(localized: "Thinking…") : AgentText.doing(step)
    }
}

/// Every step of a run, as a fine trail: a drop of paint per step on a thread of ink, its icon
/// and its words; its thinking in gray. Steps that arrive while watched bloom in: the drop
/// swells, its icon is drawn stroke by stroke, the words wipe in like ink. The step it's on
/// pulses, and a faint dotted line waits under it for the next.
private struct StepTrail: View {
    let steps: [AgentStep]
    let freshAfter: Int
    let isLive: Bool

    var body: some View {
        let shown = steps.filter { $0.kind == .tool || $0.kind == .thinking || $0.kind == .answer }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(shown) { step in
                TrailRow(step: step, isFresh: step.id > freshAfter, isCurrent: isLive && step.id == shown.last?.id)
                    .transition(.identity)
            }
            if isLive {
                NextStepHint()
                    .transition(.opacity)
            }
        }
        .padding(.leading, 2)
    }
}

/// Under the step it's on: three dots of ink that wait for the next one.
private struct NextStepHint: View {
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(Theme.graphite.opacity(0.5))
                    .frame(width: 4, height: 4)
                    .phaseAnimator([0.25, 1]) { dot, phase in dot.opacity(phase) } animation: { _ in
                        .easeInOut(duration: 0.6).delay(Double(index) * 0.18)
                    }
            }
        }
        .frame(width: 20, height: 18)
        .accessibilityHidden(true)
    }
}

private struct TrailRow: View {
    let step: AgentStep
    let isFresh: Bool
    let isCurrent: Bool
    @State private var isOpen = false
    @State private var arrived: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(step: AgentStep, isFresh: Bool, isCurrent: Bool) {
        self.step = step
        self.isFresh = isFresh
        self.isCurrent = isCurrent
        _arrived = State(initialValue: !isFresh)
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s) {
            VStack(spacing: 0) {
                ZStack {
                    if isCurrent {
                        Circle()
                            .stroke(paint.rim.opacity(0.6), lineWidth: 1.5)
                            .frame(width: 20, height: 20)
                            .phaseAnimator([1, 1.55]) { ring, phase in
                                ring.scaleEffect(phase).opacity(Double(1.6 - phase))
                            } animation: { _ in .easeOut(duration: 1.1) }
                    }
                    InkBlob(variant: step.id % 3)
                        .fill(paint.fill.opacity(step.kind == .thinking ? 0.3 : 0.65))
                    Group {
                        if isFresh, !reduceMotion {
                            InkGlyph(glyph, size: 10, weight: 1.9, delay: 0.15)
                        } else {
                            GlyphIcon(glyph, size: 10, weight: 1.9)
                        }
                    }
                    .foregroundStyle(step.kind == .thinking ? Theme.graphite : paint.deep)
                }
                .frame(width: 20, height: 20)
                .scaleEffect(arrived ? 1 : 0.2)
                Rectangle()
                    .fill(Theme.line)
                    .frame(width: 1)
                    .frame(maxHeight: .infinity)
                    .scaleEffect(y: arrived ? 1 : 0, anchor: .top)
            }
            content
                .font(.jfSecondary)
                .padding(.top, 1)
                .padding(.bottom, Theme.Space.s)
                .mask(alignment: .leading) {
                    // The words wipe in from the left, like ink running along the line.
                    GeometryReader { proxy in
                        Rectangle().frame(width: arrived ? proxy.size.width + 40 : 0)
                    }
                }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .opacity(arrived ? 1 : 0)
        .onAppear {
            guard !arrived else { return }
            if reduceMotion { arrived = true } else { withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.7)) { arrived = true } }
        }
    }

    @ViewBuilder
    private var content: some View {
        if step.kind == .thinking {
            Button { withAnimation(Theme.Motion.standard) { isOpen.toggle() } } label: {
                Text(verbatim: step.detail ?? "")
                    .italic()
                    .lineLimit(isOpen ? nil : 2)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(Theme.graphite)
            }
            .buttonStyle(.plain)
        } else if step.kind == .answer {
            Text(verbatim: String(localized: "You answered: \(step.detail ?? "")"))
                .foregroundStyle(Theme.ink2)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: AgentText.tool(step))
                    .foregroundStyle(step.failed ? Theme.graphite : (isCurrent ? Theme.ink : Theme.ink2))
                    .strikethrough(step.failed, color: Theme.graphite)
                if step.failed, let detail = step.detail {
                    Text(verbatim: detail).font(.jfLabel).foregroundStyle(Theme.graphite)
                }
            }
        }
    }

    private var paint: InkPaint {
        switch step.tool ?? "" {
        case "search_pages", "recent_pages", "read_page", "create_page", "project_tree", "move_page": .sky
        case "open_tasks", "add_task", "complete_task", "update_task", "remember", "forget", "set_home_card", "clear_home_card": .sage
        case "code", "list_agents", "create_agent", "message_agent", "check_agent": .honey
        default: .peach
        }
    }

    private var glyph: Glyph {
        if step.kind == .thinking { return .brain }
        if step.kind == .answer { return .reply }
        switch step.tool ?? "" {
        case "search_pages", "recent_pages": return .searchSoft
        case "project_tree", "move_page": return .folder
        case "read_link": return .globe
        case "list_agents", "create_agent", "check_agent": return .users
        case "create_image": return .image
        case "message_agent": return .send
        case "update_task": return .pencil
        case "trash_page": return .trash
        case "set_home_card", "clear_home_card": return .home
        case "read_page": return .fileText
        case "open_tasks", "add_task", "complete_task": return .listTodo
        case "create_page": return .filePlus
        case "append_to_page", "replace_page_content", "rename_page": return .pencil
        case "remember", "forget": return .bookmark
        case "web_search": return .globe
        case "code": return .code
        default: return .sparkle
        }
    }
}

private extension AgentStep {
    var changesPages: Bool {
        kind == .tool && !failed && ["create_page", "append_to_page", "replace_page_content", "rename_page", "add_task", "complete_task", "update_task", "move_page", "trash_page"].contains(tool ?? "")
    }
}

// MARK: - Editor

struct AgentEditor: View {
    let agent: Agent?
    @State private var store = AgentsStore.shared
    @State private var name = ""
    @State private var icon: String?
    @State private var instructions = ""
    @State private var every: String = "never"
    @State private var time = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: .now) ?? .now
    @State private var days: Set<Int> = [1, 2, 3, 4, 5]
    @State private var canWrite = true
    @State private var project: UUID?
    @State private var web = true
    @State private var isPickingIcon = false
    @State private var isPickingProject = false
    @State private var isSaving = false
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: Theme.Space.m) {
                        Button { isPickingIcon = true } label: { AgentMark(icon: icon, size: 44) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Icon"))
                        TextField("Name", text: $name)
                            .font(.jfBody)
                    }
                }
                Section {
                    TextField("What should it do? Be specific: what to read, what to make, where, and how.", text: $instructions, axis: .vertical)
                        .font(.jfBody)
                        .lineLimit(5...14)
                } header: {
                    Text("Task")
                }
                Section {
                    Picker("Works", selection: $every) {
                        Text("Only when you ask").tag("never")
                        Text("Every hour").tag("hour")
                        Text("Every day").tag("day")
                        Text("Some days").tag("week")
                    }
                    if every == "day" || every == "week" {
                        DatePicker("At", selection: $time, displayedComponents: .hourAndMinute)
                    }
                    if every == "week" {
                        HStack(spacing: 6) {
                            ForEach(1...7, id: \.self) { day in
                                let on = days.contains(day)
                                Button {
                                    if on { days.remove(day) } else { days.insert(day) }
                                } label: {
                                    Text(verbatim: String(Calendar.current.veryShortWeekdaySymbols[day % 7]))
                                        .font(.jfSecondary.weight(.semibold))
                                        .frame(maxWidth: .infinity, minHeight: 34)
                                        .foregroundStyle(on ? Theme.paper : Theme.ink)
                                        .background(Circle().fill(on ? Theme.ink : Theme.ink.opacity(0.06)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } header: {
                    Text("Schedule")
                }
                Section {
                    Toggle("Can change pages", isOn: $canWrite)
                    if canWrite {
                        Button { isPickingProject = true } label: {
                            HStack {
                                Text("Writes in")
                                    .foregroundStyle(Theme.ink)
                                Spacer()
                                Text(verbatim: projectTitle)
                                    .foregroundStyle(Theme.graphite)
                            }
                        }
                        if project != nil {
                            Button("Let it write anywhere") { project = nil }
                                .foregroundStyle(Theme.graphite)
                        }
                    }
                    Toggle("Can search the web", isOn: $web)
                } header: {
                    Text("Permissions")
                } footer: {
                    Text("Agents work on the server with your notes, even with the app closed. Every run can be undone.")
                }
            }
            .tint(Theme.ink)
            .navigationTitle(agent == nil ? Text("New Agent") : Text("Edit Agent"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(agent == nil ? "Create" : "Save") { save() }
                        .disabled(isSaving || name.trimmingCharacters(in: .whitespaces).isEmpty
                                  || instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .sheet(isPresented: $isPickingIcon) {
                IconPicker(selection: icon) { picked in
                    icon = picked
                    isPickingIcon = false
                }
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $isPickingProject) {
                JotPagePicker(current: project) { project = $0 }
            }
            .alert("Agents", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: failure ?? "")
            }
        }
        .onAppear(perform: load)
    }

    private var projectTitle: String {
        guard let project else { return String(localized: "Anywhere") }
        return PageRepository(context: modelContext).page(with: project)?.displayTitle ?? String(localized: "A project")
    }

    private func load() {
        guard let agent else { return }
        name = agent.name
        icon = agent.icon
        instructions = agent.instructions
        canWrite = agent.canWrite
        project = agent.writeRoot
        web = agent.web
        if let schedule = agent.schedule {
            every = schedule.every.rawValue
            if let at = schedule.at {
                let parts = at.split(separator: ":").compactMap { Int($0) }
                if parts.count == 2, let date = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: .now) { time = date }
            }
            if let chosen = schedule.days, !chosen.isEmpty { days = Set(chosen) }
        }
    }

    private func save() {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        let at = String(format: "%02d:%02d", parts.hour ?? 8, parts.minute ?? 0)
        let schedule = AgentSchedule.Every(rawValue: every).map {
            AgentSchedule(every: $0, at: $0 == .hour ? nil : at, days: $0 == .week ? Array(days).sorted() : nil, timeZone: TimeZone.current.identifier)
        }
        var edited = agent ?? Agent(name: "", instructions: "")
        edited.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.icon = icon
        edited.instructions = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.schedule = schedule
        edited.canWrite = canWrite
        edited.writeRoot = canWrite ? project : nil
        edited.web = web
        edited.timeZone = TimeZone.current.identifier
        isSaving = true
        Task {
            do {
                try await store.save(edited, isNew: agent == nil)
                dismiss()
            } catch {
                failure = AgentsStore.message(error)
            }
            isSaving = false
        }
    }
}


// MARK: - Asking and pictures

/// Reads what an agent's question step asks: plain words, options to pick, or a quiz.
enum AgentAsk {
    static func request(_ step: AgentStep) -> AssistantRequest? {
        guard let tool = step.tool, let detail = step.detail, let json = try? JSONValue(data: Data(detail.utf8)) else { return nil }
        switch tool {
        case AssistantQuestion.choiceTool:
            return AssistantQuestion(tool: tool, args: json).map { .question($0) }
        case StudyQuiz.tool:
            return StudyQuiz(args: json).map { .quiz($0) }
        default:
            return nil
        }
    }

    /// What the thread says while it waits.
    static func words(_ step: AgentStep) -> String {
        switch step.tool {
        case StudyQuiz.tool: String(localized: "I made you a quiz: \(step.subject ?? "")")
        case AssistantQuestion.choiceTool: step.subject ?? ""
        default: step.detail ?? ""
        }
    }

    /// A finished quiz, in words the agent reads: the score, then each question missed.
    static func results(_ result: StudyResult, of quiz: StudyQuiz) -> String {
        var lines = ["Quiz \u{201C}\(quiz.title)\u{201D}: \(result.correctCount) of \(result.total) right (\(result.answeredCount) answered)."]
        let given = Dictionary(result.answers.map { ($0.questionID, $0.given) }, uniquingKeysWith: { _, last in last })
        for question in result.missed(in: quiz) {
            let said = given[question.id].map { $0.isEmpty ? "" : "; they said \u{201C}\($0)\u{201D}" } ?? ""
            lines.append("Missed \(question.id). \(question.prompt) (answer: \(question.answer)\(said))")
        }
        if let reply = result.reply, !reply.isEmpty { lines.append("They stopped early and wrote: \(reply)") }
        lines.append("The app already showed the score and the answers: in one to three sentences, say what to review.")
        return String(lines.joined(separator: "\n").prefix(3900))
    }
}

/// A picture an agent made: fetched once from the person's files into the pictures the chat
/// keeps, then shown with the chat's own card.
private struct AgentPicture: View {
    let step: AgentStep
    @State private var image: GeneratedImage?
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext

    private var file: (folder: String, hash: String)? {
        guard let detail = step.detail, let json = try? JSONValue(data: Data(detail.utf8)),
              let path = json["file"]?.stringValue else { return nil }
        let parts = path.split(separator: "/").map(String.init)
        return parts.count == 2 ? (parts[0], parts[1]) : nil
    }

    private var aspect: Double {
        guard let detail = step.detail, let json = try? JSONValue(data: Data(detail.utf8)) else { return 1 }
        switch json["shape"]?.stringValue {
        case "portrait": return 2.0 / 3
        case "landscape": return 3.0 / 2
        default: return 1
        }
    }

    var body: some View {
        GeneratedImageCard(image: image, aspect: aspect) { pageID in
            guard let page = PageRepository(context: modelContext).page(with: pageID), !page.isTrashed else { return }
            appModel.open(page)
        }
        .task(id: step.id) { await load() }
    }

    private func load() async {
        guard image == nil, let file else { return }
        // The same id every time for the same file, so it's fetched once.
        let id = UUID(uuidString: AgentPicture.uuid(from: file.hash)) ?? UUID()
        let made = GeneratedImage(id: id, prompt: step.subject ?? "", model: "gpt-image-1")
        if GeneratedImageStore.data(id) == nil {
            guard let data = try? await SharingClient.send({ SyncAPI.download($0, accessToken: $1, userID: file.folder, hash: file.hash) }) else { return }
            try? GeneratedImageStore.save(data, id: id)
        }
        image = made
    }

    static func uuid(from hash: String) -> String {
        let hex = Array(hash.prefix(32))
        guard hex.count == 32 else { return "" }
        let s = String(hex)
        return "\(s.prefix(8))-\(s.dropFirst(8).prefix(4))-\(s.dropFirst(12).prefix(4))-\(s.dropFirst(16).prefix(4))-\(s.dropFirst(20))"
    }
}
