#if os(iOS)
import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI

/// What a page's menu asks of the document it shows.
enum PaperRequest: Equatable { case find, setup, importFile, print }

/// A document like Word's, whole.
struct PaperScreen: View {
    let page: Page
    let paper: Block
    let editor: PageEditor
    var canEdit = true
    @Binding var request: PaperRequest?

    var body: some View { Theme.page }
}
#endif
