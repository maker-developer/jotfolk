#if os(iOS)
import JotfolkCore
import JotfolkData
import JotfolkDesign
import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// What a page's menu asks of the presentation it shows.
enum DeckRequest: Equatable { case present, setup, importFile }

/// A presentation like PowerPoint's, whole.
struct DeckScreen: View {
    let page: Page
    let deck: Block
    let editor: PageEditor
    var canEdit = true
    @Binding var request: DeckRequest?
    @State private var model: DeckModel?

    var body: some View {
        ZStack {
            Theme.page.ignoresSafeArea()
            if let model {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-deckWide") {
                    DeckWorkspace(model: model, request: $request).environment(\.horizontalSizeClass, .regular).environment(\.verticalSizeClass, .regular)
                } else { DeckWorkspace(model: model, request: $request) }
                #else
                DeckWorkspace(model: model, request: $request)
                #endif
            }
        }
        .onAppear { if model == nil { model = DeckModel(page: page, editor: editor, canEdit: mayEdit) } }
        // Another device, Jot or a version restored: any of its blocks.
        .onChange(of: stamp) { model?.refresh() }
        .onDisappear { model?.close() }
    }

    private var mayEdit: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-deckReadOnly") { return false }
        #endif
        return canEdit
    }

    /// Changes when anything of the presentation is written, here or elsewhere.
    private var stamp: Int {
        var hasher = Hasher()
        for block in page.blocks ?? [] { hasher.combine(block.uuid); hasher.combine(block.updatedAt); hasher.combine(block.sortKey) }
        return hasher.finalize()
    }
}

/// What's open under the slide, or beside it when it lies down.
enum DeckPanel: Hashable {
    case newSlide, layout, add, background, transition, notes
    case color, text, frame, arrange, entrance
}

struct DeckCanvasView: UIViewRepresentable {
    let model: DeckModel
    let onAsk: (SlideItem) -> Void

    func makeUIView(context: Context) -> DeckCanvas {
        let view = DeckCanvas(model: model)
        view.onAsk = onAsk
        model.canvas = view
        return view
    }

    func updateUIView(_ view: DeckCanvas, context: Context) { view.onAsk = onAsk }
}

struct DeckWorkspace: View {
    @Bindable var model: DeckModel
    @Binding var request: DeckRequest?

    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var panel: DeckPanel?
    @State private var photos: [PhotosPickerItem] = []
    @State private var picksPhotos = false
    @State private var takesPhoto = false
    @State private var picksFile = false
    /// The photo a new one takes the place of.
    @State private var replaced: UUID?
    @State private var showsSetup = false
    @State private var editsTable: Edited?
    @State private var editsChart: Edited?
    @State private var show: DeckShow?
    @State private var isImporting = false
    @State private var coming: (deck: Presentation, name: String)?
    @State private var asksToReplace = false
    @State private var importFailed = false
    @AppStorage("deck.notes") private var keepsNotes = true

    struct Edited: Identifiable { let id: UUID }

    private var isUpright: Bool { width == .compact && height != .compact }
    private var isWriting: Bool { model.writing != nil }

