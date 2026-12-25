import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// What Jot's thread and every agent's have in common: how they begin, the day between what was said on
// one and on the next, the light on what was looked for, and an answer kept as a page.

// MARK: - How it begins

/// A thread with nothing said yet: who it is, and what to say to it.
struct ThreadGreeting: View {
    let look: CursorLook
    var mood = CursorMood.calm
    var title: LocalizedStringKey = "What shall we do?"
    let line: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            AgentFace(look, mood: mood, size: 76).padding(.leading, -6).padding(.bottom, Theme.Space.xs)
            Text(title).font(.jfPageTitle).foregroundStyle(Theme.ink)
            Text(verbatim: line).font(.jfBody).foregroundStyle(Theme.graphite).lineLimit(4)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: ChatInk.readingWidth, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// In the middle of an empty thread, a little up; with very large type, from the top down, as long as it is.
struct ThreadMiddle: ViewModifier {
    @Environment(\.dynamicTypeSize) private var type

    func body(content: Content) -> some View {
        if type.isAccessibilitySize {
            content.padding(.top, Theme.Space.l)
        } else {
            content.containerRelativeFrame(.vertical, alignment: .center) { length, _ in length * 0.82 }
        }
    }
}

/// What to say to it, as quiet rows.
struct SuggestionRows: View {
    struct Row: Hashable {
        let title: String
        let symbol: String
        let prompt: String
    }

    var heading: String?
    let rows: [Row]
    let onSend: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let heading {
                Text(verbatim: heading)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(1)
                    .padding(.bottom, Theme.Space.xs)
                    .contentTransition(.opacity)
            }
            ForEach(Array(rows.enumerated()), id: \.element) { index, row in
                Button { onSend(row.prompt) } label: {
                    HStack(spacing: Theme.Space.m) {
                        ChatSymbol(row.symbol, size: 20, weight: .regular)
                            .foregroundStyle(Theme.graphite)
                            .frame(width: 24)
                        Text(row.title)
                            .font(.jfBody)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: Theme.Space.s)
                    }
                    .padding(.vertical, Theme.Space.s + 2)
                    .contentShape(.rect)
                }
                .buttonStyle(.pressableRow)
                .accessibilityHint(Text(row.prompt))
                // One after another, under the greeting.
                .jfArrival(index + 1)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension SuggestionRows.Row {
    /// What a new agent could take care of. The ones that need a subject wait in the field for it.
    static let jobs: [Self] = [
        .init(title: String(localized: "Every morning, tell me what I have today"), symbol: "clock", prompt: String(localized: "Every morning at 8, tell me what I have that day and what's overdue.")),
        .init(title: String(localized: "Follow a subject and tell me what's new"), symbol: "globe", prompt: String(localized: "Follow this subject and tell me what's new every morning: ")),
        .init(title: String(localized: "Look after a project"), symbol: "flag", prompt: String(localized: "Look after this project, tell me what's missing and move it forward: ")),
        .init(title: String(localized: "Tidy my pages every week"), symbol: "folder", prompt: String(localized: "Every Sunday at 6 PM, look over my new pages, put each one where it goes and tell me what you moved.")),
    ]
}

// MARK: - As it goes

/// The day, between what was said on one and on the next.
struct DayMark: View {
    let day: Date

    var body: some View {
        Text(verbatim: Self.words(day)).font(.jfLabel).foregroundStyle(Theme.graphite).frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
    }

    static func words(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return String(localized: "Today") }
        if calendar.isDateInYesterday(day) { return String(localized: "Yesterday") }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: calendar.startOfDay(for: .now)).day ?? 0
        let words = (0..<7).contains(days) ? day.formatted(.written.weekday(.wide)) : day.formatted(.written.weekday(.abbreviated).day().month(.abbreviated))
        return words.capitalizedFirst
    }

    /// Those that start a day: the first of each one, but not today's when it's all there is.
    static func days(_ dates: [Date?]) -> [Date?] {
        var last: Date?
        return dates.map { date in
            guard let date else { return nil }
            defer { last = date }
            if let last { return Calendar.current.isDate(last, inSameDayAs: date) ? nil : date }
            return Calendar.current.isDateInToday(date) ? nil : date
        }
    }
}

/// Under a thread's field: the words are seen bending in its glass and are gone by its lower edge, so
/// no line of them is left between it and the tabs. It starts at the glass, never above it, where it
/// would be a strip that cuts them.
struct FieldFade: ViewModifier {
    func body(content: Content) -> some View {
        content.background {
            VStack(spacing: 0) {
                LinearGradient(stops: [
                    .init(color: Theme.page.opacity(0), location: 0), .init(color: Theme.page.opacity(0.1), location: 0.2),
                    .init(color: Theme.page.opacity(0.45), location: 0.5), .init(color: Theme.page.opacity(0.85), location: 0.8), .init(color: Theme.page, location: 1),
                ], startPoint: .top, endPoint: .bottom)
                .frame(height: 64)
                Theme.page
            }
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Coming back to something

/// A place in a thread, to go back to.
struct ThreadSpot: Equatable {
    /// Whose thread: Jot's too.
    let agent: UUID
    /// The message, the run or the call.
    let id: UUID
    let date: Date?
}

/// A light on what the person came back to, gone in a moment.
struct FoundLight: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        content.background {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.accent.opacity(isOn ? 0.1 : 0))
                .padding(-Theme.Space.s)
                .animation(Theme.Motion.gentle, value: isOn)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - Kept

/// An answer as a page of its own.
enum AnswerPage {
    /// Written words as what goes in a page.
    static func blocks(_ text: String) -> [JSONValue] {
        AnswerBlock.parse(text).compactMap { block in
            switch block {
            case .paragraph(let words): return ["type": "paragraph", "text": .string(words)]
            case .heading(let words): return ["type": "heading2", "text": .string(words)]
            case .bullet(let words, _): return ["type": "bulleted", "text": .string(words)]
            case .numbered(_, let words): return ["type": "numbered", "text": .string(words)]
            case .quote(let words): return ["type": "quote", "text": .string(words)]
            case .table(let table): return ["type": "table", "text": .string(table.markdown)]
            case .code(let code, let language):
                var item: [String: JSONValue] = ["type": "code", "text": .string(code)]
                if let language { item["language"] = .string(language) }
                return .object(item)
            case .rule: return nil
            }
        }
    }

    @MainActor
    static func make(_ text: String, title: String, in context: ModelContext) -> Page? {
        let blocks = blocks(text)
        guard !blocks.isEmpty else { return nil }
        let repository = PageRepository(context: context)
        let outcome = AssistantTools(repository: repository, edits: EditSession()).run("create_page", ["title": .string(title), "blocks": .array(blocks)])
        try? context.save()
        guard let id = outcome.response["created_page_id"]?.stringValue.flatMap(UUID.init(uuidString:)) else { return nil }
        Sounds.play(.create)
        return repository.page(with: id)
    }
}
