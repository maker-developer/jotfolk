import SwiftUI
import Foundation

/// One icon of the full Glyphfolk catalog: its name (what a page stores), its words to find it
/// by (Spanish and English) and its outline.
public struct CatalogIcon: Identifiable, Hashable, Sendable {
    public let name: String
    /// Glyphfolk's tags, in Spanish and English, lowercased.
    public let tags: String
    let program: String

    public var id: String { name }

    /// The outline on the 24 x 24 grid.
    public var outline: Path { GlyphCatalog.outline(of: self) }

    public static func == (a: CatalogIcon, b: CatalogIcon) -> Bool { a.name == b.name }
    public func hash(into hasher: inout Hasher) { hasher.combine(name) }
}

/// A family of the catalog, as Glyphfolk sorts them (`productividad`, `educación`…).
public struct CatalogFamily: Identifiable, Sendable {
    /// Glyphfolk's own name for the family, in Spanish.
    public let id: String
    public let icons: [CatalogIcon]

    public init(id: String, icons: [CatalogIcon]) {
        self.id = id
        self.icons = icons
    }
}

/// Every Glyphfolk icon there is for a project's mark (brand logos and the animated ones aside),
/// read once from the bundled catalog written by scripts/generate_catalog.py.
public enum GlyphCatalog {
    public static let families: [CatalogFamily] = load()

    private static let byName: [String: CatalogIcon] = {
        var all: [String: CatalogIcon] = [:]
        for family in families { for icon in family.icons { all[icon.name] = icon } }
        return all
    }()

    /// The catalog icon with this name, if there is one.
    public static func icon(named name: String?) -> CatalogIcon? {
        guard let name, !name.isEmpty, name.first?.isASCII == true else { return nil }
        return byName[name]
    }

    private static let cache = OutlineCache()

    static func outline(of icon: CatalogIcon) -> Path {
        cache.path(for: icon.name) { GlyphOutlineCache.parse(icon.program) }
    }

    private static func load() -> [CatalogFamily] {
        guard let url = Bundle.module.url(forResource: "GlyphfolkCatalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [[Any]] else { return [] }
        return raw.compactMap { entry in
            guard entry.count == 2, let id = entry[0] as? String, let list = entry[1] as? [[String]] else { return nil }
            let icons = list.compactMap { item in
                item.count == 3 ? CatalogIcon(name: item[0], tags: item[1], program: item[2]) : nil
            }
            return CatalogFamily(id: id, icons: icons)
        }
    }

    private final class OutlineCache: @unchecked Sendable {
        private let lock = NSLock()
        private var paths: [String: Path] = [:]

        func path(for name: String, make: () -> Path) -> Path {
            lock.lock()
            defer { lock.unlock() }
            if let path = paths[name] { return path }
            let path = make()
            paths[name] = path
            return path
        }
    }
}

/// A catalog icon's outline scaled to fit its frame.
public struct CatalogIconShape: Shape {
    public var icon: CatalogIcon

    public init(_ icon: CatalogIcon) {
        self.icon = icon
    }

    public func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let unit = side / 24
        let transform = CGAffineTransform(translationX: rect.midX - side / 2, y: rect.midY - side / 2)
            .scaledBy(x: unit, y: unit)
        return icon.outline.applying(transform)
    }
}

/// A catalog icon at a fixed size, drawn like `GlyphIcon`. Inherits the foreground style.
public struct CatalogIconView: View {
    private let icon: CatalogIcon
    private let size: CGFloat
    private let weight: CGFloat

    public init(_ icon: CatalogIcon, size: CGFloat = 20, weight: CGFloat = GlyphStroke.weight) {
        self.icon = icon
        self.size = size
        self.weight = weight
    }

    public var body: some View {
        CatalogIconShape(icon)
            .stroke(style: StrokeStyle(lineWidth: weight * size / 24, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