    var body: some View {
        Group { if isUpright { upright } else { wide } }
            .animation(reduceMotion ? nil : Theme.Motion.standard, value: panel)
            .animation(reduceMotion ? nil : Theme.Motion.quick, value: isWriting)
            .animation(reduceMotion ? nil : Theme.Motion.quick, value: model.isDrawing)
            // Lying down, the keyboard leaves room for the words and nothing else.
            .toolbarVisibility(isWriting && height == .compact ? .hidden : .automatic, for: .navigationBar)
            .toolbar { if !isWriting { ToolbarItem(placement: .primaryAction) { present } } }
            .onChange(of: model.selection) { selectionChanged() }
            .onChange(of: model.current) { if panel == .newSlide || panel == .layout { panel = nil } }
            .onChange(of: isWriting) { if isWriting, panel != .notes { panel = nil } }
            .onChange(of: scenePhase) { if scenePhase != .active { model.settle() } }
            .onChange(of: request, initial: true) { _, new in take(new) }
            .onChange(of: model.editor.agentScroll) { _, block in if let block { model.show(block: block) } }
            .photosPicker(isPresented: $picksPhotos, selection: $photos, maxSelectionCount: replaced == nil ? 6 : 1, matching: .images)
            .onChange(of: photos) { bringPhotos() }
            .fullScreenCover(isPresented: $takesPhoto) { CameraPicker { model.addPicture($0, replacing: replaced); replaced = nil }.ignoresSafeArea() }
            .sheet(isPresented: $showsSetup) { DeckSetupSheet(model: model) }
            .sheet(item: $editsTable, onDismiss: { model.settle() }) { SlideTableSheet(model: model, id: $0.id) }
            .sheet(item: $editsChart, onDismiss: { model.settle() }) { SlideChartSheet(model: model, id: $0.id) }
            .fullScreenCover(item: $show, onDismiss: { leaveShow() }) { DeckShowView(show: $0) }
            .background {
                // One importer for photos and another for files: two on the same view, and only one opens.
                Color.clear.fileImporter(isPresented: $picksFile, allowedContentTypes: [.image], allowsMultipleSelection: replaced == nil) { result in
                    for url in (try? result.get()) ?? [] { if let image = Self.read(url).flatMap({ UIImage(data: $0) }) { model.addPicture(image, replacing: replaced) } }
                    replaced = nil
                }
            }
            .fileImporter(isPresented: $isImporting, allowedContentTypes: DeckFileTypes.all) { result in if case .success(let url) = result { open(url) } }
            .alert("Replace this presentation?", isPresented: $asksToReplace) {
                Button("Cancel", role: .cancel) { coming = nil }
                Button("Replace", role: .destructive) { bringFile() }
            } message: { Text("Its slides give way to those of the file. You can undo it.") }
            .alert("That file couldn't be read", isPresented: $importFailed) { Button("OK", role: .cancel) {} } message: { Text("Jotfolk opens PowerPoint presentations (.pptx).") }
            #if DEBUG
            .onAppear { DeckStates.open(model, panel: $panel, setup: $showsSetup, chart: { editsChart = Edited(id: $0) }, table: { editsTable = Edited(id: $0) }, show: $show) }
            #endif
    }

    // MARK: - Standing up: the slide on top, the rest under it

