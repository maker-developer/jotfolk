import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Earlier versions of a page: look at one, and put it back.
struct PageHistorySheet: View {
    let page: Page
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var versions: [PageSnapshot]?

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        NavigationStack {
            ZStack {
                if let versions {
                    if versions.isEmpty {
                        InkVignette(
                            scene: .noHistory, width: 200,
                            title: Text("No Earlier Versions Yet"),
                            detail: Text("Versions are kept on this device as you write: when the page opens, every ten minutes and when you leave it.")
                        )
                    } else {
                        list(versions).transition(.opacity)
                    }
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.page)
            .navigationTitle("Page History")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationDestination(for: UUID.self) { id in
                if let version = versions?.first(where: { $0.id == id }) {
                    VersionPreview(version: version, isCurrent: isCurrent(version)) {
                        restore(version)
                    }
                }
            }
            .sheetClose()
        }
        .presentationDetents([.medium, .large])
        .task {
            let kept = await PageHistoryStore.shared.versions(of: page.uuid)
            withAnimation(Theme.Motion.standard) { versions = kept }
        }
    }

    private func list(_ versions: [PageSnapshot]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(versions) { version in
                    NavigationLink(value: version.id) {
                        VersionRow(version: version, isCurrent: isCurrent(version))
                    }
                    .buttonStyle(.pressableRow)
                }
                Text("Kept on this device for 60 days.")
                    .font(.footnote)
                    .foregroundStyle(Theme.graphite)
                    .padding(.top, Theme.Space.l)
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(.horizontal, Theme.Space.l)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.xxl)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    private func isCurrent(_ version: PageSnapshot) -> Bool {
        version.hasSameContent(as: repository.snapshot(of: page))
    }

    /// Keeps the page as it is first, so putting a version back can itself be undone from here.
    private func restore(_ version: PageSnapshot) {
        PageHistoryStore.shared.record(page, repository: repository, force: true)
        withAnimation(Theme.Motion.standard) {
            repository.restore(version, to: page)
        }
        ReminderScheduler.shared.refreshSoon()
        dismiss()
    }
}

/// When it was, and how it began or that it's the same as now.
private struct VersionRow: View {
    let version: PageSnapshot
    let isCurrent: Bool

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(version.date, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute())
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                Group {
                    if isCurrent {
                        Text("Same as now")
                    } else if version.preview.isEmpty {
                        Text("\(version.wordCount) words")
                    } else {
                        Text(verbatim: version.preview.split(whereSeparator: \.isNewline).joined(separator: " "))
                    }
                }
                .font(.footnote)
                .foregroundStyle(Theme.graphite)
                .lineLimit(1)
            }
            Spacer(minLength: Theme.Space.s)
            AccountRowEnd(detail: nil, opens: true)
        }
        .padding(.vertical, Theme.Space.row)
        .frame(minHeight: 56)
        .contentShape(.rect)
    }
}

/// A version as it read, without editing, with the button to put it back.
private struct VersionPreview: View {
    let version: PageSnapshot
    let isCurrent: Bool
    let onRestore: () -> Void

    var body: some View {
        let items = version.items
        let numbers = BlockEditing.listNumbers(items.map {
            BlockEditing.Shape(BlockType(rawValue: $0.type) ?? .paragraph, indent: $0.indent)
        })
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                if let icon = version.icon {
                    PageIconView(icon, size: 30)
                        .foregroundStyle(Theme.ink2)
                }
                Text(version.title.isEmpty ? String(localized: "Untitled") : version.title)
                    .jfText(.pageTitle)
                    .foregroundStyle(Theme.ink)
                    .padding(.bottom, Theme.Space.m)
                ForEach(items.indices, id: \.self) { index in
                    ItemView(item: items[index], number: numbers[index])
                }
            }
            .frame(maxWidth: Theme.readingWidth, alignment: .leading)
            .padding(Theme.Space.xl)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.page)
        .navigationTitle(Text(version.date, format: .dateTime.day().month(.abbreviated).hour().minute()))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .safeAreaInset(edge: .bottom) {
            if !isCurrent {
                Button(action: onRestore) {
                    Label { Text("Restore This Version") } icon: { GlyphIcon(.undo, size: Theme.Icon.m) }
                        .font(.jfBody.weight(.semibold))
                        .padding(.horizontal, Theme.Space.l)
                        .padding(.vertical, Theme.Space.s)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.accent)
                .padding(.bottom, Theme.Space.m)
            }
        }
    }
}

