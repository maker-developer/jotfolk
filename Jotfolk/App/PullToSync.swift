import SwiftUI
import JotfolkDesign

extension View {
    /// Pull down to sync now: what changed on the account's other devices comes in. The pull and
    /// its spinner are the system's.
    func pullToSync() -> some View {
        refreshable {
            // On its own task: the screen redrawing under it must not cut it short.
            await Task { await AccountSpaces.shared.current?.sync.refresh() }.value
        }
    }
}
