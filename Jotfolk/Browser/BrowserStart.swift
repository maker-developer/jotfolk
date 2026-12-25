#if os(iOS)
import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkDesign

/// Where one starts from: the sites they like, where they've been, and what can be asked of Jot.
struct BrowserStart: View {
    let browser: JotBrowser
    @Binding var isWriting: Bool
    @Environment(AppModel.self) private var appModel
    @State private var library = BrowserLibrary.shared
    @State private var vault = Vault.shared

    private let columns = [GridItem(.adaptive(minimum: 72, maximum: 96), spacing: Theme.Space.m, alignment: .top)]

    /// Their favorites and, after them, the sites they keep a password for.
    private var places: [BrowserLibrary.Place] {
        let known = Set(library.favorites.map(\.site))
        let kept = Set(vault.logins.map(\.site)).subtracting(known).sorted().prefix(4).compactMap { site in BrowserAddress.url(site).map { BrowserLibrary.Place(url: $0, title: "") } }
        return library.favorites + kept
    }

    private static let ideas: [LocalizedStringResource] = ["Empty my cart", "Compare the price of…", "Find me a table for tonight near…"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                HStack(spacing: Theme.Space.m) {
                    AgentCursor(Crew.shared.front.look, size: 40)
                    Text("Where to?").font(.system(size: Theme.Size.figure, weight: .bold)).foregroundStyle(Theme.ink)
                }
                .jfArrival(0)
                if !places.isEmpty {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.Space.l) {
                        ForEach(places) { place in tile(place) }
                    }
                    .jfArrival(1)
                }
                let recent = Array(library.recent.filter { place in !places.contains { $0.site == place.site } }.prefix(5))
                if !recent.isEmpty {
                    section("Recent") { ForEach(recent) { row($0) } }.jfArrival(2)
                }
                section("\(Crew.shared.front.name) Does It for You") {
                    ForEach(Array(Self.ideas.enumerated()), id: \.offset) { _, idea in
                        Button { ask(String(localized: idea)) } label: {
                            HStack(spacing: Theme.Space.m) {
                                AgentCursor(Crew.shared.front.look, size: 24, hasShadow: false).frame(width: 34)
                                Text(idea).font(.jfBody).foregroundStyle(Theme.ink).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 48).contentShape(.rect)
                        }
                        .buttonStyle(.pressableRow)
                    }
                }
                .jfArrival(3)
            }
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.Space.xl)
            .padding(.top, 104)
            .padding(.bottom, 130)
        }
        .scrollIndicators(.hidden)
        .background(Theme.page)
        .onTapGesture { isWriting = false }
    }

    private func section(_ title: LocalizedStringKey, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(title).font(.jfSecondary).foregroundStyle(Theme.graphite)
            content()
        }
    }

    private func tile(_ place: BrowserLibrary.Place) -> some View {
        Button { browser.goByHand(to: place.url) } label: {
            VStack(spacing: 7) {
                SiteIcon(site: place.site, size: 58)
                Text(verbatim: place.title.isEmpty ? place.site : place.title).font(.caption).foregroundStyle(Theme.ink).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .contextMenu {
            Button { browser.open(place.url, inNewTab: true) } label: { Label("Open in a New Tab", glyph: .plus) }
            if library.isFavorite(place.url) { Button(role: .destructive) { withAnimation(Theme.Motion.standard) { library.removeFavorite(place.url) } } label: { Label("Remove from Favorites", glyph: .starOff) } } else {
                Button { withAnimation(Theme.Motion.standard) { library.addFavorite(place.url, title: place.title) } } label: { Label("Add to Favorites", glyph: .star) }
            }
        }
        .draggable(place.url) { SiteIcon(site: place.site, size: 58) }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            withAnimation(Theme.Motion.lively) { library.moveFavorite(url, before: place.url) }
            return true
        }
    }

    private func row(_ place: BrowserLibrary.Place) -> some View {
        Button { browser.goByHand(to: place.url) } label: {
            HStack(spacing: Theme.Space.m) {
                SiteIcon(site: place.site, size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: place.name).font(.jfBody).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(verbatim: place.site).font(.footnote).foregroundStyle(Theme.graphite).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 52).contentShape(.rect)
        }
        .buttonStyle(.pressableRow)
        .contextMenu {
            Button { library.addFavorite(place.url, title: place.title) } label: { Label("Add to Favorites", glyph: .star) }
            Button(role: .destructive) { withAnimation(Theme.Motion.standard) { library.forget(place) } } label: { Label("Remove", glyph: .trash) }
        }
    }

    private func ask(_ words: String) {
        browser.show(browser.ownTabs.isEmpty ? .closed : .small)
        appModel.composerDraft = words.replacingOccurrences(of: "…", with: " ")
        appModel.openJot()
        appModel.composerFocusRequest += 1
    }
}

/// While one writes where to go: where they've been that begins so, a search, or Jot to do it.
struct BrowserSuggestions: View {
    let browser: JotBrowser
    let words: String
    let onGo: (String) -> Void
    let onAsk: (String) -> Void
    @State private var library = BrowserLibrary.shared

