import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The pieces of Home (`HomeView`): the greeting, the section titles and the recent pages as
// small sheets of paper, each the page in miniature. Favorites are rows (`PagesRow`), as in
// Pages. Each page keeps a soft color of its own (`homeTint`), which Trash still shows; Home and
// Pages show icons on plain paper.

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

// MARK: - Section title

/// A section's name in plain gray. When the section has more somewhere else (Today, Pages), the
/// name is a button with a small chevron, as Apple's apps do; on the right, whatever the section
/// shows (the day's progress).
struct HomeSectionTitle<Accessory: View>: View {
    let title: LocalizedStringKey
    var action: (() -> Void)?
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            if let action {
                Button(action: action) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(title)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.graphite.opacity(0.6))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.pressable)
            } else {
                Text(title)
            }
            Spacer(minLength: Theme.Space.s)
            accessory
        }
        .font(.jfSecondary)
        .foregroundStyle(Theme.graphite)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isHeader)
    }
}

extension HomeSectionTitle where Accessory == EmptyView {
    init(_ title: LocalizedStringKey, action: (() -> Void)? = nil) {
        self.init(title: title, action: action) { EmptyView() }
    }
}

extension HomeSectionTitle {
    init(_ title: LocalizedStringKey, action: (() -> Void)? = nil, @ViewBuilder accessory: () -> Accessory) {
        self.init(title: title, action: action, accessory: accessory)
    }
}

// MARK: - Recent

/// A recent page as a small sheet of paper, the page itself in miniature: its icon, its title
/// and its first lines in tiny type fading out (a database shows the lines of a table). Under
/// the sheet, the title and when it was edited. The page grows out of the sheet when opened.
struct HomePageThumb: View {
    let page: Page
    let zoomID: String

    static let size = CGSize(width: 112, height: 146)
    private static let radius: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            sheet
                .pageZoomSource(zoomID)
            VStack(alignment: .leading, spacing: 1) {
                Text(page.displayTitle)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text(page.updatedAt, format: .relative(presentation: .named))
                    .font(.caption2)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(1)
            }
            .padding(.horizontal, Theme.Space.xxs)
        }
        .frame(width: Self.size.width, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var sheet: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        return VStack(alignment: .leading, spacing: 5) {
            PageIconView(page.icon, size: 13)
                .foregroundStyle(Theme.graphite)
            Text(page.displayTitle)
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
            if page.kind == .database {
                MiniTable()
            } else if let text = page.homePreview(limit: 320) {
                Text(verbatim: text)
                    .font(.system(size: 6.5))
                    .foregroundStyle(Theme.graphite)
                    .lineSpacing(1.5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .mask {
                        LinearGradient(stops: [.init(color: .black, location: 0.55), .init(color: .clear, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                    }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(Theme.page, in: shape)
        .overlay { shape.strokeBorder(Theme.line, lineWidth: 1) }
        .clipShape(shape)
        .shadow(color: .black.opacity(0.06), radius: 10, y: 4)
        .accessibilityHidden(true)
    }
}

/// The lines of a table in miniature, for a database's sheet.
private struct MiniTable: View {
    var body: some View {
        Canvas { context, size in
            let rows = 7
            let rowHeight = min(11, size.height / CGFloat(rows))
            let column = size.width * 0.42
            var lines = Path()
            for row in 0...rows {
                let y = CGFloat(row) * rowHeight + 0.5
                guard y <= size.height else { break }
                lines.move(to: CGPoint(x: 0, y: y))
                lines.addLine(to: CGPoint(x: size.width, y: y))
            }
            lines.move(to: CGPoint(x: column, y: 0))
            lines.addLine(to: CGPoint(x: column, y: min(size.height, CGFloat(rows) * rowHeight)))
            context.stroke(lines, with: .color(Theme.line), lineWidth: 0.75)
            // A bar of words in each cell, short and long by turns; the header a little darker.
            for row in 0..<rows {
                let y = CGFloat(row) * rowHeight + rowHeight / 2
                guard y < size.height else { break }
                let tone = Theme.graphite.opacity(row == 0 ? 0.7 : 0.35)
                let first = CGRect(x: 3, y: y - 1, width: column * (row.isMultiple(of: 2) ? 0.6 : 0.45), height: 2)
                let second = CGRect(x: column + 4, y: y - 1, width: (size.width - column) * (row.isMultiple(of: 3) ? 0.5 : 0.7), height: 2)
                context.fill(Path(roundedRect: first, cornerRadius: 1), with: .color(tone))
                context.fill(Path(roundedRect: second, cornerRadius: 1), with: .color(tone))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 2)
    }
}
