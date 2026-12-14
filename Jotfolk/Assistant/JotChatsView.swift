import SwiftUI
import JotfolkDesign

/// The Jot tab on iPhone: every conversation, newest (and pinned) first. A tap opens it full
/// screen; + starts a new one; a swipe deletes one.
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

    var body: some View {
        Group {
            if assistant.conversations.isEmpty {
                ContentUnavailableView {
                    Label { Text("No conversations yet") } icon: { JotCat(mood: .idle, size: Theme.Control.touch) }
                } description: {
                    Text("Ask about your pages, plan your week or study a topic.")
                } actions: {
                    // The same button as Home's empty state.
                    // The gray above is for the words; the button keeps its own white label.
                    Button("New Conversation") { startNew() }
                        .buttonStyle(.glassProminent)
                        .foregroundStyle(Theme.onAccent)
                }
                .foregroundStyle(Theme.graphite)
            } else if shown.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                List {
                    ForEach(groups) { group in
                        Section {
                            ForEach(group.conversations) { conversation in
                                row(conversation)
                            }
                        } header: {
                            SectionLabel(group.title)
                        } footer: {
                            if query.isEmpty, group.id == groups.last?.id {
                                Text("Your conversations with Jot stay on this device.")
                                    .font(.jfLabel)
                                    .foregroundStyle(Theme.graphite)
                                    .padding(.top, Theme.Space.s)
                            }
                        }
                    }
                }
                // The same paper cards as Today and Pages.
                .jfCardList()
                .pullToSync()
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

    /// Conversations in the order they're listed, under when they last moved: pinned first,
    /// then today, yesterday, the last week and earlier. Searching shows one list of results.
    private struct ChatGroup: Identifiable {
        let id: String
        let title: LocalizedStringKey
        let conversations: [ConversationSummary]
    }

    private var groups: [ChatGroup] {
        if !query.isEmpty { return [ChatGroup(id: "results", title: "Results", conversations: shown)] }
        let calendar = Calendar.current
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: .now)) ?? .distantPast
        var pinned: [ConversationSummary] = [], today: [ConversationSummary] = [], yesterday: [ConversationSummary] = []
        var week: [ConversationSummary] = [], earlier: [ConversationSummary] = []
        for conversation in shown {
            if conversation.isPinned { pinned.append(conversation) }
            else if calendar.isDateInToday(conversation.updatedAt) { today.append(conversation) }
            else if calendar.isDateInYesterday(conversation.updatedAt) { yesterday.append(conversation) }
            else if conversation.updatedAt >= weekAgo { week.append(conversation) }
            else { earlier.append(conversation) }
        }
        return [
            ChatGroup(id: "pinned", title: "Pinned Conversations", conversations: pinned),
            ChatGroup(id: "today", title: "Today", conversations: today),
            ChatGroup(id: "yesterday", title: "Yesterday", conversations: yesterday),
            ChatGroup(id: "week", title: "Previous 7 Days", conversations: week),
            ChatGroup(id: "earlier", title: "Earlier", conversations: earlier),
        ].filter { !$0.conversations.isEmpty }
    }

    private func row(_ conversation: ConversationSummary) -> some View {
        Button { open(conversation.id) } label: {
            ConversationRow(
                conversation: conversation,
                isCurrent: assistant.isThinking && conversation.id == assistant.conversationID
            )
        }
        .buttonStyle(.pressableRow)
        // While Jot answers, only that conversation can be opened.
        .disabled(assistant.isThinking && conversation.id != assistant.conversationID)
        .listRowBackground(Theme.paper)
        .swipeActions {
            Button(role: .destructive) {
                Sounds.delete()
                withAnimation { assistant.deleteConversation(conversation.id) }
            } label: {
                Label("Delete", glyph: .trash)
            }
            .disabled(assistant.isThinking && conversation.id == assistant.conversationID)
        }
    }

    private func open(_ id: UUID) {
        if id != assistant.conversationID { assistant.openConversation(id) }
        appModel.jotPath.append(.jotChat)
    }

    private func startNew() {
        // An empty conversation is already a new one.
        if !assistant.messages.isEmpty { assistant.startNewConversation() }
        appModel.jotPath.append(.jotChat)
    }
}
