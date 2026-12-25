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
    /// The runs whose steps were asked for.
    @State private var open: Set<UUID> = []
    /// The last step each run had when first seen: later ones arrive with their animation.
    @State private var baseline: [UUID: Int] = [:]
    /// Runs that finished while watched: their reply writes itself in.
    @State private var justFinished: Set<UUID> = []
    @State private var finishes = 0
    @State private var sendCount = 0
    /// The newest words are kept in view, until the person scrolls up to read.
    @State private var isFollowing = true
    /// On its way back to something that was said: whatever moves meanwhile isn't them going to the end.
    @State private var isReturning = false
    @State private var isAtEnd = true
    /// Within a couple of lines of the end.
    @State private var isNearEnd = true
    @State private var isPersonScrolling = false
    /// How far back it's been read, whether there's more, and whether more is on its way.
    @State private var reach = 30
    @State private var hasOlder = false
    @State private var isReachingBack = false
    /// What they came back to, in light for a moment.
    @State private var lit: UUID?
    @State private var draft = ""
    @State private var undoing: AgentRun?
    @State private var failure: String?
    @State private var isBusy = false
    @State private var isLoaded = false
    @State private var isPickingPage = false
    @State private var isPickingPhotos = false
    @State private var isImporting = false
    @State private var isShowingAdd = false
    @State private var isShowingDetails = false
    /// What goes with the next message.
    @State private var tray = AttachmentTray()
    @State private var dictation = Dictation()
    /// The answers given so far in a quiz the agent set.
    @State private var quizAnswers: [StudyAnswer] = []
    @FocusState private var isFocused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppModel.self) private var appModel

    private var agent: Agent? { store.agents.first { $0.id == id } }
    private var latest: AgentRun? { runs.last }
    /// What it does in the app is work too: only a question of its own is waiting for the person.
    private var isWorking: Bool { latest.map { $0.status.isActive || ($0.status == .waiting && !store.asksPerson($0)) } ?? false }
    private var isWaiting: Bool { latest.map(store.asksPerson) ?? false }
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
        // Felt as it's sent and as the answer arrives, and nothing else.
        .jfFeedback(.jfReceive, trigger: finishes)
        .jfFeedback(.jfSend, trigger: sendCount)
        .task { await follow() }
        .task { await JotCall.shared.look() }
        .task(id: JotCall.shared.isOn(with: id)) { await store.readCalls(of: id) }
        // Emptied, here or on another device.
        .onChange(of: Crew.shared.clearedAt(id)) { Task { await refresh() } }
        .sheet(isPresented: $isShowingDetails) { if let agent { AgentSheet(.agent(agent)) } }
        .onChange(of: appModel.handedPages, initial: true) { _, pages in
            guard appModel.openAgentID == id, !pages.isEmpty else { return }
            appModel.handedPages = []
            pages.forEach(mention)
        }
        #if os(iOS)
        .onChange(of: appModel.handedGuests.count, initial: true) {
            guard appModel.openAgentID == id, !appModel.handedGuests.isEmpty else { return }
            let words = tray.take(appModel.handedGuests)
            appModel.handedGuests = []
            if !words.isEmpty { draft = draft.isEmpty ? words : draft + " " + words }
            isFocused = true
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { appModel.carry.threadPlace = $0 }
        #endif
        .sheet(isPresented: $isPickingPage) { JotPagePicker(current: nil) { id in mention(id) } }
        .modifier(AttachmentPickers(tray: tray, isShowingAdd: $isShowingAdd, isPickingPage: $isPickingPage, isPickingPhotos: $isPickingPhotos, isImporting: $isImporting,
                                    onAdd: { isFocused = true }))
        #if DEBUG
        .task {
            let arguments = ProcessInfo.processInfo.arguments
            try? await Task.sleep(for: .milliseconds(900))
            if arguments.contains("-details") { isShowingDetails = true }
            if arguments.contains("-addSheet") { isShowingAdd = true }
            if arguments.contains("-asked"), store.latest[id] == nil, let agent { send(agent, text: JotScript.question) }
            if let at = arguments.firstIndex(of: "-attached"), at + 1 < arguments.count, let photos = Int(arguments[at + 1]), store.latest[id] == nil || !arguments.contains("-sendAttached") {
                tray.sample(photos: photos, pdf: !arguments.contains("-noPDF"))
                while tray.isReading { try? await Task.sleep(for: .milliseconds(100)) }
                if arguments.contains("-sendAttached"), let agent { send(agent, text: arguments.contains("-noWords") ? "" : JotScript.isOn ? JotScript.question : "Léelo y arregla Ideas") }
            }
        }
        #endif
        // What iOS had told about it has been seen.
        .onAppear { AgentNotices.clear(id) }
        .onChange(of: [latest?.id.uuidString ?? "", latest?.status.rawValue ?? "", "\(appModel.stage.showsThread(of: id))"], initial: true) {
            if appModel.stage.showsThread(of: id), let latest, latest.status.isOver { ThreadsRead.shared.saw(id, latest.id.uuidString) }
        }
        // Words left for its field from elsewhere.
        .onChange(of: appModel.composerFocusRequest) {
            guard let words = appModel.composerDraft else { return }
            appModel.composerDraft = nil
            draft = draft.isEmpty ? words : draft + "\n" + words
            isFocused = true
        }
        // What it does is seen as it does it, not at the next look.
        .onChange(of: latestBeat) { Task { await refresh() } }
        // What it's asked from elsewhere, on a call or over a web page, is part of its thread at once.
        .onChange(of: store.latest[id].map { [$0.id.uuidString, $0.status.rawValue] }) { Task { await refresh() } }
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
            // Its icon and name on glass, like a chat's name, level with the buttons beside it: touched,
            // how it's called, how it looks and how it sounds.
            ToolbarItem(placement: .principal) { nameButton(agent) }
                .sharedBackgroundVisibility(.hidden)
            #if os(iOS)
            ToolbarItem(placement: .topBarTrailing) { CallButton(id: agent.id) }
                .sharedBackgroundVisibility(.hidden)
            #endif
        }
    }

    private func nameButton(_ agent: Agent) -> some View {
        Button { isShowingDetails = true } label: { nameCapsule(agent).modifier(CallBubble(id: agent.id)) }
            .buttonStyle(.plain)
            .modifier(AgentSwipe())
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text("Details"))
    }

    private func nameCapsule(_ agent: Agent) -> some View {
        HStack(spacing: 8) {
            AgentFace(agent.look, mood: agent.mood(latest), size: 26)
            let name = Text(verbatim: agent.name)
                .font(.jfSecondary.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            // In the side panel it has only what the buttons leave.
            if isPanel { name } else { name.frame(maxWidth: 200).fixedSize(horizontal: true, vertical: false) }
        }
        .modifier(BarTitleCapsule())
        .accessibilityElement(children: .combine)
        .contentTransition(.opacity)
        .animation(Theme.Motion.standard, value: agent.name)
    }

    /// The same as Jot's in the side panel.
    private var header: some View {
        HStack(spacing: Theme.Space.xs) {
            Button { appModel.isAssistantDrawerOpen.toggle() } label: { ChatSymbol("text.alignleft", size: GlyphStroke.controlSize) }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .tint(Theme.ink)
                .accessibilityLabel(Text("Agents"))
            Spacer(minLength: 0)
            if let agent { nameButton(agent) }
            Spacer(minLength: 0)
            CallButton(id: id).frame(minWidth: Theme.Control.large, minHeight: Theme.Control.large)
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.top, Theme.Space.m)
        .padding(.bottom, Theme.Space.s)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { JotCall.shared.rooms[id] = $0 }
        .onDisappear { JotCall.shared.rooms[id] = nil }
    }

    /// What there is in the thread, in its order: what was asked and done, and the calls.
    private enum Entry: Identifiable {
        case run(AgentRun), call(AgentCall)
        var id: UUID { switch self { case .run(let run): run.id; case .call(let call): call.id } }
        var date: Date { switch self { case .run(let run): run.createdAt ?? .now; case .call(let call): call.createdAt ?? .now } }
    }
    private var entries: [Entry] {
        let calls = store.calls[id] ?? []
        // With no more than these runs read, a call from before them would stand alone at the top.
        let first = runs.first?.createdAt ?? .distantPast
        return (runs.map(Entry.run) + calls.filter { runs.count < 30 || ($0.createdAt ?? .now) > first }.map(Entry.call)).sorted { $0.date < $1.date }
    }

    /// Each with its day, when it's the first thing on it.
    private var rows: [(entry: Entry, day: Date?)] {
        let entries = entries
        return Array(zip(entries, DayMark.days(entries.map(\.date)))).map { (entry: $0, day: $1) }
    }

    private func isOpen(_ run: AgentRun) -> Bool { open.contains(run.id) }

    private func turn(_ agent: Agent, _ run: AgentRun) -> some View {
        AgentTurn(
            agent: agent,
            run: run,
            steps: steps[run.id],
            freshAfter: baseline[run.id] ?? Int.max,
            isOpen: isOpen(run),
            isFresh: justFinished.contains(run.id),
            isLast: run.id == runs.last?.id,
            onToggle: { toggle(run) },
            onUndo: { undoing = run },
            onEdit: {
                draft = run.request
                isFocused = true
            }
        )
    }

    private static let arrival = AnyTransition.opacity.combined(with: .offset(y: 16)).combined(with: .scale(scale: 0.98, anchor: .bottom)).jfMotion()

    /// One with nothing to take care of yet says what it could; the others start like Jot.
    private func beginning(_ agent: Agent) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            ThreadGreeting(look: agent.look, mood: agent.mood(latest), title: agent.isNew ? "What do I take care of?" : "What shall we do?",
                           line: agent.isNew ? String(localized: "Tell me once, and I'll go on by myself.") : agent.instructions)
                .jfArrival(0)
            SuggestionRows(rows: agent.isNew ? SuggestionRows.Row.jobs : appModel.assistant.suggestions.map { .init(title: $0.title, symbol: $0.symbol, prompt: $0.prompt) }) { words in
                if words.hasSuffix(" ") {
                    draft = words
                    isFocused = true
                } else { send(agent, text: words) }
            }
            .frame(maxWidth: ChatInk.readingWidth)
        }
        .frame(maxWidth: .infinity)
        .modifier(ThreadMiddle())
        .onAppear { appModel.assistant.refreshSuggestions(context: modelContext) }
    }

    private func thread(_ agent: Agent) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    // Before the first message: who it is and what to say, as Jot's begins.
                    if runs.isEmpty && isLoaded && store.calls[agent.id]?.isEmpty != false {
                        beginning(agent).transition(.opacity)
                    }
                    if isReachingBack { ProgressView().controlSize(.small).frame(maxWidth: .infinity).transition(.opacity) }
                    ForEach(rows, id: \.entry.id) { row in
                        VStack(alignment: .leading, spacing: Theme.Space.xl) {
                            if let day = row.day { DayMark(day: day) }
                            switch row.entry {
                            case .run(let run): turn(agent, run)
                            case .call(let call):
                                CallRow(note: CallNote(seconds: call.seconds, lines: call.lines.map { CallNote.Line(isPerson: $0.isPerson, text: $0.text) }), name: agent.name, look: agent.look)
                            }
                        }
                        .modifier(FoundLight(isOn: lit == row.entry.id))
                        .transition(Self.arrival)
                    }
                    if let words = store.queued[agent.id] {
                        QueuedBubble(text: words, files: store.filesQueued(for: agent.id).map { AssistantModel.Attachment($0) }, isHeld: !isWorking && !isWaiting, onEdit: {
                            guard let queued = store.unqueue(agent.id) else { return }
                            draft = draft.isEmpty ? queued.words : queued.words + "\n" + draft
                            tray.restore(queued.files)
                            isFocused = true
                        }, onRemove: { _ = store.unqueue(agent.id) }, onSend: isWorking || isWaiting ? nil : { sendQueuedNow(agent) })
                            .transition(.asymmetric(insertion: AnyTransition.opacity.combined(with: .offset(y: 30)).combined(with: .scale(scale: 0.92, anchor: .bottomTrailing)).jfMotion(), removal: .identity))
                    }
                }
                .frame(maxWidth: ChatInk.readingWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Theme.Space.l)
                .padding(.vertical, Theme.Space.l)
                .animation(Theme.Motion.standard, value: entries.map(\.id))
                .animation(Theme.Motion.standard, value: store.queued[agent.id])
                .id(Self.whole)
            }
            .defaultScrollAnchor(runs.isEmpty ? .top : .bottom, for: .initialOffset)
            // What comes before is added over what's being read, which stays where it is.
            .defaultScrollAnchor(isFollowing || isReachingBack ? .bottom : nil, for: .sizeChanges)
            .scrollDismissesKeyboard(.interactively)
            .onScrollPhaseChange { old, new in
                isPersonScrolling = new.isPersons
                if old.isPersons || new.isPersons { isFollowing = isAtEnd }
                // Let go a line or two from the end: it's the end they wanted.
                if new == .idle, isNearEnd, !isFollowing, isWorking { goToEnd(proxy) }
            }
            .onScrollGeometryChange(for: Bool.self) { $0.distanceFromEnd <= 130 } action: { _, isNear in isNearEnd = isNear }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top < 240 } action: { _, isNear in
                if isNear, isPersonScrolling || !isFollowing { Task { await reachBack() } }
            }
            .onChange(of: appModel.threadSpot, initial: true) { _, spot in
                if let spot, spot.agent == id { Task { await goBack(to: spot, proxy) } }
            }
            .onScrollGeometryChange(for: Bool.self) { $0.distanceFromEnd <= 24 } action: { _, isEnd in
                isAtEnd = isEnd
                // Only the person's own scrolling stops it; new words arriving don't.
                if isPersonScrolling || (isEnd && !isReturning) { isFollowing = isEnd }
            }
            // What grows all at once, like several pictures, can leave the end out of sight.
            .task(id: isAtEnd) {
                // Until it's there: told twice at once, a scroll view may do neither.
                for _ in 0..<4 {
                    try? await Task.sleep(for: .milliseconds(450))
                    guard !Task.isCancelled, !isAtEnd, isFollowing, !isPersonScrolling, !entries.isEmpty else { return }
                    goToEnd(proxy)
                }
            }
            .overlay(alignment: .bottom) {
                if !isFollowing, !isAtEnd, !entries.isEmpty {
                    JumpToLatest(doing: hasDock ? nil : appModel.partner(id).doing, isFollowing: isFollowing) { goToEnd(proxy) }
                }
            }
            .animation(Theme.Motion.quick, value: isFollowing || isAtEnd)
            // What's just been said is there to be seen, wherever they were reading.
            .onChange(of: sendCount) { goToEnd(proxy) }
            #if DEBUG
            .task {
                guard ProcessInfo.processInfo.arguments.contains("-scrolledUp") else { return }
                try? await Task.sleep(for: .milliseconds(1500))
                isFollowing = false
                if let first = entries.first { withAnimation { proxy.scrollTo(first.id, anchor: .top) } }
            }
            #endif
            .onChange(of: runs.last?.id) { old, _ in
                // The first load lands at the newest turn; later turns glide in.
                if old == nil {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(60))
                        proxy.scrollTo(Self.whole, anchor: .bottom)
                    }
                } else if isFollowing {
                    withAnimation(Theme.Motion.standard) { proxy.scrollTo(Self.whole, anchor: .bottom) }
                }
            }
            // While it works, the view follows each new step down, like a camera on the work.
            .onChange(of: latest.flatMap { steps[$0.id]?.count }) {
                guard isFollowing, let latest, isOpen(latest) || latest.status.isOver else { return }
                withAnimation(Theme.Motion.gentle) { proxy.scrollTo(Self.whole, anchor: .bottom) }
            }
            .onChange(of: store.queued[agent.id]) { _, words in
                if words != nil, isFollowing { withAnimation(Theme.Motion.standard) { proxy.scrollTo(Self.whole, anchor: .bottom) } }
            }
            .onChange(of: latest?.status) {
                if isFollowing { withAnimation(Theme.Motion.gentle) { proxy.scrollTo(Self.whole, anchor: .bottom) } }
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
            .modifier(FieldGround())
        }
        .animation(Theme.Motion.standard, value: pendingRequest)
        // The words soften under the bars, the system's own way, as in a chat: no band.
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectStyle(.soft, for: .bottom)
    }

    /// All that's been said, by its name.
    private static let whole = "thread"

    private func goToEnd(_ proxy: ScrollViewProxy) {
        isFollowing = true
        withAnimation(reduceMotion ? nil : Theme.Motion.quick) { proxy.scrollTo(Self.whole, anchor: .bottom) }
    }

    /// The web page it's on has its place by the field, and says what's being done there.
    private var hasDock: Bool {
        #if os(iOS)
        JotBrowser.shared.size == .small && (JotBrowser.shared.window == nil || JotBrowser.shared.window === appModel)
        #else
        false
        #endif
    }

    // MARK: Composer

    /// The field, the same as the chat's: one capsule of Liquid Glass floating over the
    /// conversation (+, the words, the ink circle), the words softening as they pass under it.
    /// Writing opens it into a card; the circle is the microphone at rest, the arrow once there
    /// are words, and stop while the agent works.
    private func composer(_ agent: Agent) -> some View {
        VStack(spacing: Theme.Space.s) {
            #if os(iOS)
            // The web page it's on, small, has its place here and not over the words.
            if hasDock {
                BrowserDock(browser: .shared).transition(AnyTransition.opacity.combined(with: .offset(y: 16)).jfMotion())
            }
            #endif
            field(agent)
        }
        .padding(.horizontal, 20)
        .padding(.top, Theme.Space.s)
        .padding(.bottom, Theme.Space.s)
        .frame(maxWidth: ChatInk.readingWidth + 40)
        .frame(maxWidth: .infinity)
        .animation(Theme.Motion.standard, value: isComposing)
        .animation(Theme.Motion.standard, value: tray.items)
        #if os(iOS)
        .animation(Theme.Motion.standard, value: JotBrowser.shared.size)
        #endif
    }

    private func field(_ agent: Agent) -> some View {
        VStack(spacing: 0) {
            if !tray.items.isEmpty { AttachmentShelf(tray: tray).transition(.opacity) }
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
        }
        .glassEffect(.regular.tint(Theme.page.opacity(0.35)).interactive(),
                     in: .rect(cornerRadius: Self.restHeight / 2, style: .continuous))
    }

    private static let inset: CGFloat = 6
    private static let restHeight: CGFloat = 40 + 6 * 2

    private var hasDraft: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var isComposing: Bool { isFocused || !draft.isEmpty || !tray.items.isEmpty }

    private func placeholder(_ agent: Agent) -> String {
        if isWorking { return String(localized: "\(agent.name) is working…") }
        return isWaiting ? String(localized: "Answer \(agent.name)…") : String(localized: "Message \(agent.name)…")
    }

    /// + : the same as Jot's: photos, the camera, files, and a page to look at.
    @ViewBuilder
    private var addMenu: some View {
        let plus = ChatSymbol("plus", size: 22.5, weight: .regular)
            .foregroundStyle(Theme.ink2)
            .frame(width: 40, height: 40)
            .contentShape(.circle)
        #if os(iOS)
        Button { isShowingAdd = true } label: { plus }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text("Add"))
        #else
        Menu {
            Button { isPickingPage = true } label: { Label("Choose a Page", glyph: .fileText) }
            Button { isImporting = true } label: { Label("Attach PDF", glyph: .paperclip) }
            Button { isPickingPhotos = true } label: { Label("Attach Photos", glyph: .image) }
        } label: { plus }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("Add"))
        #endif
    }

    private func mention(_ id: UUID) {
        guard let page = PageRepository(context: modelContext).page(with: id) else { return }
        let named = "“\(page.displayTitle)” (page \(id.uuidString.lowercased()))"
        draft = draft.isEmpty ? named + " " : draft.trimmingCharacters(in: .whitespaces) + " " + named + " "
        isFocused = true
    }

    private enum Primary: Equatable { case dictate, listening, send, stop }

    private var primaryKind: Primary {
        if dictation.state == .listening || dictation.state == .starting { return .listening }
        // At work it can be stopped, or told something else for when it finishes.
        if hasDraft || !tray.items.isEmpty && !isWaiting { return .send }
        return isWorking ? .stop : .dictate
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
                    RoundedRectangle(cornerRadius: Theme.Radius.mark, style: .continuous)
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
            .animation(Theme.Motion.lively, value: kind)
        }
        .buttonStyle(.pressable)
        .disabled((isBusy && kind != .listening) || (kind == .send && tray.isReading))
        .accessibilityLabel(kind == .stop ? Text("Stop") : kind == .send ? Text("Send") : kind == .listening ? Text("Stop Dictation") : Text("Dictate"))
    }

    /// What the waiting run asks, when it's options to pick or a quiz to take.
    private var pendingRequest: AssistantRequest? {
        if let latest, !latest.status.isOver, let asked = store.asked[latest.id] { return .permission(asked.request) }
        guard isWaiting, !store.telling.contains(id), let latest, let step = steps[latest.id]?.last(where: { $0.kind == .question }) else { return nil }
        return AgentAsk.request(step)
    }

    /// Sends the pick, the words written instead, or the quiz's results, as the answer.
    private func answer(_ request: AssistantRequest, with reply: AssistantModel.RequestReply) {
        guard let agent else { return }
        quizAnswers = []
        isFollowing = true
        perform {
            try await store.respond(reply, by: agent, on: appModel.stage)
            await refresh()
        }
    }

    private func send(_ agent: Agent, text: String) {
        guard !tray.isReading else { return }
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines), files = tray.documents
        // An answer to its question is only words: the files wait in the field for the next message.
        let isAnswer = isWaiting && latest != nil && !isWorking
        guard !words.isEmpty || (!files.isEmpty && !isAnswer) else { return }
        sendCount += 1
        draft = ""
        isFocused = false
        JotCall.shared.wrote(words, to: agent.id)
        if isWorking {
            // It goes on with what it's on, and reads this after; only words that ask for it stop it.
            let stops = SpokenAnswer.stop(words)
            if stops != .only || !files.isEmpty { store.queue(words, attaching: files, for: agent.id) }
            tray.clear()
            if stops != nil { perform { await store.stopWork(of: agent.id); await refresh() } }
            return
        }
        if isAnswer, let latest {
            perform {
                // Words instead of a yes to what it wanted to do: it's told no, and why.
                if store.asked[latest.id] != nil { try await store.reply(false, words: words, to: latest.id, of: agent, on: appModel.stage) } else {
                    try await store.answer(latest.id, words)
                    store.lead(agent, run: latest.id, on: appModel.stage)
                }
                await refresh()
            }
        } else {
            tray.clear()
            perform {
                let run = try await store.start(agent, request: words, attaching: files)
                store.lead(agent, run: run, on: appModel.stage)
                await refresh()
            }
        }
    }

    /// What was waiting and couldn't go by itself.
    private func sendQueuedNow(_ agent: Agent) {
        perform {
            if !isWorking { try await store.sendQueued(agent) }
            await refresh()
        }
    }

    // MARK: Loading

    private func toggle(_ run: AgentRun) {
        withAnimation(Theme.Motion.standard) {
            if open.contains(run.id) { open.remove(run.id) } else { open.insert(run.id) }
        }
        if steps[run.id] == nil { Task { await loadSteps(run.id) } }
    }

    private func refresh(whole: Bool = false) async {
        if agent == nil {
            // Opened before the list was read, or deleted elsewhere: then back to Jot.
            await store.refresh()
            if agent == nil, store.isLoaded { if showsMenu { appModel.openAgentID = nil } else { dismiss() } }
        }
        guard let agent else { return }
        let fresh: [AgentRun]
        if !whole, isLoaded, let last = runs.last, !last.status.isOver, let now = await store.now(last) {
            // While it works only that changes: what was said before isn't brought again each time.
            fresh = runs.dropLast() + (now.quiet && now.status.isOver ? [] : [now])
        } else {
            guard let found = try? await store.runs(of: agent, limit: reach) else { return }
            hasOlder = found.hasOlder
            fresh = found.runs.reversed()
        }
        let before = Dictionary(runs.map { ($0.id, $0.status) }, uniquingKeysWith: { a, _ in a })
        // A run that was working a moment ago and is over now: its reply writes itself in.
        let ended = fresh.filter { run in run.status.isOver && before[run.id].map { $0.isActive || $0 == .waiting } == true }
        // Found waiting, with nobody here who followed it: for the person, or for the app?
        if let last = fresh.last, last.status == .waiting { _ = await store.reallyAsks(last) }
        store.recallQueue(of: agent.id)
        withAnimation(Theme.Motion.standard) { runs = fresh }
        for run in runs.suffix(3) where steps[run.id] == nil || run.status.isActive || run.status == .waiting || ended.contains(where: { $0.id == run.id }) {
            await loadSteps(run.id)
        }
        // A run started while watched animates every step from its first.
        for run in fresh where before[run.id] == nil && isLoaded && !isReachingBack { baseline[run.id] = 0 }
        // What was said while it worked goes now, unless something went wrong.
        if let last = fresh.last, last.status == .done || last.status == .stopped, store.queued[agent.id] != nil {
            try? await store.sendQueued(agent)
        }
        if !ended.isEmpty {
            justFinished.formUnion(ended.map(\.id))
            finishes += 1
        }
        isLoaded = true
    }

    /// What was said before, as they get to it.
    private func reachBack() async {
        guard hasOlder, isLoaded, !isReachingBack, reach < 300 else { return }
        withAnimation(Theme.Motion.quick) { isReachingBack = true }
        reach += 30
        await refresh(whole: true)
        withAnimation(Theme.Motion.quick) { isReachingBack = false }
    }

    /// Back to something that was said, however long ago.
    private func goBack(to spot: ThreadSpot, _ proxy: ScrollViewProxy) async {
        for _ in 0..<100 where !isLoaded { try? await Task.sleep(for: .milliseconds(60)) }
        while !entries.contains(where: { $0.id == spot.id }), hasOlder, reach < 300 {
            isFollowing = false
            reach += 90
            isReachingBack = true
            await refresh(whole: true)
            isReachingBack = false
        }
        appModel.threadSpot = nil
        guard entries.contains(where: { $0.id == spot.id }) else { return }
        // After the thread has gone to its end, as it does when it opens, and no more from now on.
        isFollowing = false
        isReturning = true
        try? await Task.sleep(for: .milliseconds(180))
        proxy.scrollTo(spot.id, anchor: .center)
        try? await Task.sleep(for: .milliseconds(260))
        isReturning = false
        lit = spot.id
        try? await Task.sleep(for: .seconds(1.4))
        lit = nil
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
            // At rest, only whether something new began.
            if isLoaded, !isWorking, !isWaiting {
                if await store.hasNews(of: id, since: runs.last) { await refresh(whole: true) }
            } else { await refresh() }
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

// MARK: - A turn

/// One run in the conversation: what started it, and what the agent said. Working, one line of
/// what it's on; done, its words (written in when it just finished), what it made in one block,
/// and the same quiet line of actions as Jot's.
private struct AgentTurn: View {
    let agent: Agent
    let run: AgentRun
    let steps: [AgentStep]?
    /// Steps after this id arrived while watched.
    let freshAfter: Int
    let isOpen: Bool
    /// It finished while watched.
    let isFresh: Bool
    /// The last one: what can be done with it is in sight, under it.
    let isLast: Bool
    let onToggle: () -> Void
    let onUndo: () -> Void
    let onEdit: () -> Void
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL

    private func open(_ id: UUID) {
        if let page = PageRepository(context: modelContext).page(with: id), !page.isTrashed { appModel.open(page) }
    }

    /// In the app's own browser, over the thread.
    private func openWeb(_ url: URL) {
        #if os(iOS)
        JotBrowser.shared.window = appModel
        JotBrowser.shared.open(url, inNewTab: true)
        #else
        openURL(url)
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            opening
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                reply
                if isOpen, let steps, !steps.isEmpty {
                    StepTrail(steps: steps, freshAfter: freshAfter, isLive: run.status.isActive, color: agent.look.color)
                        .transition(AnyTransition.opacity.combined(with: .offset(y: -6)).jfMotion())
                }
                if isLast, run.status.isOver {
                    footer
                        .transition(AnyTransition.opacity.combined(with: .offset(y: 4)).jfMotion())
                }
                // While it works, it stands here itself, under what it's doing.
                if run.status.isActive, appModel.stage.actors.contains(where: { $0.id == agent.id && $0.isOut }) {
                    Color.clear.frame(width: 44, height: 46).agentPlace(.chat).transition(.identity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .contextMenu { if !isLast, run.status.isOver { more } }
            .animation(Theme.Motion.standard, value: run.status)
        }
    }

    @ViewBuilder
    private var opening: some View {
        if let news = run.news {
            NewsLine(news: news, onOpen: open)
        } else if !run.request.isEmpty || !run.files.isEmpty {
            VStack(alignment: .trailing, spacing: Theme.Space.s) {
                if !run.files.isEmpty { SentAttachments(attachments: run.files.map { AssistantModel.Attachment($0) }) }
                if !run.request.isEmpty { PersonBubble(text: run.request, onEdit: onEdit) }
            }
        } else {
            Text(verbatim: run.trigger == "schedule"
                 ? String(localized: "Its scheduled time · \(when)")
                 : String(localized: "You asked it to do its task · \(when)"))
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
                .frame(maxWidth: .infinity)
        }
    }

    /// The day is said over the first thing on it.
    private var when: String { (run.createdAt ?? .now).formatted(date: .omitted, time: .shortened) }

    @ViewBuilder
    private var reply: some View {
        switch run.status {
        case .queued, .running:
            WorkLine(words: doing, since: run.createdAt ?? .now, isOpen: isOpen, canOpen: steps?.isEmpty == false, color: agent.look.color, onToggle: onToggle)
        case .waiting:
            WrittenText(text: steps?.last(where: { $0.kind == .question }).map { AgentAsk.words($0) } ?? String(localized: "Waiting for your answer"), isFresh: isFresh || freshAfter == 0)
        case .done:
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                WrittenText(text: run.summary ?? String(localized: "Done"), isFresh: isFresh)
                places
                results
                pictures
                handouts
                made
            }
        case .failed:
            HStack(alignment: .top, spacing: Theme.Space.s) {
                GlyphIcon(.info, size: 15).foregroundStyle(Theme.graphite)
                Text(verbatim: AgentText.trouble(run.error))
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.ink2)
            }
        case .stopped:
            Text("Stopped")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
        }
    }

    /// The places it found on the map.
    @ViewBuilder
    private var places: some View {
        ForEach((steps ?? []).filter { $0.kind == .found }) { step in if let found = step.found { PlacesCard(group: found) } }
    }

    /// What it found on the web, as the cards Jot shows.
    @ViewBuilder
    private var results: some View {
        ForEach((steps ?? []).filter { $0.shown != nil }) { step in
            if let data = try? step.shown?.data(), let group = try? JSONDecoder().decode(WebCardGroup.self, from: data) { WebCardsView(group: group, onOpen: openWeb, onAsk: { card in
                appModel.composerDraft = String(localized: "About “\(card.title)” (\(card.link ?? card.site)): ")
                appModel.composerFocusRequest += 1
            }, onKeep: { card in if let page = BrowserPageMaker.page(of: card, in: modelContext) { appModel.open(page) } }) }
        }
    }

    /// The pictures it made, as the chat shows them: to add to a page, make a cover or share.
    @ViewBuilder
    private var pictures: some View {
        let made = (steps ?? []).filter { $0.kind == .tool && !$0.failed && $0.tool == "create_image" }
        ForEach(made) { step in AgentPicture(step: step) }
    }

    /// What it leaves for the person: files, messages ready to go, events.
    @ViewBuilder
    private var handouts: some View {
        let steps = steps ?? [], given = steps.flatMap(\.given)
        if !given.isEmpty {
            HandoutList(given: HandoutList.loose(given, used: steps.compactMap { $0.args.map(JotBudget.canonical) }.joined(separator: " ")), onOpen: open)
        }
    }

    /// The pages it made or changed, as small painted cards that bloom in one after another.
    @ViewBuilder
    private var made: some View {
        let refused = Set(zip(steps ?? [], (steps ?? []).dropFirst()).compactMap { $1.kind == .refused ? $0.id : nil })
        let cards = (steps ?? []).filter { $0.kind == .tool && !$0.failed && !refused.contains($0.id) && ["create_page", "append_to_page", "replace_page_content", "rename_page", "add_task", "update_task", "move_page", "trash_page", "create_agent", "message_agent", "create_task", "make_folder", "make_smart_folder", "make_spreadsheet", "create_database", "make_document", "make_presentation", "make_board", "write_document", "write_presentation", "edit_slides", "write_file", "save_link", JotCraft.bring, AssistantTools.mergeTool, AssistantTools.splitTool, AssistantTools.replaceAllTool].contains($0.tool ?? "") }
        let isUndone = (steps ?? []).contains { $0.kind == .undone }
        if !cards.isEmpty {
            MadeWell {
                ForEach(Array(cards.prefix(6).enumerated()), id: \.element.id) { index, step in
                    AgentMadeRow(step: step, index: index, isUndone: isUndone, isFresh: isFresh)
                }
            }
        }
    }

    /// What it's on now, in words.
    private var doing: String {
        guard let step = steps?.last(where: { $0.kind == .tool || $0.kind == .thinking }) else { return String(localized: "Getting started…") }
        return step.kind == .thinking ? String(localized: "Thinking…") : AgentText.doing(step)
    }

    private var canUndo: Bool {
        (steps ?? []).contains(where: \.changesPages) && !(steps ?? []).contains { $0.kind == .undone }
    }

    /// The same line as under Jot's last answer.
    private var footer: some View {
        HStack(spacing: 0) {
            if let words = run.summary, !words.isEmpty {
                CopyButton(text: AgentText.clean(words)).chatArrival(1, isOn: isFresh)
            }
            if canUndo {
                Button(action: onUndo) { AnswerIconLabel(glyph: .undo) }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text("Undo"))
                    .chatArrival(2, isOn: isFresh)
            }
            AnswerMenu(date: run.finishedAt) {
                if let words = run.summary, !words.isEmpty {
                    ShareLink(item: BackgroundAnswer.plainText(of: AgentText.clean(words))) { Label("Share", glyph: .upload) }
                    saveButton(words)
                }
                stepsButton
            }
            .chatArrival(3, isOn: isFresh)
            Spacer(minLength: 0)
        }
        .padding(.leading, -(AnswerIconLabel.square - AnswerIconLabel.glyphSize) / 2)
    }

    /// The same, held, for an earlier one.
    @ViewBuilder
    private var more: some View {
        if let words = run.summary, !words.isEmpty {
            Button { Clipboard.copy(BackgroundAnswer.plainText(of: AgentText.clean(words))) } label: { Label("Copy", glyph: .copy) }
            ShareLink(item: BackgroundAnswer.plainText(of: AgentText.clean(words))) { Label("Share", glyph: .upload) }
            saveButton(words)
        }
        stepsButton
        if canUndo { Button(role: .destructive, action: onUndo) { Label("Undo", glyph: .undo) } }
    }

    private func saveButton(_ words: String) -> some View {
        Button {
            let title = run.request.isEmpty ? agent.name : String(OneLine.of(run.request).prefix(60))
            if let page = AnswerPage.make(AgentText.clean(words), title: title, in: modelContext) { appModel.open(page) }
        } label: { Label("Save as Page", glyph: .fileText) }
    }

    private var stepsButton: some View {
        Button(action: onToggle) { Label(isOpen ? "Hide Its Steps" : "See Its Steps", glyph: .history) }
    }
}

