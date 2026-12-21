import SwiftUI
import JotfolkDesign

/// Every conversation with Jot kept on this device, newest first. A tap opens one; a swipe
/// deletes it.
struct ConversationsSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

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
        NavigationStack {
            Group {
                if assistant.conversations.isEmpty {
                    InkVignette(
                        scene: .chat, width: 220,
                        title: Text("No conversations yet"),
                        detail: Text("Your conversations stay on this device.")
                    )
                } else if shown.isEmpty {
                    InkVignette(
                        scene: .noResults, width: 180,
                        title: Text("No Results for “\(query)”"),
                        detail: Text("Check the spelling or try a new search.")
                    )
                    .id(query)
                } else {
                    List {
                        ForEach(shown) { conversation in
                                Button {
                                    assistant.openConversation(conversation.id)
                                    dismiss()
                                } label: {
                                    ConversationRow(conversation: conversation, isCurrent: conversation.id == assistant.conversationID)
                                }
                                .buttonStyle(.pressableRow)
                                .disabled(assistant.isThinking)
                                .listRowBackground(Color.clear)
                                .swipeActions {
                                    Button(role: .destructive) {
                                        Sounds.delete(); withAnimation { assistant.deleteConversation(conversation.id) }
                                    } label: {
                                        Label("Delete", glyph: .trash)
                                    }
                                }
                        }
                        if query.isEmpty {
                            Text("Your conversations stay on this device.")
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
            .navigationTitle(Text("Conversations"))
            .searchable(text: $query, prompt: Text("Search conversations"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            #if os(macOS)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            #endif
        }
        // The sheet's own Liquid Glass shows through: no paper behind it.
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(width: 460, height: 560)
        #endif
    }
}

/// A conversation in a list: what was asked, the start of Jot's answer, and when.
struct ConversationRow: View {
    let conversation: ConversationSummary
    var isCurrent = false

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                HStack(spacing: Theme.Space.xs) {
                    if conversation.isPinned {
                        GlyphIcon(.pin, size: Theme.Icon.s)
                            .foregroundStyle(Theme.accent)
                            .accessibilityLabel(Text("Pinned"))
                    }
                    Text(conversation.title.isEmpty ? String(localized: "Untitled") : conversation.title)
                        .font(.jfBody.weight(.medium))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                }
                if !conversation.preview.isEmpty {
                    Text(conversation.preview)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: Theme.Space.s)
            VStack(alignment: .trailing, spacing: Theme.Space.xs) {
                Text(conversation.updatedAt, format: .relative(presentation: .named, unitsStyle: .abbreviated))
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                if isCurrent {
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 7, height: 7)
                        .accessibilityLabel(Text("Current conversation"))
                }
            }
        }
        .padding(.vertical, Theme.Space.xs)
        .contentShape(.rect)
    }
}
