import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The top of a code project, or of one of its folders: what kind of project it is, its
/// languages as one bar of watercolor, its files as a tree with their line counts, and what
/// can be done with it — export, add a file, write the README. "Map" shows under each file what
/// it declares and what it uses: the same map the assistant reads.
struct ProjectPanel: View {
    let root: Page
    /// The folder shown: the project itself, or a folder inside it.
    let folder: Page
    /// A ZIP or Swift Playgrounds package to share or save.
    let onExport: (ProjectArchive) -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var summary: ProjectSummary?
    @State private var collapsed: Set<UUID> = []
    @State private var showsMap = false
    @State private var isNamingFile = false
    @State private var newFileName = ""
    @State private var newFileFolder: Page?
    @State private var isReplacingReadme = false
    @State private var problem: String?
    @State private var isPreviewing = false
    @State private var isShowingHistory = false
    @State private var history = ProjectHistoryStore.shared

    private var repository: PageRepository { PageRepository(context: modelContext) }
    private var isRoot: Bool { folder.uuid == root.uuid }

    var body: some View {
        let tree = repository.projectTree(root)
        let shown = isRoot ? tree : (Self.node(folder.uuid, in: tree)?.children ?? [])
        let files = summary.map { Dictionary($0.index.files.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first }) } ?? [:]