    private var typed: String { words == browser.url?.absoluteString ? "" : words.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        if !typed.isEmpty {
            VStack(spacing: 0) {
                ForEach(library.matches(typed).prefix(3)) { place in
                    row { SiteIcon(site: place.site, size: 28) } _: { Text(verbatim: place.name) } action: { onGo(place.url.absoluteString) }
                }
                if BrowserAddress.url(typed) == nil {
                    row { Image(systemName: "magnifyingglass").font(.system(size: Theme.Size.control)).foregroundStyle(Theme.graphite) } _: { Text("Search “\(typed)”") } action: { onGo(typed) }
                }
                row { AgentCursor(Crew.shared.front.look, size: 24, hasShadow: false) } _: { Text(verbatim: "\(Crew.shared.front.name), \(typed)") } action: { onAsk(typed) }
            }
            .padding(.vertical, 6)
            .glassEffect(.regular.tint(Theme.card.opacity(0.55)), in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
            .animation(Theme.Motion.quick, value: typed)
        }
    }

    private func row(@ViewBuilder _ icon: () -> some View, _ title: () -> Text, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.m) {
                icon().frame(width: 30)
                title().font(.jfBody).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Space.l).frame(minHeight: 46).contentShape(.rect)
        }
        .buttonStyle(.pressableRow)
    }
}

/// Every page that's open, as it was left: the person's and Jot's, and those of its helpers with
/// whoever is on them.
struct BrowserTabsView: View {
    let browser: JotBrowser
    @Environment(AppModel.self) private var appModel
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: width == .compact ? 150 : 210), spacing: Theme.Space.l)], spacing: Theme.Space.xl) {
                ForEach(browser.tabs) { tab in card(tab).transition(AnyTransition.scale(scale: 0.85).combined(with: .opacity).jfMotion()) }
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.top, Theme.Space.xl)
            .padding(.bottom, 100)
        }
        .background(Theme.page)
        .overlay {
            if browser.tabs.isEmpty { Text("No pages open").font(.jfBody).foregroundStyle(Theme.graphite) }
        }
        .overlay(alignment: .bottom) {
            HStack {
                Button { withAnimation(Theme.Motion.standard) { browser.newTab() } } label: { Label("New Tab", systemImage: "plus").font(.jfBody.weight(.semibold)).padding(.horizontal, Theme.Space.xs) }
                    .buttonStyle(.glass).buttonBorderShape(.capsule).controlSize(.large)
                Spacer()
                Button { withAnimation(Theme.Motion.standard) { browser.showsTabs = false } } label: { Text("Done").font(.jfBody.weight(.semibold)).padding(.horizontal, Theme.Space.xs) }
                    .buttonStyle(.glass).buttonBorderShape(.capsule).controlSize(.large)
            }
            .tint(Theme.ink)
            .padding(.horizontal, Theme.Space.l)
            .padding(.bottom, Theme.Space.s)
        }
        .animation(Theme.Motion.standard, value: browser.tabs.count)
        .task {
            // Those at work, as they go.
            while !Task.isCancelled {
                for tab in browser.tabs where tab.worker != nil || tab.picture == nil { await tab.takePicture() }
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .accessibilityAddTraits(.isModal)
    }

    private func card(_ tab: BrowserTab) -> some View {
        let worker = appModel.stage.actors.first { $0.id == tab.worker }, isFront = browser.front === tab
        return VStack(spacing: Theme.Space.s) {
            Button { withAnimation(Theme.Motion.standard) { browser.select(tab) } } label: {
                Color.clear
                    .aspectRatio(width == .compact ? 0.74 : 1.3, contentMode: .fit)
                    .overlay(alignment: .top) {
                        if let picture = tab.picture { Image(uiImage: picture).resizable().scaledToFill() } else { SiteIcon(site: tab.site, size: 52).frame(maxHeight: .infinity) }
                    }
                    .background(Theme.paper)
                    .clipShape(.rect(cornerRadius: Theme.Radius.panel, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous).strokeBorder(worker?.look.color.body ?? (isFront ? Theme.accent : Theme.line), lineWidth: worker != nil || isFront ? 2 : 0.75) }
                    .jfShadow(.resting)
            }
            .buttonStyle(.pressable)
            .overlay(alignment: .topTrailing) {
                if tab.worker == nil {
                    Button { withAnimation(Theme.Motion.standard) { browser.close(tab) } } label: {
                        Image(systemName: "xmark").font(.system(size: Theme.Size.note, weight: .bold)).foregroundStyle(Theme.ink).frame(width: 28, height: 28).glassEffect(.regular, in: .circle).padding(7).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Close"))
                }
            }
            HStack(spacing: 6) {
                if let worker { AgentFace(worker.look, mood: .reading, size: 20) } else { SiteIcon(site: tab.site, size: 18) }
                Text(verbatim: worker?.name ?? (tab.title.isEmpty ? tab.site : tab.title)).font(.footnote.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(1)
            }
        }
    }
}
#endif
