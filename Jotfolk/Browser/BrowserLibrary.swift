#if os(iOS)
import Foundation
import Observation
import SwiftUI
import UIKit
import WebKit
import JotfolkCore
import JotfolkDesign

/// What the browser remembers for the person: their favorites, where they've been and how they like it.
/// In a file of the account's folder on this device; it isn't sent anywhere.
@MainActor
@Observable
final class BrowserLibrary {
    static let shared = BrowserLibrary()

    struct Place: Codable, Hashable, Identifiable {
        var url: URL
        var title: String
        var at = Date.now
        var id: URL { url }
        var site: String { BrowserAddress.site(url) }
        var name: String { title.isEmpty ? site : title }
    }

    enum Engine: String, CaseIterable, Identifiable {
        case duckDuckGo, google, bing
        var id: Self { self }
        var name: String {
            switch self { case .duckDuckGo: "DuckDuckGo"
                case .google: "Google"
                case .bing: "Bing" }
        }
        func url(for words: String) -> URL? {
            var parts = URLComponents(string: self == .duckDuckGo ? "https://duckduckgo.com/" : self == .google ? "https://www.google.com/search" : "https://www.bing.com/search")
            parts?.queryItems = [URLQueryItem(name: "q", value: words)]
            return parts?.url
        }
    }

    /// The button beside the address: the person's pick.
    enum Quick: String, CaseIterable, Identifiable {
        case tabs, askJot, reload, favorite, share, read
        var id: Self { self }
        var name: LocalizedStringKey {
            switch self { case .tabs: "Tabs"
                case .askJot: "Ask \(Crew.shared.front.name)"
                case .reload: "Reload"
                case .favorite: "Favorite"
                case .share: "Share"
                case .read: "Reading View" }
        }
    }

    private(set) var favorites: [Place] = []
    private(set) var visits: [Place] = []
    @ObservationIgnored private var icons: [String: UIImage] = [:]
    @ObservationIgnored private var asked: Set<String> = []
    /// Moves on when an icon arrives.
    private(set) var iconCount = 0
    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var defaults: UserDefaults?
    @ObservationIgnored private var saving: Task<Void, Never>?

    private struct Kept: Codable { var favorites: [Place]; var visits: [Place] }

    func use(folder: URL?, defaults: UserDefaults?) {
        self.folder = folder?.appendingPathComponent("Browser", isDirectory: true)
        self.defaults = defaults
        icons = [:]
        asked = []
        guard let file, let data = try? Data(contentsOf: file), let kept = try? JSONDecoder().decode(Kept.self, from: data) else {
            (favorites, visits) = ([], [])
            return
        }
        (favorites, visits) = (kept.favorites, kept.visits)
    }

    private var file: URL? { folder?.appendingPathComponent("Places.json") }

