import SwiftUI
import JotfolkDesign

/// A grid of Glyphfolk icons for a page.
struct IconPicker: View {
    let selection: String?
    /// The page's own paint, for the chosen icon.
    var ink: AccountInk = .sky
    let onPick: (String?) -> Void

    private let columns = Array(repeating: GridItem(.fixed(40), spacing: Theme.Space.s), count: 6)

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            LazyVGrid(columns: columns, spacing: Theme.Space.s) {
                ForEach(Glyph.pageIcons, id: \.self) { glyph in
                    Button {
                        onPick(glyph.rawValue)
                    } label: {
                        let isChosen = selection == glyph.rawValue
                        GlyphIcon(glyph, size: Theme.Icon.l)
                            .foregroundStyle(isChosen ? Theme.ink : Theme.ink2)
                            .frame(width: Theme.Control.large, height: Theme.Control.large)
                            // The chosen icon sits in a quiet rounded well: no paint, so the
                            // icon itself is never blurred.
                            .background {
                                if isChosen {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Theme.paper)
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(Theme.accent.opacity(0.55), lineWidth: 1.5)
                                        }
                                }
                            }
                            .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text(glyph.rawValue))
                    .accessibilityAddTraits(selection == glyph.rawValue ? .isSelected : [])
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
