import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The agents, where the conversations are: a section on top of the drawer's list, each agent
// opening to its task, its runs and what each run did, step by step, as it works.

/// The drawer's Agents section: each agent with how its last run went, and New Agent.
struct AgentsSection: View {
    @State private var store = AgentsStore.shared
    @State private var isCreating = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Agents")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .padding(.horizontal, Theme.Space.m)
                .padding(.top, Theme.Space.l)
                .padding(.bottom, Theme.Space.xs)
            ForEach(store.agents) { agent in
                NavigationLink(value: AgentRoute.agent(agent.id)) {
                    AgentRow(agent: agent, run: store.latest[agent.id])
                }
                .buttonStyle(.pressableRow)
            }
            Button { isCreating = true } label: {
                HStack(spacing: Theme.Space.s) {
                    AgentMark(icon: nil, glyph: .plus)
                    Text("New Agent")
                        .font(.jfBody)
                        .foregroundStyle(Theme.ink)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Theme.Space.m)
                .frame(minHeight: AssistantDrawer.rowHeight)
                .contentShape(.rect(cornerRadius: 14))
            }
            .buttonStyle(.pressableRow)
        }
        .sheet(isPresented: $isCreating) {
            AgentEditor(agent: nil)
        }
        .task {
            await store.refresh()
        }
    }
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
/// of the ring's colors. It blooms in when it first shows; while the agent works the halo glows
/// and turns and the patch breathes, so the face itself says it's busy. Reduce Motion: at rest.
struct AgentPortrait: View {
    let agent: Agent
    var size: CGFloat = 76
    var isWorking = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bloom: CGFloat = 0
    @State private var hops = 0

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || !isWorking)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let breath = isWorking && !reduceMotion ? sin(t * 2.2) * 0.035 : 0
            ZStack {
                Circle()
                    .fill(AngularGradient(colors: AssistantRing.paintColors, center: .center))
                    .frame(width: size * 1.25, height: size * 1.25)
                    .blur(radius: size * 0.28)
                    .opacity(isWorking ? 0.55 : 0.22)
                    .rotationEffect(.degrees(isWorking && !reduceMotion ? t * 40 : 0))
                InkPatch(paint: agent.paint, variant: agent.variant)
                    .frame(width: size, height: size)
                    .rotationEffect(.degrees(isWorking && !reduceMotion ? sin(t * 0.9) * 6 : 0))
                    .scaleEffect(1 + breath)
                AgentIcon(icon: agent.icon, size: size * 0.44)
                    .foregroundStyle(agent.paint.deep)
                    .symbolEffect(.bounce, value: hops)
            }
        }
        .frame(width: size * 1.3, height: size * 1.3)
        .scaleEffect(0.35 + 0.65 * bloom)
        .opacity(Double(min(1, bloom * 1.6)))
        .animation(Theme.Motion.gentle, value: isWorking)
        .onAppear {
            if reduceMotion { bloom = 1 } else { withAnimation(Theme.Motion.lively.delay(0.05)) { bloom = 1 } }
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
/// it. While it works, its reply is one live line (what it's doing now) that opens to every
/// step. Its questions are answered in the same field.
struct AgentDetailView: View {
    let id: UUID
    @State private var store = AgentsStore.shared
    @State private var runs: [AgentRun] = []
    @State private var steps: [UUID: [AgentStep]] = [:]
    @State private var open: Set<UUID> = []
    @State private var draft = ""
    @State private var isEditing = false
    @State private var confirmDelete = false
    @State private var undoing: AgentRun?
    @State private var failure: String?
    @State private var isBusy = false
    @State private var isLoaded = false
    @FocusState private var isFocused: Bool
    @Environment(\.dismiss) private var dismiss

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
        .navigationTitle(Text(verbatim: agent?.name ?? ""))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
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
                    dismiss()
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
        .task { await follow() }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if let agent {
            ToolbarItem(placement: .primaryAction) {
                Menu {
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

    private func thread(_ agent: Agent) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    AgentIntro(agent: agent, isWorking: isWorking, onEdit: { isEditing = true })
                        .padding(.bottom, Theme.Space.s)
                    ForEach(runs) { run in
                        AgentTurn(
                            agent: agent,
                            run: run,
                            steps: steps[run.id],
                            isOpen: open.contains(run.id),
                            onToggle: { toggle(run) },
                            onUndo: { undoing = run }
                        )
                        .id(run.id)
                        .transition(AnyTransition.opacity.combined(with: .offset(y: 12)).jfMotion())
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
            .onChange(of: latest.flatMap { steps[$0.id]?.count }) {
                guard let latest, open.contains(latest.id) else { return }
                withAnimation(Theme.Motion.standard) { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) { composer(agent) }
    }

    // MARK: Composer

    private func composer(_ agent: Agent) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if showsTaskChip {
                TaskSpark(agent: agent) { send(agent, text: "") }
                    .disabled(isBusy)
                    .transition(AnyTransition.scale(scale: 0.85, anchor: .bottomLeading).combined(with: .opacity).jfMotion())
            }
            HStack(alignment: .bottom, spacing: Theme.Space.s) {
                TextField(placeholder(agent), text: $draft, axis: .vertical)
                    .font(.jfBody)
                    .lineLimit(1...6)
                    .focused($isFocused)
                    .submitLabel(.send)
                    .padding(.leading, Theme.Space.m + 2)
                    .padding(.vertical, 12)
                    .frame(minHeight: 52)
                primary(agent)
                    .padding(6)
            }
            .background(Theme.paper.opacity(0.72), in: .rect(cornerRadius: 26))
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.top, Theme.Space.s)
        .padding(.bottom, Theme.Space.s)
        .frame(maxWidth: ChatInk.readingWidth + Theme.Space.l * 2)
        .frame(maxWidth: .infinity)
        // The conversation fades out under the field instead of showing through it.
        .background {
            LinearGradient(stops: [.init(color: Theme.paper.opacity(0), location: 0), .init(color: Theme.paper, location: 0.45)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .animation(Theme.Motion.standard, value: showsTaskChip)
    }

    private var hasDraft: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var showsTaskChip: Bool {
        isLoaded && !hasDraft && !isWorking && !isWaiting && !isFocused
    }

    private func placeholder(_ agent: Agent) -> String {
        isWaiting ? String(localized: "Answer \(agent.name)…") : String(localized: "Message \(agent.name)…")
    }

    /// Stop while it works; send once there are words.
    private func primary(_ agent: Agent) -> some View {
        Button {
            if isWorking, let latest {
                perform { try await store.stop(latest.id); await refresh() }
            } else {
                send(agent, text: draft)
            }
        } label: {
            ZStack {
                if isWorking {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Theme.onAccent)
                        .frame(width: 12, height: 12)
                        .transition(AnyTransition.scale(scale: 0.5).combined(with: .opacity).jfMotion())
                } else {
                    GlyphIcon(.arrowUp, size: 22, weight: GlyphStroke.control + 0.6)
                        .foregroundStyle(Theme.onAccent)
                        .transition(AnyTransition.scale(scale: 0.5).combined(with: .opacity).jfMotion())
                }
            }
            .frame(width: 40, height: 40)
            .background(Theme.accent.opacity(isWorking || hasDraft ? 1 : 0.3), in: .circle)
            .contentShape(.circle)
            .animation(Theme.Motion.pop, value: isWorking)
            .animation(Theme.Motion.quick, value: hasDraft)
        }
        .buttonStyle(.plain)
        .disabled(isBusy || (!isWorking && !hasDraft))
        .jfFeedback(.jfSelect, trigger: runs.count)
        .accessibilityLabel(isWorking ? Text("Stop") : Text("Send"))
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
                let started = try await store.start(agent, request: words)
                await refresh()
                open.insert(started)
            }
        }
    }

    // MARK: Loading

    private func toggle(_ run: AgentRun) {
        withAnimation(Theme.Motion.standard) {
            if open.contains(run.id) { open.remove(run.id) } else { open.insert(run.id) }
        }
        if steps[run.id] == nil { Task { await loadSteps(run.id) } }
    }

    private func refresh() async {
        guard let agent, let found = try? await store.runs(of: agent) else { return }
        withAnimation(Theme.Motion.standard) { runs = found.reversed() }
        for run in runs.suffix(3) where steps[run.id] == nil || run.status.isActive || run.status == .waiting {
            await loadSteps(run.id)
        }
        isLoaded = true
    }

    private func loadSteps(_ run: UUID, fresh: Bool = false) async {
        let have = fresh ? [] : (steps[run] ?? [])
        guard let more = try? await store.steps(of: run, after: have.last?.id ?? 0) else { return }
        if more.isEmpty, steps[run] != nil, !fresh { return }
        withAnimation(Theme.Motion.standard) { steps[run] = have + more }
    }

    /// Keeps the conversation fresh: every two seconds while the agent works, slower while it
    /// waits for an answer, every half minute otherwise (a scheduled run may start).
    private func follow() async {
        while !Task.isCancelled {
            await refresh()
            if AgentsStore.isSample { return }
            let pause: Double = isWorking ? 2 : isWaiting ? 6 : 30
            try? await Task.sleep(for: .seconds(pause))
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

/// The chip over the field when nothing is typed: the agent's task, one tap away. A small patch
/// of the agent's paint with the play mark drawn on it, and a soft band of the ring's colors that
/// drifts through it now and then.
private struct TaskSpark: View {
    let agent: Agent
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.s) {
                ZStack {
                    InkPatch(paint: agent.paint, variant: agent.variant + 1)
                        .frame(width: 26, height: 26)
                    GlyphIcon(.play, size: 12, weight: 2.2)
                        .foregroundStyle(agent.paint.deep)
                }
                Text("Do its task now")
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(Theme.ink)
            }
            .padding(.leading, 6)
            .padding(.trailing, Theme.Space.m)
            .frame(height: 38)
            .background {
                TimelineView(.animation(paused: reduceMotion)) { context in
                    let cycle = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4) / 4
                    let x = CGFloat(cycle) * 3 - 1
                    Capsule()
                        .fill(LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: AssistantRing.paintColors[0].opacity(0.16), location: 0.4),
                                .init(color: AssistantRing.paintColors[2].opacity(0.16), location: 0.5),
                                .init(color: AssistantRing.paintColors[3].opacity(0.16), location: 0.6),
                                .init(color: .clear, location: 1),
                            ],
                            startPoint: UnitPoint(x: x - 0.5, y: 0.5),
                            endPoint: UnitPoint(x: x + 0.5, y: 0.5)
                        ))
                        .opacity(reduceMotion ? 0 : 1)
                }
            }
            .glassEffect(.regular.interactive(), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Do its task now"))
    }
}

/// The top of the conversation: the portrait, the name, when it works, its task as a quoted
/// note, and what it can use as small painted marks.
private struct AgentIntro: View {
    let agent: Agent
    let isWorking: Bool
    let onEdit: () -> Void

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            AgentPortrait(agent: agent, size: 76, isWorking: isWorking)
            VStack(spacing: 4) {
                Text(verbatim: agent.name)
                    .font(.jfHeading2)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                HStack(spacing: 5) {
                    GlyphIcon(agent.schedule == nil ? .play : .clock, size: 12)
                    Text(verbatim: agent.enabled ? AgentText.schedule(agent.schedule) : String(localized: "Paused"))
                }
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
            }
            Button(action: onEdit) {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    Text(verbatim: agent.instructions)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: Theme.Space.s) {
                        ability(.sky, .fileText, agent.canWrite ? "Writes" : "Reads")
                        if agent.web { ability(.peach, .globe, "Web") }
                        ability(.honey, .code, "Code")
                        if !agent.memory.isEmpty { ability(.sage, .bookmark, "\(agent.memory.count)") }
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

    private func ability(_ paint: InkPaint, _ glyph: Glyph, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 5) {
            ZStack {
                InkPatch(paint: paint, variant: Int(glyph.rawValue.count) % 3, pooled: false, strength: 0.8)
                    .frame(width: 20, height: 20)
                GlyphIcon(glyph, size: 11, weight: 1.9)
                    .foregroundStyle(paint.deep)
            }
            Text(text)
                .font(.jfLabel.weight(.medium))
                .foregroundStyle(Theme.graphite)
        }
    }
}

// MARK: - A turn

/// One run in the conversation: what started it, and the agent's reply beside its small
/// portrait. Working, the reply is the live line; done, its words, the pages it made as cards,
/// and a quiet footer (its steps, undo, the time).
private struct AgentTurn: View {
    let agent: Agent
    let run: AgentRun
    let steps: [AgentStep]?
    let isOpen: Bool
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
                        StepTrail(steps: steps)
                            .transition(AnyTransition.opacity.combined(with: .offset(y: -6)).jfMotion())
                    }
                    if !run.status.isActive { footer }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 3)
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
            LiveLine(step: steps?.last(where: { $0.kind == .tool || $0.kind == .thinking }), since: run.createdAt ?? .now, isOpen: isOpen, onToggle: onToggle)
        case .waiting:
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                JotText(text: steps?.last(where: { $0.kind == .question })?.detail ?? String(localized: "Waiting for your answer"))
                Label { Text("Waiting for your answer") } icon: { GlyphIcon(.reply, size: 12) }
                    .font(.jfLabel.weight(.medium))
                    .foregroundStyle(InkPaint.honey.deep)
                    .padding(.horizontal, Theme.Space.s + 2)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(InkPaint.honey.fill.opacity(0.35)))
            }
        case .done:
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                JotText(text: run.summary ?? String(localized: "Done"))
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

    /// The pages it made or changed, as small painted cards.
    @ViewBuilder
    private var made: some View {
        let cards = (steps ?? []).filter { $0.kind == .tool && !$0.failed && ["create_page", "append_to_page", "replace_page_content", "rename_page", "add_task"].contains($0.tool ?? "") }
        let isUndone = (steps ?? []).contains { $0.kind == .undone }
        if !cards.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(cards.prefix(6).enumerated()), id: \.element.id) { index, step in
                    HStack(spacing: Theme.Space.s) {
                        InkBadge(paint: step.tool == "add_task" ? .sage : step.tool == "create_page" ? .sky : .peach,
                                 glyph: step.tool == "add_task" ? .listTodo : step.tool == "create_page" ? .filePlus : .pencil,
                                 size: 30, variant: index, isFaded: isUndone)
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

/// The agent's small portrait beside its reply: its patch and icon; a ring of the ring's paint
/// runs round it while it works.
private struct AgentAvatar: View {
    let agent: Agent
    let isWorking: Bool

    var body: some View {
        ZStack {
            InkPatch(paint: agent.paint, variant: agent.variant, pooled: false)
                .frame(width: 28, height: 28)
            AgentIcon(icon: agent.icon, size: 13)
                .foregroundStyle(agent.paint.deep)
            if isWorking {
                AssistantRing(.thinking, size: 38)
                    .transition(.opacity)
            }
        }
        .frame(width: 34, height: 34)
        .animation(Theme.Motion.standard, value: isWorking)
        .accessibilityHidden(true)
    }
}

/// While it works: what it's doing right now, in words a band of watercolor drifts through, and
/// how long it has been at it. A tap opens every step under it.
private struct LiveLine: View {
    let step: AgentStep?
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
                        .contentTransition(.opacity)
                        .id(words)
                        .transition(AnyTransition.opacity.combined(with: .offset(y: 6)).jfMotion())
                }
                ElapsedTime(since: since)
                GlyphIcon(.chevronDown, size: 11)
                    .foregroundStyle(Theme.graphite)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                Spacer(minLength: 0)
            }
            .frame(minHeight: 28)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .animation(Theme.Motion.standard, value: words)
    }

    private var words: String {
        guard let step else { return String(localized: "Getting started…") }
        return step.kind == .thinking ? String(localized: "Thinking…") : AgentText.tool(step)
    }
}