    private func save() {
        saving?.cancel()
        saving = Task {
            guard (try? await Task.sleep(for: .milliseconds(500))) != nil, let folder, let file, let data = try? JSONEncoder().encode(Kept(favorites: favorites, visits: visits)) else { return }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    // MARK: Places

    func isFavorite(_ url: URL?) -> Bool { favorites.contains { $0.url == url } }

    func addFavorite(_ url: URL, title: String) {
        guard !isFavorite(url) else { return }
        favorites.append(Place(url: url, title: title))
        save()
    }

    func removeFavorite(_ url: URL) {
        favorites.removeAll { $0.url == url }
        save()
    }

    func toggleFavorite(_ url: URL?, title: String) {
        guard let url else { return }
        isFavorite(url) ? removeFavorite(url) : addFavorite(url, title: title)
    }

    func moveFavorite(_ url: URL, before other: URL) {
        guard url != other, let from = favorites.firstIndex(where: { $0.url == url }), let to = favorites.firstIndex(where: { $0.url == other }) else { return }
        favorites.insert(favorites.remove(at: from), at: to)
        save()
    }

    func visited(_ url: URL?, title: String) {
        guard let url, url.scheme == "https" || url.scheme == BrowserAddress.sampleScheme else { return }
        // Without what comes after the "?", which can be a key to the person's account.
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if !BrowserAddress.isSearch(BrowserAddress.site(url)) { parts?.query = nil }
        parts?.fragment = nil
        guard let place = parts?.url else { return }
        visits.removeAll { $0.url == place }
        visits.insert(Place(url: place, title: title), at: 0)
        if visits.count > 400 { visits.removeLast(visits.count - 400) }
        save()
    }

    func forgetVisits() {
        visits = []
        save()
    }

    func forget(_ place: Place) {
        visits.removeAll { $0.id == place.id }
        save()
    }

    /// The last of each site.
    var recent: [Place] {
        var seen: Set<String> = []
        return visits.filter { !BrowserAddress.isSearch($0.site) && seen.insert($0.site).inserted }
    }

    /// Where they may be going, from the first letters.
    func matches(_ words: String) -> [Place] {
        let words = words.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return [] }
        var seen: Set<URL> = []
        return (favorites + visits).filter { ($0.site.localizedCaseInsensitiveContains(words) || $0.title.localizedCaseInsensitiveContains(words)) && seen.insert($0.url).inserted }
            .sorted { a, b in a.site.lowercased().hasPrefix(words.lowercased()) && !b.site.lowercased().hasPrefix(words.lowercased()) }
            .prefix(4).map { $0 }
    }

    // MARK: As they like it

    private func setting(_ key: String) -> String? {
        access(keyPath: \.iconCount)
        return defaults?.string(forKey: "browser." + key)
    }
    private func set(_ key: String, _ value: String) { withMutation(keyPath: \.iconCount) { defaults?.set(value, forKey: "browser." + key) } }

    var engine: Engine {
        get { setting("engine").flatMap(Engine.init) ?? .duckDuckGo }
        set { set("engine", newValue.rawValue) }
    }
    var quick: Quick {
        get { setting("quick").flatMap(Quick.init) ?? .tabs }
        set { set("quick", newValue.rawValue) }
    }
    var blocksTrackers: Bool {
        get { setting("trackers") != "no" }
        set { set("trackers", newValue ? "yes" : "no") }
    }

    /// How big its letters are, by site.
    func textSize(for site: String) -> Double { (defaults?.dictionary(forKey: "browser.text")?[site] as? Double) ?? 1 }
    func setTextSize(_ size: Double, for site: String) {
        var all = defaults?.dictionary(forKey: "browser.text") ?? [:]
        all[site] = size == 1 ? nil : size
        withMutation(keyPath: \.iconCount) { defaults?.set(all, forKey: "browser.text") }
    }

    // MARK: Icons

    private static func file(_ site: String) -> String { site.replacingOccurrences(of: "/", with: "_") + ".png" }

    func icon(of site: String) -> UIImage? {
        _ = iconCount
        if let icon = icons[site] { return icon }
        guard let folder, !asked.contains("disk " + site) else { return nil }
        asked.insert("disk " + site)
        guard let icon = UIImage(contentsOfFile: folder.appendingPathComponent("Icons/" + Self.file(site)).path) else { return nil }
        icons[site] = icon
        return icon
    }

    /// Keeps the site's own picture of itself, once.
    func findIcon(of tab: BrowserTab) async {
        let site = tab.site
        guard !site.isEmpty, icon(of: site) == nil, asked.insert(site).inserted, let folder,
              let said = try? await tab.view.callAsyncJavaScript("return jot.icon()", contentWorld: JotBrowser.world) as? String, let url = URL(string: said), BrowserAddress.isPublic(url),
              let (data, response) = try? await LinkReader.session.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200, data.count < 600_000,
              let image = UIImage(data: data), image.size.width >= 16, let small = await image.byPreparingThumbnail(ofSize: CGSize(width: 120, height: 120)) else { return }
        icons[site] = small
        iconCount += 1
        let icons = folder.appendingPathComponent("Icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: icons, withIntermediateDirectories: true)
        try? small.pngData()?.write(to: icons.appendingPathComponent(Self.file(site)), options: .atomic)
    }
}

/// What there is to read on a page, without the rest of it.
struct BrowserArticle: Codable, Hashable, Identifiable {
    struct Block: Codable, Hashable { var kind: String; var text: String; var link: String? }
    var title: String
    var site: String
    var author: String
    var image: String
    var blocks: [Block]
    var address = ""
    var id: String { address + title }

    private enum CodingKeys: String, CodingKey { case title, site, author, image, blocks }
}

/// Those that only follow people from site to site: their requests aren't made. Only as third parties,
/// so nothing breaks when one is visited.
@MainActor
enum BrowserShield {
    private static let trackers = [
        "google-analytics.com", "analytics.google.com", "doubleclick.net", "googlesyndication.com", "googleadservices.com", "adservice.google.com", "connect.facebook.net", "hotjar.com", "hotjar.io", "clarity.ms", "scorecardresearch.com",
        "quantserve.com", "quantcount.com", "criteo.com", "criteo.net", "taboola.com", "outbrain.com", "adnxs.com", "adsrvr.org", "rubiconproject.com", "pubmatic.com", "openx.net", "casalemedia.com", "moatads.com", "amazon-adsystem.com",
        "bat.bing.com", "ads-twitter.com", "analytics.twitter.com", "analytics.tiktok.com", "ads.linkedin.com", "px.ads.linkedin.com", "snap.licdn.com", "sc-static.net", "mixpanel.com", "segment.io", "fullstory.com", "mouseflow.com", "crazyegg.com",
        "chartbeat.com", "chartbeat.net", "newrelic.com", "nr-data.net", "branch.io", "appsflyer.com", "adjust.com", "bluekai.com", "demdex.net", "everesttech.net", "krxd.net", "mathtag.com", "rlcdn.com", "smartadserver.com", "teads.tv", "yieldmo.com", "3lift.com", "bidswitch.net", "sharethrough.com",
    ]

    static func rules() async -> WKContentRuleList? {
        let rules: [[String: Any]] = trackers.map { domain in
            ["trigger": ["url-filter": "^https?://([^/]+\\.)?" + domain.replacingOccurrences(of: ".", with: "\\.") + "[/:]", "load-type": ["third-party"]], "action": ["type": "block"]]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: rules), let store = WKContentRuleListStore.default() else { return nil }
        return try? await store.compileContentRuleList(forIdentifier: "jot.trackers.1", encodedContentRuleList: String(decoding: data, as: UTF8.self))
    }
}

/// A site by its own picture, or by its letter.
struct SiteIcon: View {
    let site: String
    var size: CGFloat = 52
    @State private var library = BrowserLibrary.shared

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
        ZStack {
            if let icon = library.icon(of: site) {
                Theme.paper
                Image(uiImage: icon).resizable().scaledToFit().padding(icon.size.width < 60 ? size * 0.2 : 0)
            } else {
                Self.color(site).opacity(0.16)
                Text(verbatim: String(site.first ?? "·").uppercased()).font(.system(size: size * 0.42, weight: .semibold, design: .rounded)).foregroundStyle(Self.color(site))
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Theme.line, lineWidth: 0.5) }
        .accessibilityHidden(true)
    }

    private static func color(_ site: String) -> Color {
        let all = [Theme.accent, InkPaint.peach.rim, InkPaint.honey.rim, InkPaint.sky.rim, InkPaint.sage.rim]
        return all[site.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % all.count]
    }
}
#endif
