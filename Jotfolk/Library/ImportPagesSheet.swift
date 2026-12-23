import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Brings in pages exported as Markdown & CSV (Notion's export, read by `NotionImport`): the
/// file picker, progress, and what came in
/// (with Open and Undo). Reading happens away from the screen; pages are created in small
/// batches so the app keeps drawing, even for thousands of pages.
/// Kept discreet, in Account, and without naming any other app.
/// What to do and the button; a page filling with ink while it works; and what came in, under the
/// one painted mark (`AccountInk.swift`).
struct ImportPagesSheet: View {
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
                .animation(Theme.Motion.quick, value: phase)
            }
            .background(Theme.page)
            .navigationTitle("Import Pages")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if isBusy {
                        Button("Stop") { work?.cancel() }
                    } else {
                        Button(role: .close) { dismiss() }
                            .accessibilityLabel(Text("Close"))
                    }
                }
            }
        }
        .interactiveDismissDisabled(isBusy)
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.zip, .folder] + OfficeFiles.types) { result in
            guard case .success(let url) = result else { return }
            if OfficeFiles.types.contains(where: { UTType(filenameExtension: url.pathExtension)?.conforms(to: $0) ?? false }) { bring(url) } else { start(url) }
        }
        .jfFeedback(.jfSuccess, trigger: phase) { _, new in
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
            AccountGroup {
                StepRow(number: 1, text: Text("Export your pages as **Markdown & CSV**, with subpages."))
                StepRow(number: 2, text: Text("Save the .zip in Files."))
            }
            Text("A file of Word, PowerPoint or Excel opens as it is.")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)

            Button {
                isPicking = true
            } label: {
                Text("Choose the File")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.accent)
            .controlSize(.large)
        }
    }

    /// One file, which is one page.
    private func bring(_ url: URL) {
        phase = .reading
        work = Task {
            do {
                let page = try await OfficeFiles.open(url, in: modelContext)
                dismiss()
                appModel.open(page)
            } catch { phase = .failed(String(localized: "That file couldn't be read. Jotfolk opens .docx, .pptx and .xlsx.")) }
        }
    }

    /// The page fills with ink as the pages are made, in place of a bar and a percentage.
    /// VoiceOver still hears how far it is.
    private func working(_ title: String, progress: Double?) -> some View {
        VStack(spacing: Theme.Space.l) {
            PageInk(progress: progress)
                .padding(.top, Theme.Space.xxl)
                .padding(.bottom, Theme.Space.xs)
            VStack(spacing: Theme.Space.xs) {
                Text(title)
                    .jfText(.heading3)
                    .foregroundStyle(Theme.ink)
                Text("Keep Jotfolk open.")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
            }
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityValue(progress.map { Text($0.formatted(.percent.precision(.fractionLength(0)))) } ?? Text(verbatim: ""))
    }

    private func done(_ summary: NotionImporter.Summary) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                if !wasUndone {
                    InkMark(.sage, glyph: .check, size: 52)
                        .padding(.bottom, Theme.Space.xs)
                }
                Text(wasUndone ? "Import undone" : "Your pages are here")
                    .jfText(.heading1)
                    .foregroundStyle(Theme.ink)
                if wasUndone {
                    Text("The imported pages are in the Trash.")
                        .font(.jfBody)
                        .foregroundStyle(Theme.ink2)
                }
            }

            if !wasUndone {
                AccountGroup {
                    SettingsRow(Text("Pages"), detail: summary.pages.formatted())
                    if summary.databases > 0 {
                        SettingsRow(Text("Databases"), detail: summary.databases.formatted())
                        SettingsRow(Text("Database rows"), detail: summary.rows.formatted())
                    }
                    if summary.files > 0 { SettingsRow(Text("Pictures and files"), detail: summary.files.formatted()) }
                }
                .jfArrival(1)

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
                        .tint(Theme.accent)
                        .controlSize(.large)
                    }
                    Button("Undo Import", role: .destructive) { confirmsUndo = true }
                        .font(.jfLabel)
                        .buttonStyle(.pressable)
                        .foregroundStyle(Theme.graphite)
                        .padding(.top, Theme.Space.s)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func failed(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text("That didn't work")
                .jfText(.heading1)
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
            .tint(Theme.accent)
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
            String(localized: "This file isn't a ZIP. Export again in Markdown & CSV.")
        case NotionImport.Failure.nothingToImport:
            String(localized: "No pages were found in this file. Export them in Markdown & CSV (not HTML or PDF).")
        case ZipReader.Failure.encrypted:
            String(localized: "This ZIP is locked with a password. Export it again without one.")
        case ZipReader.Failure.damaged, ZipReader.Failure.unsupported:
            String(localized: "The ZIP looks damaged. Download it again and try once more.")
        default:
            error.localizedDescription
        }
    }
}