/// Every step of a run, as a fine trail: a dot of paint per step on a thread of ink, its icon and
/// its words; its thinking in gray, open on a tap.
private struct StepTrail: View {
    let steps: [AgentStep]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(steps.filter { $0.kind == .tool || $0.kind == .thinking || $0.kind == .answer }) { step in
                TrailRow(step: step)
                    .transition(AnyTransition.opacity.combined(with: .offset(y: 6)).jfMotion())
            }
        }
        .padding(.leading, 2)
    }
}

private struct TrailRow: View {
    let step: AgentStep
    @State private var isOpen = false

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s) {
            VStack(spacing: 0) {
                ZStack {
                    Circle().fill(paint.fill.opacity(step.kind == .thinking ? 0.25 : 0.55))
                    GlyphIcon(glyph, size: 10, weight: 1.9)
                        .foregroundStyle(step.kind == .thinking ? Theme.graphite : paint.deep)
                }
                .frame(width: 20, height: 20)
                Rectangle()
                    .fill(Theme.line)
                    .frame(width: 1)
                    .frame(maxHeight: .infinity)
            }
            Group {
                if step.kind == .thinking {
                    Button { withAnimation(Theme.Motion.standard) { isOpen.toggle() } } label: {
                        Text(verbatim: step.detail ?? "")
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
                            .foregroundStyle(step.failed ? Theme.graphite : Theme.ink2)
                            .strikethrough(step.failed, color: Theme.graphite)
                        if step.failed, let detail = step.detail {
                            Text(verbatim: detail).font(.jfLabel).foregroundStyle(Theme.graphite)
                        }
                    }
                }
            }
            .font(.jfSecondary)
            .padding(.top, 1)
            .padding(.bottom, Theme.Space.s)
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var paint: InkPaint {
        switch step.tool ?? "" {
        case "search_pages", "recent_pages", "read_page", "create_page": .sky
        case "open_tasks", "add_task", "complete_task", "remember", "forget": .sage
        case "code": .honey
        default: .peach
        }
    }

    private var glyph: Glyph {
        if step.kind == .thinking { return .brain }
        if step.kind == .answer { return .reply }
        switch step.tool ?? "" {
        case "search_pages", "recent_pages": return .searchSoft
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
        kind == .tool && !failed && ["create_page", "append_to_page", "replace_page_content", "rename_page", "add_task", "complete_task"].contains(tool ?? "")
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
