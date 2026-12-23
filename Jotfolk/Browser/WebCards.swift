import Foundation
import SwiftUI
import LinkPresentation
import JotfolkCore
import JotfolkDesign

// What's found on the web, shown in the thread as what it is: a product with its picture and its
// price, a place, an article. The model says which; the pictures and the addresses are the page's own,
// by their numbers, so it neither reads nor writes them.

/// One thing found.
struct WebCard: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var title: String
    var price = ""
    /// What it was before, if it's less now.
    var before = ""
    /// A line or two: when it arrives, how many stars, why this one.
    var detail = ""
    /// A word to set it apart: "La más barata".
    var badge = ""
    var facts: [Fact] = []
    var link: String?
    var image: String?

    struct Fact: Codable, Hashable, Sendable { var name: String; var value: String }

    var url: URL? { link.flatMap(BrowserAddress.url) }
    var site: String { BrowserAddress.site(url) }
}

/// Those of one answer that go together.
struct WebCardGroup: Codable, Hashable, Identifiable, Sendable {
    enum Look: String, Codable, Sendable { case cards, list, one }
    var id = UUID()
    var title = ""
    var look = Look.cards
    var cards: [WebCard]
}

/// `show_results`.
enum WebCardTools {
    nonisolated static let show = "show_results"
    nonisolated static let most = 12

    nonisolated static let item: JSONValue = [
        "type": "object",
        "properties": [
            "card": ["type": "string", "description": "One a helper found, by its id: then nothing else is needed."],
            "title": ["type": "string"],
            "price": ["type": "string", "description": "As written, with its currency."],
            "before": ["type": "string", "description": "The price it had, if it's reduced."],
            "detail": ["type": "string", "description": "A short line: stars, when it arrives, where it is, why this one."],
            "badge": ["type": "string", "description": "Two or three words to set one apart, like “La más barata”. On one or two at most."],
            "facts": ["type": "array", "items": ["type": "object", "properties": ["name": ["type": "string"], "value": ["type": "string"]]], "description": "For look one: what's worth knowing of it."],
            "picture": ["type": "integer", "description": "The number of its picture on the page (picture 12)."],
            "ref": ["type": "integer", "description": "The number of its link on the page."],
            "link": ["type": "string", "description": "Its address, when there's no ref (from search_web or read_link). Its picture is found by itself."],
        ],
    ]

    nonisolated static let declaration: JSONValue = [
        "name": "show_results",
        "description": "Shows the person what was found as cards in the thread, with their pictures, prices and links: products, places, homes, recipes, articles, videos… Use it instead of a list in words. Pictures and links go by the numbers use_browser gave in this request, or with the link.",
        "parameters": [
            "type": "object",
            "properties": [
                "title": ["type": "string", "description": "Optional: a few words over them."],
                "look": ["type": "string", "enum": ["cards", "list", "one"], "description": "cards: side by side, for what's chosen by its picture. list: one under another, for articles or places. one: a single thing in full, with its facts."],
                "items": ["type": "array", "items": item],
            ],
            "required": ["items"],
        ],
    ]

    /// The things a call tells, with the page's own pictures and links in the place of their numbers.
    static func cards(_ args: JSONValue, pictures: [Int: String], links: [Int: String], page: (url: URL, title: String)? = nil, found: [String: WebCard] = [:]) -> [WebCard] {
        (args["items"]?.arrayValue ?? []).prefix(most).compactMap { item in
            func text(_ key: String, _ length: Int) -> String { String((item[key]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(length)) }
            var card = item["card"]?.stringValue.flatMap { found[$0] } ?? WebCard(title: "")
            card.id = UUID()
            if !text("title", 160).isEmpty { card.title = text("title", 160) }
            if !text("price", 40).isEmpty { card.price = text("price", 40) }
            if !text("before", 40).isEmpty { card.before = text("before", 40) }
            if !text("detail", 200).isEmpty { card.detail = text("detail", 200) }
            card.badge = text("badge", 32)
            card.facts = (item["facts"]?.arrayValue ?? []).prefix(8).compactMap { fact in
                guard let name = fact["name"]?.stringValue, let value = fact["value"]?.stringValue, !value.isEmpty else { return nil }
                return WebCard.Fact(name: String(name.prefix(40)), value: String(value.prefix(120)))
            }
            if let link = item["ref"]?.intValue.flatMap({ links[$0] }) ?? item["link"]?.stringValue, let url = BrowserAddress.url(link), isOpen(url) { card.link = url.absoluteString }
            // A thing's own page has no link to itself: it's the page it's on.
            if card.link == nil, let page, isOpen(page.url), BrowserRules.isPage(page.url, titled: page.title, of: card.title) { card.link = page.url.absoluteString }
            if let image = item["picture"]?.intValue.flatMap({ pictures[$0] }), let url = URL(string: image), isOpen(url) { card.image = image }
            return card.title.isEmpty ? nil : card
        }
    }

    private static func isOpen(_ url: URL) -> Bool {
        #if DEBUG
        if url.scheme == BrowserAddress.sampleScheme { return true }
        #endif
        return BrowserAddress.isPublic(url) && url.scheme == "https"
    }
}

/// The pictures of the cards: a page's own, or the one a link says it has. Kept while the app runs.
@MainActor
enum WebPictures {
    private static let kept = NSCache<NSString, UIImage>()
    private static var asking: [String: Task<UIImage?, Never>] = [:]

