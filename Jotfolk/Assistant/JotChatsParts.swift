import SwiftUI
import JotfolkDesign

// The pieces of the Jot tab's list of conversations (`JotChatsView`): the bar to ask Jot, with
// the cat lying on it, pinned conversations as small paper cards, and the rows below them.

// MARK: - Topic

/// What a conversation seems to be about, read from its title, for the small badge beside it.
/// Only a hint for the eye: a title it doesn't recognise gets a speech bubble.
enum ChatTopic: CaseIterable {
    case plan, study, tasks, document, idea, writing, code, mail, chat

    init(_ conversation: ConversationSummary) {
        let words = conversation.title
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
        self = Self.allCases.first { topic in
            words.contains { word in topic.starts.contains { word.hasPrefix($0) } }
        } ?? .chat
    }

    /// How words that point to the topic start, in Spanish and English, without accents.
    /// Checked in the order of the cases, so "Plan de estudio" is a plan.
    private var starts: [String] {
        switch self {
        case .plan: ["plan", "semana", "week", "agenda", "calendar", "examen", "exam", "fecha", "horario", "schedule", "cita", "viaje", "trip", "reunion", "meeting"]
        case .study: ["estudi", "study", "repas", "guia", "guide", "aprend", "learn", "clase", "class", "curso", "course", "temario", "flashcard", "quiz", "tarjeta"]
        case .tasks: ["tarea", "task", "pendiente", "checklist", "lista", "list", "compra", "shopping"]
        case .document: ["resum", "summar", "pdf", "document", "pagina", "page", "nota", "note", "lectura", "reading", "libro", "book"]
        case .idea: ["idea", "brainstorm", "lluvia", "nombre", "name"]
        case .writing: ["escrib", "write", "redact", "draft", "borrador", "ensayo", "essay", "texto", "carta", "letter"]
        case .code: ["codigo", "code", "swift", "bug", "script", "programa"]
        case .mail: ["correo", "email", "mail", "mensaje", "message", "respuesta", "reply"]
        case .chat: []
        }
    }

    var glyph: Glyph {
        switch self {
        case .plan: .calendar
        case .study: .graduationCap
        case .tasks: .listTodo
        case .document: .fileText
        case .idea: .bulbSoft
        case .writing: .penNib
        case .code: .code
        case .mail: .mail
        case .chat: .message
        }
    }

    /// The same soft colors as tags, one per topic, so a kind of conversation is easy to spot.
    var color: TagColor {
        switch self {
        case .plan: .sky
        case .study: .lavender
        case .tasks: .sage
        case .document: .sand
        case .idea: .peach
        case .writing: .rose
        case .code: .mint
        case .mail, .chat: .mist
        }
    }
}

extension ConversationSummary {
    /// The title as listed: "Untitled" when there is none yet.
    var listedTitle: String {
        title.isEmpty ? String(localized: "Untitled") : title
    }
}

// MARK: - Badge

/// A round badge for a conversation: its topic's glyph on its color. While Jot answers in it,
/// the cat thinks there instead.
struct ChatBadge: View {
    let topic: ChatTopic
    var isLive = false
    var size: CGFloat = Theme.Control.regular

