import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The assistant's changes to a code project in one answer, to look over afterwards: the
/// restore point kept before it first wrote there, and whether the person accepted the changes
/// or undid them. The changes are already in the project; undoing them puts the point back.
struct ProjectReview: Codable, Hashable, Identifiable {
    enum State: String, Codable {
        case pending
        case accepted
        case undone
    }

    var root: UUID
    var title: String
    /// The restore point the changes started from.
    var point: UUID
    var state: State = .pending

    var id: UUID { root }
}

/// Under an answer that changed a project: how many files and lines, the first file names, and
/// Review, Accept, Undo All. Once settled, one quiet line.
struct ProjectReviewCard: View {
    let review: ProjectReview
    let messageID: UUID
    /// Still answering: the card waits for the answer to end before it counts.
    var isLive = false

    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var store = ProjectHistoryStore.shared
    @State private var changes: [ProjectFileChange]?
    @State private var isReviewing = false
    @State private var isConfirmingUndo = false

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        // Always a view, even before the changes are counted: an empty group would never
        // appear, and its task would never count them.
        VStack(alignment: .leading, spacing: 0) {
            if let changes, !changes.isEmpty || review.state != .pending {
                VStack(alignment: .leading, spacing: 0) {
                    switch review.state {
                    case .pending:
                        pending(changes)
                            .transition(.opacity)
                    case .accepted, .undone:
                        settled(changes)
                            .transition(.opacity.combined(with: .offset(y: -4)))
                    }
                }
                .padding(.horizontal, Theme.Space.m + 2)
                .padding(.vertical, Theme.Space.m)
                // The same soft well as the other things the assistant made: no edge, no shadow.
                .background(ChatInk.bubble, in: .rect(cornerRadius: 18, style: .continuous))
                .animation(reduceMotion ? nil : Theme.Motion.standard, value: review.state)
                .transition(AnyTransition.opacity.combined(with: .scale(scale: 0.97, anchor: .top)).combined(with: .offset(y: 6)).jfMotion())
            }
        }
        .task(id: "\(isLive)\(review.state)\(isReviewing)\(store.revision)") {
            guard !isLive else { return }
            changes = currentChanges()
            #if DEBUG
            // Screenshots: `-reviewSheet` opens the review.
            if ProcessInfo.processInfo.arguments.contains("-reviewSheet"), changes?.isEmpty == false, !isReviewing, review.state == .pending {
                try? await Task.sleep(for: .seconds(1))
                isReviewing = true
            }
            #endif
        }
        .sheet(isPresented: $isReviewing) {
            if let root = repository.page(with: review.root), let baseline {
                ProjectReviewSheet(review: review, root: root, baseline: baseline) { state in
                    settle(state)
                }
            }
        }
        .confirmationDialog("Undo the assistant's changes?", isPresented: $isConfirmingUndo, titleVisibility: .visible) {
            Button("Undo All", role: .destructive) { undoAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every file in “\(review.title)” goes back to how it was before this answer. The project as it is now is kept in its history.")
        }
    }

    private func pending(_ changes: [ProjectFileChange]) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            // The project's own mark, with the sign that it was edited.
            ElementIcon(mark: .symbol("folder", Theme.ink2), badge: "pencil", size: 24, ground: ChatInk.bubble)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Text("Changes in “\(review.title)”")
                        .font(.jfBody.weight(.medium))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: Theme.Space.s)
                    DiffCounts(added: changes.linesAdded, removed: changes.linesRemoved)
                }
                Text(fileLine(changes))
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(2)
                ViewThatFits(in: .horizontal) {
                    actions(compact: false)
                    actions(compact: true)
                }
                .padding(.top, Theme.Space.s)
            }
        }
    }

    private func actions(compact: Bool) -> some View {
        HStack(spacing: Theme.Space.s) {
            Button { isReviewing = true } label: {
                Text("changes.review")
                    .font(.jfSecondary.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, Theme.Space.m + 2)
                    .frame(height: 30)
                    .background(Theme.accent.opacity(0.1), in: .capsule)
                    .contentShape(.capsule)
            }
            Button { settle(.accepted) } label: {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Accept")
                }
                .font(.jfSecondary.weight(.medium))
                .foregroundStyle(Theme.ink2)
                .padding(.horizontal, Theme.Space.m)
                .frame(height: 30)
                .background(Theme.page, in: .capsule)
                .contentShape(.capsule)
            }
            Button { isConfirmingUndo = true } label: {
                HStack(spacing: Theme.Space.xs) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 13, weight: .medium))
                    if !compact {
                        Text("Undo All")
                    }
                }
                .font(.jfSecondary.weight(.medium))
                .foregroundStyle(Theme.graphite)
                .padding(.horizontal, Theme.Space.s)
                .frame(height: 30)
                .contentShape(.capsule)
            }
            .accessibilityLabel(Text("Undo All"))
        }
        .buttonStyle(.pressable)
        .fixedSize()
    }

    private func settled(_ changes: [ProjectFileChange]) -> some View {
        HStack(spacing: Theme.Space.s) {
            Image(systemName: review.state == .accepted ? "checkmark.circle" : "arrow.uturn.backward.circle")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(review.state == .accepted ? DiffInk.added : Theme.graphite)
            Text(review.state == .accepted ? "Changes accepted in “\(review.title)”" : "Changes undone in “\(review.title)”")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .lineLimit(1)
            Spacer(minLength: Theme.Space.s)
            if review.state == .accepted, baseline != nil {
                Button("History") {
                    if let root = repository.page(with: review.root) { appModel.openProjectHistory(of: root) }
                }
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.pressable)
            }
        }
    }

    private func fileLine(_ changes: [ProjectFileChange]) -> String {
        let names = changes.map { ($0.path as NSString).lastPathComponent }
        let count = String(localized: "\(changes.count) files")
        guard !names.isEmpty else { return count }
        let shown = names.prefix(2).joined(separator: ", ")
        if names.count > 2 {
            return count + " · " + String(localized: "\(shown) and \(names.count - 2) more")
        }
        return count + " · " + shown
    }

    private var baseline: [String: String]? {
        store.point(review.point, of: review.root)?.files
    }

    private func currentChanges() -> [ProjectFileChange]? {
        guard let baseline, let root = repository.page(with: review.root), !root.isTrashed else { return nil }
        return ProjectFileChange.between(baseline, repository.projectSnapshotFiles(root))
    }

    private func settle(_ state: ProjectReview.State) {
        appModel.assistant.settleProjectReview(root: review.root, message: messageID, state: state)
    }

    private func undoAll() {
        guard let baseline, let root = repository.page(with: review.root) else { return }
        store.record(repository.projectSnapshotFiles(root), label: String(localized: "Before undoing the assistant's changes"), origin: .restore, of: root.uuid)
        repository.restore(baseline, in: root)
        try? modelContext.save()
        Sounds.delete()
        settle(.undone)
    }
}

