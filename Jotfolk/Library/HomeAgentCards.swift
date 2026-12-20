import SwiftUI
import JotfolkCore
import JotfolkDesign

// The agents' cards on Home: each agent keeps one, like a widget, with what its task leaves to
// glance at (a short summary, a few figures, a short list), and refreshes it each time it
// works, so not everything an agent does has to become a page. The agent sets it on the server
// (set_home_card, see supabase/functions/agents); Home only shows it.

/// Home's Agents section: one card per agent that has set one, the newest first. A card opens
/// the agent's chat (on iPhone in the Assistant tab, elsewhere over everything); its menu also
/// opens the page it points to and takes it off Home.
struct HomeAgentCards: View {
    /// Opens a page the card points to, when this device has it.
    let openPage: (UUID) -> Bool

    @Environment(AppModel.self) private var appModel
    @State private var store = AgentsStore.shared
    @State private var opened: OpenedAgent?

    private struct Shown: Identifiable, Equatable {
        let card: AgentCard
        let agent: Agent
        var id: UUID { card.id }
    }

    /// The cards of agents that still exist, with their agent.
    private var shown: [Shown] {
        store.cards.compactMap { card in
            store.agents.first { $0.id == card.id }.map { Shown(card: card, agent: $0) }
        }
    }

    var body: some View {
        Group {
            if !shown.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    HomeSectionTitle("Agents")
                        .jfArrival(3)
                    VStack(spacing: Theme.Space.m) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, pair in
                            Button { open(pair.agent) } label: {
                                AgentHomeCard(card: pair.card, agent: pair.agent, isWorking: store.latest[pair.agent.id]?.status.isActive == true)
                            }
                            .buttonStyle(.pressableCard)
                            .contextMenu { menu(pair.card, pair.agent) }
                            .jfArrival(4 + index, rise: 10)
                            .transition(.opacity.combined(with: .scale(scale: 0.97)))
                        }
                    }
                }
                .animation(Theme.Motion.standard, value: shown)
            }
        }
        .fullScreenCover(item: $opened) { open in
            NavigationStack {
                AgentDetailView(id: open.id, isCover: true)
            }
        }
        .task { await store.refresh() }
    }

    @ViewBuilder
    private func menu(_ card: AgentCard, _ agent: Agent) -> some View {
        Button { open(agent) } label: { Label("Open Chat", glyph: .message) }
        if let page = card.page {
            Button { _ = openPage(page) } label: { Label("Open Page", glyph: .fileText) }
        }
        Divider()
        Button(role: .destructive) {
            Task { try? await store.removeCard(card) }
        } label: {
            Label("Remove from Home", glyph: .close)
        }
    }

    /// On the phone the agent's chat takes the Assistant tab, as from the drawer; elsewhere it
    /// opens over everything.
    private func open(_ agent: Agent) {
        if appModel.usesTabs {
            appModel.openAgentID = agent.id
            appModel.isAssistantDrawerOpen = false
            appModel.tab = .jot
        } else {
            opened = OpenedAgent(id: agent.id)
        }
    }
}

/// One agent's card: whose it is and when it changed, then its title, its words, its figures
/// side by side and its list, on a sheet of paper like Home's other cards.
struct AgentHomeCard: View {
    let card: AgentCard
    let agent: Agent
    var isWorking = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            header
            Text(verbatim: card.title)
                .font(.jfBody.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
            if !card.body.isEmpty {
                Text(Self.markdown(card.body))
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !card.figures.isEmpty {
                figures
                    .padding(.top, Theme.Space.xxs)
            }
            if !card.items.isEmpty {
                items
            }
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .contentShape(.rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var header: some View {
        HStack(spacing: Theme.Space.s) {
            AgentMark(icon: agent.icon ?? "", size: 22, paint: agent.paint, variant: agent.variant)
            Text(verbatim: agent.name)
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .lineLimit(1)
            Spacer(minLength: Theme.Space.s)
            if isWorking {
                InkThinkingCube(size: 12)
                    .foregroundStyle(Theme.ink2)
                    .accessibilityLabel(Text("Working…"))
            } else if let updated = card.updatedAt {
                Text(updated, format: .relative(presentation: .named))
                    .font(.footnote)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(1)
            }
        }
    }

    private var figures: some View {
        HStack(alignment: .top, spacing: Theme.Space.l) {
            ForEach(Array(card.figures.enumerated()), id: \.offset) { _, figure in
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(verbatim: figure.value)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                            .monospacedDigit()
                        if let note = figure.note {
                            Text(verbatim: note)
                                .font(.footnote)
                                .foregroundStyle(Theme.graphite)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    Text(verbatim: figure.label)
                        .font(.footnote)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var items: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(card.items.enumerated()), id: \.offset) { index, item in
                if index > 0 {
                    Rectangle().fill(Theme.line).frame(height: 0.5)
                        .padding(.leading, 18)
                }
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Group {
                        if item.done {
                            GlyphIcon(.check, size: 11)
                        } else {
                            Circle().frame(width: 5, height: 5)
                                .frame(width: 11)
                        }
                    }
                    .foregroundStyle(Theme.graphite)
                    .frame(width: 10)
                    Text(verbatim: item.text)
                        .font(.jfSecondary)
                        .foregroundStyle(item.done ? Theme.graphite : Theme.ink)
                        .strikethrough(item.done, color: Theme.graphite)
                        .lineLimit(2)
                    Spacer(minLength: Theme.Space.s)
                    if let detail = item.detail {
                        Text(verbatim: detail)
                            .font(.footnote)
                            .foregroundStyle(Theme.graphite)
                            .lineLimit(1)
                    }
                }
                .padding(.vertical, 7)
            }
        }
    }

    /// The card's words with their light Markdown (bold, italics, links); plain if it won't read.
    static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}
