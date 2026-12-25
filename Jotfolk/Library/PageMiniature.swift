import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// A page seen small: its first words, its icon, and the page in miniature on its sheet of paper
// (`PageMiniature`), which Projects shows.

// MARK: - Page color and words

extension Page {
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

/// A page's icon, bare on the paper and in ink at the controls' line: nothing painted or boxed
/// behind it, so a Glyphfolk icon, an emoji or a file's symbol always reads crisp. It keeps the column's width, so the words of
/// every row still start on the same line.
struct PageBadge: View {
    let page: Page
    var size: CGFloat = Theme.Control.regular
    /// Kept for callers; the icon no longer sits in a shape.
    var radius: CGFloat = 10
    var plain = false

    var body: some View {
        PageGlyph(page: page, size: size * 0.92)
            .foregroundStyle(Theme.ink)
            .frame(width: size, height: size)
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

// MARK: - Miniature

/// A page as its own sheet, small and as it is (`PagePreviews`); an empty one has its face. The page
/// can grow out of the sheet when opened.
struct PageMiniature: View {
    let page: Page
    let size: CGSize
    var radius: CGFloat = Theme.Radius.card
    #if os(iOS)
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    /// The last one drawn, in sight while a newer one is made.
    @State private var last: UIImage?
    #endif

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            Theme.page
            content
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Theme.line, lineWidth: 1) }
        .accessibilityHidden(true)
    }

    #if os(iOS)
    @ViewBuilder
    private var content: some View {
        let key = PagePreviews.key(page, size, isDark: colorScheme == .dark)
        if let ready = PagePreviews.known(key) {
            Image(uiImage: ready).resizable()
        } else {
            switch PreviewKind(page) {
            case .empty: face
            // All of it, on its own paper from edge to edge.
            case .board(let block): BoardThumbnail(block: block)
            default:
                ZStack {
                    if let last { Image(uiImage: last).resizable().transition(.opacity) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .task(id: key) {
                    guard let made = await PagePreviews.picture(of: page, key: key, size: size, radius: radius, isDark: colorScheme == .dark, scale: displayScale) else { return }
                    withAnimation(Theme.Motion.quick) { last = made }
                }
            }
        }
    }
    #else
    private var content: some View { face }
    #endif

    private var face: some View { PageGlyph(page: page, size: min(size.width, size.height) * 0.42) }
}