/// Every file the assistant changed in a project, each with its lines: undo one file, undo all,
/// or accept.
struct ProjectReviewSheet: View {
    let review: ProjectReview
    let root: Page
    let baseline: [String: String]
    let onSettle: (ProjectReview.State) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var changes: [ProjectFileChange] = []
    @State private var open: Set<String> = []
    @State private var undoneFiles = 0

    private var repository: PageRepository { PageRepository(context: modelContext) }
    private var isPending: Bool { review.state == .pending }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(changes.count) files changed")
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                            .contentTransition(.numericText())
                        Spacer()
                        DiffCounts(added: changes.linesAdded, removed: changes.linesRemoved, font: .system(.subheadline, design: .monospaced))
                    }
                    .padding(.bottom, Theme.Space.l)
                    .jfArrival(0, rise: 4)

                    ForEach(Array(changes.enumerated()), id: \.element.id) { index, change in
                        FileChangeSection(
                            change: change,
                            isOpen: open.contains(change.path),
                            onToggle: { toggle(change.path) },
                            onUndo: isPending ? { undo(change) } : nil
                        )
                        .transition(.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .offset(x: -24))))
                        .jfArrival(min(index, 8) + 1, rise: 4, blur: false)
                    }
                }
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.s)
                .padding(.bottom, 120)
                .frame(maxWidth: Theme.readingWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
                .animation(reduceMotion ? nil : Theme.Motion.standard, value: changes.map(\.path))
            }
            .background(Theme.page)
            .navigationTitle(Text(verbatim: review.title))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if isPending, !changes.isEmpty {
                    GlassEffectContainer(spacing: Theme.Space.s) {
                        HStack(spacing: Theme.Space.s) {
                            Button(action: undoAll) {
                                Label("Undo All", systemImage: "arrow.uturn.backward")
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4)
                            }
                            .buttonStyle(.glass)
                            .tint(Theme.ink)
                            Button {
                                onSettle(.accepted)
                                dismiss()
                            } label: {
                                Label("Accept", systemImage: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4)
                            }
                            .buttonStyle(.glassProminent)
                            .tint(Theme.accent)
                        }
                    }
                    .frame(maxWidth: 520)
                    .padding(.horizontal, Theme.Space.l)
                    .padding(.bottom, Theme.Space.s)
                }
            }
        }
        .jfFeedback(.jfDone, trigger: undoneFiles) { _, new in new > 0 }
        .task {
            let fresh = ProjectFileChange.between(baseline, repository.projectSnapshotFiles(root))
            changes = fresh
            if fresh.count <= 2 { open = Set(fresh.map(\.path)) } else if let first = fresh.first { open = [first.path] }
        }
        #if os(macOS)
        .frame(minWidth: 620, minHeight: 600)
        #endif
    }

    private func toggle(_ path: String) {
        withAnimation(reduceMotion ? nil : Theme.Motion.standard) {
            if open.contains(path) { open.remove(path) } else { open.insert(path) }
        }
    }

    private func undo(_ change: ProjectFileChange) {
        repository.restoreFile(change.path, to: baseline[change.path], in: root)
        try? modelContext.save()
        undoneFiles += 1
        Sounds.delete()
        withAnimation(reduceMotion ? nil : Theme.Motion.standard) {
            changes = ProjectFileChange.between(baseline, repository.projectSnapshotFiles(root))
        }
        if changes.isEmpty {
            onSettle(.undone)
            dismiss()
        }
    }

    private func undoAll() {
        ProjectHistoryStore.shared.record(repository.projectSnapshotFiles(root), label: String(localized: "Before undoing the assistant's changes"), origin: .restore, of: root.uuid)
        repository.restore(baseline, in: root)
        try? modelContext.save()
        Sounds.delete()
        onSettle(.undone)
        dismiss()
    }
}
