import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// A project's restore points, newest first: what came after each one (the assistant's request,
/// a point kept by hand, a return to an earlier point) and how far the project has moved on
/// since. A point opens what changed since then, file by file, and goes back to it.
struct ProjectHistorySheet: View {
    let root: Page

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var store = ProjectHistoryStore.shared
    @State private var current: [String: String] = [:]
    @State private var savedPulse = 0
    @State private var path: [UUID] = []

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        let points = store.points(of: root.uuid)
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("The assistant keeps a point before it changes “\(root.displayTitle)”. Go back to any of them; going back keeps a point too.")
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, Theme.Space.xl)
                        .jfArrival(0, rise: 4)

                    if points.isEmpty {
                        empty
                    } else {
                        HomeSectionTitle("Points") {
                            Text("\(points.count)")
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.graphite.opacity(0.7))
                                .monospacedDigit()
                        }
                        .padding(.bottom, Theme.Space.xs)
                        ForEach(Array(points.enumerated()), id: \.element.id) { index, point in
                            NavigationLink(value: point.id) {
                                PointRow(point: point, differing: differing(point), isNewest: index == 0)
                            }
                            .buttonStyle(.pressable)
                            .contextMenu {
                                Button(role: .destructive) {
                                    withAnimation(reduceMotion ? nil : Theme.Motion.standard) { store.delete(point.id, of: root.uuid) }
                                } label: {
                                    Label("Delete Point", systemImage: "trash")
                                }
                            }
                            .transition(.opacity.combined(with: .offset(y: -6)))
                            .jfArrival(min(index, 8) + 1, rise: 4, blur: false)
                        }
                    }
                }
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.s)
                .padding(.bottom, Theme.Space.xxl)
                .frame(maxWidth: Theme.readingWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
                .animation(reduceMotion ? nil : Theme.Motion.standard, value: points.map(\.id))
            }
            .background(Theme.page)
            .navigationTitle("History")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(action: saveNow) {
                        Label("Save a Point", systemImage: "bookmark")
                            .symbolEffect(.bounce, value: savedPulse)
                    }
                    .disabled(!store.isAvailable)
                }
            }
            .navigationDestination(for: UUID.self) { id in
                ProjectPointView(root: root, pointID: id, onRestored: { dismiss() })
            }
        }
        .jfFeedback(.jfDone, trigger: savedPulse) { _, new in new > 0 }
        .task(id: store.revision) { current = repository.projectSnapshotFiles(root) }
        #if DEBUG
        // Screenshots: `-projectPoint` opens the oldest point.
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("-projectPoint"), let oldest = store.points(of: root.uuid).last {
                path = [oldest.id]
            }
        }
        #endif
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 560)
        #endif
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Theme.graphite)
            Text("No points yet")
                .font(.jfHeading3)
                .foregroundStyle(Theme.ink)
            Text("Keep one now, before a big change, to come back to it.")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
            Button(action: saveNow) {
                Label("Save a Point", systemImage: "bookmark")
            }
            .buttonStyle(.glass)
            .tint(Theme.ink)
            .padding(.top, Theme.Space.xs)
            .disabled(!store.isAvailable)
        }
        .padding(.top, Theme.Space.l)
        .jfArrival(1, rise: 6)
    }

    /// How many files are different now from how the point has them.
    private func differing(_ point: ProjectSnapshot) -> Int {
        Set(point.files.keys).union(current.keys).filter { point.files[$0] != current[$0] }.count
    }

    private func saveNow() {
        let files = repository.projectSnapshotFiles(root)
        let before = store.points(of: root.uuid).first?.id
        let point = store.record(files, label: String(localized: "Saved by hand"), origin: .manual, of: root.uuid)
        if point?.id != before { Sounds.play(.create) }
        savedPulse += 1
    }
}

/// A point in the list: its symbol, what came after it, when, and how far the project has
/// moved on since.
private struct PointRow: View {
    let point: ProjectSnapshot
    let differing: Int
    let isNewest: Bool

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            Image(systemName: point.origin.symbol)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(Theme.ink2)
                .frame(width: 22, height: 22)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title)
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 5) {
                    Text(point.date, format: .relative(presentation: .named))
                    Text(verbatim: "·")
                    if differing == 0 {
                        Text("Same as now")
                    } else {
                        Text("\(differing) files differ")
                    }
                }
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
            }
            Spacer(minLength: Theme.Space.s)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.graphite.opacity(0.6))
                .padding(.top, 5)
        }
        .padding(.vertical, Theme.Space.s + 2)
        .contentShape(.rect)
    }

    private var title: String {
        switch point.origin {
        case .assistant: String(localized: "Before: \(point.label)")
        case .manual, .restore: point.label
        }
    }
}