    private var upright: some View {
        GeometryReader { room in
            VStack(spacing: 0) {
                canvas.frame(height: min(room.size.height * 0.62, (room.size.width - 24) * model.setup.shape.height / model.setup.shape.width + 24))
                if model.isDrawing {
                    Spacer(minLength: 0)
                    DeckInkRow(model: model)
                } else if isWriting {
                    Spacer(minLength: 0)
                    DeckKeys(model: model)
                } else {
                    strip(isAcross: true).frame(height: 92)
                    Theme.line.frame(height: 0.5)
                    under.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).clipped()
                    if model.canEdit {
                        Theme.line.frame(height: 0.5)
                        DeckTools(model: model, panel: $panel, onSetup: { showsSetup = true }, onEdit: ask, onReplace: { replaced = $0; picksPhotos = true })
                    }
                }
            }
        }
    }

    /// Under the slides, what's being chosen; else, what to say.
    @ViewBuilder
    private var under: some View {
        if let panel, panel != .notes { panelView(panel) } else if model.canEdit, model.isEmpty { ScrollView { starters }.scrollBounceBehavior(.basedOnSize) } else { DeckNotes(model: model) }
    }

    // MARK: - Lying down, and with room: the slides at the side

    private var wide: some View {
        HStack(spacing: 0) {
            if !(isWriting && height == .compact) {
                strip(isAcross: false).frame(width: height == .compact ? 132 : 196)
                Theme.line.frame(width: 0.5)
            }
            VStack(spacing: 0) {
                canvas.overlay(alignment: .bottom) {
                    if model.canEdit, model.isEmpty, !isWriting, panel == nil, height != .compact { starters.padding(.bottom, Theme.Space.m) }
                }
                if model.isDrawing { DeckInkRow(model: model) } else if isWriting { DeckKeys(model: model) } else {
                    if height != .compact, keepsNotes || !model.canEdit {
                        Theme.line.frame(height: 0.5)
                        DeckNotes(model: model).frame(height: 120)
                    }
                    if model.canEdit {
                        Theme.line.frame(height: 0.5)
                        DeckTools(model: model, panel: $panel, notesShown: height == .compact ? nil : $keepsNotes, opensNotes: height == .compact, onSetup: { showsSetup = true }, onEdit: ask, onReplace: { replaced = $0; picksPhotos = true })
                    }
                }
            }
            if let panel, !isWriting, !model.isDrawing {
                Theme.line.frame(width: 0.5)
                panelView(panel).frame(width: height == .compact ? 270 : 320).transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
    }

    // MARK: - Pieces

    private var canvas: some View {
        DeckCanvasView(model: model, onAsk: ask)
            .background { Color.clear.padding(20).agentPlace(model.block(model.current).map { .block($0, in: model.page.uuid) }) }
            .accessibilityLabel(Text("Slide \(model.index + 1)"))
    }

    private func strip(isAcross: Bool) -> some View {
        HStack(spacing: 0) {
            if isAcross {
                DeckStrip(model: model, isAcross: true)
                if model.canEdit { plus.padding(.trailing, Theme.Space.s) }
            } else {
                VStack(spacing: 0) {
                    DeckStrip(model: model, isAcross: false)
                    if model.canEdit { plus }
                }
            }
        }
    }

    private var plus: some View {
        Button { panel = panel == .newSlide ? nil : .newSlide } label: {
            GlyphIcon(.plus, size: 22, weight: GlyphStroke.control)
                .rotationEffect(.degrees(panel == .newSlide ? 45 : 0))
                .foregroundStyle(panel == .newSlide ? Theme.accent : Theme.ink2)
                .frame(width: 44, height: 48)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("New Slide"))
        .agentButton("New Slide") { panel = .newSlide }
    }

    private var present: some View {
        Menu {
            Button { start(at: 0) } label: { Label("From the Beginning", glyph: .play) }
            Button { start(at: model.index) } label: { Label("From This Slide", glyph: .slides) }
        } label: { Label("Present", systemImage: "play") } primaryAction: { start(at: model.index) }
            .tint(Theme.ink)
            .agentButton("Present") { start(at: 0) }
    }

    private var starters: some View {
        DeckStartersCard { starter in
            model.bring(Presentation(setup: starter.setup, pages: starter.slides().map { Presentation.Page($0) }))
            if model.page.title.isEmpty, let title = model.slide(model.state.order[0])[.title]?.text { PageRepository(context: modelContext).rename(model.page, to: title) }
            Sounds.play(.create)
        } onImport: { isImporting = true }
    }

    private func panelView(_ panel: DeckPanel) -> some View {
        DeckPanelView(model: model, panel: panel, onClose: { self.panel = nil }, onPhoto: { replaced = nil; picksPhotos = true }, onCamera: { replaced = nil; if CameraPicker.isAvailable { takesPhoto = true } else { picksPhotos = true } },
                      onFile: { replaced = nil; picksFile = true }, onEdit: ask)
            .id(panel)
            .transition(.opacity)
    }

    // MARK: - What it does

    /// Panels about something picked close when nothing is, and the other way round.
    private func selectionChanged() {
        guard let now = panel else { return }
        let isOfItems = [.color, .text, .frame, .arrange, .entrance].contains(now)
        if isOfItems == model.selection.isEmpty { panel = nil }
        if now == .text, let item = model.single, item.kind != .text, item.kind != .shape { panel = nil }
    }

    /// A place that waits for something, or a table or a chart to change.
    private func ask(_ item: SlideItem) {
        guard model.canEdit else { return }
        switch item.kind {
        case .picture: replaced = item.id; picksPhotos = true
        case .table:
            if item.isEmpty, item.table == nil { model.addTable() }
            editsTable = Edited(id: item.id)
        case .chart:
            if item.isEmpty { model.addChart() }
            editsChart = Edited(id: item.id)
        default: model.write(in: item.id)
        }
    }

    private func take(_ new: DeckRequest?) {
        switch new {
        case .present: start(at: 0)
        case .setup: model.stopWriting(); showsSetup = true
        case .importFile: model.stopWriting(); isImporting = true
        case nil: return
        }
        request = nil
    }

    private func start(at index: Int) {
        model.stopWriting()
        model.settle()
        model.isDrawing = false
        show = DeckShow(shots: model.state.order.map { model.shot($0) }, ids: model.state.order, start: index)
    }

    /// Back to the slide it ended on, with what was drawn on the way.
    private func leaveShow() { if let last = DeckShow.left { model.show(last); DeckShow.left = nil } }

    private func bringPhotos() {
        guard !photos.isEmpty else { return }
        let picked = photos, target = replaced
        photos = []
        replaced = nil
        Task {
            for item in picked { if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { model.addPicture(image, replacing: target) } }
        }
    }

    // MARK: - Files

    static func read(_ url: URL) -> Data? {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        return try? Data(contentsOf: url)
    }

    private func open(_ url: URL) {
        guard let data = Self.read(url), let deck = try? Presentation(pptx: data, inflate: ZipExportFiles.inflate), !deck.pages.isEmpty else { importFailed = true; return }
        coming = (deck, url.deletingPathExtension().lastPathComponent)
        if model.isEmpty { bringFile() } else { asksToReplace = true }
    }

    private func bringFile() {
        guard let coming else { return }
        self.coming = nil
        model.bring(coming.deck)
        if model.page.title.isEmpty { PageRepository(context: modelContext).rename(model.page, to: coming.name) }
        Sounds.play(.create)
    }
}

enum DeckFileTypes {
    static let all = [UTType("org.openxmlformats.presentationml.presentation"), UTType(filenameExtension: "pptx")].compactMap { $0 }
}

// MARK: - Notes

/// What to say while the slide is up: only whoever presents sees it.
struct DeckNotes: View {
    let model: DeckModel
    @FocusState private var isFocused: Bool

    var body: some View {
        let words = Binding(get: { model.slide.notes }, set: { model.writeNotes($0) })
        ScrollView {
            Group {
                if model.canEdit {
                    TextField(text: words, axis: .vertical) { Text("Notes for you") }.focused($isFocused).textFieldStyle(.plain)
                } else if !model.slide.notes.isEmpty {
                    Text(verbatim: model.slide.notes).textSelection(.enabled)
                }
            }
            .font(.jfBody)
            .foregroundStyle(Theme.ink2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.m)
        }
        .contentShape(.rect)
        .onTapGesture { if model.canEdit { isFocused = true } }
        .scrollDismissesKeyboard(.interactively)
        .toolbar { if isFocused { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { isFocused = false } } } }
        .onChange(of: isFocused) { if !isFocused { model.settle() } }
        .id(model.current)
    }
}

