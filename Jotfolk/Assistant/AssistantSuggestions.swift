import Foundation
import SwiftData
import JotfolkCore
import JotfolkData

/// One thing to ask, on the empty conversation: a short title to show and what it sends.
struct AssistantSuggestion: Codable, Hashable, Identifiable, Sendable {
    var title: String
    var prompt: String
    /// An SF Symbol from `AssistantSuggestions.symbols`.
    var symbol: String
    var id: String { title + "\u{1F}" + prompt }
}

/// What the empty conversation suggests, from what the person keeps in Jotfolk.
///
/// Nothing is asked of the model when the conversation opens. The suggestions on screen
/// are the ones kept from the last study, or, until there is one, a few made right here from
/// the person's own pages and to-dos. A study (one short call, a few hundred tokens) runs in
/// the background only when what the person keeps has changed and the last one is old
/// enough: at most every six hours, and at least every three days while things change. A
/// person with almost nothing written yet gets the general suggestions and no study at all.
enum AssistantSuggestions {
    /// What a study is made from: the titles of the person's own recent pages and their
    /// to-dos that are late or due soon. The sample pages don't count.
    struct Snapshot: Equatable, Sendable {
        struct PageLine: Equatable, Sendable {
            var title: String
            var parent: String?
            var daysAgo: Int
            var isDatabase: Bool
            var words: Int
        }

        struct TodoLine: Equatable, Sendable {
            var text: String
            var page: String
            /// Negative when late, 0 today.
            var dueIn: Int?
        }

        var pages: [PageLine] = []
        var todos: [TodoLine] = []
        /// All that's late and all that's for today, the same numbers the calendar shows.
        var late = 0
        var today = 0

        /// Too little to read anything into: the general suggestions fit better.
        var isNew: Bool {
            pages.filter { $0.words >= 20 || $0.isDatabase }.count < 2 && todos.count < 2
        }

        /// Changes when what is worth suggesting changes: the latest pages and the due to-dos,
        /// not every word typed.
        var fingerprint: String {
            let pagePart = pages.prefix(8).map(\.title).joined(separator: "|")
            let todoPart = todos.prefix(8).map { "\($0.text)@\($0.dueIn ?? 99)" }.joined(separator: "|")
            var hasher = StableHasher()
            hasher.combine(pagePart + "#" + todoPart)
            return hasher.value
        }

        /// The snapshot as the model reads it: short lines, nothing else.
        var digest: String {
            var lines: [String] = []
            if !pages.isEmpty {
                lines.append("Recent pages (newest first):")
                for page in pages.prefix(20) {
                    var line = "- " + page.title
                    if let parent = page.parent { line += " (in " + parent + ")" }
                    line += page.isDatabase ? ", a database" : ", \(page.words) words"
                    line += page.daysAgo == 0 ? ", edited today" : ", edited \(page.daysAgo) days ago"
                    lines.append(line)
                }
            }
            if !todos.isEmpty {
                lines.append("Open to-dos:")
                for todo in todos.prefix(12) {
                    var line = "- " + todo.text + " (page " + todo.page + ")"
                    if let due = todo.dueIn {
                        line += due < 0 ? ", \(-due) days late" : due == 0 ? ", due today" : ", due in \(due) days"
                    }
                    lines.append(line)
                }
            }
            return lines.joined(separator: "\n")
        }
    }

    /// The symbols a suggestion may use, so the model can't name one that doesn't exist.
    static let symbols: Set<String> = [
        "calendar", "checklist", "list.bullet.clipboard", "doc.text", "doc.text.magnifyingglass",
        "text.magnifyingglass", "questionmark.circle", "lightbulb", "graduationcap", "chart.bar",
        "pencil", "clock", "flag", "book", "text.append", "arrow.triangle.branch", "target",
    ]

    /// The first time, and for people with almost nothing written yet.
    static var general: [AssistantSuggestion] {
        [
            .init(title: String(localized: "What do I have today?"), prompt: String(localized: "What do I have today?"), symbol: "calendar"),
            .init(title: String(localized: "Start a project"), prompt: String(localized: "Help me start a project"), symbol: "flag"),
            .init(title: String(localized: "Set a reminder"), prompt: String(localized: "Help me set a reminder. Ask me what and when."), symbol: "clock"),
            .init(title: String(localized: "Make a study plan"), prompt: String(localized: "Help me make a study plan for my next exam. Ask me what I need first."), symbol: "graduationcap"),
        ]
    }

    /// What comes first, always: something of theirs, as it is now, that it can take care of.
    static func lead(from snapshot: Snapshot) -> AssistantSuggestion? {
        let late = snapshot.late, today = snapshot.today
        if late > 0 {
            return .init(title: late == 1 ? String(localized: "You have 1 task overdue. Shall I move it to today?") : String(localized: "You have \(late) tasks overdue. Shall I move them to today?"),
                         prompt: String(localized: "Move my overdue tasks to today."), symbol: "checklist")
        }
        if today > 1 {
            return .init(title: String(localized: "You have \(today) things today. Shall I put them in order?"),
                         prompt: String(localized: "Put what I have today in order: what first and why, in a few words."), symbol: "calendar")
        }
        return nil
    }