/// A page the agent made or changed: a line in the block of what it made, like Jot's. Just made
/// while watched, each comes in after the reply, one after another.
private struct AgentMadeRow: View {
    let step: AgentStep
    let index: Int
    let isUndone: Bool
    let isFresh: Bool
    @State private var shown: Bool
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext

    init(step: AgentStep, index: Int, isUndone: Bool, isFresh: Bool) {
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
            HStack(spacing: Theme.Space.m) {
                GlyphIcon(glyph, size: 19)
                    .foregroundStyle(isUndone ? Theme.graphite : Theme.ink2)
                    .frame(width: 25)
                Text(verbatim: AgentText.tool(step))
                    .font(.jfBody)
                    .foregroundStyle(isUndone ? Theme.graphite : Theme.ink)
                    .strikethrough(isUndone, color: Theme.graphite)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, MadeRow.inset)
            .padding(.vertical, 6)
            .frame(minHeight: 42)
            .contentShape(.rect)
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
        case "make_document", "write_document": .paperSheet
        case "make_presentation", "write_presentation", "edit_slides": .slides
        case "make_board": .penNib
        case "make_spreadsheet", "create_database": .filePlus
        case "trash_page": .trash
        case "create_agent": .users
        case "message_agent": .send
        case let name: JotCraft.glyph(name) ?? .pencil
        }
    }
}

