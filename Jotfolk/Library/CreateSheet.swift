import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The form of something that needs a few words before it's made: a to-do or a reminder
/// (`QuickTaskSheet`), or a code project. + (`CreateMenu`) opens it. No close button: the system's
/// grabber sits on top, and a swipe down closes it.
struct CreateSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    enum Step: Hashable, Identifiable {
        case todo(withReminder: Bool)
        case project

        var id: Self { self }
    }

    let step: Step

    var body: some View {
        switch step {
        case .todo(let withReminder):
            QuickTaskSheet(draft: TaskDraft(isReminder: withReminder))
        case .project:
            NavigationStack {
                NewProjectForm { project in
                    dismiss()
                    if appModel.tab == .jot { appModel.tab = .projects }
                    Sounds.play(.create)
                    appModel.open(project)
                }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }
}
