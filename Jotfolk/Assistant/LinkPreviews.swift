import SwiftUI
import LinkPresentation
import JotfolkCore
import JotfolkDesign

/// The links in a person's message, each as a small card under it: the page's title and its
/// site, a tap away in the browser.
struct LinkPreviews: View {
    let text: String

    var body: some View {
        let links = Self.links(in: text)
        if !links.isEmpty {
            VStack(alignment: .trailing, spacing: Theme.Space.xs) {
                ForEach(links, id: \.self) { url in
                    LinkPreviewCard(url: url)
                }
            }
        }
    }

    /// Web addresses in the text, in order, each once, at most three.
    static func links(in text: String) -> [URL] {
        guard text.contains("."), let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        var found: [URL] = []
        for match in detector.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)) {
            guard let url = match.url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
                  !found.contains(url) else { continue }
            found.append(url)
            if found.count == 3 { break }
        }
        return found
    }
}

private struct LinkPreviewCard: View {
    let url: URL
    @State private var title: String?
    @Environment(\.openURL) private var openURL

    private var bookmark: Bookmark { Bookmark(url: url.absoluteString) }

    var body: some View {
        Button {
            openURL(url)
        } label: {
            HStack(spacing: Theme.Space.s) {
                Image(systemName: bookmark.youTubeID != nil ? "play.rectangle" : "globe")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title ?? bookmark.host)
                        .font(.jfSecondary.weight(.medium))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                    Text(bookmark.host)
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.graphite.opacity(0.7))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: 300, alignment: .leading)
            .background(Theme.paper, in: .rect(cornerRadius: 14, style: .continuous))
            .contentShape(.rect(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(verbatim: "\(title ?? bookmark.host), \(bookmark.host)"))
        .accessibilityHint(Text("Opens in the browser"))
        .contextMenu {
            Button { openURL(url) } label: { Label("Open in Browser", systemImage: "safari") }
            Button { Clipboard.copy(url.absoluteString) } label: { Label("Copy Link", systemImage: "link") }
            ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
        }
        .task(id: url) {
            let found = await LinkTitles.title(for: url)
            withAnimation(Theme.Motion.quick) { title = found }
        }
    }
}

/// Page titles for the link cards, asked once per address and kept while the app runs.
@MainActor
enum LinkTitles {
    private static var known: [URL: String] = [:]

    static func title(for url: URL) async -> String? {
        if let title = known[url] { return title }
        guard LinkReader.isAllowed(url) else { return nil }
        let provider = LPMetadataProvider()
        provider.timeout = 10
        guard let metadata = try? await provider.startFetchingMetadata(for: url),
              let title = metadata.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
        known[url] = title
        return title
    }
}
