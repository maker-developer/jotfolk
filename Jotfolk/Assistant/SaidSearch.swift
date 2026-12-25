import SwiftUI
import JotfolkCore
import JotfolkDesign

// Looking for something that was said, with Jot or with any agent, from their list.

/// Something said where the words looked for are.
struct SaidResult: Identifiable {
    let id: UUID
    let agent: UUID
    let isPerson: Bool
    let match: SaidMatch
    let date: Date?

    var spot: ThreadSpot { ThreadSpot(agent: agent, id: id, date: date) }
}

@MainActor
enum SaidSearch {
    static let most = 40

    /// In Jot's thread, which is all on the device, the newest first.
    static func jot(_ words: String, in assistant: AssistantModel, around room: Int = 60) -> [SaidResult] {
        guard Crew.shared.hasJot else { return [] }
        var date = Date.now, found: [SaidResult] = []
        for message in assistant.messages.reversed() {
            date = message.startedAt ?? message.finishedAt ?? date
            if let call = message.call {
                if let line = call.lines.lazy.compactMap({ line in SaidMatch.find(words, in: line.text, around: room).map { (line.isPerson, $0) } }).first { found.append(.init(id: message.id, agent: AgentStage.jot, isPerson: line.0, match: line.1, date: date)) }
            } else if !message.text.isEmpty, message.news == nil, let match = SaidMatch.find(words, in: message.role == .person ? message.text : BackgroundAnswer.plainText(of: message.text), around: room) {
                found.append(.init(id: message.id, agent: AgentStage.jot, isPerson: message.role == .person, match: match, date: date))
            }
        }
        return found
    }

    /// In what's been said with an agent: one for each thing asked, where the answer counts first.
    static func agents(_ words: String, runs: [AgentRun], calls: [AgentCall], around room: Int = 60) -> [SaidResult] {
        let said = runs.compactMap { run -> SaidResult? in
            if let summary = run.summary, let match = SaidMatch.find(words, in: BackgroundAnswer.plainText(of: AgentText.clean(summary)), around: room) { return .init(id: run.id, agent: run.agent, isPerson: false, match: match, date: run.createdAt) }
            return SaidMatch.find(words, in: run.request, around: room).map { .init(id: run.id, agent: run.agent, isPerson: true, match: $0, date: run.createdAt) }
        }
        let spoken = calls.compactMap { call -> SaidResult? in
            call.lines.lazy.compactMap { line in SaidMatch.find(words, in: line.text, around: room).map { .init(id: call.id, agent: call.agent, isPerson: line.isPerson, match: $0, date: call.createdAt) } }.first
        }
        return said + spoken
    }

    /// As it was looked for, first; then the newest.
    static func sorted(_ results: [SaidResult]) -> [SaidResult] {
        Array(results.sorted { $0.match.isWhole == $1.match.isWhole ? ($0.date ?? .distantPast) > ($1.date ?? .distantPast) : $0.match.isWhole }.prefix(most))
    }
}

/// What was found, in the place of the list: whose thread, the words in what was said, and when.
struct SaidResults: View {
    let words: String
    let onOpen: (SaidResult) -> Void
    @Environment(AppModel.self) private var appModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var remote: (words: String, results: [SaidResult]) = ("", [])
    @State private var isLooking = false

    private var results: [SaidResult] {
        SaidSearch.sorted(SaidSearch.jot(words, in: appModel.assistant) + (remote.words == words ? remote.results : []))
    }

    var body: some View {
        let results = results
        VStack(alignment: .leading, spacing: 2) {
            ForEach(results) { result in row(result) }
            if results.isEmpty, !isLooking {
                Text("No Results").font(.jfSecondary).foregroundStyle(Theme.graphite).padding(Theme.Space.m).transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Theme.Motion.quick, value: results.map(\.id))
        .task(id: words) {
            isLooking = true
            defer { isLooking = false }
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            let found = await AgentsStore.shared.search(words)
            if !Task.isCancelled { remote = (words, found) }
        }
    }

    private func row(_ result: SaidResult) -> some View {
        let partner = appModel.partner(result.agent), match = result.match
        return Button { onOpen(result) } label: {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                AgentCursor(partner.look, size: 28, hasShadow: false).padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    (Text(verbatim: match.before) + Text(verbatim: match.words).fontWeight(.semibold) + Text(verbatim: match.after))
                        .font(.jfSecondary).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                    Text(verbatim: [result.isPerson ? String(localized: "You") : partner.name, result.date.map(DayMark.words)].compactMap { $0 }.joined(separator: " · "))
                        .font(.jfLabel).foregroundStyle(Theme.graphite).lineLimit(typeSize.isAccessibilitySize ? 2 : 1).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.s + 2)
            .contentShape(.rect(cornerRadius: Theme.Radius.panel))
        }
        .buttonStyle(.pressableRow)
        .transition(.opacity)
    }
}
