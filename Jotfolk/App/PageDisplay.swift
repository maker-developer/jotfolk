import SwiftUI
import JotfolkData
import JotfolkDesign

extension Page {
    /// The title to show, with a localized placeholder for untitled pages.
    var displayTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? String(localized: "Untitled") : title
    }

    /// "Parent › Child" path of the ancestors, or `nil` for top-level pages.
    var pathDescription: String? {
        let names = ancestors.map(\.displayTitle)
        return names.isEmpty ? nil : names.joined(separator: " › ")
    }

    /// The page and all of its descendants, trashed or not.
    var subtreeIDs: Set<UUID> {
        var ids: Set<UUID> = [uuid]
        for child in children ?? [] {
            ids.formUnion(child.subtreeIDs)
        }
        return ids
    }

}

extension Label where Title == Text, Icon == Image {
    /// A label for menus, toolbars and swipe actions: Apple's outline symbol for the glyph, or
    /// the Glyphfolk drawing where Apple has none.
    init(_ titleKey: LocalizedStringKey, glyph: Glyph, weight: CGFloat = GlyphStroke.weight) {
        self.init {
            Text(titleKey)
        } icon: {
            glyph.appleSymbol.map { Image(systemName: $0) } ?? glyph.image(weight: weight)
        }
    }

    /// The same, with text that is shown as it is (a name, not a key).
    init(verbatim title: String, glyph: Glyph) {
        self.init {
            Text(verbatim: title)
        } icon: {
            glyph.controlImage
        }
    }
}

/// A page's icon and title, as shown in lists.
struct PageRowLabel: View {
    let page: Page
    var showsPath = false

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(page.displayTitle)
                    .lineLimit(1)
                if showsPath, let path = page.pathDescription {
                    Text(path)
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
            }
        } icon: {
            PageIconView(page.icon, size: Theme.Icon.m)
                .foregroundStyle(Theme.graphite)
        }
    }
}
