#if os(iOS)
import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// What the page's menu asks of the project on screen.
enum ProjectRequest: Equatable {
    case map, history, readme, archive, playground
}

/// A code project on the whole screen: what it does on top, alive (its page, what its script
/// says), its files under it, and at the thumb a new file, a word to Jot and running it. On iPad
/// the files stand on one side and what they do on the other. One of its folders shows its own files.
struct ProjectScreen: View {
    let root: Page
    /// The project itself, or a folder inside it.
    let folder: Page
    let canEdit: Bool
    @Binding var request: ProjectRequest?
    /// A ZIP or a Swift Playgrounds package, to share or save.
    let onExport: (ProjectArchive) -> Void
    /// What's written about the project, on its page.
    let onNotes: () -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var zoom

    @State private var summary: ProjectSummary?
    @State private var script: CodeRunner?
    @State private var collapsed: Set<UUID> = []
    @State private var showsMap = false
    @State private var width: CGFloat = 0
    @State private var naming: Naming?
    @State private var name = ""
    @State private var isReplacingReadme = false
    @State private var problem: String?
    @State private var isPreviewing = false
    @State private var isShowingHistory = false

    /// A file being named: a new one of a kind, or one that has a name.
    private enum Naming {
        case new(NewFile, in: Page), old(Page)
    }

    private var repository: PageRepository { PageRepository(context: modelContext) }
    private var isRoot: Bool { folder.uuid == root.uuid }
    private var kind: ProjectKind { summary?.kind ?? .generic }

