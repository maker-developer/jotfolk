import SwiftUI
import JotfolkCore
import JotfolkDesign

/// What Jot changed in a page, block by block: the words it took out struck through, the
/// ones it put in marked, and the blocks it added, removed or moved.
struct PageEditSheet: View {
    let title: String
    let edit: PageEdit
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(edit.lines) { line in
                    row(line)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .navigationTitle(Text("Changes in “\(title.isEmpty ? String(localized: "Untitled") : title)”"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ line: PageEdit.Line) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            GlyphIcon(glyph(line.kind), size: Theme.Icon.s)
                .foregroundStyle(Theme.graphite)
                .accessibilityLabel(Text(label(line.kind)))
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                switch line.kind {
                case .changed:
                    Text(changed(line))
                case .removed:
                    Text(words(line.before, type: line.type))
                        .strikethrough()
                        .foregroundStyle(Theme.graphite)
                case .added:
                    Text(words(line.after, type: line.type))
                        .foregroundStyle(Theme.ink)
                case .moved:
                    Text(words(line.after, type: line.type))
                        .foregroundStyle(Theme.ink)
                    Text("Moved")
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                }
            }
            .font(.jfBody)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Theme.Space.xxs)
    }

    /// The new words marked, the old ones struck through, in reading order.
    private func changed(_ line: PageEdit.Line) -> AttributedString {
        var result = AttributedString()
        for piece in WordDiff.pieces(from: line.before, to: line.after) {
            var part = AttributedString(piece.text)
            switch piece.kind {
            case .same:
                part.foregroundColor = Theme.ink
            case .removed:
                part.foregroundColor = Theme.graphite
                part.strikethroughStyle = .single
            case .added:
                part.foregroundColor = Theme.ink
                // Marked in Jot's peach, like a highlighter.
                part.backgroundColor = InkPaint.peach.fill.opacity(0.45)
                part.font = .jfBody.weight(.semibold)
            }
            result += part
        }
        if result.characters.isEmpty {
            // Only the type or the check changed.
            var same = AttributedString(words(line.after, type: line.type))
            same.foregroundColor = Theme.ink
            result = same
        }
        return result
    }

    /// A block's words, or what it is when it has none (a photo, a drawing).
    private func words(_ text: String, type: String) -> String {
        if !text.isEmpty { return text }
        switch BlockType(rawValue: type) {
        case .image: return String(localized: "Photo")
        case .canvas: return String(localized: "Handwriting")
        case .pdf: return String(localized: "PDF")
        case .table: return String(localized: "Table")
        case .divider: return String(localized: "Divider")
        case .file, .audio: return String(localized: "File")
        default: return String(localized: "Empty block")
        }
    }

    private func glyph(_ kind: PageEdit.Kind) -> Glyph {
        switch kind {
        case .added: .plus
        case .removed: .minus
        case .changed: .pencil
        case .moved: .gripVertical
        }
    }

    private func label(_ kind: PageEdit.Kind) -> LocalizedStringKey {
        switch kind {
        case .added: "Added"
        case .removed: "Removed"
        case .changed: "Changed"
        case .moved: "Moved"
        }
    }
}
