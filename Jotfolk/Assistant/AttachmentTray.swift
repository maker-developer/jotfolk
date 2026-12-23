import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import JotfolkCore
import JotfolkDesign

/// What's added in a field before it's sent, the same in Jot's thread and in each agent's: PDFs, photos
/// and long voice notes, read on the device as they come.
@MainActor
@Observable
final class AttachmentTray {
    var items: [PendingAttachment] = []

    /// Something added is still being read: sending waits for it.
    var isReading: Bool { items.contains { !$0.isReady && !$0.failed } }
    var documents: [JotDocument] { items.compactMap(\.document) }

    func clear() { withAnimation(Theme.Motion.quick) { items = [] } }
    func remove(_ id: UUID) { withAnimation(Theme.Motion.quick) { items.removeAll { $0.id == id } } }

    /// Back in the field, already read.
    func restore(_ documents: [JotDocument]) {
        items += documents.map { document in
            var pending = PendingAttachment(name: document.name, kind: document.kind)
            pending.document = document
            return pending
        }
    }

    func addPDF(at url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), DocumentReader.isPDF(data) else { return }
        read(data, name: url.deletingPathExtension().lastPathComponent, kind: .pdf)
    }

    func addPhotos(_ items: [PhotosPickerItem]) {
        let base = String(localized: "Photo")
        Task {
            for (index, item) in items.enumerated() {
                guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                read(data, name: items.count > 1 ? "\(base) \(index + 1)" : base, kind: .photo)
            }
        }
    }

    /// Adds a file and reads it on the device; sending waits until it's read.
    func read(_ data: Data, name: String, kind: JotDocument.Kind) {
        let pending = PendingAttachment(name: name, kind: kind), id = pending.id
        withAnimation(Theme.Motion.standard) { items.append(pending) }
        Task {
            let document = await DocumentReader.read(data, name: name, kind: kind) { done, total in self.change(id) { $0.progress = (done, total) } }
            change(id) { if document.isEmpty { $0.failed = true } else { $0.document = document } }
        }
    }

    /// Longer than this, a transcript goes as a file rather than as words.
    private static let longest = 4_000

    /// A voice note's words, with what was already written; a very long one, like a class, goes as a
    /// transcript to be read in parts.
    func words(of transcript: AITranscription.Transcript, after draft: String) -> String {
        let base = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard transcript.text.count > Self.longest else { return base.isEmpty ? transcript.text : base + "\n\n" + transcript.text }
        let name = String(localized: "Voice note · \(Date.now.formatted(date: .omitted, time: .shortened))")
        var pending = PendingAttachment(name: name, kind: .audio)
        pending.document = JotDocument.transcript(transcript.text, name: name, seconds: transcript.seconds, id: pending.id)
        items.append(pending)
        return base.isEmpty ? String(localized: "Here is my voice note.") : base
    }

    private func change(_ id: UUID, _ change: (inout PendingAttachment) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
    }
}

/// The files over the words, while they're there.
struct AttachmentShelf: View {
    let tray: AttachmentTray

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Space.s) {
                ForEach(tray.items) { attachment in
                    PendingAttachmentChip(attachment: attachment) { tray.remove(attachment.id) }
                        .transition(AnyTransition.scale(scale: 0.9).combined(with: .opacity).jfMotion())
                }
            }
            .padding(.horizontal, Theme.Space.m)
        }
        .scrollIndicators(.hidden)
        .padding(.top, Theme.Space.m)
        .animation(Theme.Motion.standard, value: tray.items)
    }
}

/// What the + opens, wherever there's a field: on the phone its sheet, and from it the photos, the
/// camera, the files and the pages.
struct AttachmentPickers: ViewModifier {
    let tray: AttachmentTray
    @Binding var isShowingAdd: Bool
    @Binding var isPickingPage: Bool
    @Binding var isPickingPhotos: Bool
    @Binding var isImporting: Bool
    /// The page open behind the thread, offered when it isn't in the message yet.
    var currentPage: String?
    var onCurrentPage: () -> Void = {}
    /// Something was added: the field is what comes next.
    var onAdd: () -> Void = {}
    @State private var photos: [PhotosPickerItem] = []
    @State private var isTakingPhoto = false

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isImporting, allowedContentTypes: [.pdf], allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result else { return }
                for url in urls.prefix(5) { tray.addPDF(at: url) }
                onAdd()
            }
            .photosPicker(isPresented: $isPickingPhotos, selection: $photos, maxSelectionCount: 10, matching: .images)
            .onChange(of: photos) { _, items in
                guard !items.isEmpty else { return }
                photos = []
                tray.addPhotos(items)
                onAdd()
            }
            #if os(iOS)
            .sheet(isPresented: $isShowingAdd) {
                ComposerAddSheet(
                    currentPage: currentPage,
                    onCurrentPage: onCurrentPage,
                    onChoosePage: { isPickingPage = true },
                    onFiles: { isImporting = true },
                    onPhotos: { isPickingPhotos = true },
                    onCamera: { isTakingPhoto = true },
                    onPhoto: add
                )
            }
            .fullScreenCover(isPresented: $isTakingPhoto) {
                CameraPicker { image in if let data = image.jpegData(compressionQuality: 0.85) { add(data) } }.ignoresSafeArea()
            }
            #endif
    }

    private func add(_ data: Data) {
        tray.read(data, name: String(localized: "Photo"), kind: .photo)
        onAdd()
    }
}
