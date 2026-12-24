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
        if offersDates, !dates.isEmpty {
            Section {
                ForEach(dates, id: \.date) { item in
                    Button { choose(item.date) } label: {
                        row(.calendar, Text(verbatim: item.title)) {
                            Text(item.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.graphite)
                        }
                    }
                }
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button { isPickingDate = true } label: { row(.calendarDays, Text("Pick a Date…")) { EmptyView() } }
                }
                if isTodo {
                    row(.bellClassic, Text("Remind Me at \(ReminderFormat.label(for: AccountPreferences.current.reminderTime))")) {
                        Toggle(isOn: $remind) { Text("Remind Me") }.labelsHidden().tint(Theme.accent)
                    }
                }
            }
        }
    }

    private func row(_ glyph: Glyph, _ title: Text, @ViewBuilder end: () -> some View) -> some View {
        HStack(spacing: Theme.Space.m) {
            GlyphIcon(glyph, size: 20).foregroundStyle(Theme.ink2).frame(width: 30)
            title.font(.jfBody).foregroundStyle(Theme.ink).lineLimit(1)
            Spacer(minLength: Theme.Space.s)
            end()
        }
        .contentShape(.rect)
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
                Group {
                    dateSection
                    let trimmed = query.trimmingCharacters(in: .whitespaces)
                    Section {
                        ForEach(matches) { page in
                            Button {
                                editor.insertLink(to: page, for: request)
                                dismiss()
                            } label: {
                                PageRowLabel(page: page, showsPath: true)
                            }
                            .foregroundStyle(Theme.ink)
                        }
                        if !trimmed.isEmpty {
                            Button {
                                editor.insertNewPageLink(titled: trimmed, for: request)
                                dismiss()
                            } label: {
                                row(.plus, Text("New page “\(trimmed)”")) { EmptyView() }
                            }
                        }
                    } header: {
                        if offersDates, !matches.isEmpty { ProjectsSectionLabel("Pages") }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.page)
            .sheet(isPresented: $isPickingDate) { DayPicker(title: Text("Pick a Date…"), day: nil) { choose($0.date()) } }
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
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
                .onMove { editor.reorder(fromOffsets: $0, toOffset: $1) }
                .onDelete { offsets in
                    let blocks = editor.blocks
                    for index in offsets { editor.delete(blocks[index]) }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.page)
            #if os(iOS)
            .environment(\.editMode, .constant(.active))
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationTitle("Organize Blocks")
            .sheetClose()
        }
        .presentationDetents([.medium, .large])
    }

    private func glyph(for block: Block) -> Glyph {
        switch block.type {
        case .pageLink: .link
        case .image: .image
        case .canvas: .pencil
        case .table: .table
        case .sheet: .spreadsheet
        case .paper: .paperSheet
        case .deck, .slide: .slides
        case .meeting: .waveform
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
        case .paper: String(localized: "Paper")
        case .deck: String(localized: "Presentation")
        case .meeting: String(localized: "Meeting")
        case .slide: block.slide.name.isEmpty ? String(localized: "Slide") : block.slide.name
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
