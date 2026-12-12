import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Jot's panel: a quiet page of paper with the conversation, cards for what Jot created and
/// a glass field at the bottom. A side panel on iPad and Mac, a sheet on iPhone.
struct AssistantPanel: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    /// The page the person has open, if any ("this page").
    let pageID: UUID?

    @State private var draft = ""
    @State private var isEditingKey = false
    @FocusState private var isFieldFocused: Bool

    private var assistant: AssistantModel { appModel.assistant }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Space.xl) {
                        if !assistant.hasKey {
                            KeyPrompt { isEditingKey = true }
                        }
                        if assistant.messages.isEmpty {
                            ExampleConversation()
                            suggestions
                        } else {
                            ForEach(assistant.messages) { message in
                                MessageView(message: message, onOpen: open, onUndo: undo, isUndone: assistant.undone.contains)
                                    .id(message.id)
                            }
                            if assistant.isThinking {
                                ThinkingRow()
                                    .id("thinking")
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Space.l)
                    .padding(.top, Theme.Space.s)
                    .padding(.bottom, Theme.Space.xl)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: assistant.messages.count) {
                    withAnimation { proxy.scrollTo(assistant.messages.last?.id, anchor: .bottom) }
                }
                .onChange(of: assistant.isThinking) {
                    if assistant.isThinking { withAnimation { proxy.scrollTo("thinking", anchor: .bottom) } }
                }
            }
            inputBar
        }
        .background(Theme.page)
        .sheet(isPresented: $isEditingKey) {
            AssistantKeySheet()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: Theme.Space.s) {
            GlyphIcon(.sparkle, size: 18)
                .foregroundStyle(Theme.ink2)
            Text(verbatim: "Jot")
                .font(.jfHeading3)
                .foregroundStyle(Theme.ink)
            Spacer()
            Menu {
                Button {
                    assistant.clear()
                } label: {
                    Label("New Conversation", glyph: .plus)
                }
                .disabled(assistant.messages.isEmpty)
                Button {
                    isEditingKey = true
                } label: {
                    Label("Gemini Key", glyph: .settings)
                }
            } label: {
                GlyphIcon(.moreHorizontal, size: 20)
                    .foregroundStyle(Theme.graphite)
                    .frame(width: 36, height: 36)
                    .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Jot Options"))
            if appModel.usesTabs {
                Button("Done") { dismiss() }
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(Theme.ink2)
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.top, Theme.Space.m)
        .padding(.bottom, Theme.Space.s)
    }

    // MARK: - Suggestions

    /// A few things to ask, depending on where the person is. Jot stays quiet otherwise.
    private var suggestions: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Try")
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
                .textCase(.uppercase)
            ForEach(Array(suggestionKeys.enumerated()), id: \.offset) { _, key in
                Button {
                    send(String(localized: key))
                } label: {
                    Text(key)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.ink2)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, Theme.Space.m)
                        .padding(.vertical, Theme.Space.s)
                        .background(Theme.card, in: .capsule)
                        .overlay(Capsule().strokeBorder(Theme.line))
                }
                .buttonStyle(.plain)
                .disabled(!assistant.hasKey)
            }
        }
    }

    private var suggestionKeys: [LocalizedStringResource] {
        if pageID != nil {
            ["Summarize this page", "Pull the to-dos out of this page", "Quiz me on this page"]
        } else {
            ["What do I have today?", "When is my next exam?", "Remind me to review Krebs on Thursday at 9"]
        }
    }

    // MARK: - Input

    private var canSend: Bool {
        assistant.hasKey && !assistant.isThinking && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: Theme.Space.s) {
            TextField("Ask Jot", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.jfBody)
                .lineLimit(1...5)
                .focused($isFieldFocused)
                .disabled(!assistant.hasKey)
                .onSubmit { send(draft) }
                .padding(.vertical, Theme.Space.s + Theme.Space.xxs)
            if assistant.isThinking {
                Button {
                    assistant.stop()
                } label: {
                    Circle()
                        .strokeBorder(Theme.graphite, lineWidth: 1.5)
                        .overlay(RoundedRectangle(cornerRadius: 2).fill(Theme.graphite).frame(width: 9, height: 9))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Stop"))
            } else {
                Button {
                    send(draft)
                } label: {
                    GlyphIcon(.arrowUp, size: 18)
                        .foregroundStyle(canSend ? Color.white : Theme.graphite)
                        .frame(width: 32, height: 32)
                        .background(canSend ? Theme.accent : Theme.well, in: .circle)
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityLabel(Text("Send"))
            }
        }
        .padding(.leading, Theme.Space.l)
        .padding(.trailing, Theme.Space.xs + Theme.Space.xxs)
        .padding(.vertical, Theme.Space.xs)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Theme.Radius.panel))
        .padding(.horizontal, Theme.Space.m)
        .padding(.bottom, Theme.Space.m)
    }

    // MARK: - Actions

    private func send(_ text: String) {
        guard assistant.hasKey, !assistant.isThinking, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        assistant.send(text, openPageID: pageID, context: modelContext)
        draft = ""
    }

    private func open(_ pageID: UUID) {
        guard let page = PageRepository(context: modelContext).page(with: pageID), !page.isTrashed else { return }
        if appModel.usesTabs { dismiss() }
        appModel.open(page)
    }

    private func undo(_ change: AssistantChange) {
        withAnimation {
            let removed = assistant.undo(change, context: modelContext)
            if !removed.isEmpty { appModel.leave(pageIDs: removed) }
        }
    }
}

