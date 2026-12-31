import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// What Jot's thread and every agent's have in common: how they begin, the day between what was said on
// one and on the next, the light on what was looked for, and an answer kept as a page.

// MARK: - How it begins

/// A thread with nothing said yet, Jot's and every agent's alike: the agent, large, and what it asks, in
/// the middle of what the bars leave free. Nothing else: not its instructions, nor things to ask for.
struct ThreadGreeting: View {
    let look: CursorLook

    var body: some View {
        // Smaller when the keyboard, or very large type, leaves it less room.
        ViewThatFits(in: .vertical) {
            whole(148)
            whole(96)
            title
        }
        .frame(maxWidth: .infinity)
        .containerRelativeFrame(.vertical) { height, _ in max(height - Theme.Space.l * 2, 0) }
        .accessibilityElement(children: .combine)
    }

    private func whole(_ size: CGFloat) -> some View {
        VStack(spacing: Theme.Space.l) {
            AgentFace(look, size: size)
            title
        }
    }

    private var title: some View {
        Text("What shall we do?").font(.jfPageTitle).foregroundStyle(Theme.ink).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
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
