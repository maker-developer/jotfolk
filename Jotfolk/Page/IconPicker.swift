import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The whole Glyphfolk catalog, for a project's mark: in Glyphfolk's own families (productivity,
/// education, business…), with a field to find one by its Spanish or English words. Icons are
/// drawn at the controls' line, in ink; the chosen one is painted, as the page will wear it.
struct IconPicker: View {
    let selection: String?
    /// The page's own paint, for the chosen icon.
    var paint: Gouache = .sky
    let onPick: (String?) -> Void

    @State private var query = ""

    private let columns = [GridItem(.adaptive(minimum: 48, maximum: 56), spacing: Theme.Space.xs)]

    var body: some View {
        VStack(spacing: 0) {
            searchField
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.l)
                .padding(.bottom, Theme.Space.s)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Space.l) {
                    let families = IconPickerFamilies.matching(query)
                    if families.isEmpty {
                        VStack(spacing: Theme.Space.s) {
                            InkSceneDrawIn(scene: .noResults, width: 150)
                            Text("No icons match.")
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.graphite)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, Theme.Space.xl)
                        .id(query)
                    }
                    ForEach(families) { family in
                        VStack(alignment: .leading, spacing: Theme.Space.xs) {
                            Text(IconPickerFamilies.title(of: family.id))
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.graphite)
                                .padding(.horizontal, Theme.Space.xs)
                            LazyVGrid(columns: columns, spacing: Theme.Space.xs) {
                                ForEach(family.icons) { icon in
                                    cell(icon)
                                }
                            }
                        }
                    }
                    if selection != nil {
                        Button {
                            onPick(nil)
                        } label: {
                            Label("Remove Icon", glyph: .close)
                                .font(.jfBody)
                                .foregroundStyle(Theme.graphite)
                        }
                        .buttonStyle(.pressable)
                        .frame(maxWidth: .infinity)
                        .padding(.top, Theme.Space.s)
                    }
                }
                .padding(.horizontal, Theme.Space.l - Theme.Space.xs)
                .padding(.bottom, Theme.Space.xl)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        #if os(macOS)
        .frame(width: 380, height: 460)
        #endif
    }

    private var searchField: some View {
        HStack(spacing: Theme.Space.s) {
            GlyphIcon(.searchSoft, size: 18, weight: GlyphStroke.control)
                .foregroundStyle(Theme.graphite)
            TextField("Search icons", text: $query)
                .textFieldStyle(.plain)
                .font(.jfBody)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
            if !query.isEmpty {
                Button { query = "" } label: {
                    GlyphIcon(.close, size: 16, weight: GlyphStroke.control)
                        .foregroundStyle(Theme.graphite)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Clear"))
            }
        }
        .padding(.horizontal, Theme.Space.m)
        .frame(height: 40)
        .background(Theme.paper, in: .capsule)
    }

    private func cell(_ icon: CatalogIcon) -> some View {
        let isChosen = selection == icon.name
        return Button {
            onPick(icon.name)
        } label: {
            // The chosen one is seen as the page will wear it.
            Group {
                if isChosen {
                    SignFace(sign: icon.name, paint: paint, size: 44)
                } else {
                    CatalogIconView(icon, size: 26, weight: GlyphStroke.control).foregroundStyle(Theme.ink)
                }
            }
                .frame(width: 48, height: 48)
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(verbatim: icon.tags.split(separator: " ").first.map(String.init) ?? icon.name))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// A page's icon: its paint on top, and every sign under it. Its place as a folder is kept.
struct PageIconPicker: View {
    let page: Page
    let done: () -> Void
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        let mark = page.mark
        VStack(spacing: 0) {
            PaintJars(paint: Binding(get: { page.gouache.rawValue }, set: { set(PageMark(sign: mark.sign ?? plain, paint: $0, isFolder: mark.isFolder)) }), hasPaper: false)
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.l)
            IconPicker(selection: mark.sign, paint: page.gouache) { sign in
                set(PageMark(sign: sign, paint: mark.paint, isFolder: mark.isFolder))
                done()
            }
        }
    }

    /// A database without an icon of its own keeps looking like one once it's painted.
    private var plain: String? { page.kind == .database ? Glyph.layoutList.rawValue : nil }

    private func set(_ mark: PageMark) {
        withAnimation(Theme.Motion.lively) { PageRepository(context: modelContext).setIcon(page, to: mark.icon) }
    }
}

/// The catalog's families in the picker: their names in the app's language, and the search.
enum IconPickerFamilies {
    private static let titles: [String: LocalizedStringResource] = [
        "productividad": "Productivity", "educación": "Education", "negocio": "Business",
        "archivos": "Files", "texto": "Text", "tiempo": "Dates and Time", "personas": "People",
        "comunicación": "Communication", "social": "Social", "lugar": "Places",
        "naturaleza": "Nature", "comida": "Food and Drink", "salud": "Health", "ciencia": "Science",
        "matemáticas": "Math", "desarrollo": "Development", "dispositivos": "Devices",
        "multimedia": "Media", "juegos": "Games", "comercio": "Shopping", "interfaz": "Interface",
        "acciones": "Actions", "estado": "Status", "flechas": "Arrows",
    ]

    static func title(of family: String) -> String {
        titles[family].map { String(localized: $0) } ?? family.capitalized
    }

    /// The families with the icons whose name or tags hold every word of `query`, accents
    /// aside; all of them for an empty query.
    static func matching(_ query: String) -> [CatalogFamily] {
        let words = fold(query).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return GlyphCatalog.families }
        return GlyphCatalog.families.compactMap { family in
            let title = fold(title(of: family.id))
            let icons = family.icons.filter { icon in
                let text = fold(icon.name.replacingOccurrences(of: "-", with: " ") + " " + icon.tags)
                return words.allSatisfy { text.contains($0) || title.contains($0) }
            }
            return icons.isEmpty ? nil : CatalogFamily(id: family.id, icons: icons)
        }
    }

    private static func fold(_ text: String) -> String {
        text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
    }
}
