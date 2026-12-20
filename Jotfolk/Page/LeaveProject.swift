import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Leaving a project someone shared with this account: it goes from this person's projects on
/// every device, and stays whole for the owner and everyone else, with what this person added.
/// Only the owner can bring them back, with a new invite or the link.
enum LeaveProject {
    /// Leaves the share `page` is the top of. Answers what went wrong, if anything.
    @MainActor
    static func leave(_ page: Page, appModel: AppModel) async -> String? {
        guard let sync = AccountSpaces.shared.current?.sync, let share = sync.share(of: page), !share.isMine,
              let me = CloudAccount.shared.session?.userID else { return nil }
        do {
            _ = try await SharingClient.send { SharingAPI.remove($0, accessToken: $1, share: share.id, userID: me, email: "") }
        } catch {
            return SharingClient.message(error)
        }
        Sounds.delete()
        withAnimation(Theme.Motion.standard) { appModel.leave(pageIDs: page.subtreeIDs) }
        await sync.sharingChanged()
        return nil
    }
}

/// Asks before leaving the project in `page`, then leaves it; says so if it couldn't.
private struct LeaveProjectConfirmation: ViewModifier {
    @Binding var page: Page?
    @Environment(AppModel.self) private var appModel
    @State private var failure: String?

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Leave this project?",
                                isPresented: Binding(get: { page != nil }, set: { if !$0 { page = nil } }),
                                titleVisibility: .visible, presenting: page) { leaving in
                Button("Leave Project", role: .destructive) {
                    Task { failure = await LeaveProject.leave(leaving, appModel: appModel) }
                }
            } message: { _ in
                Text("It goes from your projects on all your devices. The owner and everyone else keep it, with what you added. The owner can invite you again.")
            }
            .alert("Couldn't leave the project", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: failure ?? "")
            }
    }
}

extension View {
    /// The confirmation, and the leaving, for a project set in `page`.
    func leaveProjectConfirmation(_ page: Binding<Page?>) -> some View {
        modifier(LeaveProjectConfirmation(page: page))
    }
}