    static func known(_ card: WebCard) -> UIImage? { kept.object(forKey: key(card) as NSString) }
    private static func key(_ card: WebCard) -> String { card.image ?? card.link ?? card.title }

    static func picture(of card: WebCard) async -> UIImage? {
        let key = key(card)
        if let image = kept.object(forKey: key as NSString) { return image }
        if let task = asking[key] { return await task.value }
        let task = Task { () -> UIImage? in
            if let image = card.image, let found = await load(image) { return found }
            guard let url = card.url, BrowserAddress.isPublic(url) else { return nil }
            // The one the page says is its own.
            let provider = LPMetadataProvider()
            provider.timeout = 10
            guard let data = try? await provider.startFetchingMetadata(for: url), let item = data.imageProvider else { return nil }
            return await withCheckedContinuation { done in _ = item.loadObject(ofClass: UIImage.self) { image, _ in done.resume(returning: image as? UIImage) } }
        }
        asking[key] = task
        let image = await task.value
        asking[key] = nil
        let small = await image?.byPreparingThumbnail(ofSize: fitted(image?.size ?? .zero))
        if let small { kept.setObject(small, forKey: key as NSString) }
        return small
    }

    private static func fitted(_ size: CGSize) -> CGSize {
        let scale = min(1, 900 / max(size.width, size.height, 1))
        return CGSize(width: max(1, size.width * scale), height: max(1, size.height * scale))
    }

