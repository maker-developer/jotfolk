import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

#if os(iOS)
/// A page to be read: its words in the app's own letters, without the rest.
struct BrowserReader: View {
    let article: BrowserArticle
    let onKeep: (BrowserArticle) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Space.l) {
                    VStack(alignment: .leading, spacing: Theme.Space.s) {
                        HStack(spacing: 6) {
                            SiteIcon(site: BrowserAddress.site(URL(string: article.address)), size: 18)
                            Text(verbatim: article.site.isEmpty ? BrowserAddress.site(URL(string: article.address)) : article.site)
                        }
                        .font(.footnote).foregroundStyle(Theme.graphite)
                        Text(verbatim: article.title).font(.system(size: Theme.Size.figure, weight: .bold)).foregroundStyle(Theme.ink)
                        if !article.author.isEmpty { Text(verbatim: article.author).font(.jfSecondary).foregroundStyle(Theme.graphite) }
                    }
                    .padding(.bottom, Theme.Space.s)
                    ForEach(Array(article.blocks.enumerated()), id: \.offset) { _, block in
                        if block.text != article.title { line(block) }
                    }
                }
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Theme.Space.xl)
                .padding(.vertical, Theme.Space.l)
                .textSelection(.enabled)
            }
            .background(Theme.page)
            .navigationBarTitleDisplayMode(.inline)
            .sheetClose()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Save to My Notes") { onKeep(article) } } }
        }
        .presentationBackground(Theme.page)
    }

    @ViewBuilder private func line(_ block: BrowserArticle.Block) -> some View {
        switch block.kind {
        case "heading1", "heading2": Text(verbatim: block.text).font(.system(size: Theme.Size.title, weight: .bold)).foregroundStyle(Theme.ink).padding(.top, Theme.Space.s)
        case "heading3": Text(verbatim: block.text).font(.system(size: Theme.Size.title, weight: .semibold)).foregroundStyle(Theme.ink)
        case "bulleted":
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Text(verbatim: "•").foregroundStyle(Theme.graphite)
                Text(verbatim: block.text).foregroundStyle(Theme.ink)
            }
            .font(.system(size: Theme.Size.title)).lineSpacing(6)
        case "quote": Text(verbatim: block.text).font(.system(size: Theme.Size.title)).italic().foregroundStyle(Theme.graphite).lineSpacing(6).padding(.leading, Theme.Space.l).overlay(alignment: .leading) { Capsule().fill(Theme.line).frame(width: 3) }
        case "code": Text(verbatim: block.text).font(.system(size: Theme.Size.label, design: .monospaced)).foregroundStyle(Theme.ink).padding(Theme.Space.m).frame(maxWidth: .infinity, alignment: .leading).background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        case "image":
            if let link = block.link, let url = URL(string: link) {
                AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { Theme.paper.frame(height: 180) }.clipShape(.rect(cornerRadius: Theme.Radius.card, style: .continuous))
            }
        default: Text(verbatim: block.text).font(.system(size: Theme.Size.title)).foregroundStyle(Theme.ink).lineSpacing(7)
        }
    }
}

/// Settings › Browser: what it searches with, what's at hand in its bar and what it keeps.
struct BrowserSettings: View {
    @State private var library = BrowserLibrary.shared
    @State private var browser = JotBrowser.shared
    @State private var forgetsSites = false
    @State private var forgetsVisits = false

    var body: some View {
        SettingsPage("Browser") {
            SettingsGroup {
                SettingsMenu(Text("Search With"), selection: $library.engine) { ForEach(BrowserLibrary.Engine.allCases) { Text(verbatim: $0.name).tag($0) } }
                SettingsMenu(Text("Button in the Bar"), selection: $library.quick) { ForEach(BrowserLibrary.Quick.allCases) { Text($0.name).tag($0) } }
                SettingsToggle(Text("Block Trackers"), subtitle: Text("Those that follow you from site to site."), isOn: $library.blocksTrackers)
            }
            if !browser.trusted.isEmpty {
                SettingsGroup("\(Crew.shared.front.name) Uses Without Asking", footer: Text("Buying, sending or publishing there is still asked every time.")) {
                    ForEach(browser.trusted, id: \.self) { site in
                        SettingsRow(Text(verbatim: site)) {
                            Button { withAnimation(Theme.Motion.standard) { browser.trusted.removeAll { $0 == site } } } label: {
                                GlyphIcon(.close, size: Theme.Icon.m).foregroundStyle(Theme.graphite).frame(width: Theme.Control.touch, height: Theme.Control.touch).contentShape(.rect)
                            }
                            .buttonStyle(.pressable)
                            .accessibilityLabel(Text("Remove \(site)"))
                        }
                    }
                }
            }
            SettingsGroup(footer: Text("Your favorites and your passwords stay.")) {
                SettingsAction(Text("Clear History")) { forgetsVisits = true }
                SettingsAction(Text("Sign Out of Every Site"), isDestructive: true) { forgetsSites = true }
            }
        }
        .confirmationDialog("Clear where you've been?", isPresented: $forgetsVisits, titleVisibility: .visible) {
            Button("Clear History", role: .destructive) { library.forgetVisits() }
        }
        .confirmationDialog("Sign out of every site?", isPresented: $forgetsSites, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await browser.forgetSites() } }
        }
    }
}
#endif

/// Something of the web kept as a page: where it's from, and what it said.
@MainActor
enum BrowserPageMaker {
    #if os(iOS)
    static func page(of article: BrowserArticle, in context: ModelContext) -> Page? {
        let blocks = article.blocks.filter { $0.kind != "image" && $0.text != article.title }.prefix(300).map { JSONValue.object(["type": .string($0.kind), "text": .string($0.text)]) }
        return make(title: article.title, address: article.address, site: article.site, summary: article.blocks.first { $0.kind == "paragraph" }?.text ?? "", blocks: Array(blocks), in: context)
    }
    #endif

    static func page(of card: WebCard, in context: ModelContext) -> Page? {
        var blocks: [JSONValue] = []
        if !card.price.isEmpty { blocks.append(["type": "heading2", "text": .string(card.price)]) }
        if !card.detail.isEmpty { blocks.append(["type": "paragraph", "text": .string(card.detail)]) }
        blocks += card.facts.map { ["type": "bulleted", "text": .string("\($0.name): \($0.value)")] }
        guard let page = make(title: card.title, address: card.link ?? "", site: card.site, summary: card.detail, blocks: blocks, in: context) else { return nil }
        if let data = WebPictures.known(card)?.jpegData(compressionQuality: 0.85) {
            _ = PageRepository(context: context).insertImage(in: page, after: nil, data: data)
            try? context.save()
        }
        return page
    }

    private static func make(title: String, address: String, site: String, summary: String, blocks: [JSONValue], in context: ModelContext) -> Page? {
        let repository = PageRepository(context: context), tools = AssistantTools(repository: repository, edits: EditSession())
        let name = title.isEmpty ? site : title
        let outcome = address.isEmpty ? tools.run("create_page", ["title": .string(name), "blocks": .array(blocks)])
            : tools.run("save_link", ["url": .string(address), "clip": ["url": .string(address), "title": .string(name), "site": .string(site), "summary": .string(String(summary.prefix(280))), "blocks": .array(blocks)]])
        try? context.save()
        return outcome.response["created_page_id"]?.stringValue.flatMap(UUID.init(uuidString:)).flatMap { repository.page(with: $0) }
    }
}
