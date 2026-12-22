import SwiftUI
import JotfolkDesign

// The assistant's drawer: the conversations live behind the chat, and the chat slides aside to
// show them, its left edge rounded and lifted off the paper like a sheet pulled back. ☰ opens
// it; a swipe from the left edge opens it too, and a tap on the chat or a swipe back closes it.

/// Holds the chat (`content`) over the drawer, and slides it aside while the drawer is open.
struct AssistantDrawerHost<Content: View>: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Whether a swipe from the edge may open it: not while a page is pushed over the chat,
    /// where that swipe goes back.
    var canOpen = true
    /// The whole screen (the iPhone tab): the chat runs edge to edge, under the status bar,
    /// so sliding it aside shows one clean sheet with rounded corners, not a band at the top.
    var fullScreen = false
    @ViewBuilder var content: Content

    /// How far the finger moved the chat, while dragging.
    @State private var drag: CGFloat = 0
    @State private var isDragging = false

    private var isOpen: Bool { appModel.isAssistantDrawerOpen }

    var body: some View {
        GeometryReader { proxy in
            let width = Self.drawerWidth(for: proxy.size.width)
            let offset = min(width, max(0, (isOpen ? width : 0) + drag))
            let progress = width > 0 ? offset / width : 0
            ZStack(alignment: .leading) {
                AssistantDrawer()
                    .environment(\.drawerProgress, progress)
                    .frame(width: width)
                    .frame(maxHeight: .infinity)
                    // The list drifts in a little behind the chat, as if from under it.
                    .offset(x: reduceMotion ? 0 : -24 * (1 - progress))
                    .opacity(0.4 + 0.6 * progress)
                    .accessibilityHidden(!isOpen)

                content
                    .clipShape(.rect(cornerRadius: (fullScreen ? Self.screenRadius : 28) * progress, style: .continuous))
                    // Pulled aside, the chat steps back a little, like a card set down on the
                    // desk, and dims a touch so the list in front reads first.
                    .overlay {
                        Color.black.opacity(0.05 * progress)
                            .clipShape(.rect(cornerRadius: (fullScreen ? Self.screenRadius : 28) * progress, style: .continuous))
                            .allowsHitTesting(false)
                    }
                    .scaleEffect(reduceMotion ? 1 : 1 - 0.07 * progress, anchor: .leading)
                    .overlay {
                        // A tap on the chat closes the drawer; it takes no other taps meanwhile.
                        if isOpen {
                            Color.black.opacity(0.0001)
                                .contentShape(.rect)
                                .onTapGesture { close() }
                                .accessibilityAddTraits(.isButton)
                                .accessibilityLabel(Text("Close Conversations"))
                        }
                    }
                    .shadow(color: .black.opacity(0.10 * progress), radius: 24, x: -4, y: 0)
                    .offset(x: offset)
                    .accessibilityHidden(isOpen)
            }
            .background(Theme.paper.ignoresSafeArea())
            // Full screen: edge to edge (the keyboard still lifts the field).
            .ignoresSafeArea(fullScreen ? .container : [], edges: .all)
            .overlay(alignment: .leading) {
                // The edge the finger opens it from.
                if canOpen, !isOpen {
                    Color.clear
                        .frame(width: 18)
                        .contentShape(.rect)
                        .gesture(dragGesture(width: width))
                }
            }
            .simultaneousGesture(isOpen ? dragGesture(width: width) : nil)
            .animation(isDragging ? nil : Theme.Motion.standard, value: isOpen)
            .animation(isDragging ? nil : Theme.Motion.standard, value: drag)
        }
        .onChange(of: canOpen) { _, can in if !can { close() } }
        .jfFeedback(.jfSelect, trigger: isOpen)
    }

    private func dragGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                // Mostly sideways, or it's the list scrolling.
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                isDragging = true
                drag = value.translation.width
            }
            .onEnded { value in
                isDragging = false
                let travelled = (isOpen ? width : 0) + value.predictedEndTranslation.width
                let open = travelled > width / 2
                drag = 0
                appModel.isAssistantDrawerOpen = open
            }
    }

    private func close() {
        appModel.isAssistantDrawerOpen = false
    }

    /// The sheet's corners while it's pulled aside: close to the screen's own.
    static var screenRadius: CGFloat { 54 }

    /// Most of a phone's width, leaving a strip of the chat to tap; narrower on big screens.
    static func drawerWidth(for width: CGFloat) -> CGFloat {
        min(max(width - 72, 240), 340)
    }
}

