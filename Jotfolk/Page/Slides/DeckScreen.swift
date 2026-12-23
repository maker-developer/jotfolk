#if os(iOS)
import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI

/// What a page's menu asks of the presentation it shows.
enum DeckRequest: Equatable { case present, setup, importFile }

/// A presentation like PowerPoint's, whole.
struct DeckScreen: View {
    let page: Page
    let deck: Block
    let editor: PageEditor
    var canEdit = true
    @Binding var request: DeckRequest?

    var body: some View { Theme.page }
}
#endif