    var body: some View {
        ZStack {
            if isLive {
                Circle()
                    .fill(Theme.page)
                    .overlay(Circle().strokeBorder(Theme.line, lineWidth: 0.75))
                JotCat(mood: .thinking, size: size * 0.68)
            } else {
                Circle()
                    .fill(topic.color.background)
                GlyphIcon(topic.glyph, size: size * 0.5)
                    .foregroundStyle(Theme.ink2)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Time

/// When a conversation last moved, short: the time today, then the day of the week, then the
/// date. Under the Today and Yesterday headers the time is enough.
struct ChatTime: View {
    let date: Date
    /// Whether a section header already says which day it was.
    var dayIsShown = false

    var body: some View {
        label
            .font(.jfLabel)
            .foregroundStyle(Theme.graphite)
            .monospacedDigit()
            .lineLimit(1)
    }

    @ViewBuilder
    private var label: some View {
        let calendar = Calendar.current
        let weekAgo = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: .now)) ?? .distantPast
        if calendar.isDateInToday(date) || (dayIsShown && calendar.isDateInYesterday(date)) {
            Text(date, format: .dateTime.hour().minute())
        } else if calendar.isDateInYesterday(date) {
            Text("Yesterday")
        } else if date >= weekAgo {
            Text(date, format: .dateTime.weekday(.wide))
        } else {
            Text(date, format: .dateTime.day().month(.abbreviated))
        }
    }
}

// MARK: - Row

/// A conversation in the list: its badge, title and time, and the start of Jot's last answer.
struct ChatLine: View {
    let conversation: ConversationSummary
    var isLive = false
    var dayIsShown = false

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            ChatBadge(topic: ChatTopic(conversation), isLive: isLive)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Text(conversation.listedTitle)
                        .font(.jfBody.weight(.medium))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: Theme.Space.s)
                    ChatTime(date: conversation.updatedAt, dayIsShown: dayIsShown)
                }
                if isLive {
                    Text("Jot is answering…")
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                } else if !conversation.preview.isEmpty {
                    Text(conversation.preview)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, Theme.Space.xs)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Pinned card

/// A pinned conversation as a small sheet of paper, the same size as Home's recent pages.
struct ChatCard: View {
    let conversation: ConversationSummary
    var isLive = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                ChatBadge(topic: ChatTopic(conversation), isLive: isLive, size: Theme.Control.compact)
                Spacer(minLength: 0)
                GlyphIcon(.pin, size: Theme.Icon.s)
                    .foregroundStyle(Theme.accent)
            }
            .padding(.bottom, Theme.Space.m)
            Text(conversation.listedTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if isLive {
                Text("Jot is answering…")
                    .font(.caption)
                    .foregroundStyle(Theme.accent)
                    .lineLimit(2)
                    .padding(.top, Theme.Space.xxs)
            } else if !conversation.preview.isEmpty {
                Text(conversation.preview)
                    .font(.caption)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .padding(.top, Theme.Space.xxs)
            }
            Spacer(minLength: Theme.Space.s)
            ChatTime(date: conversation.updatedAt)
        }
        .padding(Theme.Space.m + Theme.Space.xxs)
        .frame(width: 164, height: 164, alignment: .topLeading)
        .jfCard()
        .contentShape(.rect(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Ask bar

/// The way into a new conversation at the top of the list: a glass bar that reads like the
/// place to type, with Jot's cat lying along its top edge. While Jot answers, the cat thinks
/// and the bar opens that conversation.
struct AskJotBar: View {
    let isThinking: Bool
    let action: () -> Void

    /// The lying cat's width; its paws hang over the bar's top edge.
    private let catWidth: CGFloat = 64
    /// How much of the cat sits above the edge it lies on.
    private var catAboveEdge: CGFloat { catWidth * 26 / 40 * JotCat.lyingSurface }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.m) {
                GlyphIcon(.sparkle, size: Theme.Icon.m)
                    .foregroundStyle(isThinking ? Theme.accent : Theme.graphite)
                Text(isThinking ? LocalizedStringKey("Jot is answering…") : LocalizedStringKey("Ask Jot"))
                    .font(.jfBody)
                    .foregroundStyle(isThinking ? Theme.ink : Theme.graphite)
                    .lineLimit(1)
                Spacer(minLength: 0)
                GlyphIcon(isThinking ? .arrowRight : .plus, size: Theme.Icon.s, weight: GlyphStroke.bar)
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: Theme.Control.compact, height: Theme.Control.compact)
                    .background(Theme.accent, in: .circle)
            }
            .padding(.leading, Theme.Space.l)
            .padding(.trailing, Theme.Space.s)
            .frame(height: 52)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .buttonStyle(.pressable)
        .overlay(alignment: .topTrailing) {
            JotCat(mood: isThinking ? .thinking : .idle, size: catWidth, form: .lying, fill: Theme.page)
                .offset(x: -(Theme.Control.compact + Theme.Space.xl), y: -catAboveEdge)
                .allowsHitTesting(false)
        }
        .padding(.top, catAboveEdge)
        .accessibilityLabel(Text(isThinking ? LocalizedStringKey("Jot is answering…") : LocalizedStringKey("New Conversation")))
    }
}
