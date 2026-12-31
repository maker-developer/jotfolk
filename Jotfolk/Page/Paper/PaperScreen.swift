#if os(iOS)
import JotfolkCore
import JotfolkData
import JotfolkDesign
import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// What a page's menu asks of the document it shows.
enum PaperRequest: Equatable { case find, setup, importFile, print }

/// A document like Word's, whole: written across the screen or on its sheets.
struct PaperScreen: View {
    let page: Page
    let paper: Block
    let editor: PageEditor
    var canEdit = true
    @Binding var request: PaperRequest?

    @Environment(AppModel.self) private var appModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// How this device shows documents, once the person says.
    @AppStorage("paper.sight") private var kept = ""
    @State private var model: PaperModel?

    var body: some View {
        ZStack {
            Theme.page.ignoresSafeArea()
            if let model { PaperWorkspace(model: model, request: $request) { kept = $0.rawValue } }
        }
        .onAppear {
            guard model == nil else { return }
            var sight = PaperSight(rawValue: kept) ?? (sizeClass == .regular ? .sheets : .write)
            #if DEBUG
            if let state = PaperDemo.state { sight = PaperDemo.sight(state) ?? sight }
            #endif
            let new = PaperModel(page: page, paper: paper, editor: editor, canEdit: canEdit, sight: sight, stage: appModel.stage)
            model = new
        }
        .onDisappear { model?.save() }
    }
}

private struct PaperSurface: UIViewRepresentable {
    let model: PaperModel
    let insets: EdgeInsets

    final class Coordinator { var insets = UIEdgeInsets.zero }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PaperTextView {
        let view = PaperTextView(model: model)
        model.view = view
        return view
    }

    func updateUIView(_ view: PaperTextView, context: Context) {
        let new = UIEdgeInsets(top: insets.top, left: 0, bottom: insets.bottom, right: 0), old = context.coordinator.insets
        guard old != new else { return }
        let wasAtTop = view.contentOffset.y <= -old.top + 1
        context.coordinator.insets = new
        view.contentInset = new
        view.verticalScrollIndicatorInsets = new
        if wasAtTop, !view.isFirstResponder { view.contentOffset.y = -new.top } else if new.bottom > old.bottom, model.isWriting { view.keepCaretInSight() }
    }
}

private struct PaperWorkspace: View {
    @Bindable var model: PaperModel
    @Binding var request: PaperRequest?
    let keep: (PaperSight) -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isSettingUp = false
    @State private var isImporting = false
    @State private var failed = false
    /// A file that was read, waiting for a yes to go over what's written.
    @State private var coming: Coming?
    @State private var showsOutline = false
    @State private var opened: Block?
    @State private var photo: PhotosPickerItem?
    @State private var panel: PaperPanel?
    @State private var hasKeyboard = false

    private struct Coming { var document: PaperDocument, title: String }
    private var isWide: Bool { sizeClass == .regular }

