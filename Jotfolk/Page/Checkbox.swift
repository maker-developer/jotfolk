import SwiftUI
import JotfolkData
import JotfolkDesign

/// The to-do checkbox: a rounded square, filled with the accent and a check when done.
struct Checkbox: View {
    let isChecked: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5)
                .fill(isChecked ? Theme.accent : .clear)
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(isChecked ? Theme.accent : Theme.graphite, lineWidth: 1.5)
            if isChecked {
                GlyphIcon(.check, size: 13)
                    .foregroundStyle(Theme.onAccent)
            }
        }
        .frame(width: 18, height: 18)
        .accessibilityElement()
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isChecked ? Text("Done") : Text("Not done"))
    }
}