// MARK: - Messages

private struct MessageView: View {
    let message: AssistantModel.Message
    let onOpen: (UUID) -> Void
    let onUndo: (AssistantChange) -> Void
    let isUndone: (UUID) -> Bool

    var body: some View {
        switch message.role {
        case .person:
            PersonBubble(text: message.text)
        case .jot:
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                JotText(text: message.text, isError: message.isError)
                ForEach(message.changes) { change in
                    ChangeCard(change: change, isUndone: isUndone(change.id), onOpen: { onOpen(change.pageID) }, onUndo: { onUndo(change) })
                }
                if !message.sources.isEmpty {
                    SourceLinks(ids: message.sources, onOpen: onOpen)
                }
            }
        }
    }
}

/// The person's words: a soft gray block on the right.
private struct PersonBubble: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: Theme.Space.xxl)
            Text(text)
                .font(.jfBody)
                .foregroundStyle(Theme.ink)
                .textSelection(.enabled)
                .padding(.horizontal, Theme.Space.m)
                .padding(.vertical, Theme.Space.s + Theme.Space.xxs)
                .background(Theme.well, in: .rect(cornerRadius: Theme.Radius.card))
        }
    }
}

/// Jot's words: plain text on the paper, with light Markdown (bold, lists).
private struct JotText: View {
    let text: String
    var isError = false

    var body: some View {
        Text(attributed)
            .font(.jfBody)
            .foregroundStyle(isError ? Theme.graphite : Theme.ink)
            .lineSpacing(3)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var attributed: AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

/// What Jot created, with Open and Undo.
private struct ChangeCard: View {
    let change: AssistantChange
    var isUndone = false
    /// The sample card in the example conversation: drawn the same, but does nothing.
    var isSample = false
    var onOpen: () -> Void = {}
    var onUndo: () -> Void = {}

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            GlyphIcon(glyph, size: 18)
                .foregroundStyle(Theme.graphite)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(headline)
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(isUndone ? Theme.graphite : Theme.ink)
                    .strikethrough(isUndone)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(2)
                }
                if isUndone {
                    Text("Undone")
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                        .padding(.top, Theme.Space.xxs)
                } else {
                    HStack(spacing: Theme.Space.l) {
                        Button("Open", action: onOpen)
                            .foregroundStyle(Theme.accent)
                        Button("Undo", action: onUndo)
                            .foregroundStyle(Theme.graphite)
                    }
                    .font(.jfSecondary.weight(.medium))
                    .buttonStyle(.plain)
                    .disabled(isSample)
                    .padding(.top, Theme.Space.xs)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Theme.Space.m)
        .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.control))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.line))
    }

    private var glyph: Glyph {
        switch change.kind {
        case .createdPage: .fileText
        case .addedBlocks: .plus
        case .addedTask: .checkSquare
        }
    }

    private var headline: String {
        switch change.kind {
        case .createdPage: String(localized: "Created “\(change.pageTitle)”")
        case .addedBlocks: String(localized: "Added to “\(change.pageTitle)”")
        case .addedTask: change.detail
        }
    }

    private var subtitle: String {
        switch change.kind {
        case .createdPage:
            let count = Int(change.detail) ?? 0
            return String(localized: "\(count) blocks")
        case .addedBlocks:
            let count = Int(change.detail) ?? 0
            return String(localized: "\(count) blocks")
        case .addedTask:
            var parts: [String] = []
            if let due = change.due {
                var text = due.date().formatted(.dateTime.weekday(.wide).day().month(.wide))
                if let time = change.reminder {
                    text += " · " + time.date(on: due).formatted(date: .omitted, time: .shortened)
                }
                parts.append(text)
            }
            parts.append(String(localized: "in “\(change.pageTitle)”"))
            return parts.joined(separator: " · ")
        }
    }
}