    var body: some View {
        let tree = repository.projectTree(root), signature = signature(tree)
        let shown = isRoot ? tree : (Self.node(folder.uuid, in: tree)?.children ?? [])
        let stage = stage
        Group {
            if sizeClass == .regular, width >= 700, isRoot, stage != .none {
                HStack(spacing: 0) {
                    files(shown, stage: .none, isBeside: true).frame(width: min(max(width * 0.38, 334), 400))
                    Theme.line.frame(width: 0.5).ignoresSafeArea()
                    ProjectSide(stage: stage, root: root, script: script) { export(asPlayground: true) }
                }
            } else {
                files(shown, stage: isRoot ? stage : .none, signature: signature)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onAppear {
            if summary == nil { summary = repository.summary(of: root) }
            if script == nil { script = makeScript(tree) }
            takeRequests()
            #if DEBUG
            openForScreenshots()
            #endif
        }
        .task(id: signature) {
            // Once the writing rests: it reads every file.
            guard summary != nil, (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            let fresh = repository.summary(of: root)
            withAnimation(reduceMotion ? nil : Theme.Motion.gentle) { summary = fresh }
            if script == nil || script?.block.modelContext == nil { script = makeScript(repository.projectTree(root)) }
        }
        .onChange(of: request) { _, new in
            guard let new else { return }
            request = nil
            carryOut(new)
        }
        .onChange(of: appModel.projectHistoryRequest) { takeRequests() }
        .onChange(of: appModel.webPreviewRequest) { takeRequests() }
        .modifier(Asking(isReplacingReadme: $isReplacingReadme, problem: $problem, writeReadme: writeReadme))
        .alert(namingTitle, isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Name", text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Cancel", role: .cancel) { naming = nil }
            Button(isRenaming ? "Save" : "Create") { finishNaming() }
        } message: {
            if !isRenaming { Text("To put it in a folder, write it first, like Views/Detail.") }
        }
        .sheet(isPresented: $isShowingHistory) { ProjectHistorySheet(root: root) }
        .fullScreenCover(isPresented: $isPreviewing) {
            WebPreviewSheet(root: root).navigationTransition(.zoom(sourceID: ProjectStage.web, in: zoom))
        }
    }

    // MARK: - Parts

    private func files(_ shown: [ProjectNode], stage: ProjectStage, signature: Int = 0, isBeside: Bool = false) -> some View {
        let rows = visibleRows(shown, baseDepth: shown.first?.depth ?? 0)
        let known = summary.map { Dictionary($0.index.files.map { ($0.path, $0) }) { first, _ in first } } ?? [:]
        let side = isBeside ? Theme.Space.l : max(Theme.Space.l, (width - Theme.readingWidth) / 2)
        return List {
            Group {
                switch stage {
                case .web:
                    WebStage(root: root, signature: signature) { isPreviewing = true }
                        .matchedTransitionSource(id: ProjectStage.web, in: zoom) { $0.clipShape(.rect(cornerRadius: Theme.Radius.panel, style: .continuous)) }
                case .script: if let script { ScriptStage(runner: script) }
                case .app: AppStage { export(asPlayground: true) }
                case .none: EmptyView()
                }
            }
            .padding(.top, Theme.Space.s)
            .modifier(ProjectLine(side: side))
            ProjectHeader(summary: isRoot ? summary : nil, count: shown.flatMap(\.flattened).count { !$0.isFolder }, place: isRoot ? nil : root.displayTitle)
                .modifier(ProjectLine(side: side))
            ForEach(rows, id: \.node.id) { row in
                ProjectFileRow(node: row.node, depth: row.depth, file: showsMap ? known[row.node.path] : nil, isCollapsed: collapsed.contains(row.node.id)) { tap(row.node) }
                    .agentPlace(.folder(row.node.page.uuid))
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if canEdit {
                            Button(role: .destructive) { trash(row.node.page) } label: { Label("Move to Trash", glyph: .trash) }.tint(Theme.overdue)
                            Button { rename(row.node.page) } label: { Label("Rename", glyph: .type) }.tint(Theme.accent)
                        }
                    }
                    .contextMenu { menu(row.node) }
                    .modifier(ProjectLine(side: side))
            }
            if !repository.hasNoContent(folder) {
                NotesRow(text: folder.plainTextCache, open: onNotes).modifier(ProjectLine(side: side))
            }
            if rows.isEmpty {
                Text("No files yet. Add one, or ask \(Crew.shared.front.name) to write them.").font(.jfSecondary).foregroundStyle(Theme.graphite)
                    .padding(.vertical, Theme.Space.m).modifier(ProjectLine(side: side))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .scrollDismissesKeyboard(.interactively)
        .pullToSync()
        .overlay(alignment: .bottom) { UndoPill(offer: appModel.undo) }
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .safeAreaBar(edge: .bottom, spacing: 0) {
            ProjectBar(root: root, canEdit: canEdit, kinds: NewFile.offered(for: kind), action: isRoot && (!isBeside || script != nil) ? action : nil) { start(new: $0, in: folder) }
        }
        .animation(reduceMotion ? nil : Theme.Motion.standard, value: collapsed)
        .animation(reduceMotion ? nil : Theme.Motion.standard, value: showsMap)
    }

    @ViewBuilder
    private func menu(_ node: ProjectNode) -> some View {
        if node.isFolder, canEdit {
            Menu {
                ForEach(NewFile.offered(for: kind)) { file in Button { start(new: file, in: node.page) } label: { Label(file.title, glyph: .filePlus) } }
            } label: { Label("New File Here", glyph: .filePlus) }
        } else if !node.isFolder {
            Button { Clipboard.copy(node.path) } label: { Label("Copy Path", glyph: .copy) }
        }
        if canEdit {
            Button { rename(node.page) } label: { Label("Rename", glyph: .type) }
            Divider()
            Button(role: .destructive) { trash(node.page) } label: { Label("Move to Trash", glyph: .trash) }
        }
    }

    // MARK: - What it does

    private var stage: ProjectStage {
        if repository.hasWebPage(root) { return .web }
        if script != nil { return .script }
        return kind.canExportPlayground ? .app : .none
    }

    /// The button at the thumb: what one does most with this kind of project.
    private var action: ProjectBar.Action? {
        switch stage {
        case .web: ProjectBar.Action(name: "Preview", glyph: .play) { isPreviewing = true }
        case .script: ProjectBar.Action(name: "Run", glyph: .play, isBusy: script?.isRunning == true) { script?.run() }
        case .app: ProjectBar.Action(name: "Export", glyph: .share) { export(asPlayground: true) }
        case .none: nil
        }
    }

    /// The script the project starts with: main.py, or the only one that isn't a test.
    private func makeScript(_ tree: [ProjectNode]) -> CodeRunner? {
        guard !repository.hasWebPage(root) else { return nil }
        let scripts = tree.flatMap(\.flattened).filter { $0.fileType?.language == .python && !$0.name.lowercased().hasPrefix("test") }
        guard let node = scripts.first(where: { $0.name.lowercased() == "main.py" }) ?? (scripts.count == 1 ? scripts[0] : nil),
              let block = node.page.orderedBlocks.first(where: { $0.type == .code }) else { return nil }
        let runner = CodeRunner(block: block, editor: PageEditor(page: node.page))
        runner.canKeep = false
        runner.canAsk = false
        return runner
    }

    // MARK: - Doing

    private func carryOut(_ request: ProjectRequest) {
        switch request {
        case .map: showsMap.toggle()
        case .history: isShowingHistory = true
        case .readme: if repository.existingReadmePath(in: root) != nil { isReplacingReadme = true } else { writeReadme() }
        case .archive: export(asPlayground: false)
        case .playground: export(asPlayground: true)
        }
    }

    /// A history or a preview asked for from elsewhere (Jot's review, a file's header).
    private func takeRequests() {
        guard isRoot else { return }
        if appModel.projectHistoryRequest == root.uuid {
            appModel.projectHistoryRequest = nil
            isShowingHistory = true
        }
        if appModel.webPreviewRequest == root.uuid {
            appModel.webPreviewRequest = nil
            isPreviewing = true
        }
    }

    private func export(asPlayground: Bool) { onExport(repository.exportArchive(of: root, asPlayground: asPlayground)) }

    private func writeReadme() {
        guard let readme = repository.writeReadme(for: root) else { return }
        Sounds.play(.create)
        appModel.open(readme)
    }

    private func tap(_ node: ProjectNode) {
        guard node.isFolder else { return appModel.open(node.page) }
        if collapsed.contains(node.id) { collapsed.remove(node.id) } else { collapsed.insert(node.id) }
    }

    private func trash(_ page: Page) {
        appModel.leave(pageIDs: page.subtreeIDs)
        Sounds.delete()
        withAnimation(Theme.Motion.standard) { repository.trash(page) }
        appModel.undo.offer("Moved to the trash") { repository.restore(page) }
    }

    // MARK: - Names

    private var isRenaming: Bool { if case .old = naming { true } else { false } }
    private var namingTitle: Text {
        if case .new(let file, _) = naming { Text(file.title) } else { Text("Rename") }
    }

    private func start(new file: NewFile, in folder: Page) {
        name = ""
        naming = .new(file, in: folder)
    }

    private func rename(_ page: Page) {
        name = page.title
        naming = .old(page)
    }

    private func finishNaming() {
        guard let naming else { return }
        self.naming = nil
        let written = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !written.isEmpty else { return }
        switch naming {
        case .old(let page): repository.rename(page, to: written)
        case .new(let file, let folder):
            let prefix = folder.uuid == root.uuid ? "" : Self.node(folder.uuid, in: repository.projectTree(root)).map { $0.path + "/" } ?? ""
            do {
                let path = prefix + file.named(written)
                if let there = repository.page(atPath: path, in: root) { return appModel.open(there) }
                let made = try repository.writeFile(at: path, text: "", in: root).page
                Sounds.play(.create)
                appModel.open(made)
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    // MARK: - Tree

    private func visibleRows(_ nodes: [ProjectNode], baseDepth: Int) -> [(node: ProjectNode, depth: Int)] {
        nodes.flatMap { node in
            [(node, node.depth - baseDepth)] + (node.isFolder && !collapsed.contains(node.id) ? visibleRows(node.children, baseDepth: baseDepth) : [])
        }
    }

    private static func node(_ id: UUID, in nodes: [ProjectNode]) -> ProjectNode? {
        for node in nodes {
            if node.id == id { return node }
            if let found = Self.node(id, in: node.children) { return found }
        }
        return nil
    }

    /// Changes when a file is added, renamed, moved or edited.
    private func signature(_ tree: [ProjectNode]) -> Int {
        var hasher = Hasher()
        for node in tree.flatMap(\.flattened) {
            hasher.combine(node.path)
            hasher.combine(node.page.updatedAt)
        }
        return hasher.finalize()
    }

    /// The questions that are only a yes or an OK.
    private struct Asking: ViewModifier {
        @Binding var isReplacingReadme: Bool
        @Binding var problem: String?
        let writeReadme: () -> Void

        func body(content: Content) -> some View {
            content
                .confirmationDialog("Write the README again?", isPresented: $isReplacingReadme, titleVisibility: .visible) {
                    Button("Replace README", action: writeReadme)
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("It's rewritten from the project's files: what each one declares and how to open it.")
                }
                .alert("Couldn't Create the File", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: { Text(problem ?? "") }
        }
    }

    #if DEBUG
    /// Screenshots: `-projectMap`, `-projectHistory`, `-webPreview`; `-projectRun` runs its script;
    /// `-webCheck` prints check_web's answer to the project as it is and with two mistakes in it.
    private func openForScreenshots() {
        let arguments = ProcessInfo.processInfo.arguments
        guard isRoot, arguments.contains("-screenshots") else { return }
        if arguments.contains("-projectMap") { showsMap = true }
        if arguments.contains("-projectHistory") { ScreenshotHistory.prepare(root: root, repository: repository); isShowingHistory = true }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if arguments.contains("-webPreview"), stage == .web { isPreviewing = true }
            if arguments.contains("-projectRun") { script?.run() }
            guard arguments.contains("-webCheck"), let entry = repository.webEntry(of: root) else { return }
            let good = await WebCheck.run(root: root, path: entry, repository: repository)
            var files = repository.projectWebFiles(root)
            func spoil(_ path: String?, _ word: String, _ other: String) {
                guard let path, let text = files[path].map({ String(decoding: $0, as: UTF8.self) }) else { return }
                files[path] = Data(text.replacingOccurrences(of: word, with: other).utf8)
            }
            spoil(files.keys.first { $0.hasSuffix(".js") }, "console.log(", "hint.textContnt.trim();\nconsole.log(")
            spoil(entry, "styles.css", "style.css")
            let broken = await WebCheck.run(root: root.uuid, path: entry, files: files)
            for (name, answer) in [("GOOD", good), ("BROKEN", broken)] {
                print("WEBCHECK-\(name) \((try? JSONEncoder().encode(answer)).map { String(decoding: $0, as: UTF8.self) } ?? "?")")
            }
        }
    }
    #endif
}

/// What a new file can be, so nobody has to know extensions.
struct NewFile: Identifiable {
    let title: LocalizedStringKey
    let ending: String
    var id: String { ending }

    /// "inicio" is inicio.html; "inicio.htm" stays as written.
    func named(_ name: String) -> String {
        ending.isEmpty || FileType(fileName: (name as NSString).lastPathComponent) != nil ? name : "\(name).\(ending)"
    }

    static func offered(for kind: ProjectKind) -> [NewFile] {
        let page = NewFile(title: "Page (HTML)", ending: "html"), styles = NewFile(title: "Styles (CSS)", ending: "css"), script = NewFile(title: "JavaScript", ending: "js")
        let swift = NewFile(title: "Swift", ending: "swift"), python = NewFile(title: "Python", ending: "py")
        let notes = NewFile(title: "Notes", ending: "md"), other = NewFile(title: "Another Kind", ending: "")
        switch kind {
        case .web: return [page, styles, script, notes, other]
        case .swiftUIApp, .swiftPackage: return [swift, notes, other]
        case .python: return [python, notes, other]
        case .node: return [script, notes, other]
        case .generic: return [page, python, swift, notes, other]
        }
    }
}

private struct ProjectLine: ViewModifier {
    let side: CGFloat
    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(top: 0, leading: side, bottom: 0, trailing: side))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

// MARK: - Lines

/// How many files, of what kind, over their languages as one stroke of colors: the same as the
/// faces of the files below, so it needs no legend.
private struct ProjectHeader: View {
    let summary: ProjectSummary?
    let count: Int
    let place: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(count) files").font(.title2.weight(.semibold)).foregroundStyle(Theme.ink).contentTransition(.numericText())
                Spacer(minLength: Theme.Space.s)
                Group {
                    if let place { Text("in “\(place)”") } else if let summary { Text(verbatim: summary.kind.title) }
                }
                .font(.subheadline).foregroundStyle(Theme.graphite).lineLimit(1)
            }
            if let summary, !summary.languages.isEmpty { LanguageBar(languages: summary.languages).frame(height: 6) }
        }
        .padding(.top, Theme.Space.l)
        .padding(.bottom, Theme.Space.s)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct ProjectFileRow: View {
    let node: ProjectNode
    let depth: Int
    /// What it declares and uses, when that's shown.
    let file: ProjectIndex.File?
    let isCollapsed: Bool
    let tap: () -> Void

    private static let indent: CGFloat = 26
    private static let face: CGFloat = 32

    var body: some View {
        Button(action: tap) {
            HStack(spacing: Theme.Space.m) {
                Group {
                    if node.isFolder { FolderFace(paint: .slate, size: Self.face) } else if let type = node.fileType { FileFace(type: type, size: Self.face) } else { FormatFace(format: .document, size: Self.face) }
                }
                VStack(alignment: .leading, spacing: 2) {
                    FileNameText(name: node.isFolder ? node.name : node.fileType == nil ? node.page.displayTitle : node.name, type: node.fileType)
                        .font(.body).lineLimit(1).truncationMode(.middle)
                    if let file, let words = Self.words(file) {
                        Text(verbatim: words).font(.system(.caption, design: .monospaced)).foregroundStyle(Theme.graphite).lineLimit(2)
                    }
                }
                Spacer(minLength: Theme.Space.s)
                if node.isFolder {
                    if isCollapsed { Text(verbatim: "\(node.flattened.count { !$0.isFolder })").font(.subheadline.monospacedDigit()).foregroundStyle(Theme.graphite) }
                    ChatSymbol("chevron.right", size: 13, weight: .semibold).foregroundStyle(Theme.graphite.opacity(0.7)).rotationEffect(.degrees(isCollapsed ? 0 : 90))
                }
            }
            .padding(.vertical, 9)
            .frame(minHeight: 54)
            .padding(.leading, CGFloat(depth) * Self.indent)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 0.5).padding(.leading, CGFloat(depth) * Self.indent + Self.face + Theme.Space.m) }
            .contentShape(.rect)
        }
        .buttonStyle(.pressableRow)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: node.path))
        .accessibilityValue(node.isFolder ? Text("Folder") : Text(verbatim: node.fileType?.label ?? ""))
        .accessibilityHint(node.isFolder ? Text(isCollapsed ? "Shows its files" : "Hides its files") : Text("Opens the file"))
    }

    private static func words(_ file: ProjectIndex.File) -> String? {
        let declared = file.symbols.filter { $0.kind != .heading }.prefix(4).map(\.signature)
        var parts = declared.isEmpty ? [] : [declared.joined(separator: " · ")]
        if !file.uses.isEmpty { parts.append("→ " + file.uses.prefix(3).map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")) }
        if parts.isEmpty { parts = [file.symbols.filter { $0.kind == .heading }.prefix(3).map(\.name).joined(separator: " · ")] }
        let words = parts.joined(separator: "   ")
        return words.isEmpty ? nil : words
    }
}

/// What the person wrote about the project, on its own page.
private struct NotesRow: View {
    let text: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: Theme.Space.m) {
                FormatFace(format: .document, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Notes").font(.body).foregroundStyle(Theme.ink)
                    Text(verbatim: text.replacingOccurrences(of: "\n", with: " ")).font(.subheadline).foregroundStyle(Theme.graphite).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 9)
            .frame(minHeight: 54)
            .contentShape(.rect)
        }
        .buttonStyle(.pressableRow)
    }
}

/// On a page that has files besides what's written in it: the way to them.
struct ProjectLink: View {
    let count: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: Theme.Space.m) {
                FormatFace(format: .project, size: 32)
                Text("\(count) files").font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                ChatSymbol("chevron.right", size: 13, weight: .semibold).foregroundStyle(Theme.graphite.opacity(0.7))
            }
            .padding(.horizontal, Theme.Space.m)
            .frame(minHeight: 56)
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .agentButton("Files", press: open)
    }
}

