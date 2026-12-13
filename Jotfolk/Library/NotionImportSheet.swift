import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Brings a Notion workspace in: how to export it, the file picker, progress, and what came in
/// (with Open and Undo). Reading happens away from the screen; pages are created in small
/// batches so the app keeps drawing, even for thousands of pages.
struct NotionImportSheet: View {
    /// Set once the person imports, or dismisses the card on Home.
    static let cardDismissedKey = "jotfolk.notionImport.cardDismissed"

    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    private enum Phase: Equatable {
        case intro
        case reading
        case importing(Double)
        case done(NotionImporter.Summary)
        case failed(String)
    }

    @State private var phase: Phase = .intro
    @State private var isPicking = false
    @State private var work: Task<Void, Never>?
    @State private var confirmsUndo = false
    @State private var wasUndone = false
    @AppStorage(cardDismissedKey) private var cardDismissed = false

    private var isBusy: Bool {
        switch phase {
        case .reading, .importing: true
        default: false
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    switch phase {
                    case .intro: intro
                    case .reading: working(String(localized: "Reading your export…"), progress: nil)
                    case .importing(let value): working(String(localized: "Creating your pages…"), progress: value)
                    case .done(let summary): done(summary)
                    case .failed(let message): failed(message)
                    }
                }
                .padding(Theme.Space.xl)
                .frame(maxWidth: Theme.readingWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
                .animation(.smooth(duration: 0.25), value: phase)
            }
            .background(Theme.page)
            .navigationTitle("Import from Notion")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if isBusy {
                        Button("Stop") { work?.cancel() }
                    } else {
                        Button { dismiss() } label: { Glyph.chevronDown.image(size: 22) }
                            .accessibilityLabel(Text("Close"))
                    }
                }
            }
        }
        .interactiveDismissDisabled(isBusy)
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.zip, .folder]) { result in
            if case .success(let url) = result { start(url) }
        }
        .sensoryFeedback(.success, trigger: phase) { _, new in
            if case .done = new { return true }
            return false
        }
        .confirmationDialog("Undo the import?", isPresented: $confirmsUndo, titleVisibility: .visible) {
            Button("Move Imported Pages to the Trash", role: .destructive) { undo() }
        } message: {
            Text("You can bring them back from the Trash.")
        }
    }

    // MARK: - Phases

    private var intro: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                GlyphIcon(.arrowDown, size: 28)
                    .foregroundStyle(Theme.accent)
                Text("Bring your Notion pages")
                    .font(.jfHeading1)
                    .foregroundStyle(Theme.ink)
                Text("Pages and subpages, databases with their columns and rows, to-dos, tables, callouts, equations, pictures and files. Nothing changes in Notion.")
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink2)
            }

            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Text("In Notion")
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                ImportStep(number: 1, text: "On a computer, open **notion.so** or the Notion app for Mac. The iPhone app can't export.")
                ImportStep(number: 2, text: "Go to **Settings › General** (under Workspace) and, at the bottom, choose **Export all workspace content**. For a single page, use ⋯ › **Export** on that page.")
                ImportStep(number: 3, text: "Choose **Markdown & CSV**, with subpages.")
                ImportStep(number: 4, text: "Notion emails you a link to the .zip (it can take a while). Download it and save it in Files, for example in iCloud Drive.")
                Text("Only the workspace's owner sees the export option. Other people's private pages aren't included.")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
            }

            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Button {
                    isPicking = true
                } label: {
                    Text("Choose the .zip File")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                Text("A folder you already unzipped works too. Your pages land at the top of the Pages list, with their subpages inside.")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
            }
        }
    }

    private func working(_ title: String, progress: Double?) -> some View {
        VStack(spacing: Theme.Space.l) {
            JotCat(mood: .reading, size: 96)
                .padding(.top, Theme.Space.xxl)
            Text(title)
                .font(.jfHeading3)
                .foregroundStyle(Theme.ink)
            if let progress {
                ProgressView(value: progress)
                    .tint(Theme.accent)
                    .frame(maxWidth: 280)
                Text(progress.formatted(.percent.precision(.fractionLength(0))))
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                    .monospacedDigit()
            } else {
                ProgressView()
            }
            Text("Keep Jotfolk open. You can stop at any time and nothing is left half done.")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private func done(_ summary: NotionImporter.Summary) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                JotCat(mood: wasUndone ? .idle : .happy, size: 72)
                Text(wasUndone ? "Import undone" : "Your Notion pages are here")
                    .font(.jfHeading1)
                    .foregroundStyle(Theme.ink)
                if wasUndone {
                    Text("The imported pages are in the Trash.")
                        .font(.jfBody)
                        .foregroundStyle(Theme.ink2)
                }
            }

            if !wasUndone {
                VStack(spacing: 0) {
                    SummaryRow(glyph: .fileText, title: "Pages", value: summary.pages)
                    SummaryRow(glyph: .layoutList, title: "Databases", value: summary.databases)
                    SummaryRow(glyph: .list, title: "Database rows", value: summary.rows)
                    SummaryRow(glyph: .image, title: "Pictures and files", value: summary.files)
                }
                .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.card))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.line))

                if summary.missingFiles > 0 {
                    Text("\(summary.missingFiles) pictures or files weren't in the export, so their names were kept instead.")
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                }

                VStack(spacing: Theme.Space.s) {
                    if let first = summary.rootIDs.first {
                        Button {
                            open(first)
                        } label: {
                            Text("Open").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                    }
                    Button("Undo Import", role: .destructive) { confirmsUndo = true }
                        .font(.jfLabel)
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.graphite)
                        .padding(.top, Theme.Space.s)
                }
                .frame(maxWidth: .infinity)

                Text("Tip: ask Jot to summarize a page, make a quiz from your notes or find something across everything you brought.")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
            }
        }
    }

    private func failed(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            JotCat(mood: .sad, size: 72)
            Text("That didn't work")
                .font(.jfHeading1)
                .foregroundStyle(Theme.ink)
            Text(message)
                .font(.jfBody)
                .foregroundStyle(Theme.ink2)
            Button {
                phase = .intro
                isPicking = true
            } label: {
                Text("Choose Another File").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
        }
    }

    // MARK: - Work

    private func start(_ url: URL) {
        phase = .reading
        wasUndone = false
        let context = modelContext
        work = Task {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                let (files, plan) = try await Task.detached(priority: .userInitiated) { () throws -> (any NotionImport.Files, NotionImport.Plan) in
                    let files: any NotionImport.Files = isFolder ? try FolderExportFiles(url: url) : try ZipExportFiles(url: url)
                    return (files, try NotionImport.plan(from: files))
                }.value
                try Task.checkCancellation()
                phase = .importing(0)
                let summary = try await NotionImporter(context: context, names: .localized).run(plan, files: files) { value in
                    phase = .importing(value)
                }
                phase = .done(summary)
                cardDismissed = true
                Sounds.play(.done)
            } catch is CancellationError {
                phase = .intro
            } catch {
                phase = .failed(Self.message(for: error))
            }
        }
    }

    private func undo() {
        guard case .done(let summary) = phase else { return }
        NotionImporter(context: modelContext).undo(summary)
        try? modelContext.save()
        wasUndone = true
    }

    private func open(_ id: UUID) {
        guard let page = PageRepository(context: modelContext).page(with: id) else { return }
        dismiss()
        appModel.open(page)
    }

    static func message(for error: Error) -> String {
        switch error {
        case ZipReader.Failure.notAnArchive:
            String(localized: "This file isn't a ZIP from Notion. Export again and choose Markdown & CSV.")
        case NotionImport.Failure.nothingToImport:
            String(localized: "There are no Notion pages in this file. When you export, choose Markdown & CSV (not HTML or PDF).")
        case ZipReader.Failure.encrypted:
            String(localized: "This ZIP is locked with a password. Export it again from Notion without one.")
        case ZipReader.Failure.damaged, ZipReader.Failure.unsupported:
            String(localized: "The ZIP looks damaged. Download it again from Notion's email and try once more.")
        default:
            error.localizedDescription
        }
    }
}

private struct ImportStep: View {
    let number: Int
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            Text(number, format: .number)
                .font(.jfLabel)
                .foregroundStyle(Theme.accent)
                .frame(width: 22, height: 22)
                .background(Theme.paper, in: .circle)
            Text(text)
                .font(.jfBody)
                .foregroundStyle(Theme.ink2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct SummaryRow: View {
    let glyph: Glyph
    let title: LocalizedStringKey
    let value: Int

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            GlyphIcon(glyph, size: 18)
                .foregroundStyle(Theme.graphite)
                .frame(width: 22)
            Text(title)
                .foregroundStyle(Theme.ink)
            Spacer()
            Text(value, format: .number)
                .foregroundStyle(Theme.graphite)
                .monospacedDigit()
        }
        .font(.jfBody)
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.m)
    }
}