/// The conversations: pinned first, then under when they last moved, the open one marked.
/// On top the title and the system's Liquid Glass search field; at the bottom only New Chat, on
/// glass tinted with the accent, as wide as the field above so the two frame the list.
struct AssistantDrawer: View {
    @Environment(AppModel.self) private var appModel
    @State private var query = ""
    @State private var isSearching = false
    @Environment(\.drawerProgress) private var progress
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The conversation being renamed, and the name being typed.
    @State private var renaming: UUID?
    @State private var renameDraft = ""
    @State private var agents = AgentsStore.shared
    @State private var isCreatingAgent = false
    @State private var agentFailure: String?

    private var assistant: AssistantModel { appModel.assistant }

    var body: some View {
        NavigationStack {
            list
                .background(Theme.paper)
                .navigationTitle(Text("Conversations"))
                #if os(iOS)
                // Small in the bar, like the tabs' titles.
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .alert("Rename Conversation", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                    TextField("Name", text: $renameDraft)
                    Button("Rename") {
                        if let id = renaming {
                            withAnimation(Theme.Motion.standard) { assistant.renameConversation(id, to: renameDraft) }
                        }
                        renaming = nil
                    }
                    Button("Cancel", role: .cancel) { renaming = nil }
                }
                #if os(iOS)
                .searchable(text: $query, isPresented: $isSearching,
                            placement: .navigationBarDrawer(displayMode: .always),
                            prompt: Text("Search conversations"))
                #else
                .searchable(text: $query, isPresented: $isSearching, prompt: Text("Search conversations"))
                #endif
                // Out of the way while searching, when the keyboard is up.
                .safeAreaBar(edge: .bottom, spacing: 0) {
                    if !isSearching {
                        newButton
                            .transition(AnyTransition.opacity.combined(with: .offset(y: 12)).jfMotion())
                    }
                }
                .animation(Theme.Motion.standard, value: isSearching)
                .navigationDestination(for: AgentRoute.self) { route in
                    switch route {
                    case .agent(let id): AgentDetailView(id: id)
                    case .run(let agent, _): AgentDetailView(id: agent)
                    }
                }
        }
        .alert("Agents", isPresented: Binding(get: { agentFailure != nil }, set: { if !$0 { agentFailure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: agentFailure ?? "")
        }
        .onChange(of: appModel.isAssistantDrawerOpen) { _, open in
            if !open {
                query = ""
                isSearching = false
            }
        }
    }

    /// New, at the bottom left: a small glass capsule with the pencil and the word. A tap lifts
    /// two choices over it: a new chat with Jot, or a new agent.
    private var newButton: some View {
        HStack {
            Menu {
                Button(action: newAgent) { Label("New Agent", glyph: .sparkle) }
                    .disabled(isCreatingAgent)
                Button(action: startNew) { Label("New Chat", glyph: .compose) }
                    .disabled(assistant.isThinking)
            } label: {
                Label("New (chat or agent)", glyph: .compose)
                    .labelStyle(.titleAndIcon)
                    .font(.jfBody.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, Theme.Space.xs)
            }
            .menuOrder(.fixed)
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .accessibilityLabel(Text("New"))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.top, Theme.Space.s)
        .padding(.bottom, Theme.Space.s)
    }

    /// Makes an agent with no task and opens its chat: the first message tells it what it's for.
    private func newAgent() {
        isCreatingAgent = true
        Task {
            do {
                let made = try await agents.makeNew()
                // On the phone its chat takes the Assistant tab at once, as from its row.
                if appModel.usesTabs {
                    agents.openRequest = nil
                    appModel.openAgentID = made.id
                    appModel.isAssistantDrawerOpen = false
                }
            } catch {
                agentFailure = AgentsStore.message(error)
            }
            isCreatingAgent = false
        }
    }

    // MARK: List

    /// A title and the line under it, with their padding.
    static var rowHeight: CGFloat { 58 }

    @ViewBuilder
    private var list: some View {
        let groups = ConversationGroups.make(assistant.conversations, query: query)
        if assistant.conversations.isEmpty && (agents.agents.isEmpty || !query.isEmpty) {
            EmptyScreen(scene: .chat, width: 240, title: "No conversations yet",
                        detail: "Your conversations stay on this device.") {
                if query.isEmpty, agents.isLoaded || AgentsStore.isSample {
                    EmptyScreenButton("New Agent", action: newAgent)
                }
            }
            .task { await agents.refresh() }
        } else if groups.isEmpty && !query.isEmpty {
            empty("No Results", detail: "Try other words.", art: true)
        } else {
            // Where each conversation sits in the list, for the stagger as the drawer opens.
            let order = Dictionary(groups.flatMap(\.conversations).enumerated().map { ($1.id, $0) },
                                   uniquingKeysWith: { first, _ in first })
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    // The agents live here too, above the conversations; not while searching.
                    if query.isEmpty {
                        AgentsSection()
                    }
                    ForEach(groups) { group in
                        Text(group.title)
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                            .padding(.horizontal, Theme.Space.m)
                            .padding(.top, Theme.Space.l)
                            .padding(.bottom, Theme.Space.xs)
                        ForEach(group.conversations) { conversation in
                            row(conversation)
                                // Following the finger: rows further down trail a little more,
                                // so the list fans in as the drawer opens.
                                .offset(x: reduceMotion ? 0 : -(1 - progress) * (14 + CGFloat(min(order[conversation.id] ?? 0, 10)) * 7))
                        }
                    }
                }
                .padding(.horizontal, Theme.Space.s)
                .padding(.bottom, Theme.Space.l)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func row(_ conversation: ConversationSummary) -> some View {
        let isCurrent = conversation.id == assistant.conversationID && !assistant.messages.isEmpty && appModel.openAgentID == nil
        let isLive = assistant.isThinking && conversation.id == assistant.conversationID
        return Button { open(conversation.id) } label: {
            HStack(spacing: Theme.Space.s) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(conversation.listedTitle)
                        .font(.jfBody)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    // The start of the last answer, so a conversation is found by what it said.
                    if !conversation.preview.isEmpty {
                        Text(verbatim: conversation.preview)
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                // At the end, so every title starts on the same line.
                if conversation.isPinned, !isLive {
                    ChatSymbol("pin", size: Theme.Icon.xs)
                        .foregroundStyle(Theme.graphite.opacity(0.7))
                }
                if isLive {
                    InkThinkingCube(size: 14)
                        .foregroundStyle(Theme.ink2)
                }
            }
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.xs + 2)
            // One height for every row, with or without the line under the title, so the
            // list keeps an even rhythm.
            .frame(minHeight: Self.rowHeight)
            .background {
                // The open conversation, on the accent's palest wash.
                if isCurrent {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.accentWash)
                }
            }
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.pressableRow)
        // While an answer is coming, only its conversation can be opened.
        .disabled(assistant.isThinking && conversation.id != assistant.conversationID)
        .contextMenu {
            ControlGroup {
                Button {
                    withAnimation(Theme.Motion.pop) { assistant.togglePin(conversation.id) }
                } label: {
                    Label(conversation.isPinned ? "Unpin" : "Pin", glyph: .pin)
                }
                Button {
                    renameDraft = conversation.title
                    renaming = conversation.id
                } label: {
                    Label("Rename", glyph: .pencil)
                }
                if let text = assistant.transcript(of: conversation.id) {
                    ShareLink(item: text, subject: Text(verbatim: conversation.listedTitle)) {
                        Label("Share", glyph: .upload)
                    }
                }
            }
            Button(role: .destructive) {
                Sounds.delete()
                withAnimation(Theme.Motion.standard) { assistant.deleteConversation(conversation.id) }
            } label: {
                Label("Delete", glyph: .trash)
            }
            .disabled(isLive)
        }
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    /// - Parameter art: The ink and watercolor picture above the words, for No Results.
    private func empty(_ title: LocalizedStringKey, detail: LocalizedStringKey, art: Bool = false) -> some View {
        VStack(spacing: Theme.Space.xs) {
            if art {
                NoResultsInk(width: 180)
                    .padding(.bottom, Theme.Space.s)
            }
            Text(title)
                .font(.jfBody.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Text(detail)
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .multilineTextAlignment(.center)
        }
        .padding(Theme.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Actions

    private func open(_ id: UUID) {
        appModel.openAgentID = nil
        if id != assistant.conversationID {
            withAnimation(Theme.Motion.standard) { assistant.openConversation(id) }
        }
        appModel.isAssistantDrawerOpen = false
    }

    private func startNew() {
        appModel.openAgentID = nil
        if !assistant.messages.isEmpty {
            withAnimation(Theme.Motion.standard) { assistant.startNewConversation() }
        }
        appModel.isAssistantDrawerOpen = false
        appModel.composerFocusRequest += 1
    }
}

/// The conversations as the drawer lists them: pinned first, then under when they last moved
/// (today, yesterday, the last week, earlier). A search lists every match together.
struct ConversationGroups: Identifiable {
    let id: String
    let title: LocalizedStringKey
    let conversations: [ConversationSummary]

    static func make(_ all: [ConversationSummary], query: String) -> [ConversationGroups] {
        let words = query.split(whereSeparator: \.isWhitespace)
        if !words.isEmpty {
            let found = all.filter { conversation in
                let text = conversation.title + " " + conversation.preview
                return words.allSatisfy { text.localizedStandardContains($0) }
            }
            return found.isEmpty ? [] : [ConversationGroups(id: "results", title: "Results", conversations: found)]
        }
        let calendar = Calendar.current
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: .now)) ?? .distantPast
        var today: [ConversationSummary] = [], yesterday: [ConversationSummary] = []
        var week: [ConversationSummary] = [], earlier: [ConversationSummary] = []
        for conversation in all where !conversation.isPinned {
            if calendar.isDateInToday(conversation.updatedAt) { today.append(conversation) }
            else if calendar.isDateInYesterday(conversation.updatedAt) { yesterday.append(conversation) }
            else if conversation.updatedAt >= weekAgo { week.append(conversation) }
            else { earlier.append(conversation) }
        }
        return [
            ConversationGroups(id: "pinned", title: "Pinned Conversations", conversations: all.filter(\.isPinned)),
            ConversationGroups(id: "today", title: "Today", conversations: today),
            ConversationGroups(id: "yesterday", title: "Yesterday", conversations: yesterday),
            ConversationGroups(id: "week", title: "Previous 7 Days", conversations: week),
            ConversationGroups(id: "earlier", title: "Earlier", conversations: earlier),
        ].filter { !$0.conversations.isEmpty }
    }
}

private struct DrawerProgressKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    /// How open the assistant's drawer is, from 0 to 1, while it moves.
    var drawerProgress: CGFloat {
        get { self[DrawerProgressKey.self] }
        set { self[DrawerProgressKey.self] = newValue }
    }
}
