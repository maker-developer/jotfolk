import SwiftUI
import JotfolkDesign

/// Paper and the jars of gouache.
struct PaintJars: View {
    @Binding var paint: String?
    /// Whether going without paint is a choice.
    var hasPaper = true
    var jar: CGFloat = 30

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(maximum: 54), spacing: 0), count: hasPaper ? 7 : 6), spacing: 0) {
            if hasPaper { blob(nil) }
            ForEach(Gouache.allCases) { blob($0) }
        }
        .jfFeedback(.jfSelect, trigger: paint)
    }

    private func blob(_ option: Gouache?) -> some View {
        let isChosen = paint == option?.rawValue
        return Button { withAnimation(Theme.Motion.standard) { paint = option?.rawValue } } label: {
            ZStack {
                if let option {
                    InkBlob(variant: Gouache.allCases.firstIndex(of: option) ?? 0).fill(option.under)
                    InkBlob(variant: Gouache.allCases.firstIndex(of: option) ?? 0).fill(option.paint).offset(y: -1.4)
                } else {
                    InkBlob(variant: 1).fill(Theme.card)
                    InkBlob(variant: 1).stroke(Theme.graphite.opacity(0.35), lineWidth: 1)
                }
                if isChosen {
                    GlyphIcon(.check, size: jar * 0.56, weight: 3).foregroundStyle(option == nil ? Theme.ink : PageFormat.cream).transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: jar, height: jar)
            .scaleEffect(isChosen ? 1.12 : 1)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(option.map { Text($0.title) } ?? Text("Paper"))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// The same jars in a row, for where there's only room for one.
struct PaintRow: View {
    @Binding var paint: String?
    var hasPaper = true

    var body: some View {
        HStack(spacing: 0) {
            ForEach((hasPaper ? [Gouache?.none] : []) + Gouache.allCases.map(Optional.some), id: \.self) { option in
                let isChosen = paint == option?.rawValue
                let variant = option.flatMap { Gouache.allCases.firstIndex(of: $0) } ?? 1
                Button { paint = option?.rawValue } label: {
                    ZStack {
                        InkBlob(variant: variant).fill(option?.paint ?? Theme.card)
                        if option == nil { InkBlob(variant: 1).stroke(Theme.graphite.opacity(0.4), lineWidth: 1) }
                        if isChosen { GlyphIcon(.check, size: 16, weight: 3).foregroundStyle(option == nil ? Theme.ink : PageFormat.cream) }
                    }
                    .frame(width: 27, height: 27)
                    .scaleEffect(isChosen ? 1.14 : 1)
                    .frame(width: 38, height: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(option.map { Text($0.title) } ?? Text("Paper"))
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .jfFeedback(.jfSelect, trigger: paint)
    }
}