/// The pages Jot read to answer.
private struct SourceLinks: View {
    let ids: [UUID]
    let onOpen: (UUID) -> Void
    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }) private var pages: [Page]

    var body: some View {
        let found = ids.compactMap { id in pages.first { $0.uuid == id } }
        if !found.isEmpty {
            HStack(spacing: Theme.Space.s) {
                ForEach(found.prefix(3)) { page in
                    Button {
                        onOpen(page.uuid)
                    } label: {
                        HStack(spacing: Theme.Space.xs) {
                            GlyphIcon(.fileText, size: 13)
                            Text(page.title.isEmpty ? String(localized: "Untitled") : page.title)
                                .lineLimit(1)
                        }
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                        .padding(.horizontal, Theme.Space.s)
                        .padding(.vertical, Theme.Space.xs)
                        .background(Theme.paper, in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct ThinkingRow: View {
    @State private var isPulsing = false

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            GlyphIcon(.sparkle, size: 16)
                .opacity(isPulsing ? 1 : 0.35)
            Text("Thinking…")
                .font(.jfSecondary)
        }
        .foregroundStyle(Theme.graphite)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever()) { isPulsing = true }
        }
    }
}

// MARK: - Samples

/// What a conversation with Jot looks like, shown until the first message. Written in Spanish,
/// like the sample pages.
private struct ExampleConversation: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text("Example")
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
                .textCase(.uppercase)
            PersonBubble(text: "Ponme repasar Krebs el jueves a las 9")
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                JotText(text: "Listo. Lo puse en **Mi semana** con aviso a las 9:00.")
                ChangeCard(change: Self.sampleTask, isSample: true)
            }
            PersonBubble(text: "¿Cuándo es mi próximo examen?")
            JotText(text: "Fisiología, el **20 de enero**. Está en Medicina · 2.º curso.")
        }
        .opacity(0.85)
        .accessibilityElement(children: .combine)
    }

    private static var sampleTask: AssistantChange {
        let today = DueDay.today()
        // The coming Thursday (weekday 5), or a week from today if today is Thursday.
        let thursday = RepeatRule.weekly(weekday: 5).first(onOrAfter: today.adding(days: 1))
        return AssistantChange(
            kind: .addedTask,
            pageID: UUID(),
            pageTitle: "Mi semana",
            detail: "Repasar Krebs",
            due: thursday,
            reminder: ReminderTime(hour: 9)
        )
    }
}

/// Shown until a key is saved: what Jot needs and where it goes.
private struct KeyPrompt: View {
    let onAdd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Jot needs a Gemini key")
                .font(.jfSecondary.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Text("For testing, the key stays in this device's Keychain. It never goes into the app's files or its code.")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
            Button("Add Key", action: onAdd)
                .buttonStyle(.glassProminent)
                .padding(.top, Theme.Space.xs)
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card))
    }
}
