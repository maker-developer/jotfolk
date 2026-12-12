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

    /// A stable soft color for cards, derived from the page's identity.
    var cardColor: TagColor {
        TagColor.allCases[Int(uuid.uuid.15) % TagColor.allCases.count]
    }
}

extension Label where Title == Text, Icon == Image {
    /// A label with a Glyphfolk icon. Works in menus, toolbars and swipe actions.
    init(_ titleKey: LocalizedStringKey, glyph: Glyph) {
        self.init {
            Text(titleKey)
        } icon: {
            glyph.image.renderingMode(.template)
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
                        .font(.caption)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
            }
        } icon: {
            PageIconView(page.icon, size: 18)
                .foregroundStyle(Theme.graphite)
        }
    }
}
