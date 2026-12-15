import SwiftUI
import JotfolkDesign

/// The Jot tab on iPhone: every conversation as a quiet row on the white page, with a drop of
/// paint for what it's about. Pinned ones first, then the rest under when they last moved.
/// A tap opens one full screen; + starts a new one; a swipe deletes one.
struct JotChatsView: View {
    @Environment(AppModel.self) private var appModel
    @State private var query = ""

    private var assistant: AssistantModel { appModel.assistant }

    /// The conversations whose title or answer has every word searched for.
    private var shown: [ConversationSummary] {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return assistant.conversations }
        return assistant.conversations.filter { conversation in
            let text = conversation.title + " " + conversation.preview
            return words.allSatisfy { text.localizedStandardContains($0) }
        }
    }

    private var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Pinned conversations, listed above the rest while not searching.
    private var pinned: [ConversationSummary] {
        assistant.conversations.filter(\.isPinned)
    }

    var body: some View {
        Group {
            if assistant.conversations.isEmpty {
                emptyState
            } else if isSearching, shown.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                list
            }
        }
        .background(Theme.page)
        .navigationTitle("Jot")
        .searchable(text: $query, prompt: Text("Search conversations"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { startNew() } label: {
                    Glyph.plus.image(size: Theme.Icon.l, weight: GlyphStroke.bar)
                }
                .tint(Theme.ink)
                .disabled(assistant.isThinking)
                .accessibilityLabel(Text("New Conversation"))
            }
        }
    }

    // MARK: - List

    private var list: some View {
        List {
            ForEach(groups) { group in
                Section {
                    ForEach(group.conversations) { conversation in
                        line(conversation, dayIsShown: group.showsDay)
                    }
                } header: {
                    ChatSectionHeader(group.title)
                }
                .listSectionSeparator(.hidden)
            }

            if !isSearching {
                Text("Your conversations with Jot stay on this device.")
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Space.l)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        // Rows straight on the white page, with no cards behind them.
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.page)
        .pullToSync()
    }

    private func line(_ conversation: ConversationSummary, dayIsShown: Bool) -> some View {
        Button { open(conversation.id) } label: {
            ChatLine(conversation: conversation, isLive: isLive(conversation), dayIsShown: dayIsShown)
        }
        .buttonStyle(.pressableRow)
        .disabled(isLocked(conversation))
        .listRowBackground(Color.clear)
        // The line between rows starts under the title, not under the drop.
        .alignmentGuide(.listRowSeparatorLeading) { _ in 16 + Theme.Space.m }
        .swipeActions {
            Button(role: .destructive) { delete(conversation.id) } label: {
                Label("Delete", glyph: .trash)
            }
            .disabled(isLive(conversation))
        }
        .contextMenu { menu(for: conversation) }
    }

    @ViewBuilder
    private func menu(for conversation: ConversationSummary) -> some View {
        Button { open(conversation.id) } label: {
            Label("Open", glyph: .arrowRight)
        }
        .disabled(isLocked(conversation))
        Divider()
        Button(role: .destructive) { delete(conversation.id) } label: {
            Label("Delete", glyph: .trash)
        }
        .disabled(isLive(conversation))
    }

    // MARK: - Empty

    /// Jot on its patch of peach (a tap plays its drop), what it can do, and a button to start.
    private var emptyState: some View {
        VStack(spacing: Theme.Space.l) {
            Spacer(minLength: 0)
            JotInkPortrait(size: 96)
                .jfArrival(0)
            VStack(spacing: Theme.Space.s) {
                Text("No conversations yet")
                    .font(.jfHeading3)
                    .foregroundStyle(Theme.ink)
                Text("Ask about your pages, plan your week or study a topic.")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .multilineTextAlignment(.center)
            }
            .jfArrival(1)
            Button { startNew() } label: {
                Text("New Conversation")
                    .font(.jfBody.weight(.semibold))
                    .foregroundStyle(InkPaint.peach.deep)
                    .padding(.horizontal, Theme.Space.xl)
                    .frame(minHeight: Theme.Control.touch)
                    .background(InkPaint.peach.fill.opacity(0.45), in: .capsule)
                    .overlay(Capsule().strokeBorder(InkPaint.peach.rim.opacity(0.35), lineWidth: 1))
                    .contentShape(.capsule)
            }
            .buttonStyle(.pressable)
            .disabled(assistant.isThinking)
            .padding(.top, Theme.Space.xs)
            .jfArrival(2)
            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.xl)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Groups

    /// Conversations in the order they're listed: pinned first, then under when they last
    /// moved (today, yesterday, the last week and earlier). Searching shows one list of results.
    private struct ChatGroup: Identifiable {
        let id: String
        let title: LocalizedStringKey
        let conversations: [ConversationSummary]
        /// Whether the header names the day, so the rows show just the time.
        var showsDay = false
    }

    private var groups: [ChatGroup] {
        if isSearching { return [ChatGroup(id: "results", title: "Results", conversations: shown)] }
        let calendar = Calendar.current
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: .now)) ?? .distantPast
        var today: [ConversationSummary] = [], yesterday: [ConversationSummary] = []
        var week: [ConversationSummary] = [], earlier: [ConversationSummary] = []
        for conversation in assistant.conversations where !conversation.isPinned {
            if calendar.isDateInToday(conversation.updatedAt) { today.append(conversation) }
            else if calendar.isDateInYesterday(conversation.updatedAt) { yesterday.append(conversation) }
            else if conversation.updatedAt >= weekAgo { week.append(conversation) }
            else { earlier.append(conversation) }
        }
        return [
            ChatGroup(id: "pinned", title: "Pinned Conversations", conversations: pinned),
            ChatGroup(id: "today", title: "Today", conversations: today, showsDay: true),
            ChatGroup(id: "yesterday", title: "Yesterday", conversations: yesterday, showsDay: true),
            ChatGroup(id: "week", title: "Previous 7 Days", conversations: week),
            ChatGroup(id: "earlier", title: "Earlier", conversations: earlier),
        ].filter { !$0.conversations.isEmpty }
    }

    // MARK: - Actions

    /// Jot is answering in this conversation right now.
    private func isLive(_ conversation: ConversationSummary) -> Bool {
        assistant.isThinking && conversation.id == assistant.conversationID
    }

    /// While Jot answers, only that conversation can be opened.
    private func isLocked(_ conversation: ConversationSummary) -> Bool {
        assistant.isThinking && conversation.id != assistant.conversationID
    }

    private func open(_ id: UUID) {
        if id != assistant.conversationID { assistant.openConversation(id) }
        appModel.jotPath.append(.jotChat)
    }

    private func delete(_ id: UUID) {
        Sounds.delete()
        withAnimation(Theme.Motion.standard) { assistant.deleteConversation(id) }
    }

    private func startNew() {
        // An empty conversation is already a new one.
        if !assistant.messages.isEmpty { assistant.startNewConversation() }
        appModel.jotPath.append(.jotChat)
    }
}
