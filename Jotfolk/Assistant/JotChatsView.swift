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
                    Label { Text("No conversations yet") } icon: { JotCat(mood: .idle, size: 48) }
                } description: {
                    Text("Ask about your pages, plan your week or study a topic.")
                } actions: {
                    Button { startNew() } label: {
                        Text("New Conversation")
                            .font(.jfSecondary.weight(.medium))
                            .foregroundStyle(Theme.onAccent)
                            .padding(.horizontal, Theme.Space.l)
                            .padding(.vertical, Theme.Space.s)
                            .background(Theme.accent, in: .capsule)
                    }
                    .buttonStyle(.pressable)
                }
                .foregroundStyle(Theme.graphite)
            } else if shown.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                List {
                    ForEach(shown) { conversation in
                        Button { open(conversation.id) } label: {
                            ConversationRow(
                                conversation: conversation,
                                isCurrent: assistant.isThinking && conversation.id == assistant.conversationID
                            )
                        }
                        .buttonStyle(.pressableRow)
                        // While Jot answers, only that conversation can be opened.
                        .disabled(assistant.isThinking && conversation.id != assistant.conversationID)
                        .listRowBackground(Color.clear)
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
                    if query.isEmpty {
                        Text("Your conversations with Jot stay on this device.")
                            .font(.jfLabel)
                            .foregroundStyle(Theme.graphite)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
                .pullToSync()
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .background(Theme.page)
        .navigationTitle("Jot")
        .searchable(text: $query, prompt: Text("Search conversations"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { startNew() } label: {
                    Glyph.plus.image(size: Theme.Icon.l)
                }
                .tint(Theme.ink)
                .disabled(assistant.isThinking)
                .accessibilityLabel(Text("New Conversation"))
            }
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
