#if os(iOS)
import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftData
import SwiftUI

/// Code on the whole screen: what's written, the signs a phone's keyboard hides, and what it
/// gives. On iPad its files and its result stand beside it.
struct CodeScreen: View {
    let block: Block
    let editor: PageEditor
    var canEdit = true
    /// True when the page is the file, rather than a note with code in it.
    var isFile = false
    @Binding var request: CodeRequest?

    @Environment(\.modelContext) private var context
    @State private var model: CodeModel?
    @State private var root: Page?

    var body: some View {
        ZStack {
            Theme.page.ignoresSafeArea()
            if let model {
                CodeWorkspace(model: model, isFile: isFile, root: root, request: $request) { show($0) }
                    .id(model.block.uuid)
            }
        }
        .onAppear {
            guard model == nil else { return }
            let repository = PageRepository(context: context)
            root = isFile ? repository.projectRoot(of: editor.page) : nil
            show(block)
        }
    }

    private func show(_ block: Block) {
        guard model?.block.uuid != block.uuid else { return }
        let isWeb = root.map { PageRepository(context: context).webEntry(of: $0) != nil } ?? false
        let made = CodeModel(block: block, editor: editor, canEdit: canEdit, isNote: !isWeb)
        made.runner.canKeep = !isFile
        model = made
    }
}

/// A note's code over everything, from its card.
struct CodeCover: View {
    let block: Block
    let editor: PageEditor
    let canEdit: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var request: CodeRequest?

    var body: some View {
        NavigationStack {
            CodeScreen(block: block, editor: editor, canEdit: canEdit, request: $request)
                .navigationTitle(editor.page.displayTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                    ToolbarItem(placement: .cancellationAction) {
                        Menu { CodeMenuItems(canEdit: canEdit, isNote: true) { request = $0 } } label: { Label("More", glyph: .moreHorizontal) }
                            .tint(Theme.ink)
                    }
                }
        }
    }
}

/// What code offers in a menu, wherever it's shown whole.
struct CodeMenuItems: View {
    let canEdit: Bool
    let isNote: Bool
    let send: (CodeRequest) -> Void

    var body: some View {
        Button { send(.find) } label: { Label(canEdit ? "Find and Replace" : "Find", glyph: .searchSoft) }
        if isNote, canEdit { Button { send(.explain) } label: { Label("Explain the Code", glyph: .bulbLit) } }
        if isNote, canEdit { Button { send(.guide) } label: { Label("What I Can Write", glyph: .bulb) } }
        Section {
            if canEdit { Button { send(.comment) } label: { Label("Comment Lines", glyph: .message) } }
            Button { send(.foldAll) } label: { Label("Fold Everything", glyph: .chevronRight) }
            Button { send(.unfoldAll) } label: { Label("Unfold Everything", glyph: .chevronDown) }
        }
        ControlGroup {
            Button { send(.smaller) } label: { Label("Smaller Text", glyph: .minus) }
            Button { send(.bigger) } label: { Label("Bigger Text", glyph: .plus) }
        }
        .menuActionDismissBehavior(.disabled)
    }
}

private struct CodeSurface: UIViewRepresentable {
    let model: CodeModel
    let insets: EdgeInsets
    /// Read so the view follows changes that come from outside: Jot, another device, history.
    let text: String
    let language: CodeLanguage
    let errorLine: Int?

    final class Coordinator { var language: CodeLanguage?; var insets = UIEdgeInsets.zero }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> CodeTextView {
        let view = CodeTextView(model: model)
        model.view = view
        Task { model.look() }
        return view
    }

    func updateUIView(_ view: CodeTextView, context: Context) {
        let old = context.coordinator
        if view.markedTextRange == nil { view.load() }
        if old.language != language {
            if old.language != nil { view.recolor() }
            old.language = language
        }
        let new = UIEdgeInsets(top: insets.top, left: 0, bottom: insets.bottom, right: 0)
        if old.insets != new {
            let wasAtTop = view.contentOffset.y <= -old.insets.top + 1
            old.insets = new
            view.contentInset = new
            view.verticalScrollIndicatorInsets = new
            if wasAtTop, !view.isFirstResponder { view.contentOffset.y = -new.top } else if view.isFirstResponder { view.scrollRangeToVisible(view.selectedRange) }
        }
        view.arrange()
    }
}

