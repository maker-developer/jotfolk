import SwiftUI
import LinkPresentation
import UniformTypeIdentifiers
import JotfolkCore
import JotfolkDesign

// The agents' cards on Home: each agent keeps one, like a widget, with what its task leaves to
// glance at (a short summary, a few figures, a short list), and refreshes it each time it
// works, so not everything an agent does has to become a page. The agent sets it on the server
// (set_home_card, see supabase/functions/agents); Home only shows it.

/// Home's Agents section: one card per agent that has set one, the newest first, one under
/// another. A card's header opens the agent's chat (on iPhone in the Assistant tab, elsewhere
/// over everything); its links open in the browser; its menu also opens the page it points to
/// and takes it off Home.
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
        // A stack, not a Group: with no cards yet it still loads them (an empty Group runs no task).
        VStack(spacing: 0) {
            if !shown.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    HomeSectionTitle("Agents")
                        .jfArrival(3)
                    VStack(spacing: Theme.Space.m) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, pair in
                            AgentHomeCard(card: pair.card, agent: pair.agent, isWorking: store.latest[pair.agent.id]?.status.isActive == true,
                                          openChat: { open(pair.agent) })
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

/// One agent's card, a bulletin: whose it is and when it changed, then its title, its words (whole,
/// or a tap away when long), its figures side by side, its list, and the web pages it points to,
/// on a sheet of paper like Home's other cards.
struct AgentHomeCard: View {
    let card: AgentCard
    let agent: Agent
    var isWorking = false
    var openChat: () -> Void = {}

    @State private var isExpanded = false

    /// Long words show their first lines, and the rest a tap away.
    private var isLong: Bool {
        card.body.count > 280 || card.body.split(separator: "\n").count > 5
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            header
            Text(verbatim: card.title)
                .font(.jfBody.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !card.body.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text(Self.markdown(card.body))
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(isLong && !isExpanded ? 5 : nil)
                        .fixedSize(horizontal: false, vertical: true)
                    if isLong {
                        Button {
                            withAnimation(Theme.Motion.standard) { isExpanded.toggle() }
                        } label: {
                            Text(isExpanded ? "Show less" : "Show more")
                                .font(.jfSecondary.weight(.medium))
                                .foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !card.figures.isEmpty {
                figures
                    .padding(.top, Theme.Space.xxs)
            }
            if !card.items.isEmpty {
                items
            }
            if !card.links.isEmpty {
                AgentCardLinks(links: card.links)
                    .padding(.top, Theme.Space.xs)
            }
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .contentShape(.rect(cornerRadius: Theme.Radius.card, style: .continuous))
    }

    /// Whose card it is, a tap away from its chat.
    private var header: some View {
        Button(action: openChat) {
            HStack(spacing: Theme.Space.s) {
                AgentMark(icon: agent.icon ?? "", size: 22, paint: agent.paint, variant: agent.variant)
                Text(verbatim: agent.name)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(1)
                Spacer(minLength: Theme.Space.s)
                if isWorking {
                    InkScribble(width: 26)
                        .foregroundStyle(Theme.ink2)
                        .accessibilityElement()
                        .accessibilityLabel(Text("Working…"))
                } else if let updated = card.updatedAt {
                    Text(updated, format: .relative(presentation: .named))
                        .font(.footnote)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
                GlyphIcon(.chevronRight, size: 11)
                    .foregroundStyle(Theme.graphite.opacity(0.7))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityHint(Text("Open Chat"))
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
                        .lineLimit(2)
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
                        .fixedSize(horizontal: false, vertical: true)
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

/// The web pages a card points to: one shows whole, several side by side to swipe through,
/// with dots saying where the person is.
struct AgentCardLinks: View {
    let links: [AgentCard.Link]

    @State private var current: Int? = 0

    var body: some View {
        if links.count == 1, let link = links.first {
            AgentCardStory(link: link, isInRow: false)
        } else {
            VStack(spacing: Theme.Space.s) {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: Theme.Space.s) {
                        ForEach(Array(links.enumerated()), id: \.offset) { index, link in
                            AgentCardStory(link: link, isInRow: true)
                                .containerRelativeFrame(.horizontal) { width, _ in width * 0.88 }
                                .id(index)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $current)
                dots
            }
        }
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(links.indices, id: \.self) { index in
                Circle()
                    .fill(index == (current ?? 0) ? Theme.ink2 : Theme.graphite.opacity(0.3))
                    .frame(width: 6, height: 6)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(Theme.Motion.quick, value: current)
        .accessibilityHidden(true)
    }
}

/// One web page on a card: its picture, its site, its headline and a line about it. A tap opens
/// it in the browser.
private struct AgentCardStory: View {
    let link: AgentCard.Link
    /// In a row to swipe: every page keeps the same height, so the row doesn't jump.
    let isInRow: Bool

    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            openURL(link.url)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                CardLinkPicture(link: link)
                    .frame(height: isInRow ? 150 : 180)
                    .frame(maxWidth: .infinity)
                    .clipped()
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text(verbatim: link.source ?? link.host)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                    Text(verbatim: link.title)
                        .font(.jfSecondary.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2, reservesSpace: isInRow)
                    if let text = link.text, !text.isEmpty {
                        Text(verbatim: text)
                            .font(.footnote)
                            .foregroundStyle(Theme.ink2)
                            .multilineTextAlignment(.leading)
                            .lineLimit(isInRow ? 3 : 5, reservesSpace: isInRow)
                    } else if isInRow {
                        Text(verbatim: " \n \n ")
                            .font(.footnote)
                            .accessibilityHidden(true)
                    }
                }
                .padding(Theme.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.card, in: .rect(cornerRadius: 12, style: .continuous))
            .clipShape(.rect(cornerRadius: 12, style: .continuous))
            .contentShape(.rect(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.pressableCard)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Opens in the browser"))
        .contextMenu {
            Button { openURL(link.url) } label: { Label("Open in Browser", glyph: .compass) }
            Button { Clipboard.copy(link.url.absoluteString) } label: { Label("Copy Link", glyph: .link) }
            ShareLink(item: link.url) { Label("Share", glyph: .upload) }
        }
    }
}

/// A link's picture: the one the agent gave, else the page's own, else its site's initial.
private struct CardLinkPicture: View {
    let link: AgentCard.Link

    @State private var image: UIImage?
    @State private var isLoading = true

    var body: some View {
        ZStack {
            Theme.line.opacity(0.5)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else if !isLoading {
                Text(verbatim: String(link.host.prefix(1)).uppercased())
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.graphite.opacity(0.6))
            }
        }
        .task(id: link.url) {
            let found = await LinkPictures.picture(for: link)
            withAnimation(Theme.Motion.quick) {
                image = found
                isLoading = false
            }
        }
        .accessibilityHidden(true)
    }
}

/// Pictures for the links on Home's cards, looked for once per address and kept while the app
/// runs: the agent's own address for it first, then the page's preview picture.
@MainActor
enum LinkPictures {
    private static var known: [URL: UIImage] = [:]
    private static var missing: Set<URL> = []

    static func picture(for link: AgentCard.Link) async -> UIImage? {
        if let image = known[link.url] { return image }
        if missing.contains(link.url) { return nil }
        var found: UIImage?
        if let address = link.image, LinkReader.isAllowed(address) {
            found = await download(address)
        }
        if found == nil, LinkReader.isAllowed(link.url) {
            found = await preview(of: link.url)
        }
        if let found { known[link.url] = found } else { missing.insert(link.url) }
        return found
    }

    private static func download(_ url: URL) async -> UIImage? {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(LinkReader.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false else { return nil }
        return await shrink(data)
    }

    private static func preview(of url: URL) async -> UIImage? {
        let provider = LPMetadataProvider()
        provider.timeout = 12
        guard let metadata = try? await provider.startFetchingMetadata(for: url),
              let item = metadata.imageProvider else { return nil }
        let data: Data? = await withCheckedContinuation { continuation in
            _ = item.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                continuation.resume(returning: data)
            }
        }
        guard let data else { return nil }
        return await shrink(data)
    }

    /// A picture no bigger than the card needs, decoded away from the main thread.
    nonisolated private static func shrink(_ data: Data) async -> UIImage? {
        guard let image = UIImage(data: data) else { return nil }
        let width: CGFloat = 900
        guard image.size.width > width else { return await image.byPreparingForDisplay() ?? image }
        let size = CGSize(width: width, height: (image.size.height * width / image.size.width).rounded())
        return await image.byPreparingThumbnail(ofSize: size) ?? image
    }
}