// MARK: - The bar

/// At the thumb: a new file, a word to Jot, and what one does most with the project.
private struct ProjectBar: View {
    struct Action {
        let name: LocalizedStringResource
        let glyph: Glyph
        var isBusy = false
        let run: () -> Void
    }

    let root: Page
    let canEdit: Bool
    let kinds: [NewFile]
    let action: Action?
    let new: (NewFile) -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @State private var words = ""
    @FocusState private var isWriting: Bool
    #if DEBUG
    private static var hasAsked = false
    #endif

    private var isEmpty: Bool { words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// What Jot is asking about this project: it's answered right here.
    private var question: String? { appModel.front.isJot ? appModel.assistant.question(in: root.uuid) : nil }
    private var isBusy: Bool { guard appModel.front.isJot else { return appModel.front.isWorking }; return appModel.assistant.isThinking || (appModel.assistant.pending?.request != nil && question == nil) }

    var body: some View {
        // Each on its own glass: sharing one, the field takes the touches of the menu over it.
        HStack(alignment: .bottom, spacing: Theme.Space.s) {
            if canEdit {
                if !isWriting {
                    Menu {
                        ForEach(kinds) { file in Button { new(file) } label: { Label(file.title, glyph: .filePlus) } }
                    } label: { GlyphIcon(.plus, size: 21, weight: GlyphStroke.control).foregroundStyle(Theme.ink).frame(width: 50, height: 50).contentShape(.circle) }
                        .glassEffect(.regular.interactive(), in: .circle)
                        .accessibilityLabel(Text("New File"))
                        .agentButton("New File") { if let first = kinds.first { new(first) } }
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
                ask
            } else { Spacer(minLength: 0) }
            if let action, !isWriting {
                Button(action: action.run) {
                    Group { if action.isBusy { ProgressView().controlSize(.small).tint(Theme.onAccent) } else { GlyphIcon(action.glyph, size: 20, weight: GlyphStroke.control) } }
                        .foregroundStyle(Theme.onAccent).frame(width: 50, height: 50).contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(Theme.accent).interactive(), in: .circle)
                .disabled(action.isBusy)
                .keyboardShortcut("r", modifiers: .command)
                .accessibilityLabel(Text(action.name))
                .agentButton(action.name, press: action.run)
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .frame(maxWidth: Theme.readingWidth)
        .padding(.horizontal, Theme.Space.m)
        .padding(.bottom, Theme.Space.s)
        .animation(Theme.Motion.quick, value: isWriting)
        .animation(Theme.Motion.quick, value: isEmpty)
        .modifier(HoldsFoot(height: 66))
        #if DEBUG
        .task {
            // Screenshots: `-projectAsk "Hazla_más_oscura"`.
            let arguments = ProcessInfo.processInfo.arguments
            guard !Self.hasAsked, let index = arguments.firstIndex(of: "-projectAsk"), index + 1 < arguments.count, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            Self.hasAsked = true
            words = arguments[index + 1].replacingOccurrences(of: "_", with: " ")
            send()
            // `-projectAnswer <text>`: and what's answered when Jot asks.
            guard let index = arguments.firstIndex(of: "-projectAnswer"), index + 1 < arguments.count else { return }
            while question == nil, !Task.isCancelled { try? await Task.sleep(for: .seconds(1)) }
            try? await Task.sleep(for: .seconds(1.5))
            words = arguments[index + 1].replacingOccurrences(of: "_", with: " ")
            send()
        }
        #endif
    }

    /// Jot does it without leaving here: its files change in front of the person.
    private var ask: some View {
        HStack(alignment: .bottom, spacing: 0) {
            AgentFace(Crew.shared.front.look, mood: isBusy ? .thinking : question != nil ? .asking : .calm, size: 27).frame(width: 44, height: 50)
            TextField(question == nil ? "Ask \(Crew.shared.front.name) for a change" : "Answer \(Crew.shared.front.name)", text: $words, axis: .vertical)
                .font(.body).foregroundStyle(Theme.ink).lineLimit(1...5).focused($isWriting).submitLabel(.send)
                .padding(.vertical, 14)
                .disabled(isBusy)
                .onChange(of: words) {
                    guard words.last?.isNewline == true else { return }
                    words.removeLast()
                    send()
                }
            if !isEmpty {
                Button(action: send) {
                    GlyphIcon(.arrowUp, size: 18, weight: 2.2).foregroundStyle(Theme.onAccent).frame(width: 34, height: 34).background(Theme.accent, in: .circle).frame(width: 46, height: 50).contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text("Send"))
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .padding(.trailing, isEmpty ? Theme.Space.m : 0)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Theme.Radius.panel))
        // Busy with something, it's talked to in its own thread.
        .overlay { if isBusy { Color.clear.contentShape(.rect).onTapGesture { appModel.openJot() } } }
    }

    private func send() {
        guard !isEmpty, !isBusy else { return }
        isWriting = false
        appModel.ask(words, from: JotRoom(id: root.uuid, title: root.displayTitle), about: root.uuid, context: modelContext)
        words = ""
    }
}
#endif
