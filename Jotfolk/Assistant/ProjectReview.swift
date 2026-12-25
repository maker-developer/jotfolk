import SwiftUI
import SwiftData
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

/// Under an answer that changed a project: one line with how much changed in it, that opens every
/// file to go over, accept or undo.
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

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        // Always a view, even before the changes are counted: an empty group would never
        // appear, and its task would never count them.
        VStack(alignment: .leading, spacing: 0) {
            // A project in the trash, or gone, has nothing to look over.
            if let changes, !changes.isEmpty || review.state != .pending, repository.page(with: review.root)?.isTrashed == false {
                row(changes)
                    .transition(AnyTransition.opacity.combined(with: .scale(scale: 0.97, anchor: .top)).combined(with: .offset(y: 6)).jfMotion())
            }
        }
        .animation(reduceMotion ? nil : Theme.Motion.standard, value: changes == nil)
        .animation(reduceMotion ? nil : Theme.Motion.standard, value: review.state)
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
    }

    /// The project, how much changed in it, and the way to go over it: accepting and undoing are
    /// there, beside what they're about.
    private func row(_ changes: [ProjectFileChange]) -> some View {
        MadeWell {
            Button(action: open) {
                HStack(spacing: Theme.Space.m) {
                    ElementIcon(mark: .symbol("folder", Theme.ink2), size: 19, ground: ChatInk.bubble, isFaded: review.state == .undone)
                    Text(verbatim: review.title)
                        .font(.jfBody)
                        .foregroundStyle(review.state == .undone ? Theme.graphite : Theme.ink)
                        .lineLimit(1)
                        .animatedStrikethrough(review.state == .undone)
                    Spacer(minLength: Theme.Space.s)
                    switch review.state {
                    case .pending:
                        DiffCounts(added: changes.linesAdded, removed: changes.linesRemoved)
                            .fixedSize()
                        Text("changes.review")
                            .font(.jfLabel.weight(.medium))
                            .foregroundStyle(Theme.accent)
                            .fixedSize()
                    case .accepted:
                        Text("Accepted").font(.jfLabel).foregroundStyle(Theme.graphite).fixedSize()
                    case .undone:
                        Text("Undone").font(.jfLabel).foregroundStyle(Theme.graphite).fixedSize()
                    }
                }
                .padding(.horizontal, MadeRow.inset)
                .frame(minHeight: 42)
                .contentShape(.rect)
            }
            .buttonStyle(.pressableRow)
            .contentTransition(.opacity)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Changes in “\(review.title)”"))
    }

    private func open() {
        switch review.state {
        case .pending: isReviewing = true
        case .accepted, .undone:
            if let root = repository.page(with: review.root) { appModel.openProjectHistory(of: root) }
        }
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
                                Label("Undo All", glyph: .undo)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4)
                            }
                            .buttonStyle(.glass)
                            .tint(Theme.ink)
                            Button {
                                onSettle(.accepted)
                                dismiss()
                            } label: {
                                Label("Accept", glyph: .check)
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
