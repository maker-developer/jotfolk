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
    @State private var isPickingDate = false
    @State private var pickedDate = Date.now
    @State private var remind = false

    /// A typed `@` can also mention a date (dates go on a block, so not from the toolbar).
    private var offersDates: Bool { request.atLocation != nil && request.blockID != nil }

    private var isTodo: Bool {
        request.blockID.flatMap { id in editor.blocks.first { $0.uuid == id } }?.type == .todo
    }

    /// Quick dates: today, tomorrow and next Monday, or what the search reads as a date.
    private var quickDates: [(title: String, date: Date)] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        if let typed = Self.detectDate(in: query) {
            return [(PageEditor.mention(for: typed), typed)]
        }
        guard query.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        var dates: [(String, Date)] = [(String(localized: "Today"), today)]
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) {
            dates.append((String(localized: "Tomorrow"), tomorrow))
        }
        if let monday = calendar.nextDate(after: today, matching: DateComponents(weekday: 2), matchingPolicy: .nextTime) {
            dates.append((String(localized: "Next Monday"), monday))
        }
        return dates
    }

    private static func detectDate(in text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.count > 2,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
              let match = detector.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
              let date = match.date else { return nil }
        return Calendar.current.startOfDay(for: date)
    }

    private func choose(_ date: Date) {
        editor.insertDate(date, remind: remind && isTodo, for: request)
        dismiss()
    }

    @ViewBuilder
    private var dateSection: some View {
        let dates = quickDates
        if offersDates, !dates.isEmpty || query.trimmingCharacters(in: .whitespaces).isEmpty {
            Section {
                ForEach(dates, id: \.date) { item in
                    Button { choose(item.date) } label: {
                        HStack {
                            Label { Text(item.title) } icon: { GlyphIcon(.calendar, size: Theme.Icon.m) }
                            Spacer()
                            Text(item.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.graphite)
                        }
                    }
                    .foregroundStyle(Theme.ink)
                }
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    DisclosureGroup(isExpanded: $isPickingDate) {
                        DatePicker("Date", selection: $pickedDate, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .labelsHidden()
                        Button("Use This Date") { choose(Calendar.current.startOfDay(for: pickedDate)) }
                            .foregroundStyle(Theme.accent)
                    } label: {
                        Label { Text("Pick a Date…") } icon: { GlyphIcon(.calendarDays, size: Theme.Icon.m) }
                            .foregroundStyle(Theme.ink)
                    }
                }
                if isTodo {
                    Toggle(isOn: $remind) {
                        Label { Text("Remind Me at \(ReminderFormat.label(for: AccountPreferences.current.reminderTime))") } icon: { GlyphIcon(.bellClassic, size: Theme.Icon.m) }
                    }
                    .tint(Theme.accent)
                }
            } header: {
                Text("Date")
            } footer: {
                Text(isTodo ? "The date becomes this to-do's due day." : "Type a date like “Friday” or “20 Dec” to find it.")
            }
        }
    }

    private var matches: [Page] {
        let query = query.trimmingCharacters(in: .whitespaces)
        let candidates = pages.filter { $0.kind != .row && $0.uuid != editor.page.uuid }
        guard !query.isEmpty else { return Array(candidates.prefix(20)) }
        return candidates.filter { $0.title.localizedStandardContains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                dateSection
                let trimmed = query.trimmingCharacters(in: .whitespaces)
                Section {
                if !trimmed.isEmpty {
                    Button {
                        editor.insertNewPageLink(titled: trimmed, for: request)
                        dismiss()
                    } label: {
                        Label {
                            Text("New page “\(trimmed)”")
                        } icon: {
                            GlyphIcon(.plus, size: Theme.Icon.m)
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
                } header: {
                    if offersDates { Text("Pages") }
                }
            }
            .listStyle(.plain)
            .searchable(text: $query, prompt: offersDates ? Text("Search pages or dates") : Text("Link to a page"))
            .navigationTitle(offersDates ? "Mention" : "Link to Page")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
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
        case .sheet: .spreadsheet
        case .pdf: .fileText
        case .databaseEmbed: .layoutList
        case .equation: .sparkle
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
        case .sheet: String(localized: "Spreadsheet")
        case .pageLink: String(localized: "Link to Page")
        case .equation: block.plainText.isEmpty ? String(localized: "Formula") : block.plainText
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
        UIImage(data: data).flatMap { prepared($0) }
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
