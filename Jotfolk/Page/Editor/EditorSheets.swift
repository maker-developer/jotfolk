import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// MARK: - Page link picker

/// Choose a page to link (typed `@` or the toolbar), or create a new one with the typed name.
struct PageLinkPicker: View {
    let editor: PageEditor
    let request: PageEditor.LinkRequest

    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }, sort: \Page.updatedAt, order: .reverse)
    private var pages: [Page]
    @State private var query = ""

    private var matches: [Page] {
        let query = query.trimmingCharacters(in: .whitespaces)
        let candidates = pages.filter { $0.kind != .row && $0.uuid != editor.page.uuid }
        guard !query.isEmpty else { return Array(candidates.prefix(20)) }
        return candidates.filter { $0.title.localizedStandardContains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                let trimmed = query.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty {
                    Button {
                        editor.insertNewPageLink(titled: trimmed, for: request)
                        dismiss()
                    } label: {
                        Label {
                            Text("New page “\(trimmed)”")
                        } icon: {
                            GlyphIcon(.plus, size: 18)
                        }
                    }
                    .foregroundStyle(Theme.accent)
                }
                ForEach(matches) { page in
                    Button {
                        editor.insertLink(to: page, for: request)
                        dismiss()
                    } label: {
                        PageRowLabel(page: page, showsPath: true)
                    }
                    .foregroundStyle(Theme.ink)
                }
            }
            .listStyle(.plain)
            .searchable(text: $query, prompt: Text("Link to a page"))
            .navigationTitle("Link to Page")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Glyph.chevronDown.image(size: 22) }
                        .accessibilityLabel(Text("Cancel"))
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Organize blocks

/// All blocks in a reorderable list: drag the handles to move them, swipe to delete.
struct BlockOrganizer: View {
    let editor: PageEditor
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(editor.blocks) { block in
                    HStack(spacing: Theme.Space.m) {
                        GlyphIcon(glyph(for: block), size: 16)
                            .foregroundStyle(Theme.graphite)
                        Text(summary(of: block))
                            .foregroundStyle(block.plainText.isEmpty && block.type.hasText ? Theme.graphite : Theme.ink)
                            .lineLimit(1)
                    }
                    .padding(.leading, CGFloat(block.indent) * 16)
                }
                .onMove { editor.reorder(fromOffsets: $0, toOffset: $1) }
                .onDelete { offsets in
                    let blocks = editor.blocks
                    for index in offsets { editor.delete(blocks[index]) }
                }
            }
            .listStyle(.plain)
            #if os(iOS)
            .environment(\.editMode, .constant(.active))
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationTitle("Organize Blocks")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func glyph(for block: Block) -> Glyph {
        switch block.type {
        case .pageLink: .link
        case .image: .image
        case .canvas: .pencil
        case .table: .table
        case .pdf: .fileText
        case .databaseEmbed: .layoutList
        default: BlockTypeOption.all.first { $0.type == block.type }?.glyph ?? .pilcrow
        }
    }

    private func summary(of block: Block) -> String {
        switch block.type {
        case .divider: String(localized: "Divider")
        case .image: String(localized: "Photo")
        case .canvas: String(localized: "Canvas")
        case .pdf: block.asset?.filename ?? "PDF"
        case .databaseEmbed: String(localized: "Database")
        case .table: block.plainText.isEmpty ? String(localized: "Table") : block.plainText.replacingOccurrences(of: "\n", with: " · ")
        case .pageLink: String(localized: "Link to Page")
        default: block.plainText.isEmpty ? String(localized: "Empty") : block.plainText
        }
    }
}

// MARK: - Pictures

/// Prepares photos for storage and decodes them for display.
enum ImageData {
    /// Longest side of a stored photo, in pixels. Sharp on any screen, light in iCloud.
    static let maxDimension: CGFloat = 2400

    #if os(iOS)
    static func prepared(_ image: UIImage) -> Data? {
        let size = image.size
        let scale = min(1, maxDimension / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: 0.82)
    }

    static func prepared(_ data: Data) -> Data? {
        UIImage(data: data).flatMap(prepared)
    }

    static func decode(_ data: Data?) async -> Image? {
        guard let data else { return nil }
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            UIImage(data: data)?.preparingForDisplay()
        }.value
        return image.map(Image.init(uiImage:))
    }
    #else
    static func prepared(_ data: Data) -> Data? {
        data
    }

    static func decode(_ data: Data?) async -> Image? {
        guard let data, let image = NSImage(data: data) else { return nil }
        return Image(nsImage: image)
    }
    #endif
}

#if os(iOS)
/// The system camera, for taking a photo of the board or a slide.
struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    static var isAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker

        init(_ parent: CameraPicker) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onImage(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
#endif
