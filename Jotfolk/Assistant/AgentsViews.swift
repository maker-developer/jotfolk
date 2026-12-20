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
struct AgentMark: View {
    let icon: String?
    var glyph: Glyph = .sparkle
    var size: CGFloat = 34

    var body: some View {
        Group {
            if let icon, GlyphCatalog.icon(named: icon) != nil || Glyph(named: icon) != nil || icon.unicodeScalars.contains(where: \.properties.isEmojiPresentation) {
                PageIconView(icon, size: size * 0.5)
            } else if let icon, let named = Glyph.allCases.first(where: { "\($0)" == icon }) {
                GlyphIcon(named, size: size * 0.5)
            } else {
                GlyphIcon(glyph, size: size * 0.5)
            }
        }
        .foregroundStyle(Theme.ink)
        .frame(width: size, height: size)
        .background(Circle().fill(Theme.ink.opacity(0.06)))
    }
}

private struct AgentRow: View {
    let agent: Agent
    let run: AgentRun?

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            AgentMark(icon: agent.icon)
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

// MARK: - Agent

struct AgentDetailView: View {
    let id: UUID
    @State private var store = AgentsStore.shared
    @State private var runs: [AgentRun] = []
    @State private var isEditing = false
    @State private var isAsking = false
    @State private var request = ""
    @State private var confirmDelete = false
    @State private var failure: String?
    @State private var isBusy = false
    @Environment(\.dismiss) private var dismiss

    private var agent: Agent? { store.agents.first { $0.id == id } }

    var body: some View {
        Group {
            if let agent {
                content(agent)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.paper)
        .navigationTitle(Text(verbatim: agent?.name ?? ""))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if let agent {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { isEditing = true } label: { Label("Edit", glyph: .pencil) }
                        Button {
                            var changed = agent
                            changed.enabled.toggle()
                            perform { try await store.save(changed, isNew: false) }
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
        .sheet(isPresented: $isEditing) {
            if let agent { AgentEditor(agent: agent) }
        }
        .alert("Run Now", isPresented: $isAsking) {
            TextField("Anything extra this time? (optional)", text: $request)
            Button("Run") { start() }
            Button("Cancel", role: .cancel) {}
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
        .alert("Agents", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: failure ?? "")
        }
        .task(id: store.latest[id]?.status) { await loadRuns() }
    }

    private func content(_ agent: Agent) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                HStack(spacing: Theme.Space.m) {
                    AgentMark(icon: agent.icon, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: agent.name)
                            .font(.jfHeading3)
                            .foregroundStyle(Theme.ink)
                        Text(verbatim: agent.enabled ? AgentText.schedule(agent.schedule) : String(localized: "Paused"))
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                    }
                }

                Button { isAsking = true } label: {
                    Label("Run Now", glyph: .play)
                        .labelStyle(.titleAndIcon)
                        .font(.jfBody.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(Theme.ink)
                .disabled(isBusy || store.latest[agent.id]?.status.isActive == true || store.latest[agent.id]?.status == .waiting)

                card(title: "Task") {
                    Text(verbatim: agent.instructions)
                        .font(.jfBody)
                        .foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                }

                card(title: "What it can do") {
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        ability(.fileText, agent.canWrite
                                ? (agent.writeRoot == nil ? String(localized: "Reads and writes your pages") : String(localized: "Reads your pages; writes only in its project"))
                                : String(localized: "Reads your pages, doesn't change them"))
                        ability(.globe, agent.web ? String(localized: "Searches the web") : String(localized: "Doesn't use the web"))
                        ability(.code, String(localized: "Runs code for numbers and tables"))
                    }
                }

                if !agent.memory.isEmpty {
                    card(title: "What it remembers") {
                        VStack(alignment: .leading, spacing: Theme.Space.xs) {
                            ForEach(Array(agent.memory.enumerated()), id: \.offset) { _, note in
                                Text(verbatim: "· " + note)
                                    .font(.jfSecondary)
                                    .foregroundStyle(Theme.ink2)
                            }
                        }
                    }
                }

                if !runs.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        Text("Runs")
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                        VStack(spacing: 0) {
                            ForEach(runs) { run in
                                NavigationLink(value: AgentRoute.run(agent: agent.id, run: run.id)) {
                                    RunRow(run: run)
                                }
                                .buttonStyle(.pressableRow)
                                if run.id != runs.last?.id { Divider().padding(.leading, Theme.Space.m) }
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.card))
                    }
                }
            }
            .padding(Theme.Space.l)
        }
        .refreshable { await loadRuns() }
    }

    private func card<Content: View>(title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(title)
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.Space.m)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.card))
        }
    }

    private func ability(_ glyph: Glyph, _ text: String) -> some View {
        HStack(spacing: Theme.Space.s) {
            GlyphIcon(glyph, size: 16)
                .foregroundStyle(Theme.ink)
            Text(verbatim: text)
                .font(.jfSecondary)
                .foregroundStyle(Theme.ink2)
        }
    }

    private func loadRuns() async {
        guard let agent else { return }
        if let found = try? await store.runs(of: agent) { runs = found }
    }

    private func start() {
        guard let agent else { return }
        let extra = request
        request = ""
        perform {
            try await store.start(agent, request: extra)
            await loadRuns()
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

private struct RunRow: View {
    let run: AgentRun

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: (run.createdAt ?? .now).formatted(date: .abbreviated, time: .shortened))
                    .font(.jfSecondary.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Text(verbatim: AgentText.status(run))
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            if run.status.isActive {
                InkThinkingCube(size: 14).foregroundStyle(Theme.ink2)
            }
            GlyphIcon(.chevronRight, size: 14)
                .foregroundStyle(Theme.graphite.opacity(0.6))
        }
        .padding(Theme.Space.m)
        .contentShape(.rect)
    }
}