    /// The first one and the rest, without asking the same in two ways.
    static func led(_ rest: [AssistantSuggestion], by snapshot: Snapshot) -> [AssistantSuggestion] {
        guard let lead = lead(from: snapshot) else { return rest }
        let today = String(localized: "What do I have today?")
        return [lead] + rest.filter { $0.title != today }.prefix(3)
    }

    /// Made right here from the snapshot, with no call: what shows until the first study.
    static func local(from snapshot: Snapshot) -> [AssistantSuggestion] {
        guard !snapshot.isNew else { return general }
        var result: [AssistantSuggestion] = []
        let written = snapshot.pages.filter { !$0.isDatabase && $0.words >= 60 }
        if let page = written.first {
            result.append(.init(title: String(localized: "Summarize “\(page.title)”"),
                                prompt: String(localized: "Summarize my page “\(page.title)”: the key ideas, short and clear."), symbol: "doc.text.magnifyingglass"))
        }
        if let page = written.dropFirst().first ?? written.first {
            result.append(.init(title: String(localized: "Quiz me on “\(page.title)”"),
                                prompt: String(localized: "Quiz me on my page “\(page.title)”."), symbol: "questionmark.circle"))
        }
        if let soon = snapshot.todos.first(where: { ($0.dueIn ?? -1) > 0 }) {
            result.append(.init(title: String(localized: "Plan for “\(soon.text)”"),
                                prompt: String(localized: "Make me a plan to get “\(soon.text)” done in time, as to-dos with dates."), symbol: "target"))
        }
        for fallback in general where result.count < 4 && !result.contains(where: { $0.title == fallback.title }) {
            result.append(fallback)
        }
        return Array(result.prefix(4))
    }