        VStack(alignment: .leading, spacing: 0) {
            if isRoot {
                overview
                    .padding(.bottom, Theme.Space.m)
                historyLine
                    .padding(.bottom, Theme.Space.l)
            } else {
                folderLine(shown)
                    .padding(.bottom, Theme.Space.m)
            }
            actions
                .padding(.bottom, Theme.Space.xl)
                .jfArrival(2, rise: 6)

            HomeSectionTitle("Files") {
                mapToggle
            }
            .padding(.bottom, Theme.Space.xs)

            if shown.isEmpty {
                HStack(spacing: Theme.Space.m) {
                    InkSceneDrawIn(scene: .emptyFolder, width: 96)
                    Text("No files yet. Add one, or ask the assistant to write them.")
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, Theme.Space.s)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    let rows = visibleRows(shown, baseDepth: shown.first?.depth ?? 0)
                    ForEach(Array(rows.enumerated()), id: \.element.node.id) { index, row in
                        ProjectTreeRow(
                            node: row.node,
                            depth: row.depth,
                            file: files[row.node.path],
                            isCollapsed: collapsed.contains(row.node.id),
                            showsMap: showsMap,
                            onTap: { tap(row.node) },
                            onNewFile: { startNewFile(in: row.node.page) },
                            onTrash: { trash(row.node.page) }
                        )
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .offset(y: -6)),
                            removal: .opacity
                        ))
                        .jfArrival(min(index, 10) + 3, rise: 4, blur: false)
                    }
                }
                .animation(reduceMotion ? nil : Theme.Motion.standard, value: collapsed)
                .animation(reduceMotion ? nil : Theme.Motion.standard, value: showsMap)
            }
        }
        #if DEBUG
        // Screenshots: `-projectMap` opens with the map on.
        .onAppear { if ProcessInfo.processInfo.arguments.contains("-projectMap") { showsMap = true } }
        #endif
        .task(id: signature(tree)) {
            let fresh = repository.summary(of: root)
            withAnimation(reduceMotion ? nil : Theme.Motion.gentle) { summary = fresh }
        }
        .alert("New File", isPresented: $isNamingFile) {
            TextField("Name.swift", text: $newFileName)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Create") { createFile() }
        } message: {
            Text("A name with its extension. Folders go before it, like Views/Detail.swift.")
        }
        .confirmationDialog("Write the README again?", isPresented: $isReplacingReadme, titleVisibility: .visible) {
            Button("Replace README") { writeReadme() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It's rewritten from the project's files: what each one declares and how to open it.")
        }
        .alert("Couldn't Create the File", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
        .sheet(isPresented: $isShowingHistory) {
            ProjectHistorySheet(root: root)
        }
        .webPreview(isPresented: $isPreviewing, root: root)
        .onAppear(perform: takeRequests)
        .onChange(of: appModel.projectHistoryRequest) { takeRequests() }
        .onChange(of: appModel.webPreviewRequest) { takeRequests() }
        #if DEBUG
        // Screenshots: `-projectHistory` and `-webPreview` open them over the project.
        .task {
            let arguments = ProcessInfo.processInfo.arguments
            guard isRoot, arguments.contains("-screenshots") else { return }
            if arguments.contains("-projectHistory") {
                ScreenshotHistory.prepare(root: root, repository: repository)
                isShowingHistory = true
            }
            if arguments.contains("-webPreview"), repository.hasWebPage(root) { isPreviewing = true }
            // `-webCheck` runs check_web on the project as it is and with two mistakes made in it,
            // and prints both answers.
            if arguments.contains("-webCheck"), let entry = repository.webEntry(of: root) {
                let good = await WebCheck.run(root: root, path: entry, repository: repository)
                var files = repository.projectWebFiles(root)
                if let script = files.keys.first(where: { $0.hasSuffix(".js") }), let text = files[script].map({ String(decoding: $0, as: UTF8.self) }) {
                    files[script] = Data(text.replacingOccurrences(of: "console.log(", with: "hint.textContnt.trim();\nconsole.log(").utf8)
                }
                if let html = files[entry].map({ String(decoding: $0, as: UTF8.self) }) {
                    files[entry] = Data(html.replacingOccurrences(of: "styles.css", with: "style.css").utf8)
                }
                let broken = await WebCheck.run(root: root.uuid, path: entry, files: files)
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
                for (name, answer) in [("GOOD", good), ("BROKEN", broken)] {
                    let text = (try? encoder.encode(answer)).map { String(decoding: $0, as: UTF8.self) } ?? "?"
                    print("WEBCHECK-\(name) \(text)")
                }
            }
        }
        #endif
    }

    /// A history or a preview asked for from elsewhere (the assistant's review, a file's header).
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

    // MARK: - History

    /// "History · 3 points · the last one 5 min ago": the way to the restore points.
    private var historyLine: some View {
        let points = history.points(of: root.uuid)
        return Button { isShowingHistory = true } label: {
            HStack(spacing: 6) {
                ChatSymbol("clock.arrow.circlepath", size: 16.25)
                Text("History")
                    .foregroundStyle(Theme.ink2)
                Text(verbatim: "·")
                if let last = points.first {
                    Text("\(points.count) points")
                    Text(verbatim: "·")
                    Text(last.date, format: .relative(presentation: .named))
                } else {
                    Text("No points yet")
                }
                ChatSymbol("chevron.right", size: 12.5, weight: .semibold)
                    .foregroundStyle(Theme.graphite.opacity(0.6))
            }
            .font(.jfSecondary)
            .foregroundStyle(Theme.graphite)
            .lineLimit(1)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .agentButton("History") { isShowingHistory = true }
        .jfArrival(1, rise: 4)
    }

    // MARK: - Overview

    private var overview: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            let kind = summary?.kind ?? .generic
            HStack(spacing: Theme.Space.s) {
                ChatSymbol(kind.symbol, size: 17.5, weight: .regular)
                    .foregroundStyle(Theme.ink2)
                    .contentTransition(.symbolEffect(.replace))
                Text(verbatim: kind.title)
                    .font(.jfLabel)
                    .foregroundStyle(Theme.ink)
                    .contentTransition(.opacity)
                Spacer(minLength: 0)
            }
            .jfArrival(0, rise: 4)

            if let summary, !summary.languages.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    LanguageBar(languages: summary.languages)
                        .frame(height: 6)
                    LanguageLegend(languages: summary.languages)
                }
                .jfArrival(1, rise: 4)
                Text(stats(summary))
                    .font(.jfSecondary)
                    .monospacedDigit()
                    .foregroundStyle(Theme.graphite)
                    .contentTransition(.numericText())
                    .jfArrival(1, rise: 4)
            } else {
                Capsule()
                    .fill(Theme.line.opacity(0.5))
                    .frame(height: 6)
            }
        }
    }

    private func folderLine(_ shown: [ProjectNode]) -> some View {
        let count = shown.flatMap(\.flattened).filter { !$0.isFolder }.count
        return HStack(spacing: 6) {
            ChatSymbol("folder", size: 16.25)
            Text("Folder in “\(root.displayTitle)” · \(count) files")
        }
        .font(.jfSecondary)
        .foregroundStyle(Theme.graphite)
        .jfArrival(0, rise: 4)
    }

    private func stats(_ summary: ProjectSummary) -> String {
        var parts = [String(localized: "\(summary.fileCount) files")]
        if summary.folderCount > 0 { parts.append(String(localized: "\(summary.folderCount) folders")) }
        parts.append(String(localized: "\(summary.index.totalLines) lines"))
        return parts.joined(separator: " · ")
    }

    // MARK: - Actions

    /// Export, a new file and the README, as buttons of glass that sit together; where their
    /// words don't fit on one line, the new file and the README keep only their symbols.
    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            actionButtons(compact: false)
            actionButtons(compact: true)
            actionButtons(compact: true, compactExport: true)
        }
    }

    private func actionButtons(compact: Bool, compactExport: Bool = false) -> some View {
        GlassEffectContainer(spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.s) {
                if isRoot, repository.hasWebPage(root) {
                    Button { isPreviewing = true } label: {
                        Label("Preview", glyph: .play)
                            .fontWeight(.semibold)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.accent)
                    .keyboardShortcut("r", modifiers: .command)
                    .agentButton("Preview") { isPreviewing = true }
                }
                if isRoot {
                    Menu {
                        Button { export(asPlayground: false) } label: {
                            Label("ZIP Archive", glyph: .archive)
                        }
                        if summary?.kind.canExportPlayground ?? false {
                            Button { export(asPlayground: true) } label: {
                                Label("Swift Playgrounds", glyph: .code)
                            }
                        }
                    } label: {
                        if compactExport {
                            Label("Export", glyph: .upload)
                                .labelStyle(.iconOnly)
                        } else {
                            Label("Export", glyph: .upload)
                                .labelStyle(.titleAndIcon)
                        }
                    }
                    .menuStyle(.button)
                    .buttonStyle(.glass)
                    .agentButton("Export") { export(asPlayground: false) }
                }
                Button { startNewFile(in: folder) } label: {
                    Label("New File", glyph: .filePlus)
                }
                .buttonStyle(.glass)
                .modifier(CompactLabel(isCompact: compact))
                .agentButton("New File") { startNewFile(in: folder) }
                if isRoot {
                    Button {
                        if repository.existingReadmePath(in: root) != nil {
                            isReplacingReadme = true
                        } else {
                            writeReadme()
                        }
                    } label: {
                        Label("README", glyph: .book)
                    }
                    .buttonStyle(.glass)
                    .modifier(CompactLabel(isCompact: compact))
                }
            }
            .lineLimit(1)
            .fixedSize()
            .font(.subheadline)
            .tint(Theme.ink)
        }
    }

    private var mapToggle: some View {
        Button {
            withAnimation(reduceMotion ? nil : Theme.Motion.standard) { showsMap.toggle() }
        } label: {
            HStack(spacing: 4) {
                ChatSymbol(showsMap ? "list.bullet.indent" : "list.bullet", size: 15)
                    .id(showsMap)
                    .transition(.opacity)
                Text("Map")
            }
            .font(.jfSecondary)
            .foregroundStyle(showsMap ? Theme.accent : Theme.graphite)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(showsMap ? "Hide the map" : "Show what each file declares"))
        .jfFeedback(.selection, trigger: showsMap)
    }

    private func export(asPlayground: Bool) {
        onExport(repository.exportArchive(of: root, asPlayground: asPlayground))
    }

    private func startNewFile(in folder: Page) {
        newFileFolder = folder
        newFileName = ""
        isNamingFile = true
    }

    private func createFile() {
        let name = newFileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let prefix = (newFileFolder.flatMap { folderPath($0) } ?? "")
        do {
            let (page, _) = try repository.writeFile(at: prefix + name, text: "", in: root)
            Sounds.play(.create)
            appModel.open(page)
        } catch {
            problem = error.localizedDescription
        }
    }

    /// The folder's path inside the project, ending in a slash ("" for the project itself).
    private func folderPath(_ page: Page) -> String? {
        guard page.uuid != root.uuid else { return "" }
        let tree = repository.projectTree(root)
        return Self.node(page.uuid, in: tree).map { $0.path + "/" }
    }

    private func writeReadme() {
        guard let readme = repository.writeReadme(for: root) else { return }
        Sounds.play(.create)
        appModel.open(readme)
    }

    private func trash(_ page: Page) {
        appModel.leave(pageIDs: page.subtreeIDs)
        Sounds.delete()
        withAnimation(reduceMotion ? nil : Theme.Motion.standard) { repository.trash(page) }
    }

    private func tap(_ node: ProjectNode) {
        if node.isFolder {
            withAnimation(reduceMotion ? nil : Theme.Motion.standard) {
                if collapsed.contains(node.id) { collapsed.remove(node.id) } else { collapsed.insert(node.id) }
            }
        } else {
            appModel.open(node.page)
        }
    }

    // MARK: - Tree

    private struct VisibleRow {
        let node: ProjectNode
        let depth: Int
    }

    private func visibleRows(_ nodes: [ProjectNode], baseDepth: Int) -> [VisibleRow] {
        var rows: [VisibleRow] = []
        func walk(_ nodes: [ProjectNode]) {
            for node in nodes {
                rows.append(VisibleRow(node: node, depth: node.depth - baseDepth))
                if node.isFolder, !collapsed.contains(node.id) { walk(node.children) }
            }
        }
        walk(nodes)
        return rows
    }

    private static func node(_ id: UUID, in nodes: [ProjectNode]) -> ProjectNode? {
        for node in nodes {
            if node.id == id { return node }
            if let found = node.children.isEmpty ? nil : self.node(id, in: node.children) { return found }
        }
        return nil
    }

    /// Changes when a file is added, renamed, moved or edited, so the summary is made again.
    private func signature(_ tree: [ProjectNode]) -> Int {
        var hasher = Hasher()
        for node in tree.flatMap(\.flattened) {
            hasher.combine(node.id)
            hasher.combine(node.path)
            hasher.combine(node.page.updatedAt)
        }
        return hasher.finalize()
    }
}