// MARK: - Run

/// One run: what it is doing, step by step, as it works; its question, its result, and undo.
struct AgentRunView: View {
    let agentID: UUID
    let runID: UUID
    @State private var store = AgentsStore.shared
    @State private var run: AgentRun?
    @State private var steps: [AgentStep] = []
    @State private var answer = ""
    @State private var failure: String?
    @State private var confirmUndo = false
    @State private var isBusy = false
    @FocusState private var answering: Bool

    private var agent: Agent? { store.agents.first { $0.id == agentID } }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    if let run, !run.request.isEmpty {
                        Text(verbatim: run.request)
                            .font(.jfBody)
                            .foregroundStyle(Theme.ink)
                            .padding(Theme.Space.m)
                            .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.accentWash))
                    }
                    ForEach(steps) { step in
                        StepRow(step: step)
                            .id(step.id)
                    }
                    if let run, run.status.isActive {
                        HStack(spacing: Theme.Space.s) {
                            InkThinkingCube(size: 16).foregroundStyle(Theme.ink2)
                            Text(verbatim: AgentText.status(run))
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.graphite)
                        }
                        .id("working")
                    }
                    if let run, run.status == .failed, let error = run.error, !steps.contains(where: { $0.kind == .error }) {
                        Text(verbatim: error)
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.ink2)
                    }
                    if let run {
                        Text(verbatim: usage(run))
                            .font(.jfLabel)
                            .foregroundStyle(Theme.graphite.opacity(0.8))
                            .padding(.top, Theme.Space.s)
                    }
                }
                .padding(Theme.Space.l)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: steps.count) {
                withAnimation(Theme.Motion.standard) { proxy.scrollTo(steps.last?.id, anchor: .bottom) }
            }
        }
        .background(Theme.paper)
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if run?.status == .waiting { answerBar }
        }
        .navigationTitle(Text(verbatim: agent?.name ?? ""))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if let run {
                ToolbarItem(placement: .primaryAction) {
                    if run.status.isActive || run.status == .waiting {
                        Button("Stop") { perform { try await store.stop(runID) } }
                            .disabled(isBusy)
                    } else if run.status != .queued, steps.contains(where: \.changesPages), !steps.contains(where: { $0.kind == .undone }) {
                        Button { confirmUndo = true } label: { Label("Undo", glyph: .undo) }
                            .disabled(isBusy)
                    }
                }
            }
        }
        .alert("Undo this run?", isPresented: $confirmUndo) {
            Button("Undo", role: .destructive) { perform { try await store.undo(runID) } }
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

    private var answerBar: some View {
        HStack(spacing: Theme.Space.s) {
            TextField("Your answer", text: $answer, axis: .vertical)
                .font(.jfBody)
                .lineLimit(1...5)
                .focused($answering)
                .padding(.horizontal, Theme.Space.m)
                .padding(.vertical, Theme.Space.s)
                .glassEffect(.regular, in: .rect(cornerRadius: 22))
            Button {
                let text = answer.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return }
                answer = ""
                answering = false
                perform { try await store.answer(runID, text) }
            } label: {
                GlyphIcon(.send, size: 18)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .tint(Theme.ink)
            .disabled(isBusy || answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel(Text("Send"))
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.s)
    }

    private func usage(_ run: AgentRun) -> String {
        let tokens = (run.inputTokens + run.outputTokens).formatted(.number.notation(.compactName))
        return String(localized: "\(run.steps) steps · \(tokens) tokens")
    }

    /// Keeps the run and its steps fresh while it works, every two seconds; slower while it
    /// waits for the person; not at all once it is over.
    private func follow() async {
        while !Task.isCancelled {
            if let fresh = await store.refreshRun(runID) { run = fresh }
            if let more = try? await store.steps(of: runID, after: steps.last?.id ?? 0), !more.isEmpty {
                withAnimation(Theme.Motion.standard) { steps.append(contentsOf: more) }
            }
            guard let run, !run.status.isOver, !AgentsStore.isSample else { return }
            try? await Task.sleep(for: .seconds(run.status == .waiting ? 6 : 2))
        }
    }

    private func perform(_ work: @escaping () async throws -> Void) {
        isBusy = true
        Task {
            do {
                try await work()
                if let fresh = await store.refreshRun(runID) { run = fresh }
                if let more = try? await store.steps(of: runID, after: steps.last?.id ?? 0) { steps.append(contentsOf: more) }
                if run?.status.isActive == true || run?.status == .waiting { Task { await follow() } }
            } catch {
                failure = AgentsStore.message(error)
            }
            isBusy = false
        }
    }
}

private extension AgentStep {
    var changesPages: Bool {
        kind == .tool && !failed && ["create_page", "append_to_page", "replace_page_content", "rename_page", "add_task", "complete_task"].contains(tool ?? "")
    }
}

private struct StepRow: View {
    let step: AgentStep
    @State private var isOpen = false

    var body: some View {
        switch step.kind {
        case .thinking:
            Button { withAnimation(Theme.Motion.standard) { isOpen.toggle() } } label: {
                HStack(alignment: .top, spacing: Theme.Space.s) {
                    GlyphIcon(.brain, size: 16).foregroundStyle(Theme.graphite)
                    Text(verbatim: step.detail ?? "")
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(isOpen ? nil : 2)
                        .multilineTextAlignment(.leading)
                }
            }
            .buttonStyle(.plain)
        case .tool:
            HStack(alignment: .top, spacing: Theme.Space.s) {
                GlyphIcon(glyph, size: 16).foregroundStyle(step.failed ? Theme.graphite : Theme.ink)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: AgentText.tool(step))
                        .font(.jfSecondary)
                        .foregroundStyle(step.failed ? Theme.graphite : Theme.ink)
                        .strikethrough(step.failed, color: Theme.graphite)
                    if step.failed, let detail = step.detail {
                        Text(verbatim: detail).font(.jfLabel).foregroundStyle(Theme.graphite)
                    }
                }
            }
        case .message:
            Text(verbatim: step.detail ?? "")
                .font(.jfBody)
                .foregroundStyle(Theme.ink)
                .textSelection(.enabled)
        case .question:
            bubble(glyph: .helpCircle, title: "Question", text: step.detail ?? "", fill: Theme.accentWash)
        case .answer:
            bubble(glyph: .reply, title: "Your answer", text: step.detail ?? "", fill: Theme.ink.opacity(0.05))
        case .done:
            bubble(glyph: .checkCircle, title: "Done", text: step.detail ?? "", fill: Theme.card)
        case .error:
            bubble(glyph: .info, title: "Couldn't finish", text: step.detail ?? "", fill: Theme.card)
        case .undone:
            bubble(glyph: .undo, title: "Undone", text: String(localized: "What this run changed went back as it was."), fill: Theme.card)
        }
    }

    private var glyph: Glyph {
        switch step.tool ?? "" {
        case "search_pages", "recent_pages": .searchSoft
        case "read_page": .fileText
        case "open_tasks", "add_task", "complete_task": .listTodo
        case "create_page": .filePlus
        case "append_to_page", "replace_page_content", "rename_page": .pencil
        case "remember", "forget": .bookmark
        case "web_search": .globe
        case "code": .code
        default: .sparkle
        }
    }

    private func bubble(glyph: Glyph, title: LocalizedStringKey, text: String, fill: Color) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Label { Text(title) } icon: { GlyphIcon(glyph, size: 16) }
                .font(.jfSecondary.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Text(verbatim: text)
                .font(.jfBody)
                .foregroundStyle(Theme.ink)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Space.m)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(fill))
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
