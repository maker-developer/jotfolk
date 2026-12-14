import SwiftUI
import JotfolkDesign

/// A grid of Glyphfolk icons for a page.
struct IconPicker: View {
    let selection: String?
    let onPick: (String?) -> Void

    private let columns = Array(repeating: GridItem(.fixed(40), spacing: Theme.Space.s), count: 6)

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            LazyVGrid(columns: columns, spacing: Theme.Space.s) {
                ForEach(Glyph.pageIcons, id: \.self) { glyph in
                    Button {
                        onPick(glyph.rawValue)
                    } label: {
                        GlyphIcon(glyph, size: Theme.Icon.l)
                            .foregroundStyle(selection == glyph.rawValue ? Theme.accent : Theme.ink2)
                            .frame(width: Theme.Control.large, height: Theme.Control.large)
                            .background(
                                selection == glyph.rawValue ? Theme.accent.opacity(0.12) : Color.clear,
                                in: .rect(cornerRadius: Theme.Radius.control)
                            )
                            .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text(glyph.rawValue))
                }
            }
            if selection != nil {
                Button("Remove Icon") { onPick(nil) }
                    .buttonStyle(.pressable)
                    .foregroundStyle(Theme.graphite)
            }
        }
        .padding(Theme.Space.l)
    }
}