    private static func load(_ address: String) async -> UIImage? {
        #if DEBUG && os(iOS)
        if address.hasPrefix(BrowserAddress.sampleScheme) { return SampleSites.picture(address) }
        #endif
        guard let url = URL(string: address), BrowserAddress.isPublic(url), url.scheme == "https",
              let (data, response) = try? await LinkReader.session.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200, data.count < 12_000_000 else { return nil }
        return UIImage(data: data)
    }
}

// MARK: - Seen

/// What was found, under the words that go with it.
struct WebCardsView: View {
    let group: WebCardGroup
    var onOpen: (URL) -> Void
    var onAsk: (WebCard) -> Void
    var onKeep: (WebCard) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if !group.title.isEmpty {
                Text(verbatim: group.title).font(.jfBody.weight(.semibold)).foregroundStyle(Theme.ink)
            }
            switch group.look {
            case .one: ForEach(group.cards) { card in touchable(card) { whole(card) } }
            case .list:
                VStack(spacing: 0) { ForEach(group.cards) { card in touchable(card) { row(card) } } }
            case .cards:
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: Theme.Space.m) {
                        ForEach(group.cards) { card in touchable(card) { tile(card) } }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, Theme.Space.l)
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
                .contentMargins(.horizontal, 0, for: .scrollContent)
                // From edge to edge of the thread, though its words keep their margin.
                .padding(.horizontal, -Theme.Space.l)
            }
        }
    }

    private func touchable(_ card: WebCard, @ViewBuilder _ content: () -> some View) -> some View {
        Button { if let url = card.url { onOpen(url) } } label: { content().contentShape(.rect) }
            .buttonStyle(.pressable)
            .disabled(card.url == nil)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isLink)
            .contextMenu {
                if let url = card.url { Button { onOpen(url) } label: { Label("Open", glyph: .compass) } }
                Button { onAsk(card) } label: { Label("Ask About This", glyph: .message) }
                Button { onKeep(card) } label: { Label("Save to My Notes", glyph: .notebook) }
                if let url = card.url {
                    Button { Clipboard.copy(url.absoluteString) } label: { Label("Copy Link", glyph: .link) }
                    ShareLink(item: url) { Label("Share", glyph: .upload) }
                }
            }
    }

    private func price(_ card: WebCard, _ font: Font) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(verbatim: card.price).font(font).foregroundStyle(Theme.ink)
            if !card.before.isEmpty { Text(verbatim: card.before).font(.footnote).strikethrough().foregroundStyle(Theme.graphite) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    private func badge(_ card: WebCard) -> some View {
        Text(verbatim: card.badge).font(.caption2.weight(.semibold)).foregroundStyle(Theme.onAccent).lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 4).background(Theme.accent, in: .capsule)
    }

    private func place(_ card: WebCard) -> some View {
        HStack(spacing: 5) {
            #if os(iOS)
            SiteIcon(site: card.site, size: 14)
            #endif
            Text(verbatim: card.site).lineLimit(1)
        }
        .font(.caption).foregroundStyle(Theme.graphite)
    }

    private static let width: CGFloat = 168

    private func tile(_ card: WebCard) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            CardPicture(card: card, fits: true)
                .frame(width: Self.width, height: 168)
                .overlay(alignment: .topLeading) { if !card.badge.isEmpty { badge(card).padding(8) } }
                .padding(.bottom, 3)
            if !card.price.isEmpty { price(card, .jfBody.weight(.semibold)) }
            Text(verbatim: card.title).font(.jfSecondary).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
            if !card.detail.isEmpty { Text(verbatim: card.detail).font(.footnote).foregroundStyle(Theme.graphite).lineLimit(2).multilineTextAlignment(.leading) }
            if !card.site.isEmpty { place(card) }
        }
        .frame(width: Self.width, alignment: .leading)
    }

    private func row(_ card: WebCard) -> some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            CardPicture(card: card, corner: 14).frame(width: 74, height: 74)
            VStack(alignment: .leading, spacing: 2) {
                if !card.badge.isEmpty { Text(verbatim: card.badge).font(.caption.weight(.semibold)).foregroundStyle(Theme.accent) }
                Text(verbatim: card.title).font(.jfSecondary.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                if !card.detail.isEmpty { Text(verbatim: card.detail).font(.footnote).foregroundStyle(Theme.graphite).lineLimit(2).multilineTextAlignment(.leading) }
                if !card.site.isEmpty { place(card) }
            }
            Spacer(minLength: 0)
            if !card.price.isEmpty { price(card, .jfSecondary.weight(.semibold)) }
        }
        .padding(.vertical, 8)
    }

    private func whole(_ card: WebCard) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            CardPicture(card: card, corner: 24)
                .frame(maxWidth: .infinity).frame(height: 230)
                .overlay(alignment: .topLeading) { if !card.badge.isEmpty { badge(card).padding(12) } }
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: card.title).font(.jfHeading3).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                Spacer(minLength: Theme.Space.m)
                if !card.price.isEmpty { price(card, .jfHeading3) }
            }
            if !card.detail.isEmpty { Text(verbatim: card.detail).font(.jfSecondary).foregroundStyle(Theme.graphite).multilineTextAlignment(.leading) }
            if !card.facts.isEmpty {
                VStack(spacing: 7) {
                    ForEach(card.facts, id: \.self) { fact in
                        HStack(alignment: .firstTextBaseline) {
                            Text(verbatim: fact.name).foregroundStyle(Theme.graphite)
                            Spacer(minLength: Theme.Space.m)
                            Text(verbatim: fact.value).foregroundStyle(Theme.ink).multilineTextAlignment(.trailing)
                        }
                    }
                }
                .font(.jfSecondary)
                .padding(.top, 4)
            }
            if !card.site.isEmpty { place(card).padding(.top, 2) }
        }
    }
}

/// A card's picture, or the site's own mark while there's none.
private struct CardPicture: View {
    let card: WebCard
    var corner: CGFloat = 20
    /// All of it seen, on white, as shops photograph things.
    var fits = false
    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    // One with room around it is seen whole; a photograph fills its place.
                    if fits, image.size.height > 0, abs(image.size.width / image.size.height - 1) > 0.35 { Image(uiImage: image).resizable().scaledToFit().padding(10) } else { Image(uiImage: image).resizable().scaledToFill() }
                } else {
                    #if os(iOS)
                    SiteIcon(site: card.site.isEmpty ? card.title : card.site, size: 38).opacity(0.8)
                    #endif
                }
            }
            .background(image == nil ? Theme.paper : Color.white)
            .clipShape(.rect(cornerRadius: corner, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(Theme.line, lineWidth: 0.5) }
            .accessibilityHidden(true)
            .task(id: card.id) {
                image = WebPictures.known(card)
                guard image == nil, let found = await WebPictures.picture(of: card) else { return }
                withAnimation(.easeOut(duration: 0.25)) { image = found }
            }
    }
}