// MARK: - Legend

/// Each language with its dot and share: Swift 86 %  Markdown 14 %.
private struct LanguageLegend: View {
    let languages: [ProjectSummary.Language]

    var body: some View {
        let total = max(1, languages.reduce(0) { $0 + $1.lines })
        ViewThatFits(in: .horizontal) {
            row(Array(languages.prefix(5)), total: total)
            row(Array(languages.prefix(3)), total: total)
            row(Array(languages.prefix(1)), total: total)
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(Theme.graphite)
    }

    private func row(_ shown: [ProjectSummary.Language], total: Int) -> some View {
        HStack(spacing: Theme.Space.m) {
            ForEach(shown) { language in
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color(fileTint: language.tint))
                        .frame(width: 7, height: 7)
                    Text(verbatim: language.label)
                        .foregroundStyle(Theme.ink2)
                    Text(verbatim: Self.percent(language.lines, of: total))
                }
                .fixedSize()
            }
        }
    }

    private static func percent(_ lines: Int, of total: Int) -> String {
        let share = Double(lines) / Double(total)
        return share < 0.01 ? "<1 %" : "\(Int((share * 100).rounded())) %"
    }
}

// MARK: - Row

/// One file or folder: its symbol in its language's color, its name with the extension set back,
/// and its line count; with the map on, what it declares and uses.
private struct ProjectTreeRow: View {
    let node: ProjectNode
    let depth: Int
    let file: ProjectIndex.File?
    let isCollapsed: Bool
    let showsMap: Bool
    let onTap: () -> Void
    let onNewFile: () -> Void
    let onTrash: () -> Void