/// One point: what changed in the project since then, file by file and line by line, and the
/// way back to it.
struct ProjectPointView: View {
    let root: Page
    let pointID: UUID
    var onRestored: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var store = ProjectHistoryStore.shared
    @State private var changes: [ProjectFileChange] = []
    @State private var open: Set<String> = []
    @State private var isConfirming = false
    @State private var restored = 0

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        let point = store.point(pointID, of: root.uuid)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let point {
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        Label {
                            Text(point.date, format: .dateTime.weekday(.wide).day().month().hour().minute())
                        } icon: {
                            Image(systemName: point.origin.symbol)
                        }
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        Text(verbatim: point.label)
                            .font(.jfHeading3)
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.bottom, Theme.Space.xl)
                    .jfArrival(0, rise: 4)

                    if changes.isEmpty {
                        Label("The project is just as this point has it.", systemImage: "checkmark.circle")
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                    } else {
                        HomeSectionTitle("Changed since then") {
                            DiffCounts(added: changes.linesAdded, removed: changes.linesRemoved)
                        }
                        .padding(.bottom, Theme.Space.xs)
                        ForEach(Array(changes.enumerated()), id: \.element.id) { index, change in
                            FileChangeSection(
                                change: change,
                                isOpen: open.contains(change.path),
                                onToggle: { toggle(change.path) }
                            )
                            .jfArrival(min(index, 8) + 1, rise: 4, blur: false)
                        }
                    }
                } else {
                    Text("This point is no longer kept.")
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                }
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, 120)
            .frame(maxWidth: Theme.readingWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.page)
        .navigationTitle("Restore Point")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .safeAreaInset(edge: .bottom) {
            if point != nil, !changes.isEmpty {
                Button { isConfirming = true } label: {
                    Label("Go Back to This Point", systemImage: "arrow.uturn.backward")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: 420)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.accent)
                .padding(.horizontal, Theme.Space.l)
                .padding(.bottom, Theme.Space.s)
                .transition(.opacity.combined(with: .offset(y: 12)))
            }
        }
        .confirmationDialog("Go back to this point?", isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Go Back") { restore() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(changes.count) files go back to how they were. The project as it is now is kept as a point, so this can be undone.")
        }
        .jfFeedback(.success, trigger: restored) { _, new in new > 0 }
        .task(id: store.revision) {
            guard let point = store.point(pointID, of: root.uuid) else { return }
            let fresh = ProjectFileChange.between(point.files, repository.projectSnapshotFiles(root))
            withAnimation(reduceMotion ? nil : Theme.Motion.gentle) {
                changes = fresh
                if open.isEmpty, let first = fresh.first, fresh.count <= 3 { open = [first.path] }
            }
        }
    }

    private func toggle(_ path: String) {
        withAnimation(reduceMotion ? nil : Theme.Motion.standard) {
            if open.contains(path) { open.remove(path) } else { open.insert(path) }
        }
    }

    private func restore() {
        guard let point = store.point(pointID, of: root.uuid) else { return }
        let now = repository.projectSnapshotFiles(root)
        store.record(now, label: String(localized: "Before going back to “\(point.label)”"), origin: .restore, of: root.uuid)
        repository.restore(point.files, in: root)
        try? modelContext.save()
        restored += 1
        Sounds.play(.create)
        onRestored()
    }
}

#if DEBUG
/// Screenshots: a few points with real differences, so the history has something to show.
enum ScreenshotHistory {
    static func prepare(root: Page, repository: PageRepository) {
        let store = ProjectHistoryStore.shared
        guard store.points(of: root.uuid).isEmpty else { return }
        let now = repository.projectSnapshotFiles(root)
        func changed(_ files: [String: String], _ suffix: String, _ edit: (String) -> String) -> [String: String] {
            var files = files
            if let path = files.keys.first(where: { $0.hasSuffix(suffix) }), let text = files[path] { files[path] = edit(text) }
            return files
        }
        var first = changed(now, "ContentView.swift") { text in
            text.replacingOccurrences(of: "spacing: 12", with: "spacing: 8")
                + "\n// Las teclas, en una cuadrícula de cuatro columnas.\n"
        }
        if let key = first.keys.first(where: { $0.hasSuffix(".css") || $0.hasSuffix("KeyButton.swift") }) { first[key] = nil }
        store.record(first, label: "Haz una calculadora con teclas de cristal", origin: .assistant, of: root.uuid, date: .now.addingTimeInterval(-7_400))
        let second = changed(now, "ContentView.swift") { $0 + "\n// Las teclas, en una cuadrícula de cuatro columnas.\n" }
        store.record(second, label: String(localized: "Saved by hand"), origin: .manual, of: root.uuid, date: .now.addingTimeInterval(-2_500))
        let third = changed(now, ".swift") { $0.replacingOccurrences(of: "func ", with: "private func ", options: [], range: nil) }
        store.record(third, label: "Pon las operaciones en naranja", origin: .assistant, of: root.uuid, date: .now.addingTimeInterval(-320))
    }
}
#endif
