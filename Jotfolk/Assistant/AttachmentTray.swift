import CoreText
import ImageIO
import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import JotfolkCore
import JotfolkDesign

/// What's added in a field before it's sent, the same in Jot's thread and in each agent's: photos, which
/// go as they are, and PDFs and long voice notes, read on the device as they come.
@MainActor
@Observable
final class AttachmentTray {
    var items: [PendingAttachment] = []

    /// The photos one message takes.
    static let mostPhotos = 8
    var roomForPhotos: Int { max(Self.mostPhotos - items.count { $0.kind == .photo }, 0) }
    /// There's something to send, with words or without.
    var hasSomething: Bool { !documents.isEmpty }
    /// Something added is still being read: sending waits for it.
    var isReading: Bool { items.contains { !$0.isReady && !$0.failed } }
    var documents: [JotDocument] { items.compactMap(\.document) }

    func clear() { withAnimation(Theme.Motion.quick) { items = [] } }
    func remove(_ id: UUID) { withAnimation(Theme.Motion.quick) { items.removeAll { $0.id == id } } }

    /// Back in the field, already read.
    func restore(_ documents: [JotDocument]) {
        items += documents.map { document in
            var pending = PendingAttachment(id: document.id, name: document.name, kind: document.kind)
            pending.document = document
            return pending
        }
        for document in documents where document.file != nil {
            Task {
                let small = await ChatFiles.shared.picture(AssistantModel.Attachment(document), side: 240)
                change(document.id) { $0.picture = small }
            }
        }
    }

    /// A PDF, a file of Word, PowerPoint or Excel, or any with words.
    func addFile(at url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return }
        if DocumentReader.isPDF(data) { read(data, name: url.deletingPathExtension().lastPathComponent, kind: .pdf) } else { read(data, name: url.lastPathComponent, kind: .file) }
    }

    func addPhotos(_ items: [PhotosPickerItem]) {
        Task { for item in items { if let data = try? await item.loadTransferable(type: Data.self) { addPhoto(data) } } }
    }

    /// A photo goes as it is, whatever it shows: it doesn't need to have words in it.
    func addPhoto(_ data: Data) {
        guard roomForPhotos > 0 else { return }
        let pending = PendingAttachment(name: String(localized: "Photo"), kind: .photo), id = pending.id
        withAnimation(Theme.Motion.standard) { items.append(pending) }
        Task {
            guard let photo = await ChatFiles.photo(data) else { return change(id) { $0.failed = true } }
            let file = ChatFiles.shared.keep(photo.data, id: id, kind: .photo)
            let document = JotDocument(id: id, name: pending.name, kind: .photo, pages: [""], file: file, aspect: photo.aspect)
            let small = await ChatFiles.shared.picture(AssistantModel.Attachment(document), side: 240)
            change(id) {
                $0.picture = small
                $0.document = document
            }
        }
    }

    /// Adds a file and reads it on the device; sending waits until it's read.
    private func read(_ data: Data, name: String, kind: JotDocument.Kind = .pdf) {
        let pending = PendingAttachment(name: name, kind: kind), id = pending.id
        withAnimation(Theme.Motion.standard) { items.append(pending) }
        Task {
            let file = ChatFiles.shared.keep(data, id: id, kind: kind, name: name)
            let small = await ChatFiles.shared.picture(AssistantModel.Attachment(id: id, name: name, kind: kind, pages: 1), side: 240)
            change(id) { $0.picture = small }
            var document = await DocumentReader.read(data, id: id, name: name, kind: kind) { done, total in self.change(id) { $0.progress = (done, total) } }
            document.file = file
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
    /// What was chosen in the sheet, which opens once the sheet is gone and never while it leaves.
    @State private var next: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isImporting, allowedContentTypes: [.pdf] + OfficeFiles.readable, allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result else { return }
                for url in urls.prefix(5) { tray.addFile(at: url) }
                onAdd()
            }
            .photosPicker(isPresented: $isPickingPhotos, selection: $photos, maxSelectionCount: max(tray.roomForPhotos, 1), matching: .images)
            .onChange(of: photos) { _, items in
                guard !items.isEmpty else { return }
                photos = []
                tray.addPhotos(items)
                onAdd()
            }
            #if os(iOS)
            .sheet(isPresented: $isShowingAdd, onDismiss: { next?(); next = nil }) {
                ComposerAddSheet(
                    currentPage: currentPage,
                    onCurrentPage: onCurrentPage,
                    onChoosePage: { next = { isPickingPage = true } },
                    onFiles: { next = { isImporting = true } },
                    onPhotos: { next = { isPickingPhotos = true } },
                    onCamera: { next = { isTakingPhoto = true } },
                    onPhoto: add
                )
            }
            .fullScreenCover(isPresented: $isTakingPhoto) {
                CameraPicker { image in if let data = image.jpegData(compressionQuality: 0.85) { add(data) } }
            }
            #endif
    }

    private func add(_ data: Data) {
        tray.addPhoto(data)
        onAdd()
    }
}

#if DEBUG
extension AttachmentTray {
    /// Made-up photos and a PDF, for screenshots: `-attached 3`.
    func sample(photos: Int, pdf: Bool) {
        // `-attachFile a,b`: real files, by their paths.
        let arguments = ProcessInfo.processInfo.arguments
        if let at = arguments.firstIndex(of: "-attachFile"), at + 1 < arguments.count { arguments[at + 1].split(separator: ",").forEach { addFile(at: URL(fileURLWithPath: String($0))) } }
        let space = CGColorSpaceCreateDeviceRGB()
        for index in 0..<photos {
            let size = index % 2 == 0 ? CGSize(width: 900, height: 1200) : CGSize(width: 1200, height: 800)
            guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { continue }
            let hue = CGFloat(index) * 0.13
            let colors = [CGColor(red: 0.95 - hue * 0.5, green: 0.55 + hue * 0.3, blue: 0.35 + hue * 0.6, alpha: 1), CGColor(red: 0.25 + hue * 0.4, green: 0.3, blue: 0.6 - hue * 0.3, alpha: 1)] as CFArray
            context.drawLinearGradient(CGGradient(colorsSpace: space, colors: colors, locations: nil)!, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            context.setFillColor(CGColor(red: 1, green: 0.95, blue: 0.8, alpha: 1))
            context.fillEllipse(in: CGRect(x: size.width * 0.55, y: size.height * 0.6, width: 220, height: 220))
            let out = NSMutableData()
            if let image = context.makeImage(), let writer = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) {
                CGImageDestinationAddImage(writer, image, nil)
                CGImageDestinationFinalize(writer)
                addPhoto(out as Data)
            }
        }
        guard pdf else { return }
        let out = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(data: out), let context = CGContext(consumer: consumer, mediaBox: &page, nil) else { return }
        for number in 1...3 {
            context.beginPDFPage(nil)
            let words = NSAttributedString(string: "Tema \(number): La célula\n\nLa célula es la unidad de la vida. La mitosis tiene cuatro fases, y en cada una los cromosomas ocupan un lugar distinto.", attributes: [.font: CTFontCreateWithName("Helvetica" as CFString, 26, nil)])
            CTFrameDraw(CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(words), CFRange(), CGPath(rect: page.insetBy(dx: 60, dy: 70), transform: nil), nil), context)
            context.endPDFPage()
        }
        context.closePDF()
        read(out as Data, name: "Biología, tema 3")
    }
}
#endif