    private static let indent: CGFloat = 20
    private static let iconWidth: CGFloat = 22

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: Theme.Space.s) {
                    leading
                    FileNameText(name: node.name, type: node.fileType)
                        .font(.jfBody)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: Theme.Space.s)
                    trailing
                }
                if showsMap, let file, !node.isFolder, !mapLine(file).isEmpty {
                    Text(verbatim: mapLine(file))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(2)
                        .padding(.leading, Self.iconWidth + Theme.Space.s)
                        .transition(.opacity.combined(with: .offset(y: -3)))
                }
            }
            .padding(.vertical, 7)
            .padding(.leading, CGFloat(depth) * Self.indent)
            .background(alignment: .leading) { guides }
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .contextMenu {
            if node.isFolder {
                Button(action: onNewFile) { Label("New File Here", glyph: .filePlus) }
            } else {
                Button(action: onTap) { Label("Open", glyph: .arrowUpRight) }
                Button {
                    Clipboard.copy(node.path)
                } label: {
                    Label("Copy Path", glyph: .copy)
                }
            }
            Divider()
            Button(role: .destructive, action: onTrash) { Label("Move to Trash", glyph: .trash) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: node.path))
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(node.isFolder ? Text(isCollapsed ? "Shows its files" : "Hides its files") : Text("Opens the file"))
    }

    @ViewBuilder
    private var leading: some View {
        if node.isFolder {
            ChatSymbol("folder", size: 18.75)
                .foregroundStyle(Theme.graphite)
                .frame(width: Self.iconWidth)
        } else {
            FileSymbol(type: node.fileType, size: 15)
                .frame(width: Self.iconWidth)
        }
    }

    /// A folder says how much it holds while closed, and its arrow turns as it opens, as in
    /// Pages; a file says how many lines it has.
    @ViewBuilder
    private var trailing: some View {
        if node.isFolder {
            HStack(spacing: 5) {
                if isCollapsed {
                    Text(verbatim: "\(node.flattened.count - 1)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.graphite.opacity(0.8))
                        .transition(.opacity)
                }
                ChatSymbol("chevron.right", size: 13.75, weight: .semibold)
                    .foregroundStyle(Theme.graphite.opacity(0.6))
                    .rotationEffect(.degrees(isCollapsed ? 0 : 90))
            }
        } else if let file {
            Text(verbatim: "\(file.lines)")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(Theme.graphite.opacity(0.8))
                .contentTransition(.numericText())
        } else if case .file(let type) = node.role, type.kind == .image {
            ChatSymbol("photo", size: 14)
                .foregroundStyle(Theme.graphite.opacity(0.6))
        }
    }

    /// Fine lines down the middle of each level's folder icons, so what's inside what reads at a
    /// glance.
    private var guides: some View {
        Canvas { context, size in
            for level in 0..<depth {
                let x = CGFloat(level) * Self.indent + Self.iconWidth / 2
                context.fill(Path(CGRect(x: x - 0.5, y: 0, width: 1, height: size.height)), with: .color(Theme.line))
            }
        }
        .accessibilityHidden(true)
    }

    private func mapLine(_ file: ProjectIndex.File) -> String {
        let declared = file.symbols.filter { $0.kind != .heading }.prefix(4).map(\.signature)
        var parts: [String] = []
        if !declared.isEmpty { parts.append(declared.joined(separator: " · ")) }
        if !file.uses.isEmpty {
            parts.append("→ " + file.uses.prefix(3).map { ($0 as NSString).lastPathComponent }.joined(separator: ", "))
        }
        if parts.isEmpty, case let headings = file.symbols.filter({ $0.kind == .heading }), !headings.isEmpty {
            parts.append(headings.prefix(3).map(\.name).joined(separator: " · "))
        }
        return parts.joined(separator: "   ")
    }

    private var accessibilityValue: Text {
        if node.isFolder { return Text("Folder") }
        if let file { return Text("\(file.lines) lines") }
        return Text(verbatim: node.fileType?.label ?? "")
    }
}

/// A label with its words, or only its symbol where space is short (VoiceOver still reads it).
private struct CompactLabel: ViewModifier {
    let isCompact: Bool

    func body(content: Content) -> some View {
        if isCompact {
            content.labelStyle(.iconOnly)
        } else {
            content.labelStyle(.titleAndIcon)
        }
    }
}