    var body: some View {
        GeometryReader { proxy in
            PaperSurface(model: model, insets: proxy.safeAreaInsets)
                .ignoresSafeArea(edges: .vertical)
        }
        .background { desk.ignoresSafeArea() }
        // The words go out softly under the bar.
        .overlay(alignment: .top) {
            if !hasBar {
                LinearGradient(colors: [desk, desk.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 14)
                    .background(alignment: .bottom) { desk.ignoresSafeArea().padding(.bottom, 14) }
                    .allowsHitTesting(false)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { top }
        .safeAreaInset(edge: .bottom, spacing: 0) { foot }
        .overlay(alignment: .bottom) {
            if model.isEmpty, model.canEdit, !model.isWriting, !model.isFinding {
                PaperStartersCard(onPick: start) { isImporting = true }
                    .padding(.bottom, 56)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : Theme.Motion.quick, value: model.isWriting)
        .animation(reduceMotion ? nil : Theme.Motion.quick, value: model.isFinding)
        .animation(reduceMotion ? nil : Theme.Motion.quick, value: panel)
        .animation(reduceMotion ? nil : Theme.Motion.standard, value: model.isEmpty)
        .jfFeedback(.jfSelect, trigger: model.sight)
        .modifier(Keyboard(isUp: $hasKeyboard))
        .onChange(of: request, initial: true) { _, new in
            guard let new else { return }
            take(new)
            request = nil
        }
        // The page's own Find is this one's here.
        .onChange(of: model.editor.isFinding) { if model.editor.isFinding { model.editor.endFinding(); take(.find) } }
        .onChange(of: model.editor.agentScroll) { _, id in if let id, let index = model.line(ofBlock: id) { model.view?.go(to: model.lines[index].id) } }
        .onChange(of: model.isWriting) { if !model.isWriting { panel = nil } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in model.save() }
        .onAppear {
            model.onOpen = open
            #if DEBUG
            openForScreenshots()
            #endif
        }
        .modifier(Sheets(model: model, isSettingUp: $isSettingUp, photo: $photo, opened: $opened))
        .fileImporter(isPresented: $isImporting, allowedContentTypes: PaperFiles.types) { result in
            guard case .success(let url) = result else { return }
            read(url)
        }
        .alert("That file couldn't be read", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Jotfolk opens Word files (.docx) and text as RTF, HTML, Markdown or plain text.")
        }
        .alert("Replace what's written?", isPresented: Binding(get: { coming != nil }, set: { if !$0 { coming = nil } })) {
            Button("Cancel", role: .cancel) { coming = nil }
            Button("Replace", role: .destructive) { if let coming { bring(coming) }; coming = nil }
        } message: {
            Text("The file takes the place of this document. You can undo it.")
        }
    }

    /// What the sheets lie on, or the page itself.
    private var desk: Color { model.sight == .sheets ? .dynamic(light: 0xEDEDEF, dark: 0x121212) : Theme.page }
    private var hasBar: Bool { model.isFinding || (isWide && model.canEdit) }

    // MARK: - Above and below

    @ViewBuilder
    private var top: some View {
        if model.isFinding {
            PaperFindBar(model: model)
        } else if isWide, model.canEdit {
            PaperTools(model: model, panel: $panel, isOnTop: true, ground: desk, onLook: { isSettingUp = true })
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private var foot: some View {
        if model.isFinding, hasKeyboard {
            Color.clear.frame(height: 0)
        } else if !isWide, model.canEdit, model.isWriting || model.picked != nil {
            PaperTools(model: model, panel: $panel, isOnTop: false, ground: desk, onLook: { model.view?.resignFirstResponder(); isSettingUp = true })
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if !hasKeyboard {
            pills
        }
    }

    /// At rest: the way it's seen, and its outline.
    private var pills: some View {
        HStack(spacing: Theme.Space.s) {
            if model.isScrolling, model.sight == .sheets, model.pages > 1 {
                Text("\(model.pageShown + 1) of \(model.pages)")
                    .font(.system(size: Theme.Size.label, weight: .medium)).monospacedDigit()
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .glassEffect(.regular, in: .capsule)
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                pill(model.sight == .write ? .paperSheet : .type, model.sight == .write ? "See as Sheets" : "See as Text") {
                    model.sight = model.sight == .write ? .sheets : .write
                    keep(model.sight)
                }
                pill(.list, "Outline") { showsOutline = true }
                    .popover(isPresented: $showsOutline) {
                        PaperOutline(model: model) { id in
                            showsOutline = false
                            model.view?.go(to: id)
                        }
                        .presentationCompactAdaptation(.sheet)
                    }
            }
            .padding(.horizontal, 3)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .animation(reduceMotion ? nil : Theme.Motion.quick, value: model.isScrolling)
        .padding(.horizontal, Theme.Space.l)
        .padding(.bottom, Theme.Space.s)
    }

    private func pill(_ glyph: Glyph, _ name: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            GlyphIcon(glyph, size: 21, weight: GlyphStroke.control)
                .foregroundStyle(.primary)
                .frame(width: 46, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(name))
    }

    // MARK: - Doing what's asked

    private func take(_ request: PaperRequest) {
        switch request {
        case .find:
            model.view?.resignFirstResponder()
            model.endCell()
            model.isFinding = true
        case .setup:
            model.view?.resignFirstResponder()
            isSettingUp = true
        case .importFile: isImporting = true
        case .print: PaperFiles.print(model)
        }
    }

    private func start(_ starter: PaperStarter) {
        withAnimation(reduceMotion ? nil : Theme.Motion.standard) { model.bring(starter.document(like: model.setup)) }
        name(starter.title)
        Sounds.play(.create)
    }

    private func name(_ title: String) {
        if model.page.title.isEmpty { PageRepository(context: context).rename(model.page, to: title) }
    }

    private func read(_ url: URL) {
        guard let document = PaperFiles.read(url, paper: model.setup, pictures: model.pictures) else { failed = true; return }
        let new = Coming(document: document, title: url.deletingPathExtension().lastPathComponent)
        if model.isEmpty { bring(new) } else { coming = new }
    }

    private func bring(_ new: Coming) {
        model.bring(new.document)
        name(new.title)
        Sounds.play(.create)
    }

    /// What a line stands for: another page goes on in the app, the rest opens over the document.
    private func open(_ block: Block) {
        switch block.type {
        case .pageLink, .databaseEmbed:
            if let id = block.linkedPageID, let page = PageRepository(context: context).page(with: id), !page.isTrashed { appModel.open(page) }
        case .bookmark: if let link = block.bookmark?.url, let url = URL(string: link) { openURL(url) }
        case .canvas, .sheet, .pdf: opened = block
        case .file, .audio:
            guard let asset = block.asset, !asset.data.isEmpty else { return }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(asset.filename.isEmpty ? "file" : asset.filename.replacingOccurrences(of: "/", with: "-"))
            if (try? asset.data.write(to: url)) != nil { PaperFiles.share(url) }
        default: break
        }
    }

    #if DEBUG
    private func openForScreenshots() {
        guard let state = PaperDemo.state else { return }
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            switch state {
            case "setup": isSettingUp = true
            case "outline": showsOutline = true
            case "panel": model.view?.becomeFirstResponder(); try? await Task.sleep(for: .seconds(0.8)); panel = .styles
            case "colors": model.view?.becomeFirstResponder(); try? await Task.sleep(for: .seconds(0.8)); panel = .colors
            case "faces": model.view?.becomeFirstResponder(); try? await Task.sleep(for: .seconds(0.8)); panel = .faces
            case "print": take(.print)
            default: if let starter = PaperStarter.allCases.first(where: { "\($0)" == state }) { start(starter) } else { await PaperDemo.run(state, model) }
            }
        }
    }
    #endif

    // MARK: - Its pieces

    /// Whether the keyboard is on screen, and not only its thin bar.
    private struct Keyboard: ViewModifier {
        @Binding var isUp: Bool

        func body(content: Content) -> some View {
            content
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                    guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
                    isUp = frame.height > 140 && frame.minY < ((note.object as? UIScreen)?.bounds.height ?? .infinity) - 100
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isUp = false }
        }
    }

    /// What opens over the document.
    private struct Sheets: ViewModifier {
        @Bindable var model: PaperModel
        @Binding var isSettingUp: Bool
        @Binding var photo: PhotosPickerItem?
        @Binding var opened: Block?
        @State private var replacing: UUID?
        @State private var request: SheetRequest?
        @State private var boardRequest: BoardRequest?

        func body(content: Content) -> some View {
            content
                .sheet(isPresented: $isSettingUp) {
                    PaperSetupSheet(model: model)
                        .presentationDetents([.medium, .large])
                        .presentationDragIndicator(.visible)
                        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                }
                .sheet(item: Binding(get: { formula }, set: { if $0 == nil { model.asks = nil } })) { ask in
                    PaperFormulaSheet(source: ask.source) { source in model.change(ask.id) { $0.object = .formula(source) } }
                }
                .photosPicker(isPresented: Binding(get: { if case .photos = model.asks { true } else { false } }, set: { if !$0 { model.asks = nil } }), selection: $photo, matching: .images)
                .onChange(of: model.asks) { _, new in if case .photos(let id) = new { replacing = id } }
                .onChange(of: photo) {
                    guard let item = photo else { return }
                    photo = nil
                    Task {
                        guard let data = try? await item.loadTransferable(type: Data.self), let small = ImageData.prepared(data) else { return }
                        put(small)
                    }
                }
                .fullScreenCover(isPresented: Binding(get: { model.asks == .camera }, set: { if !$0 { model.asks = nil } })) {
                    CameraPicker { image in if let data = ImageData.prepared(image) { replacing = nil; put(data) } }
                }
                .fullScreenCover(item: $opened, onDismiss: { model.follow() }) { block in whole(block) }
        }

        private struct Formula: Identifiable { var id: UUID, source: String }

        private var formula: Formula? {
            guard case .formula(let id) = model.asks, let index = model.galley.index(of: id), case .formula(let source) = model.lines[index].object else { return nil }
            return Formula(id: id, source: source)
        }

        private func put(_ data: Data) {
            if let replacing { model.replacePhoto(replacing, with: data) } else { model.addPhoto(data) }
            replacing = nil
        }

        /// A drawing, a spreadsheet or a PDF of the document, to work in.
        @ViewBuilder
        private func whole(_ block: Block) -> some View {
            if block.type == .pdf, let asset = block.asset { PDFScreen(asset: asset, editor: model.editor) } else {
                NavigationStack {
                    Group {
                        if block.type == .canvas { BoardScreen(block: block, editor: model.editor, canEdit: model.canEdit, request: $boardRequest) } else {
                            SheetScreen(block: block, editor: model.editor, canEdit: model.canEdit, request: $request)
                        }
                    }
                    .navigationTitle(model.page.displayTitle)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { opened = nil } } }
                }
            }
        }
    }
}
#endif