    /// Reads the snapshot from the person's pages.
    @MainActor
    static func snapshot(in context: ModelContext, today: DueDay = .today()) -> Snapshot {
        var snapshot = Snapshot()
        let pageFetch = FetchDescriptor<Page>(
            predicate: #Predicate { $0.trashedAt == nil && $0.isTemplate == false },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        let pages = ((try? context.fetch(pageFetch)) ?? []).filter { $0.kind != .row && !isSample($0) && !$0.title.isEmpty }
        let now = Date.now
        for page in pages.prefix(24) {
            let days = max(0, Calendar.current.dateComponents([.day], from: page.updatedAt, to: now).day ?? 0)
            snapshot.pages.append(.init(
                title: String(page.title.prefix(80)),
                parent: page.parent.map { String($0.title.prefix(60)) }.flatMap { $0.isEmpty ? nil : $0 },
                daysAgo: days,
                isDatabase: page.kind == .database,
                words: page.plainTextCache.split(whereSeparator: \.isWhitespace).count
            ))
        }
        let todoFetch = FetchDescriptor<Block>(predicate: #Predicate { $0.typeRaw == "todo" && $0.isChecked == false })
        let open = ((try? context.fetch(todoFetch)) ?? []).filter { $0.page.map { $0.trashedAt == nil } ?? false }
        snapshot.late = open.count { $0.dueDay.map { $0 < today } ?? false }
        snapshot.today = open.count { $0.dueDay == today }
        let todos = open.filter { block in
            guard let page = block.page, !isSample(page) else { return false }
            return !block.plainText.trimmingCharacters(in: .whitespaces).isEmpty
        }
        let lines = todos.compactMap { block -> Snapshot.TodoLine? in
            let dueIn = block.dueDay.map { today.days(to: $0) }
            // Only what is late or due within two weeks, or undated and recent.
            if let dueIn, dueIn > 14 { return nil }
            if dueIn == nil, block.updatedAt < now.addingTimeInterval(-14 * 86_400) { return nil }
            return .init(text: String(block.plainText.prefix(80)), page: String((block.page?.title ?? "").prefix(60)), dueIn: dueIn)
        }
        snapshot.todos = lines.sorted { ($0.dueIn ?? 99) < ($1.dueIn ?? 99) }.prefix(16).map { $0 }
        return snapshot
    }

    /// The samples Jotfolk adds on install all hang from pages with these fixed ids.
    private static func isSample(_ page: Page) -> Bool {
        ([page] + page.ancestors).contains { $0.uuid.uuidString.hasPrefix("6A0F0C1E-0000-4000-8000-") }
    }

    // MARK: - Study

    /// What is kept between launches, in the account's settings.
    struct Kept: Codable, Equatable {
        var suggestions: [AssistantSuggestion]
        var fingerprint: String
        var studiedAt: Date
    }

    static let keptKey = "jotfolk.assistant.suggestions.v1"

    /// Whether a new study is worth its call.
    static func needsStudy(_ kept: Kept?, snapshot: Snapshot, now: Date = .now) -> Bool {
        guard !snapshot.isNew else { return false }
        guard let kept else { return true }
        let age = now.timeIntervalSince(kept.studiedAt)
        guard age > 6 * 3600 else { return false }
        return kept.fingerprint != snapshot.fingerprint || age > 3 * 86_400
    }

    static func instructions(language: String) -> String {
        """
        You suggest what a person could ask their notes assistant next, in a notes, study and \
        to-do app. You get a list of their recent pages and open to-dos. Suggest exactly 4 \
        things that are specific to what they keep (name their real pages and to-dos), useful \
        right now (late or due-soon work first, then recent study material, then planning), \
        and different from each other. The assistant can read, summarize and edit pages, \
        make study guides and quizzes, plan with dated to-dos and set reminders.
        Reply with only a JSON array, no other text: \
        [{"title": "...", "prompt": "...", "symbol": "..."}]
        - title: at most 32 characters, starts with a verb, no final period.
        - prompt: what the person sends, one or two sentences, in first person.
        - symbol: one of \(symbols.sorted().joined(separator: ", ")).
        Write in \(language).
        """
    }

    /// The model's array, kept only if every item is sound.
    static func parse(_ text: String) -> [AssistantSuggestion]? {
        guard let start = text.firstIndex(of: "["), let end = text.lastIndex(of: "]"), start < end,
              let data = String(text[start...end]).data(using: .utf8),
              let items = try? JSONDecoder().decode([AssistantSuggestion].self, from: data)
        else { return nil }
        let clean = items.compactMap { item -> AssistantSuggestion? in
            let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
            let prompt = item.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, title.count <= 48, !prompt.isEmpty, prompt.count <= 400 else { return nil }
            return .init(title: title, prompt: prompt, symbol: symbols.contains(item.symbol) ? item.symbol : "text.append")
        }
        return clean.count >= 3 ? Array(clean.prefix(4)) : nil
    }

    /// The device's language, named for the model.
    static var languageName: String {
        let code = Locale.current.language.languageCode?.identifier ?? "en"
        return Locale(identifier: "en").localizedString(forLanguageCode: code) ?? "English"
    }
}

/// A hash that is the same on every launch (Swift's own is seeded per run).
struct StableHasher {
    private var state: UInt64 = 0xcbf2_9ce4_8422_2325

    mutating func combine(_ text: String) {
        for byte in text.utf8 {
            state ^= UInt64(byte)
            state = state &* 0x100_0000_01b3
        }
    }

    var value: String { String(state, radix: 36) }
}

// MARK: - The model's side

extension AssistantModel {
    /// Shows the kept suggestions (or ones made here) at once, and studies again in the
    /// background if it is worth it. Called when the empty conversation appears.
    func refreshSuggestions(context: ModelContext) {
        let snapshot = AssistantSuggestions.snapshot(in: context)
        let kept = keptSuggestions
        let rest = snapshot.isNew ? AssistantSuggestions.general : kept.map(\.suggestions).flatMap { $0.isEmpty ? nil : $0 } ?? AssistantSuggestions.local(from: snapshot)
        suggestions = AssistantSuggestions.led(rest, by: snapshot)
        guard suggestionStudy == nil, AssistantSuggestions.needsStudy(kept, snapshot: snapshot) else { return }
        let client = JotClient.live(includeThoughts: false)
        suggestionStudy = Task { [weak self] in
            let found = await self?.study(snapshot, client: client)
            guard let self else { return }
            suggestionStudy = nil
            guard let found, !Task.isCancelled else { return }
            let kept = AssistantSuggestions.Kept(suggestions: found, fingerprint: snapshot.fingerprint, studiedAt: .now)
            keptSuggestions = kept
            // Only swapped in while nobody is reading them: never under the person's finger.
            if messages.isEmpty { suggestions = AssistantSuggestions.led(found, by: snapshot) }
        }
    }

    private func study(_ snapshot: AssistantSuggestions.Snapshot, client: JotClient) async -> [AssistantSuggestion]? {
        let contents: [JSONValue] = [["role": "user", "parts": [["text": .string(snapshot.digest)]]]]
        var text = ""
        do {
            let system = AssistantSuggestions.instructions(language: AssistantSuggestions.languageName)
            for try await part in client.stream(system: system, contents: contents, tools: .array([]), maxTokens: 600) {
                if let usage = TokenUsage(part: part) {
                    record(usage)
                } else if part["thought"]?.boolValue != true {
                    text += part["text"]?.stringValue ?? ""
                }
            }
        } catch {
            return nil
        }
        return AssistantSuggestions.parse(text)
    }

    private var keptSuggestions: AssistantSuggestions.Kept? {
        get {
            suggestionDefaults.data(forKey: AssistantSuggestions.keptKey)
                .flatMap { try? JSONDecoder().decode(AssistantSuggestions.Kept.self, from: $0) }
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                suggestionDefaults.set(data, forKey: AssistantSuggestions.keptKey)
            } else {
                suggestionDefaults.removeObject(forKey: AssistantSuggestions.keptKey)
            }
        }
    }
}
