import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The pieces of Home (`HomeView`): the greeting, the section titles and the recent pages as
// small sheets of paper, each the page in miniature. Favorites are rows (`ProjectsRow`), as in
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
        PageGlyph(page: page, size: size * 0.72, weight: GlyphStroke.control)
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

// MARK: - Recent

/// A recent page as a sheet of paper with the page itself on it, set like the page and made
/// small: its headings, lines, to-dos and pictures (a file shows its code, a database the lines
/// of a table, an empty page its icon). Under the sheet, the page's icon, title and when it
/// was edited. The page grows out of the sheet when opened.
struct HomePageThumb: View {
    let page: Page
    let zoomID: String

    static let size = CGSize(width: 132, height: 172)
    private static let radius: CGFloat = 14
    /// The miniature is laid out on a sheet this many times larger, then shrunk to fit, so it
    /// reads as the page itself rather than as tiny type.
    private static let scale: CGFloat = 0.6

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            sheet
                .pageZoomSource(zoomID)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    PageGlyph(page: page, size: 14, weight: GlyphStroke.control)
                        .foregroundStyle(Theme.ink)
                    Text(page.displayTitle)
                        .font(.jfSecondary.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                }
                Text(page.updatedAt, format: .relative(presentation: .named))
                    .font(.footnote)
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
        let large = CGSize(width: Self.size.width / Self.scale, height: Self.size.height / Self.scale)
        return ZStack(alignment: .topLeading) {
            Theme.page
            if page.kind == .database {
                MiniTable()
                    .padding(14)
            } else if HomeMiniature.isEmpty(page) {
                PageGlyph(page: page, size: 30, weight: GlyphStroke.weight)
                    .foregroundStyle(Theme.graphite.opacity(0.35))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let drawing = HomeMiniature.drawing(page) {
                #if os(iOS)
                // All of it, on its own paper from edge to edge.
                BoardThumbnail(block: drawing)
                #endif
            } else {
                HomeMiniature(page: page)
                    .frame(width: large.width, height: large.height, alignment: .topLeading)
                    .scaleEffect(Self.scale, anchor: .topLeading)
                    .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
                    // The page runs on past the foot of the sheet.
                    .mask {
                        LinearGradient(stops: [.init(color: .black, location: 0.72), .init(color: .clear, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                    }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Theme.line, lineWidth: 1) }
        .shadow(color: .black.opacity(0.05), radius: 12, y: 5)
        .accessibilityHidden(true)
    }
}

/// A page set as on the page, for its sheet on Home: drawn large and shrunk by the sheet.
private struct HomeMiniature: View {
    let page: Page

    private static let blockLimit = 12

    /// Nothing to show: no words, no pictures, no code.
    static func isEmpty(_ page: Page) -> Bool {
        if isCode(page) { return page.plainTextCache.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return !(page.blocks ?? []).contains { block in
            switch block.type {
            case .paragraph, .heading1, .heading2, .heading3, .bulleted, .numbered, .todo, .toggle, .quote, .callout, .code:
                !block.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case .columnBreak, .tableOfContents:
                false
            default:
                true
            }
        }
    }

    /// The drawing that is all a page holds.
    static func drawing(_ page: Page) -> Block? {
        #if os(iOS)
        let blocks = (page.blocks ?? []).filter { $0.type != .paragraph || !$0.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard blocks.count == 1, let first = blocks.first, first.type == .canvas,
              first.canvas?.drawing.isEmpty == false || !first.board.items.isEmpty else { return nil }
        return first
        #else
        return nil
        #endif
    }

    var body: some View {
        if Self.isCode(page) {
            code
        } else {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(numberedBlocks, id: \.block.uuid) { item in
                    row(item.block, number: item.number)
                        .padding(.leading, CGFloat(min(item.block.indent, 3)) * 16)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 22)
        }
    }

    /// A code or plain-text file, shown as its lines; a Markdown file reads as a page.
    static func isCode(_ page: Page) -> Bool {
        guard let kind = page.fileType?.kind else { return false }
        return kind == .code || kind == .text
    }

    /// A file: its first lines in monospaced type, each on one line, with faint line numbers.
    private var code: some View {
        let lines = page.plainTextCache.split(separator: "\n", omittingEmptySubsequences: false).prefix(18)
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: "\(index + 1)")
                        .foregroundStyle(Theme.graphite.opacity(0.45))
                        .frame(width: 18, alignment: .trailing)
                    Text(verbatim: String(line).replacingOccurrences(of: "\t", with: "    "))
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
        .font(.system(size: 12, design: .monospaced))
        .padding(.horizontal, 12)
        .padding(.vertical, 20)
    }

    /// The blocks worth showing, each numbered list counted from 1.
    private var numberedBlocks: [(block: Block, number: Int)] {
        var number = 0
        return page.orderedBlocks.filter { !isBlank($0) }.prefix(Self.blockLimit).map { block in
            number = block.type == .numbered ? number + 1 : 0
            return (block, number)
        }
    }

    private func isBlank(_ block: Block) -> Bool {
        switch block.type {
        case .paragraph, .bulleted, .numbered, .todo, .toggle, .quote, .callout, .heading1, .heading2, .heading3:
            block.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .columnBreak, .tableOfContents:
            true
        default:
            false
        }
    }

    @ViewBuilder
    private func row(_ block: Block, number: Int) -> some View {
        let text = block.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch block.type {
        case .heading1:
            Text(verbatim: text).font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2)
        case .heading2:
            Text(verbatim: text).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2)
        case .heading3:
            Text(verbatim: text).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
        case .bulleted:
            marked(text) { Circle().frame(width: 5, height: 5).foregroundStyle(Theme.ink2) }
        case .numbered:
            marked(text) { Text(verbatim: "\(number).").font(.system(size: 15)).foregroundStyle(Theme.graphite) }
        case .toggle:
            marked(text) { GlyphIcon(.chevronRight, size: 13, weight: 2).foregroundStyle(Theme.graphite) }
        case .todo:
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Theme.ink2, lineWidth: block.isChecked ? 0 : 1.5)
                    .background(block.isChecked ? Theme.ink : .clear, in: .rect(cornerRadius: 4, style: .continuous))
                    .overlay { if block.isChecked { GlyphIcon(.check, size: 12, weight: 2.6).foregroundStyle(Theme.page) } }
                    .frame(width: 16, height: 16)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                Text(verbatim: text)
                    .font(.system(size: 15))
                    .foregroundStyle(block.isChecked ? Theme.graphite : Theme.ink)
                    .strikethrough(block.isChecked, color: Theme.graphite)
                    .lineLimit(2)
            }
        case .quote:
            HStack(spacing: 10) {
                Capsule().fill(Theme.ink2).frame(width: 3)
                Text(verbatim: text).font(.system(size: 15)).foregroundStyle(Theme.ink2).lineLimit(3)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .callout:
            HStack(alignment: .top, spacing: 8) {
                GlyphIcon(.bulb, size: 16, weight: GlyphStroke.control).foregroundStyle(Theme.ink)
                Text(verbatim: text).font(.system(size: 15)).foregroundStyle(Theme.ink).lineLimit(3)
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(Theme.paper, in: .rect(cornerRadius: 10, style: .continuous))
        case .code:
            Text(verbatim: text)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.ink2)
                .lineLimit(5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Theme.paper, in: .rect(cornerRadius: 10, style: .continuous))
        case .divider:
            Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 4)
        #if os(iOS)
        case .canvas where block.canvas?.drawing.isEmpty == false || !block.board.items.isEmpty:
            BoardThumbnail(block: block, fills: true)
                .frame(height: 150)
                .frame(maxWidth: .infinity)
                .clipShape(.rect(cornerRadius: 10, style: .continuous))
        #endif
        case .image, .canvas, .pdf, .table, .databaseEmbed:
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Theme.paper)
                .frame(height: block.type == .table ? 60 : 84)
                .overlay {
                    GlyphIcon(placeholder(block.type), size: 26, weight: GlyphStroke.control)
                        .foregroundStyle(Theme.graphite.opacity(0.6))
                }
        case .pageLink, .bookmark, .file, .audio, .equation:
            HStack(spacing: 8) {
                GlyphIcon(placeholder(block.type), size: 16, weight: GlyphStroke.control)
                    .foregroundStyle(Theme.graphite)
                Text(verbatim: text.isEmpty ? " " : text)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.ink)
                    .underline(block.type == .pageLink, color: Theme.line)
                    .lineLimit(1)
            }
        default:
            Text(verbatim: text).font(.system(size: 15)).foregroundStyle(Theme.ink).lineSpacing(2).lineLimit(4)
        }
    }

    private func marked<Mark: View>(_ text: String, @ViewBuilder mark: () -> Mark) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            mark().frame(width: 16)
            Text(verbatim: text).font(.system(size: 15)).foregroundStyle(Theme.ink).lineLimit(2)
        }
    }

    private func placeholder(_ type: BlockType) -> Glyph {
        switch type {
        case .image: .image
        case .canvas: .penNib
        case .pdf: .fileText
        case .table, .databaseEmbed: .table
        case .sheet: .spreadsheet
        case .pageLink: .fileText
        case .bookmark: .link
        case .file: .paperclip
        case .audio: .waveform
        case .equation: .sigma
        default: .fileText
        }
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
