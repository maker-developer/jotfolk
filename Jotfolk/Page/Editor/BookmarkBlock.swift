import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// A web link kept on a page: what the page is, from where, and a tap away. Saved pages begin
/// with one, and pages brought from Notion keep theirs.
struct BookmarkBlockView: View {
    let block: Block
    let editor: PageEditor
    @Environment(\.openURL) private var openURL

    private var bookmark: Bookmark? { block.bookmark }
    private var url: URL? { bookmark.flatMap { URL(string: $0.url) } }

    var body: some View {
        Button {
            if let url { openURL(url) }
        } label: {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                Image(systemName: bookmark?.youTubeID != nil ? "play.rectangle" : "globe")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.jfBody.weight(.medium))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let summary = bookmark?.summary, !summary.isEmpty {
                        Text(summary)
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.ink2)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Text(site)
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.graphite.opacity(0.7))
                    .padding(.top, 4)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Theme.paper, in: .rect(cornerRadius: 14, style: .continuous))
            .contentShape(.rect(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.pressable)
        .padding(.vertical, Theme.Space.xxs)
        .accessibilityLabel(Text(verbatim: "\(title), \(site)"))
        .accessibilityHint(Text("Opens in the browser"))
        .contextMenu {
            if let url {
                Button { openURL(url) } label: { Label("Open in Browser", systemImage: "safari") }
                Button {
                    Clipboard.copy(url.absoluteString)
                } label: { Label("Copy Link", systemImage: "link") }
                ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
            }
            Button(role: .destructive) { editor.delete(block) } label: { Label("Delete", systemImage: "trash") }
        }
    }

    private var title: String {
        if let title = bookmark?.title, !title.isEmpty { return title }
        return bookmark?.host ?? String(localized: "Link")
    }

    private var site: String {
        guard let bookmark else { return "" }
        if let site = bookmark.site, !site.isEmpty, site.lowercased() != bookmark.host.lowercased() {
            return "\(site) · \(bookmark.host)"
        }
        return bookmark.host
    }
}
