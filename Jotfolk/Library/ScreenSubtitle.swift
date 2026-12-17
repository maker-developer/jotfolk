import SwiftUI
import JotfolkDesign

/// The line under a screen's large title (the greeting, the day, how many pages) at the body's
/// size, so it reads at a glance instead of in the system's small print, set back in gray. On
/// the Mac the window's own subtitle shows it instead.
struct ScreenSubtitle: View {
    let text: Text

    init(_ text: Text) {
        self.text = text
    }

    var body: some View {
        text
            .font(.jfBody)
            .foregroundStyle(Theme.graphite)
            .lineLimit(1)
            .contentTransition(.numericText())
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A list row's own leading, set so its words start right under the large title.
    static let titleInset: CGFloat = 16
}

extension View {
    /// A screen's subtitle as the first row of its list: on the page's white, no line, lined up
    /// with the large title above it.
    func screenSubtitleRow() -> some View {
        // Tucked up under the title, as close as the system's own subtitle sits.
        padding(.top, -Theme.Space.m)
            .listRowInsets(EdgeInsets(top: 0, leading: ScreenSubtitle.titleInset, bottom: 0, trailing: Theme.Space.l))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .selectionDisabled()
    }
}