/// One block of a version, drawn plainly.
private struct ItemView: View {
    let item: PageSnapshot.Item
    let number: Int?

    var body: some View {
        let type = BlockType(rawValue: item.type) ?? .paragraph
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            switch type {
            case .bulleted:
                Text("•").foregroundStyle(Theme.ink2)
            case .numbered:
                Text("\(number ?? 1).").foregroundStyle(Theme.graphite).monospacedDigit()
            case .todo:
                GlyphIcon(item.checked ? .checkSquare : .listTodo, size: Theme.Icon.s)
                    .foregroundStyle(item.checked ? Theme.accent : Theme.graphite)
            case .toggle:
                GlyphIcon(.chevronRight, size: Theme.Icon.xs).foregroundStyle(Theme.graphite)
            case .quote:
                Capsule().fill(Theme.ink2).frame(width: 2, height: 18)
            default:
                EmptyView()
            }
            content(type)
        }
        .padding(.leading, CGFloat(item.indent) * 24)
        .padding(.top, [.heading1, .heading2, .heading3].contains(type) ? Theme.Space.s : 0)
    }

    @ViewBuilder
    private func content(_ type: BlockType) -> some View {
        switch type {
        case .divider:
            Rectangle().fill(Theme.line).frame(height: 1).frame(maxWidth: .infinity).padding(.vertical, Theme.Space.s)
        case .canvas:
            placeholder(.pencil, "Handwriting")
        case .image:
            placeholder(.image, "Photo")
        case .pdf:
            placeholder(.fileText, "PDF")
        case .databaseEmbed:
            placeholder(.layoutList, "Database")
        case .pageLink:
            placeholder(.link, "Link to Page")
        case .slide:
            placeholder(.slides, "Slide")
        case .meeting:
            placeholder(.waveform, "Meeting")
        case .columns, .columnBreak, .paper, .deck:
            EmptyView()
        default:
            Text(styled)
                .font(BlockStyle.font(type))
                .foregroundStyle(BlockStyle.textColor(type, isChecked: type == .todo && item.checked))
                .strikethrough(type == .todo && item.checked, color: Theme.graphite)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }

    private func placeholder(_ glyph: Glyph, _ title: LocalizedStringKey) -> some View {
        Label { Text(title) } icon: { GlyphIcon(glyph, size: Theme.Icon.s) }
            .font(.jfSecondary)
            .foregroundStyle(Theme.graphite)
    }

    /// The words with their bold, italic, crossed-out and marked parts.
    private var styled: AttributedString {
        var result = AttributedString()
        for segment in RichText(data: item.rich).segments(of: item.text) {
            var piece = AttributedString(segment.text)
            let marks = segment.marks
            if marks.contains(.bold) { piece.inlinePresentationIntent = .stronglyEmphasized }
            if marks.contains(.italic) {
                piece.inlinePresentationIntent = (piece.inlinePresentationIntent ?? []).union(.emphasized)
            }
            if marks.contains(.strikethrough) { piece.strikethroughStyle = .single }
            if marks.contains(.highlight) { piece.backgroundColor = Theme.marker }
            if let color = marks.color { piece.foregroundColor = color.ink }
            if let background = marks.background { piece.backgroundColor = background.fill }
            result += piece
        }
        return result
    }
}