// MARK: - Over the keyboard

/// What the words being written can be, over the keyboard.
struct DeckKeys: View {
    let model: DeckModel
    @State private var showsColors = false

    private var field: SlideField? { model.canvas?.field }

    var body: some View {
        let pen = model.pen, align = model.writing.flatMap { model.slide[$0] }.map { model.setup.style(of: $0, in: model.slide.layout).align } ?? .left
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    if showsColors {
                        key(.chevronLeft, "Back") { showsColors = false }
                        color(nil, isOn: pen.marks.color == nil)
                        ForEach(OptionColor.allCases, id: \.self) { color($0, isOn: pen.marks.color == $0) }
                    } else {
                        key(.bold, "Bold", isOn: pen.marks.contains(.bold)) { field?.toggle(.bold) }
                        key(.italic, "Italic", isOn: pen.marks.contains(.italic)) { field?.toggle(.italic) }
                        symbol("underline", "Underline", isOn: pen.marks.contains(.underline)) { field?.toggle(.underline) }
                        Button { showsColors = true } label: {
                            InkBlob(variant: 2).fill(ink(pen.marks.color)).frame(width: 22, height: 21).frame(width: 40, height: 44).contentShape(.rect)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(Text("Color"))
                        divider
                        key(.minus, "Smaller") { field?.resize(by: -2) }
                        Text(verbatim: "\(Int(pen.size.rounded()))").font(.system(size: Theme.Size.label, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(Theme.ink).frame(minWidth: 26)
                        key(.plus, "Bigger") { field?.resize(by: 2) }
                        divider
                        key(.list, "Bullets", isOn: pen.marker == .bullet) { field?.mark(pen.marker == .bullet ? .none : .bullet) }
                        key(.listOrdered, "Numbers", isOn: pen.marker == .number) { field?.mark(pen.marker == .number ? .none : .number) }
                        key(.outdent, "Less Indent", isEnabled: pen.level > 0) { field?.indent(-1) }
                        key(.indent, "More Indent", isEnabled: pen.level < 4) { field?.indent(1) }
                        divider
                        ForEach([PaperAlign.left, .center, .right], id: \.self) { one in
                            key(one == .left ? .alignLeft : one == .center ? .alignCenter : .alignRight, one == .left ? "Left" : one == .center ? "Center" : "Right", isOn: align == one) {
                                if let id = model.writing { model.live { $0[id]?.align = one } }
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.Space.s)
            }
            .scrollIndicators(.hidden)
            Button { model.stopWriting() } label: {
                GlyphIcon(.check, size: 19, weight: 2).foregroundStyle(Theme.onAccent).frame(width: 44, height: 34).background(Theme.accent, in: .capsule).padding(.horizontal, Theme.Space.s).contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text("Done"))
        }
        .frame(height: 50)
        .background(Theme.page)
        .overlay(alignment: .top) { Theme.line.frame(height: 0.5) }
        .animation(Theme.Motion.quick, value: showsColors)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func ink(_ color: OptionColor?) -> Color {
        guard let color else { return Theme.ink }
        return Color(uiColor: UIColor(slide: SlideInk.words(color, onDark: false)))
    }

    private var divider: some View { Theme.line.frame(width: 1, height: 20).padding(.horizontal, 4) }

    private func color(_ color: OptionColor?, isOn: Bool) -> some View {
        Button { field?.color(color); showsColors = false } label: {
            Circle().fill(ink(color)).frame(width: 26, height: 26).padding(4).overlay { if isOn { Circle().strokeBorder(Theme.accent, lineWidth: 2) } }.frame(width: 40, height: 44).contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(color.map { Text($0.name) } ?? Text("No Color"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func key(_ glyph: Glyph, _ name: LocalizedStringKey, isOn: Bool = false, isEnabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) { DeckToolFace(isOn: isOn) { GlyphIcon(glyph, size: 20, weight: GlyphStroke.control) } }
            .buttonStyle(.pressable)
            .disabled(!isEnabled)
            .opacity(isEnabled ? 1 : 0.3)
            .accessibilityLabel(Text(name))
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func symbol(_ symbol: String, _ name: LocalizedStringKey, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { DeckToolFace(isOn: isOn) { Image(systemName: symbol).font(.system(size: Theme.Size.title, weight: .medium)) } }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text(name))
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// How a tool looks in the rows, on or off.
struct DeckToolFace<Mark: View>: View {
    var isOn = false
    @ViewBuilder let mark: Mark

    var body: some View {
        mark
            .foregroundStyle(isOn ? Theme.accent : Theme.ink2)
            .frame(width: 42, height: 40)
            .background(isOn ? Theme.accentWash : .clear, in: .rect(cornerRadius: Theme.Radius.control))
            .frame(height: 44)
            .contentShape(.rect)
    }
}
#endif
