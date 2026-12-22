import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// An agent's thread: what it's for, what it was asked and what it did, step by step, as it works.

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
    /// Beside the app (iPad): it brings its own header, since the bar over it is the screen's.
    var isPanel = false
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
    private var latestStepCount: Int { latest.map { steps[$0.id]?.count ?? 0 } ?? 0 }
    private var latestBeat: Int? { latest.flatMap { store.beats[$0.id] } }
    private var isUndoing: Binding<Bool> { Binding(get: { undoing != nil }, set: { if !$0 { undoing = nil } }) }
    private var hasFailed: Binding<Bool> { Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }) }

    private var screen: some View {
        Group {
            if let agent {
                thread(agent)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.page)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        #endif
        .toolbar { if !isPanel { toolbar } }
        .modifier(PanelHeaderBar(isPanel: isPanel) { header })
        // Deleted from the drawer while open here: back to Jot's chat.
        .onChange(of: agent == nil) { _, gone in
            guard gone, isLoaded else { return }
            if showsMenu { appModel.openAgentID = nil } else { dismiss() }
        }
    }

    var body: some View {
        screen
        .alert("Undo this run?", isPresented: isUndoing) {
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
        .alert("Agents", isPresented: hasFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: failure ?? "")
        }
        .sensoryFeedback(.jfSuccess, trigger: finishes)
        .sensoryFeedback(.jfSelect, trigger: latestStepCount) { old, new in
            isWorking && new > old && old > 0
        }
        .task { await follow() }
        // What it does is seen as it does it, not at the next look.
        .onChange(of: latestBeat) { Task { await refresh() } }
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
                    Label("Agents", glyph: .menu)
                }
                .accessibilityLabel(Text("Agents"))
            }
        }
        if let agent {
            // Its icon and name on glass, like a chat's name, level with the buttons beside it.
            // Its icon and name on glass, like a chat's name: nothing to set, only to talk.
            ToolbarItem(placement: .principal) { nameCapsule(agent) }
            .sharedBackgroundVisibility(.hidden)
        }
    }

    private func nameCapsule(_ agent: Agent) -> some View {
        HStack(spacing: 7) {
            AgentCursor(agent.look, size: 24, hasShadow: false)
            Text(verbatim: agent.name)
                .font(.jfSecondary.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .frame(maxWidth: 200)
                .fixedSize(horizontal: true, vertical: false)
        }
        .modifier(BarTitleCapsule())
        .accessibilityElement(children: .combine)
        .contentTransition(.opacity)
        .animation(Theme.Motion.standard, value: agent.name)
    }

    /// The same as Jot's in the side panel.
    private var header: some View {
        HStack(spacing: Theme.Space.m) {
            Button { appModel.isAssistantDrawerOpen.toggle() } label: { ChatSymbol("text.alignleft", size: GlyphStroke.controlSize) }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .tint(Theme.ink)
                .accessibilityLabel(Text("Agents"))
            Spacer(minLength: 0)
            if let agent { nameCapsule(agent) }
            Spacer(minLength: 0)
            Color.clear.frame(width: Theme.Control.large, height: Theme.Control.large)
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.top, Theme.Space.m)
        .padding(.bottom, Theme.Space.s)
    }

    private func isOpen(_ run: AgentRun) -> Bool {
        run.status.isActive ? !collapsed.contains(run.id) : open.contains(run.id)
    }

    private func thread(_ agent: Agent) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    // Before the first message, as a new chat greets: who it is and what to say.
                    if runs.isEmpty && isLoaded {
                        AgentIntro(agent: agent, run: latest, finishes: finishes)
                            .padding(.top, Theme.Space.xxxl)
                            .transition(.opacity)
                    }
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
            Group { if let request = pendingRequest {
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
            } }
            // Where its cursor rests in its own thread, over the field or its question.
            .overlay(alignment: .topLeading) { Color.clear.frame(width: 12, height: 12).agentPlace(.chat).offset(x: 34, y: -40) }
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
        if let latest, let asked = store.asked[latest.id] { return .permission(asked.request) }
        guard isWaiting, let latest, let step = steps[latest.id]?.last(where: { $0.kind == .question }) else { return nil }
        return AgentAsk.request(step)
    }

    /// Sends the pick, the words written instead, or the quiz's results, as the answer.
    private func answer(_ request: AssistantRequest, with reply: AssistantModel.RequestReply) {
        guard let latest else { return }
        if case .permission = request, let agent {
            perform {
                switch reply {
                case .allow(let always): try await store.reply(true, always: always, to: latest.id, of: agent, on: appModel.stage)
                case .typed(let text): try await store.reply(false, words: text, to: latest.id, of: agent, on: appModel.stage)
                default: try await store.reply(false, to: latest.id, of: agent, on: appModel.stage)
                }
                await refresh()
            }
            return
        }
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
            if let agent { store.lead(agent, run: latest.id, on: appModel.stage) }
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
                store.lead(agent, run: latest.id, on: appModel.stage)
                await refresh()
            }
        } else {
            perform {
                let run = try await store.start(agent, request: words)
                store.lead(agent, run: run, on: appModel.stage)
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
        if agent == nil {
            // Opened before the list was read, or deleted elsewhere: then back to Jot.
            await store.refresh()
            if agent == nil, store.isLoaded { if showsMenu { appModel.openAgentID = nil } else { dismiss() } }
        }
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

    private var isNew: Bool { agent.isNew }

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            AgentFace(agent.look, mood: agent.mood(run), size: 96)
            Text(verbatim: agent.name)
                .font(.jfHeading2)
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
            Text(verbatim: isNew
                 ? String(localized: "Tell it what you want it to take care of. It works on its own from then on.")
                 : agent.instructions)
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .padding(.horizontal, Theme.Space.xl)
        }
        .frame(maxWidth: .infinity)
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
    @Environment(AppModel.self) private var appModel

    var body: some View {
        // At work it's there itself, moving: a still picture of it beside would make two.
        let isHere = run.status.isActive && appModel.stage.actors.contains { $0.id == agent.id && $0.isOut }
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            opening
            HStack(alignment: .top, spacing: Theme.Space.s) {
                AgentFace(agent.look, mood: agent.mood(run), size: 30)
                    .scaleEffect(isHere ? 0.3 : 1)
                    .opacity(isHere ? 0 : 1)
                    .animation(Theme.Motion.pop, value: isHere)
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    reply
                    if isOpen, let steps, !steps.isEmpty {
                        StepTrail(steps: steps, freshAfter: freshAfter, isLive: run.status.isActive, color: agent.look.color)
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
                color: agent.look.color,
                onToggle: onToggle
            )
        case .waiting:
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                WrittenText(text: steps?.last(where: { $0.kind == .question }).map { AgentAsk.words($0) } ?? String(localized: "Waiting for your answer"), isFresh: isFresh || freshAfter == 0)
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
        let cards = (steps ?? []).filter { $0.kind == .tool && !$0.failed && ["create_page", "append_to_page", "replace_page_content", "rename_page", "add_task", "update_task", "move_page", "trash_page", "create_agent", "message_agent", "create_task", "change_home", "make_folder", "make_smart_folder", "make_spreadsheet", "create_database"].contains($0.tool ?? "") }
        let isUndone = (steps ?? []).contains { $0.kind == .undone }
        if !cards.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(cards.prefix(6).enumerated()), id: \.element.id) { index, step in
                    MadeCard(step: step, index: index, isUndone: isUndone, isFresh: isFresh, color: agent.look.color)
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
    let color: CursorColor
    @State private var shown: Bool
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext

    init(step: AgentStep, index: Int, isUndone: Bool, isFresh: Bool, color: CursorColor) {
        self.color = color
        self.step = step
        self.index = index
        self.isUndone = isUndone
        self.isFresh = isFresh
        _shown = State(initialValue: !isFresh)
    }

    /// The page it's about, while it's there to open.
    private var page: Page? {
        guard !isUndone, step.tool != "trash_page", let id = step.place?.page, let page = PageRepository(context: modelContext).page(with: id), !page.isTrashed else { return nil }
        return page
    }

    var body: some View {
        let page = page
        Button { if let page { appModel.open(page) } } label: {
            HStack(spacing: Theme.Space.s + 2) {
                GlyphIcon(glyph, size: 15)
                    .foregroundStyle(isUndone ? Theme.graphite : color.deep)
                    .frame(width: 32, height: 32)
                    .background(isUndone ? Theme.ink.opacity(0.05) : color.body.opacity(0.17), in: .circle)
                Text(verbatim: AgentText.tool(step))
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(isUndone ? Theme.graphite : Theme.ink)
                    .strikethrough(isUndone, color: Theme.graphite)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if page != nil { GlyphIcon(.chevronRight, size: 13).foregroundStyle(Theme.graphite) }
            }
            .padding(.leading, 6)
            .padding(.trailing, Theme.Space.m)
            .padding(.vertical, 6)
            .background(Theme.card, in: .rect(cornerRadius: 16, style: .continuous))
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.pressableRow)
        .disabled(page == nil)
        .opacity(shown ? 1 : 0)
        .offset(y: shown ? 0 : 10)
        .task {
            guard !shown else { return }
            try? await Task.sleep(for: .seconds(0.9 + Double(index) * 0.18))
            withAnimation(Theme.Motion.lively) { shown = true }
        }
    }

    private var glyph: Glyph {
        switch step.tool ?? "" {
        case "add_task", "create_task": .listTodo
        case "create_page": .filePlus
        case "move_page", "make_folder", "make_smart_folder": .folder
        case "change_home": .home
        case "make_spreadsheet", "create_database": .filePlus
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

/// While it works: what it's doing right now, its icon drawn as it changes, in words a band of
/// watercolor drifts through, how many things it has done and how long it has been at it.
/// A tap folds the steps under it, or opens them again.
private struct LiveLine: View {
    let step: AgentStep?
    let count: Int
    let since: Date
    let isOpen: Bool
    let color: CursorColor
    let onToggle: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: Theme.Space.s) {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
                    let cycle = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
                    let x = reduceMotion ? 0.5 : CGFloat(cycle) * 2.4 - 0.7
                    Text(verbatim: words)
                        .font(.jfSecondary.weight(.medium))
                        .lineLimit(1)
                        .foregroundStyle(LinearGradient(
                            stops: [
                                .init(color: Theme.graphite, location: 0),
                                .init(color: color.body, location: 0.42),
                                .init(color: color.deep, location: 0.5),
                                .init(color: color.body, location: 0.58),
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
    let color: CursorColor
    /// At work only the latest are seen, until all are asked for.
    @State private var showsAll = false

    /// What it did, with the same thing done several times in a row said once.
    private struct Line: Identifiable {
        var step: AgentStep
        var count = 1
        var id: Int { step.id }
    }

    private var lines: [Line] {
        let told: Set<String> = ["read_page", "search_pages", "project_tree", "web_search", "read_link"]
        var lines: [Line] = []
        for step in steps where step.kind == .tool || step.kind == .thinking || step.kind == .answer {
            if let last = lines.last, step.kind == .tool, last.step.kind == .tool, last.step.tool == step.tool, !step.failed, !last.step.failed, told.contains(step.tool ?? "") {
                lines[lines.count - 1] = Line(step: step, count: last.count + 1)
            } else {
                lines.append(Line(step: step))
            }
        }
        return lines
    }

    var body: some View {
        let all = lines, hidden = isLive && !showsAll && all.count > 8 ? all.count - 6 : 0, shown = all.dropFirst(hidden)
        VStack(alignment: .leading, spacing: 0) {
            if hidden > 0 {
                Button { withAnimation(Theme.Motion.standard) { showsAll = true } } label: {
                    Text("\(hidden) steps before").font(.jfSecondary).foregroundStyle(Theme.graphite).contentTransition(.numericText()).monospacedDigit()
                        .padding(.leading, 20 + Theme.Space.s).padding(.bottom, Theme.Space.s).contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            ForEach(shown) { line in
                TrailRow(step: line.step, count: line.count, color: color, isFresh: line.id > freshAfter, isCurrent: isLive && line.id == shown.last?.id)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Drawn a few times a second: animated, it kept the whole screen being drawn at every frame.
        TimelineView(.animation(minimumInterval: 1 / 15, paused: reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { index in
                    Circle().fill(Theme.graphite.opacity(0.5)).frame(width: 4, height: 4).opacity(0.62 + 0.38 * sin(time * 5.2 - Double(index) * 0.9))
                }
            }
        }
        .frame(width: 20, height: 18)
        .accessibilityHidden(true)
    }
}

private struct TrailRow: View {
    let step: AgentStep
    let count: Int
    let color: CursorColor
    let isFresh: Bool
    let isCurrent: Bool
    @State private var isOpen = false
    @State private var arrived: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(step: AgentStep, count: Int, color: CursorColor, isFresh: Bool, isCurrent: Bool) {
        self.step = step
        self.count = count
        self.color = color
        self.isFresh = isFresh
        self.isCurrent = isCurrent
        _arrived = State(initialValue: !isFresh)
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s) {
            VStack(spacing: 0) {
                ZStack {
                    if isCurrent {
                        TimelineView(.animation(minimumInterval: 1 / 24, paused: reduceMotion)) { context in
                            let part = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.5) / 1.5, out = 1 - pow(1 - part, 3)
                            Circle().stroke(color.body.opacity(0.6 * (1 - part)), lineWidth: 1.5).frame(width: 20, height: 20).scaleEffect(1 + 0.55 * out)
                        }
                    }
                    Circle().fill(step.kind == .thinking ? Theme.ink.opacity(0.05) : color.body.opacity(0.17))
                    Group {
                        if isFresh, !reduceMotion {
                            InkGlyph(glyph, size: 10, weight: 1.9, delay: 0.15)
                        } else {
                            GlyphIcon(glyph, size: 10, weight: 1.9)
                        }
                    }
                    .foregroundStyle(step.kind == .thinking ? Theme.graphite : color.deep)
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
                Text(verbatim: count > 1 ? AgentText.several(step, count) : AgentText.tool(step))
                    .foregroundStyle(step.failed ? Theme.graphite : (isCurrent ? Theme.ink : Theme.ink2))
                    .strikethrough(step.failed, color: Theme.graphite)
                if step.failed, let detail = step.detail {
                    Text(verbatim: detail).font(.jfLabel).foregroundStyle(Theme.graphite)
                }
            }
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
        case "set_home_card", "clear_home_card", "read_home", "change_home": return .home
        case "create_task", "spread_late": return .listTodo
        case "make_folder", "make_smart_folder", "set_look", "set_favorite", "place_page", "duplicate_page", "list_library", "list_trash", "restore_page": return .folder
        case "read_comments", "add_comment": return .message
        case "publish_page": return .globe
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
        kind == .tool && !failed && tool != "set_home_card" && AgentText.writes(tool)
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
