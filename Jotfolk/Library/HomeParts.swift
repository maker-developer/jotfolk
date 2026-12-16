import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The pieces of Home (`HomeView`): the tiles that start something new, the recent pages as
// small sheets of paper and the favorites as tiles. Pages wear a soft color of their own,
// like the conversations in Jot's list.

// MARK: - Greeting

enum HomeGreeting {
    /// "Good morning, Alejandro", or only the greeting while the account has no name.
    static func line(name: String, at date: Date = .now) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        let greeting = switch hour {
        case 5..<13: String(localized: "Good morning")
        case 13..<20: String(localized: "Good afternoon")
        default: String(localized: "Good evening")
        }
        let first = name.split(separator: " ").first.map(String.init) ?? ""
        return first.isEmpty ? greeting : "\(greeting), \(first)"
    }
}

// MARK: - Page color and words

extension Page {
    /// A soft color for the page's badge on Home, the same on every launch and device.
    /// Databases are always lavender, so they read as tables at a glance.
    var homeTint: TagColor {
        if kind == .database { return .lavender }
        let colors: [TagColor] = [.sky, .sage, .peach, .lavender, .rose, .sand, .mint]
        let sum = uuid.uuidString.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return colors[sum % colors.count]
    }

    /// The first words written on the page, on one line, without repeating the title.
    func homePreview(limit: Int = 140) -> String? {
        let lines = plainTextCache
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let body = lines.first == title ? Array(lines.dropFirst()) : lines
        let text = body.prefix(4).joined(separator: " ")
        return text.isEmpty ? nil : String(text.prefix(limit))
    }

    /// The rows of a database page, outside the trash.
    var homeRowCount: Int {
        (database?.rows ?? []).filter { !$0.isTrashed }.count
    }
}

extension TagColor {
    /// The paint of this soft color, for a mark colored in from inside.
    var ink: AccountInk {
        switch self {
        case .sand: .honey
        case .sage, .mint: .sage
        case .sky: .sky
        case .lavender: .lavender
        case .rose: .rose
        case .peach: .peach
        case .mist: .mist
        }
    }
}

/// A page's icon on its soft color, in a rounded square (Jot's conversations use circles).
struct PageBadge: View {
    let page: Page
    var size: CGFloat = Theme.Control.regular
    var radius: CGFloat = 10
    /// On paper instead of the page's soft color, as the Pages tab shows its rows.
    var plain = false

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(plain ? Theme.paper : page.homeTint.background)
            .frame(width: size, height: size)
            .overlay {
                PageIconView(page.icon, size: size * 0.5)
                    .foregroundStyle(Theme.ink2)
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Start

/// What a tile on Home starts: a blank page, a checklist, a page to draw on, or a table.
enum HomeStart: String, CaseIterable, Identifiable {
    case page, list, drawing, table

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .page: "Page"
        case .list: "List"
        case .drawing: "Drawing"
        case .table: "Table"
        }
    }

    var glyph: Glyph {
        switch self {
        case .page: .fileText
        case .list: .listTodo
        case .drawing: .penNib
        case .table: .table
        }
    }

    var tint: TagColor {
        switch self {
        case .page: .sky
        case .list: .sage
        case .drawing: .peach
        case .table: .lavender
        }
    }
}

/// A tile that starts something new: its glyph on a soft circle, and its name.
struct HomeStartTile: View {
    let start: HomeStart

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            Circle()
                .fill(start.tint.background)
                .frame(width: 34, height: 34)
                .overlay {
                    GlyphIcon(start.glyph, size: Theme.Icon.m)
                        .foregroundStyle(Theme.ink2)
                }
            Text(start.title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 84)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .contentShape(.rect(cornerRadius: Theme.Radius.card))
    }
}

// MARK: - Recent

/// A recent page as a small sheet of paper: its badge, title, the first words written on it
/// and when it was edited.
struct HomePageCard: View {
    let page: Page

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageBadge(page: page, size: 30, radius: 9)
                .padding(.bottom, Theme.Space.m)
            Text(page.displayTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if let preview = page.homePreview() {
                Text(preview)
                    .font(.caption)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .padding(.top, Theme.Space.xxs)
            } else if page.kind == .database {
                Text("\(page.homeRowCount) rows")
                    .font(.caption)
                    .foregroundStyle(Theme.graphite)
                    .padding(.top, Theme.Space.xxs)
            }
            Spacer(minLength: Theme.Space.s)
            Text(page.updatedAt, format: .relative(presentation: .named))
                .font(.caption2)
                .foregroundStyle(Theme.graphite.opacity(0.85))
                .lineLimit(1)
        }
        .padding(Theme.Space.m + Theme.Space.xxs)
        .frame(width: 150, height: 168, alignment: .topLeading)
        .jfCard()
        .contentShape(.rect(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Favorites

/// A favorite page as a tile: its badge and title, on paper.
struct HomeFavoriteTile: View {
    let page: Page

    var body: some View {
        HStack(spacing: Theme.Space.s + Theme.Space.xxs) {
            PageBadge(page: page, size: 32, radius: 9)
            Text(page.displayTitle)
                .font(.jfBody.weight(.medium))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(Theme.Space.s + Theme.Space.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .contentShape(.rect(cornerRadius: Theme.Radius.card))
    }
}
