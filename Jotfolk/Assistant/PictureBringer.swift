import Foundation
import SwiftData
import JotfolkCore
import JotfolkData

/// Brings the pictures an agent put in something with the app closed, once its words have come (see
/// `AwaitedPicture`).
@MainActor
enum PictureBringer {
    private static var isBusy = false
    /// Those that couldn't be had, until the app opens again: they aren't asked for at every sync.
    private static var failed: Set<AwaitedPicture> = []

    static func bring(for account: String, into container: ModelContainer) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        let repository = PageRepository(context: container.mainContext)
        for awaited in repository.awaitedPictures(of: account) where !failed.contains(awaited) {
            guard let data = try? await SharingClient.send({ SyncAPI.download($0, accessToken: $1, userID: awaited.account, hash: awaited.hash) }), AccountSpaces.shared.current?.container === container else {
                failed.insert(awaited)
                continue
            }
            if repository.bring(data, for: awaited) { Watches.shared.hushed { try? container.mainContext.save() } }
        }
    }

    static func tryAgain() { failed = [] }
}
