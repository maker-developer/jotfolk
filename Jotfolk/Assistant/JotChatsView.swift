import SwiftUI
import JotfolkDesign

/// The Jot tab on iPhone: a bar to ask Jot, with the cat lying on it; pinned conversations as
/// small cards you can swipe through; then every other conversation under when it last moved.
/// A tap opens one full screen; the bar or + starts a new one; a swipe deletes one.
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

    /// Pinned conversations, shown as cards above the rest while not searching.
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
            if !isSearching {
                Section {
                    AskJotBar(isThinking: assistant.isThinking, action: ask)
                        .listRowInsets(EdgeInsets(top: Theme.Space.xs, leading: 0, bottom: Theme.Space.xs, trailing: 0))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .jfArrival(0)
                }

                if !pinned.isEmpty {
                    Section {
                        pinnedShelf
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    } header: {
                        SectionLabel("Pinned Conversations")
                    }
                }
            }

            ForEach(groups) { group in
                Section {
                    ForEach(group.conversations) { conversation in
                        line(conversation, dayIsShown: group.showsDay)
                    }
                } header: {
                    SectionLabel(group.title)
                }
            }

            if !isSearching {
                Section {
                    Text("Your conversations with Jot stay on this device.")
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
        }
        // The same paper cards as Today and Pages.
        .jfCardList()
        .pullToSync()
    }

    /// Pinned conversations side by side, like the recent pages on Home.
    private var pinnedShelf: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: Theme.Space.m) {
                ForEach(Array(pinned.enumerated()), id: \.element.id) { index, conversation in
                    Button { open(conversation.id) } label: {
                        ChatCard(conversation: conversation, isLive: isLive(conversation))
                    }
                    .buttonStyle(.pressableCard)
                    .disabled(isLocked(conversation))
                    .contextMenu { menu(for: conversation) }
                    .jfArrival(1 + index, rise: 14)
                }
            }
            .padding(.vertical, Theme.Space.s)
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func line(_ conversation: ConversationSummary, dayIsShown: Bool) -> some View {
        Button { open(conversation.id) } label: {
            ChatLine(conversation: conversation, isLive: isLive(conversation), dayIsShown: dayIsShown)
        }
        .buttonStyle(.pressableRow)
        .disabled(isLocked(conversation))
        .listRowBackground(Theme.paper)
        // The separator starts under the title, not under the badge.
        .alignmentGuide(.listRowSeparatorLeading) { _ in Theme.Control.regular + Theme.Space.m }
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

    private var emptyState: some View {
        VStack(spacing: Theme.Space.xl) {
            Spacer(minLength: 0)
            VStack(spacing: Theme.Space.s) {
                Text("No conversations yet")
                    .font(.jfHeading3)
                    .foregroundStyle(Theme.ink)
                Text("Ask about your pages, plan your week or study a topic.")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .multilineTextAlignment(.center)
            }
            .jfArrival(0)
            AskJotBar(isThinking: assistant.isThinking, action: ask)
                .frame(maxWidth: 420)
                .jfArrival(1)
            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.l)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Groups

    /// Conversations in the order they're listed, under when they last moved: today,
    /// yesterday, the last week and earlier (pinned ones are the cards above). Searching
    /// shows one list of results, pinned ones included.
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

    /// The ask bar: a new conversation, or the one Jot is answering in.
    private func ask() {
        if assistant.isThinking {
            appModel.jotPath.append(.jotChat)
        } else {
            startNew()
        }
    }

    private func startNew() {
        // An empty conversation is already a new one.
        if !assistant.messages.isEmpty { assistant.startNewConversation() }
        appModel.jotPath.append(.jotChat)
    }
}
