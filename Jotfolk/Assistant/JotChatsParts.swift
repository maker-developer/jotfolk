import SwiftUI
import JotfolkDesign

// The pieces of the Jot tab's list of conversations (`JotChatsView`), in the watercolor of the
// tab bar and the chat (`InkPaint`, `InkPatch`, `HeadingStroke`): a drop of paint beside each
// conversation, a brushstroke under each section's name, and Jot's watercolor cube beside the
// conversation it's answering in. Rows on the white page, nothing more.

// MARK: - Topic

/// What a conversation seems to be about, read from its title, for the drop of paint beside it.
/// Only a hint for the eye: a title it doesn't recognise gets Jot's peach.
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

    /// The paint of the drop beside it, from the tab bar's colors: plans and to-dos in Today's
    /// sage, pages and study in Pages' sky, ideas and writing in Home's honey, and plain talk in
    /// Jot's own peach.
    var paint: InkPaint {
        switch self {
        case .plan, .tasks: .sage
        case .study, .document: .sky
        case .idea, .writing, .code, .mail: .honey
        case .chat: .peach
        }
    }
}

extension ConversationSummary {
    /// The title as listed: "Untitled" when there is none yet.
    var listedTitle: String {
        title.isEmpty ? String(localized: "Untitled") : title
    }
}

// MARK: - Drop

/// The drop of paint beside a conversation, in its topic's color. Each conversation keeps the
/// same edge, so drops one under another don't look stamped. While Jot answers in it, its
/// watercolor cube turns there instead.
struct ChatDrop: View {
    let conversation: ConversationSummary
    var isLive = false

    var body: some View {
        Group {
            if isLive {
                InkThinkingCube(size: 14)
            } else {
                InkPatch(paint: ChatTopic(conversation).paint, variant: variant, pooled: false)
                    .frame(width: 14, height: 14)
            }
        }
        .frame(width: 16, height: 16)
        .accessibilityHidden(true)
    }

    /// One of the patch's edges, fixed for each conversation.
    private var variant: Int {
        withUnsafeBytes(of: conversation.id.uuid) { bytes in bytes.reduce(0) { $0 + Int($1) } }
    }
}

// MARK: - Section header

/// A section's name over a short brushstroke of peach, like the headings in Jot's answers.
struct ChatSectionHeader: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.jfLabel.weight(.semibold))
                .foregroundStyle(Theme.graphite)
                // As written, not in the capitals a list gives its headers.
                .textCase(nil)
            HeadingStroke()
        }
        .padding(.top, Theme.Space.s)
        .accessibilityAddTraits(.isHeader)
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

/// A conversation in the list: its drop, its title and time, and the start of Jot's last
/// answer, or that Jot is answering now.
struct ChatLine: View {
    let conversation: ConversationSummary
    var isLive = false
    var dayIsShown = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            ChatDrop(conversation: conversation, isLive: isLive)
                // Sits on the middle of the title's line.
                .alignmentGuide(.firstTextBaseline) { dimensions in dimensions[VerticalAlignment.center] + 5 }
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
                        .foregroundStyle(InkPaint.peach.deep)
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