private struct CodeWorkspace: View {
    @Bindable var model: CodeModel
    let isFile: Bool
    let root: Page?
    @Binding var request: CodeRequest?
    let onBlock: (Block) -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var context
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass
    @AppStorage("codeShowsFiles") private var wantsFiles = true
    @AppStorage("codeShowsResult") private var wantsResult = true
    @State private var isResultUp = false
    @State private var picksFile = false
    @State private var isPreviewing = false
    @State private var hasKeyboard = false
    @State private var resultShare: CGFloat = 0.52
    @State private var dragStart: CGFloat?
    @State private var width: CGFloat = 0
    @State private var height: CGFloat = 0
    /// How wide the code's own column is.
    @State private var room: CGFloat = 0
    @ScaledMetric(relativeTo: .subheadline) private var textScale: CGFloat = 1

    private var isWide: Bool { sizeClass == .regular && width >= 680 }
    private var isWeb: Bool { !model.isNote && [.html, .css, .javascript, .typescript, .json].contains(model.language) }
    /// The page to show: this file when it is one, else the project's own.
    private var webPath: String? {
        guard model.language == .html, let root else { return nil }
        return PageRepository(context: context).projectPath(of: model.editor.page, in: root)
    }
    private var gives: Bool { model.runs || isWeb }
    private var hasFiles: Bool { root != nil || model.editor.blocks.count { $0.type == .code } > 1 || (!isFile && model.canEdit) }
    private var showsFiles: Bool { isWide && hasFiles && wantsFiles && width >= 940 && !hasJotBeside }
    /// The assistant has a column of its own where there's room for three.
    private var fitsJot: Bool { isWide && width >= 940 }
    private var hasJotBeside: Bool { fitsJot && model.runner.jot.isOpen }
    private var showsResult: Bool { isWide && gives && wantsResult }
    private var spring: Animation? { reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.12) }

    var body: some View {
        HStack(spacing: 0) {
            if showsFiles {
                CodeFiles(model: model, root: root, onPage: { appModel.open($0) }, onBlock: onBlock)
                    .frame(width: 236)
                    .background { Theme.paper.opacity(0.6).ignoresSafeArea() }
                    .transition(.move(edge: .leading).combined(with: .opacity))
                Theme.line.frame(width: 0.5).ignoresSafeArea()
            }
            if hasJotBeside {
                CodeJotSheet(jot: model.runner.jot, runner: model.runner, isBeside: true)
                    .frame(width: 344)
                    .transition(.move(edge: .leading).combined(with: .opacity))
                Theme.line.frame(width: 0.5).ignoresSafeArea()
            }
            writing
            if showsResult {
                Theme.line.frame(width: 0.5).ignoresSafeArea()
                result
                    .frame(width: hasJotBeside ? 320 : min(max(width * 0.36, 300), 460))
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(spring, value: showsFiles)
        .animation(spring, value: showsResult)
        .animation(spring, value: hasJotBeside)
        // Beside the code it follows what's selected there.
        .onChange(of: model.picked) { if hasJotBeside, !model.runner.jot.isWorking { model.runner.jot.part = model.picked } }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { width = $0.width; if !hasKeyboard { height = $0.height } }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            // A keyboard on the desk leaves at most a thin bar on screen.
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            hasKeyboard = frame.height > 140 && frame.minY < ((note.object as? UIScreen)?.bounds.height ?? .infinity) - 100
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in hasKeyboard = false }
        .onChange(of: model.runner.finished) { if !isWide, model.view?.findInteraction?.isFindNavigatorVisible != true { withAnimation(spring) { isResultUp = true } } }
        .jfFeedback(trigger: model.runner.finished) { _, _ in model.block.codeRun?.result?.failed == true ? .jfSelect : .jfSuccess }
        .onChange(of: request) { _, new in
            guard let new else { return }
            take(new)
            request = nil
        }
        // The page's own Find is this one's here.
        .onChange(of: model.editor.isFinding) { if model.editor.isFinding { model.editor.endFinding(); take(.find) } }
        .sheet(isPresented: $picksFile) {
            NavigationStack {
                CodeFiles(model: model, root: root, onPage: { picksFile = false; appModel.open($0) }, onBlock: { picksFile = false; onBlock($0) })
                    .navigationTitle(root == nil ? "Code in This Note" : "Files")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { picksFile = false } } }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $model.showsGuide) { CodeGuide(language: model.language) { model.insert($0) } }
        .modifier(AsksJot(runner: model.runner, isBeside: fitsJot))
        .modifier(Preview(isOn: $isPreviewing, root: root, path: webPath))
        .onAppear {
            if model.canEdit, model.block.plainText.isEmpty { Task { try? await Task.sleep(for: .milliseconds(450)); model.view?.becomeFirstResponder() } }
            #if DEBUG
            openForScreenshots()
            #endif
        }
    }

    private struct Preview: ViewModifier {
        @Binding var isOn: Bool
        let root: Page?
        let path: String?
        func body(content: Content) -> some View {
            if let root { content.webPreview(isPresented: $isOn, root: root, path: path) } else { content }
        }
    }

    private func take(_ request: CodeRequest) {
        // What's looked for is under the result.
        if request == .find { isResultUp = false }
        model.take(request)
    }

    // MARK: - The code

    private var writing: some View {
        GeometryReader { proxy in
            CodeSurface(model: model, insets: proxy.safeAreaInsets, text: model.block.plainText, language: model.language, errorLine: model.errorLine)
                .ignoresSafeArea(edges: .vertical)
            if isWide, let found = model.suggestions {
                CodeSuggestionList(model: model, found: found)
                    .modifier(ByCaret(caret: model.caret.offsetBy(dx: 0, dy: -proxy.safeAreaInsets.top), room: proxy.size))
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading)).jfMotion())
            }
        }
        // The lines go out softly under the bar.
        .overlay(alignment: .top) {
            LinearGradient(colors: [Theme.page, Theme.page.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 14)
                .background(alignment: .bottom) { Theme.page.ignoresSafeArea().padding(.bottom, 14) }
                .allowsHitTesting(false)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { foot }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: model.suggestions == nil)
    }

    @ViewBuilder
    private var foot: some View {
        if !isWide, isResultUp, !model.isWriting, model.runs {
            resultPanel.transition(.move(edge: .bottom))
        } else if hasKeyboard, !model.isWriting {
            // The keyboard is Find's, which has its own bar.
            Color.clear.frame(height: 0)
        } else {
            GlassEffectContainer(spacing: Theme.Space.s) {
                VStack(spacing: Theme.Space.s) {
                    if hasKeyboard, model.isWriting {
                        if !isWide, let found = model.suggestions {
                            CodeSuggestionStrip(model: model, found: found)
                                .transition(.opacity.combined(with: .offset(y: 8)).jfMotion())
                        }
                        HStack(spacing: Theme.Space.s) {
                            CodeKeys(model: model)
                            if model.asks, model.block.plainText.isEmpty || model.picked != nil { ask } else if gives { go(isRound: true) }
                        }
                    } else {
                        bar
                    }
                }
            }
            .padding(.horizontal, Theme.Space.m)
            .padding(.bottom, Theme.Space.s)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }

    /// At rest: files and undo on the left, where the caret is, and what it gives on the right.
    private var bar: some View {
        // By its room rather than with ViewThatFits, which over glass can go on measuring forever.
        bar(names: room >= 530 * textScale, isRound: room < 465 * textScale)
    }

    private func bar(names: Bool, isRound: Bool) -> some View {
        HStack(spacing: Theme.Space.s) {
            HStack(spacing: 0) {
                if hasFiles {
                    button("Files", .sidebar, isOn: showsFiles) {
                        if hasJotBeside { model.runner.jot.stop(); model.runner.jot.isOpen = false; wantsFiles = true } else if isWide, width >= 940 { wantsFiles.toggle() } else { picksFile = true }
                    }
                }
                if model.canEdit {
                    button("Undo", .undo, isAvailable: model.canUndo) { model.undo() }
                    button("Redo", .redo, isAvailable: model.canRedo) { model.redo() }
                }
            }
            .padding(.horizontal, 3)
            .glassEffect(.regular.interactive(), in: .capsule)
            Spacer(minLength: 0)
            if isWide, room >= 700 * textScale {
                Text("Line \(model.line) of \(model.lineCount)")
                    .font(.jfLabel).monospacedDigit().foregroundStyle(Theme.graphite).lineLimit(1).fixedSize()
                    .padding(.horizontal, 14).frame(height: 44)
                    .glassEffect(.regular, in: .capsule)
            }
            if model.asks { ask }
            language(named: names)
            if gives {
                if isWide {
                    button("Result", .layout, isOn: showsResult) { wantsResult.toggle() }.glassEffect(.regular.interactive(), in: .circle)
                } else if model.runs, model.runner.state.result != nil {
                    button("Result", .barChart) { withAnimation(spring) { isResultUp = true } }.glassEffect(.regular.interactive(), in: .circle)
                }
                if model.runs || !isWide { go(isRound: isRound) }
            }
        }
    }

    /// The assistant, to write it or change it.
    private var ask: some View {
        button("Write with the Assistant", .bulbLit, isOn: hasJotBeside) { if hasJotBeside { model.runner.jot.stop(); model.runner.jot.isOpen = false } else { model.openJot() } }.glassEffect(.regular.interactive(), in: .circle)
    }

    /// What it's written in. A file's says its name; a note's can be changed.
    @ViewBuilder
    private func language(named: Bool) -> some View {
        let label = Group {
            if named { Text(verbatim: model.language.displayTitle).font(.jfLabel).lineLimit(1).fixedSize().padding(.horizontal, 14) } else { GlyphIcon(.code, size: 21, weight: GlyphStroke.control).frame(width: 44) }
        }
        .foregroundStyle(Theme.ink).frame(height: 44).contentShape(.capsule)
        if isFile || !model.canEdit {
            if isWide { label.glassEffect(.regular, in: .capsule) }
        } else {
            Menu {
                Picker("Language", selection: Binding(get: { model.block.codeLanguage }, set: { model.editor.setCodeLanguage($0, for: model.block) })) {
                    Text("Automatic").tag(CodeLanguage?.none)
                    ForEach(CodeLanguage.allCases, id: \.self) { Text(verbatim: $0.displayTitle).tag(CodeLanguage?.some($0)) }
                }
            } label: { label }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityLabel(Text("Language"))
                .accessibilityValue(Text(verbatim: model.language.displayTitle))
        }
    }

    private func button(_ title: LocalizedStringKey, _ glyph: Glyph, isOn: Bool = false, isAvailable: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            GlyphIcon(glyph, size: 21, weight: GlyphStroke.control)
                .foregroundStyle(isOn ? Theme.accent : Theme.ink.opacity(isAvailable ? 1 : 0.28))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!isAvailable)
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// Runs it, or shows its page.
    private func go(isRound: Bool) -> some View {
        func start() {
            if isWeb {
                model.view?.resignFirstResponder()
                if isWide { wantsResult = true } else { isPreviewing = true }
            } else {
                if isWide { wantsResult = true }
                model.run()
            }
        }
        return Button(action: start) {
            HStack(spacing: 7) {
                if model.runner.isRunning { ProgressView().controlSize(.small).tint(Theme.onAccent) } else { GlyphIcon(isWeb ? .eye : .play, size: 18, weight: GlyphStroke.control) }
                if !isRound { Text(isWeb ? "Preview" : "Run").font(.system(.subheadline, weight: .semibold)).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, isRound ? 0 : 18)
            .frame(width: isRound ? 48 : nil, height: isRound ? 48 : 44)
            .glassEffect(.regular.tint(Theme.accent).interactive(), in: .capsule)
            .glassEffectID("go", in: glass)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(model.runner.isRunning || (!isWeb && model.block.plainText.isEmpty))
        .accessibilityLabel(Text(isWeb ? "Preview" : "Run"))
        .agentButton(isWeb ? "Preview" : "Run", isOn: !model.runner.isRunning, press: start)
    }

    // MARK: - What it gives

    @ViewBuilder
    private var result: some View {
        if isWeb, let root {
            WebPreviewSheet(root: root, path: webPath, isBeside: true)
        } else {
            CodeResultPane(runner: model.runner)
        }
    }

    /// On a phone it comes up over the code, as tall as it's pulled.
    private var resultPanel: some View {
        VStack(spacing: 0) {
            VStack(spacing: Theme.Space.s) {
                Capsule().fill(Theme.ink.opacity(0.18)).frame(width: 38, height: 5).padding(.top, 8)
                HStack(spacing: Theme.Space.s) {
                    Text("Result").font(.jfHeading3).foregroundStyle(Theme.ink)
                    Spacer()
                    go(isRound: false)
                    button("Close", .close) { withAnimation(spring) { isResultUp = false } }.glassEffect(.regular.interactive(), in: .circle)
                }
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.bottom, Theme.Space.s)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = dragStart ?? resultShare
                        dragStart = start
                        resultShare = min(max(start - drag.translation.height / max(height, 1), 0.16), 0.86)
                    }
                    .onEnded { drag in
                        let start = dragStart ?? resultShare
                        dragStart = nil
                        let end = start - drag.predictedEndTranslation.height / max(height, 1)
                        withAnimation(spring) {
                            if end < 0.24 { isResultUp = false; resultShare = 0.52 } else { resultShare = end > 0.68 ? 0.84 : 0.52 }
                        }
                    }
            )
            CodeResultPane(runner: model.runner)
        }
        .frame(height: max(height * resultShare, 160))
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous)
                .fill(Theme.card)
                .shadow(color: .black.opacity(0.12), radius: 18, y: -3)
                .ignoresSafeArea()
        }
    }

    #if DEBUG
    /// Screenshots: `-codeState write,run,fold,files,guide,suggest`.
    private func openForScreenshots() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-codeState"), index + 1 < arguments.count else { return }
        Task {
            try? await Task.sleep(for: .seconds(1))
            for state in arguments[index + 1].split(separator: ",") {
                switch state {
                case "write": model.view?.becomeFirstResponder(); model.view?.selectedRange = NSRange(location: model.block.plainText.utf16.count, length: 0)
                case "run": model.run()
                case "ask": model.openJot()
                case "pick": model.view?.becomeFirstResponder(); model.view?.selectedRange = (model.block.plainText as NSString).lineRange(for: NSRange(location: 40, length: 70)); model.look()
                case "explain": model.take(.explain)
                case "undo": try? await Task.sleep(for: .seconds(4)); model.undo()
                case "write1": model.view?.resignFirstResponder(); model.runner.jot.isOpen = true; model.runner.jot.ask(ProcessInfo.processInfo.environment["CODE_ASK"] ?? "Hazme un gráfico de mis gastos por tipo y avísame si paso de un límite")
                case "fix": while model.runner.state.result == nil { try? await Task.sleep(for: .seconds(0.3)) }; model.runner.jot.fix()
                case "accept": try? await Task.sleep(for: .seconds(7)); model.runner.jot.accept()
                case "fold": model.take(.foldAll)
                case "files": picksFile = true
                case "find": take(.find)
                case "guide": model.showsGuide = true
                case "suggest": model.type("\n"); model.type("c"); model.type("i")
                default: break
                }
                try? await Task.sleep(for: .seconds(0.5))
            }
        }
    }
    #endif
}

/// Its data, its questions and its answers, or how to get them.
private struct CodeResultPane: View {
    @Bindable var runner: CodeRunner

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                CodeAnswers(runner: runner, isPlain: true)
                if runner.state.result == nil {
                    HStack(spacing: Theme.Space.m) {
                        GlyphIcon(.play, size: 18, weight: GlyphStroke.control)
                            .foregroundStyle(Theme.ink)
                            .frame(width: 42, height: 42)
                            .background { InkBlob(variant: 2).fill(Theme.accentTint) }
                        Text("Run it and what it shows will be here.").font(.jfSecondary).foregroundStyle(Theme.graphite)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Space.l)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}
#endif