/// Words that write themselves in when they just arrived, a few at a time like a pen keeping
/// pace, in Jot's answer style; already there, they simply show.
private struct WrittenText: View {
    let text: String
    let isFresh: Bool
    @State private var count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(text: String, isFresh: Bool) {
        self.text = AgentText.clean(text)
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

/// Every step of a run, when they're asked for: a small mark and a few words each, its thinking in
/// gray. Steps that arrive while watched wipe in like ink running along the line.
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
        }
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
            Group {
                if isFresh, !reduceMotion {
                    InkGlyph(glyph, size: 14, weight: 1.7, delay: 0.1)
                } else {
                    GlyphIcon(glyph, size: 14, weight: 1.7)
                }
            }
            .foregroundStyle(isCurrent ? color.glow.heart : Theme.graphite.opacity(0.8))
            .frame(width: 18, height: 20)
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
            if reduceMotion { arrived = true } else { withAnimation(Theme.Motion.gentle) { arrived = true } }
        }
    }

    @ViewBuilder
    private var content: some View {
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
        if let glyph = JotCraft.glyph(step.tool ?? "") { return glyph }
        switch step.tool ?? "" {
        case "search_pages", "recent_pages": return .searchSoft
        case "project_tree", "move_page": return .folder
        case "read_link": return .globe
        case "list_agents", "create_agent", "check_agent": return .users
        case "create_image": return .image
        case "message_agent": return .send
        case "update_task": return .pencil
        case "trash_page": return .trash
        case "create_task", "spread_late": return .listTodo
        case "make_folder", "make_smart_folder", "set_look", "set_favorite", "place_page", "duplicate_page", "list_library", "list_trash", "restore_page": return .folder
        case "read_comments", "add_comment": return .message
        case "publish_page": return .globe
        case "read_page": return .fileText
        case "open_tasks", "add_task", "complete_task", "set_reminder": return .listTodo
        case "read_document": return .paperclip
        case "use_browser", "sign_in", "show_results", "save_link": return .globe
        case "work_together", "update_agent", "stop_agent", "delete_agent": return .users
        case "read_project", "read_file", "write_file", "check_web": return .code
        case "place_image": return .image
        case "make_board": return .penNib
        case "make_document", "write_document", "set_paper": return .paperSheet
        case "make_presentation", "write_presentation", "edit_slides": return .slides
        case "read_blocks": return .fileText
        case "edit_block", "insert_blocks", "delete_blocks", "move_blocks", "replace_text": return .pencil
        case "create_page": return .filePlus
        case "append_to_page", "replace_page_content", "rename_page": return .pencil
        case "remember", "forget", Known.tool: return .bookmark
        case "web_search": return .globe
        case "code": return .code
        default: return .sparkle
        }
    }
}

extension AgentStep {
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
struct AgentPicture: View {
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
        JotPictures.remember(made, file: file.folder + "/" + file.hash, at: step.createdAt ?? .now)
    }

    static func uuid(from hash: String) -> String {
        let hex = Array(hash.prefix(32))
        guard hex.count == 32 else { return "" }
        let s = String(hex)
        return "\(s.prefix(8))-\(s.dropFirst(8).prefix(4))-\(s.dropFirst(12).prefix(4))-\(s.dropFirst(16).prefix(4))-\(s.dropFirst(20))"
    }
}
