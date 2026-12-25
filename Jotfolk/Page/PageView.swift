import SwiftUI
import SwiftData
import PhotosUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// A page: icon, title, the block editor and subpages.
struct PageView: View {
    @Bindable var page: Page
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var editor: PageEditor
    @State private var photoItem: PhotosPickerItem?
    @State private var isPickingCoverPhoto = false
    @State private var coverPhotoItem: PhotosPickerItem?
    @State private var isPickingIcon = false
    /// The status bar and the bar's height, measured: a cover runs up under both.
    @State private var topInset: CGFloat = 0
    /// The title has scrolled out of sight.
    @State private var isTitlePast = false
    /// True once the cover has scrolled away under the bar.
    @State private var isPastCover = false
    @State private var moving: Page?
    @State private var isShowingTemplates = false
    @State private var isShowingHistory = false
    @State private var isSharing = false
    @State private var isPublishing = false
    /// What the menu asks of the spreadsheet on screen.
    @State private var sheetRequest: SheetRequest?
    #if os(iOS)
    @State private var paperRequest: PaperRequest?
    @State private var deckRequest: DeckRequest?
    #endif
    /// And of the database.
    @State private var databaseRequest: DatabaseRequest?
    #if os(iOS)
    /// And of the drawing.
    @State private var boardRequest: BoardRequest?
    /// And of the code.
    @State private var codeRequest: CodeRequest?
    /// And of the list.
    @State private var listRequest: ChecklistRequest?
    /// And of the project.
    @State private var projectRequest: ProjectRequest?
    #endif
    /// What a list or a project shows as, once the person says: a page to write around it, or itself.
    @State private var showsAsPage: Bool?
    /// Whether it was a list when it was opened: one that becomes one while it's written stays a page.
    @State private var openedAsList: Bool?
    @State private var isRenaming = false
    @State private var newTitle = ""
    /// A PDF or Markdown file of this page, ready to share.
    @State private var exported: ExportedFile?
    #if os(macOS)
    @State private var isSavingExport = false
    #endif
    /// Pages that link here, shown under the subpages.
    @State private var backlinks: [Page] = []
    @FocusState private var isTitleFocused: Bool
    /// Where the big title ends, in the scroll content; once it slides under the bar, the bar
    /// shows the title instead.

    init(page: Page) {
        self.page = page
        _editor = State(initialValue: PageEditor(page: page))
    }

    private var repository: PageRepository { PageRepository(context: modelContext) }
    /// The account's live channel: which other devices show this page.
    private var live: LiveSync? { AccountSpaces.shared.current?.sync.live }
    private var myUserID: String { CloudAccount.shared.session?.userID ?? "" }
    /// The shared page this one is in, if any.
    private var share: ShareInfo? { AccountSpaces.shared.current?.sync.share(of: page) }
    /// False in a page shared with this account to look at only.
    private var canEdit: Bool { share?.role.canEdit ?? true }
    /// This account's own page (not one someone else shared with it): only those go on the web.
    private var isOwnPage: Bool { share?.isMine ?? true }
    /// The top of a page someone else shared with this account.
    private var isSharedWithMeRoot: Bool { share.map { !$0.isMine && $0.rootPage == page.uuid } ?? false }

    /// The spreadsheet that is all this page holds: it's shown whole, with no page around it.
    private var spreadsheet: Block? {
        guard page.kind == .document, page.coverAssetUUID == nil, let first = editor.blocks.first, first.type == .sheet,
              editor.isOnlyContent(first), page.visibleChildren.isEmpty else { return nil }
        return first
    }

    /// The paper of a document like Word's: it's laid on sheets, or written across the screen.
    private var paper: Block? {
        #if os(iOS)
        guard page.kind == .document, showsAsPage != true else { return nil }
        return editor.blocks.first { $0.type == .paper }
        #else
        return nil
        #endif
    }

    /// The setup of a presentation: its slides take the whole screen.
    private var deck: Block? {
        #if os(iOS)
        guard page.kind == .document else { return nil }
        return editor.blocks.first { $0.type == .deck }
        #else
        return nil
        #endif
    }

    /// The drawing that is all this page holds, shown whole too. (The Mac shows drawings in
    /// their page: it doesn't draw.)
    private var wholeDrawing: Block? {
        #if os(iOS)
        guard page.kind == .document, page.coverAssetUUID == nil, let first = editor.blocks.first, first.type == .canvas, first.canvas != nil,
              editor.isOnlyContent(first), page.visibleChildren.isEmpty else { return nil }
        return first
        #else
        return nil
        #endif
    }

    /// The code of a page that is a file: it's written on the whole screen.
    private var wholeCode: Block? {
        #if os(iOS)
        guard page.kind == .document, page.coverAssetUUID == nil, page.visibleChildren.isEmpty, projectPlace.isCode else { return nil }
        let blocks = editor.blocks
        return blocks.count == 1 && blocks[0].type == .code ? blocks[0] : nil
        #else
        return nil
        #endif
    }

    /// Nothing but things to do, made as a list or not.
    private var canBeList: Bool {
        #if os(iOS)
        guard page.kind == .document, page.coverAssetUUID == nil, !page.isTemplate, page.fileType == nil, page.visibleChildren.isEmpty else { return false }
        let items = editor.blocks.map(\.checklistItem)
        return page.madeAs == .checklist ? Checklist.isList(items) : Checklist.readsAsList(items)
        #else
        return false
        #endif
    }

    private var isList: Bool {
        guard showsAsPage != true, page.madeAs == .checklist || openedAsList != false || showsAsPage == false else { return false }
        return canBeList
    }

    /// The code project, or the folder of one, that's shown whole. A page with files under what's
    /// written in it stays a page, with the way to them on top.
    private var project: Page? {
        #if os(iOS)
        guard showsAsPage != true, page.coverAssetUUID == nil, case let place = projectPlace, place.isFolder, let root = place.root,
              page.mark.isFolder || showsAsPage == false || repository.hasNoContent(page) else { return nil }
        return root
        #else
        return nil
        #endif
    }

    /// A spreadsheet, a database, a drawing, a file of code, a list or a project: it takes the whole screen, and is named from the bar.
    /// The bar says the page's name: it has no title in sight.
    private var showsName: Bool { isWhole || isTitlePast }

    private var isWhole: Bool { page.kind == .database || spreadsheet != nil || wholeDrawing != nil || wholeCode != nil || isList || project != nil || paper != nil || deck != nil }

    var body: some View {
        let spreadsheet = spreadsheet
        ScrollViewReader { proxy in
        Group {
            if let spreadsheet {
                SheetScreen(block: spreadsheet, editor: editor, canEdit: canEdit, request: $sheetRequest)
                    .id(spreadsheet.uuid)
            } else if let paper {
                #if os(iOS)
                PaperScreen(page: page, paper: paper, editor: editor, canEdit: canEdit, request: $paperRequest)
                    .id(page.uuid)
                #endif
            } else if let deck {
                #if os(iOS)
                DeckScreen(page: page, deck: deck, editor: editor, canEdit: canEdit, request: $deckRequest)
                    .id(page.uuid)
                #endif
            } else if let wholeDrawing {
                #if os(iOS)
                BoardScreen(block: wholeDrawing, editor: editor, canEdit: canEdit, request: $boardRequest)
                    .id(wholeDrawing.uuid)
                #endif
            } else if let wholeCode {
                #if os(iOS)
                CodeScreen(block: wholeCode, editor: editor, canEdit: canEdit, isFile: true, request: $codeRequest)
                    .id(wholeCode.uuid)
                #endif
            } else if page.kind == .database, let database = page.database {
                DatabaseScreen(page: page, database: database, canEdit: canEdit, request: $databaseRequest)
                    .id(database.uuid)
            } else if isList {
                #if os(iOS)
                ChecklistScreen(page: page, editor: editor, canEdit: canEdit, request: $listRequest)
                    .id(page.uuid)
                    .transition(.opacity)
                #endif
            } else if let project {
                #if os(iOS)
                ProjectScreen(root: project, folder: page, canEdit: canEdit, request: $projectRequest) { share($0) } onNotes: { showsAsPage = true }
                    .id(page.uuid)
                    .transition(.opacity)
                #endif
            } else {
                ScrollView {
                    scrollContent
                }
                .pullToSync()
                .transition(.opacity)
            }
        }
        // A list, a project or a page: the same thing seen another way.
        .animation(reduceMotion ? nil : Theme.Motion.standard, value: showsAsPage)
        // Asked for with the page already on screen (the bell beside it on iPad, a reminder's banner).
        .onChange(of: appModel.pendingCommentsPageID) { takePending() }
        .onChange(of: appModel.pendingBlock) { takePending() }
        // What was just done and can be taken back: a list and a project show it themselves.
        .overlay(alignment: .bottom) { if !isList, project == nil { UndoPill(offer: appModel.undo) } }
        .onAppear {
            takePending()
            openedAsList = openedAsList ?? canBeList
            live?.show(page.uuid)
            appModel.stage.register(editor, for: page.uuid)
            PageHistoryStore.shared.record(page, repository: repository, force: true)
            AccountSpaces.shared.current?.sync.published.renewIfOld(page, repository: repository)
        }
        .onDisappear {
            live?.show(nil, leaving: page.uuid)
            appModel.stage.unregister(editor, for: page.uuid)
            PageHistoryStore.shared.record(page, repository: repository, force: true)
            removeIfLeftBlank()
        }
        .onChange(of: page.updatedAt) {
            PageHistoryStore.shared.record(page, repository: repository, force: false)
            AccountSpaces.shared.current?.sync.published.pageChanged(page, repository: repository)
        }
        .photosPicker(isPresented: $isPickingCoverPhoto, selection: $coverPhotoItem, matching: .images)
        #if os(iOS)
        .sheet(item: $exported) { file in
            ShareSheet(url: file.url)
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
        }
        #else
        .fileExporter(
            isPresented: $isSavingExport,
            document: exported.map { ExportDocument(url: $0.url) },
            contentType: ExportDocument.contentType(for: exported?.url),
            defaultFilename: exported?.url.lastPathComponent
        ) { _ in exported = nil }
        #endif
        .onChange(of: coverPhotoItem) {
            guard let item = coverPhotoItem else { return }
            coverPhotoItem = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let prepared = ImageData.prepared(data) else { return }
                repository.setCover(page, imageData: prepared)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        #if os(iOS)
        // A cover runs to the top of the screen, under the status bar and the bar's buttons,
        // with no bar drawn over it.
        // No bar over the cover; once it has scrolled away, the system's soft edge comes back
        // so the page's words don't run into the clock.
        .scrollEdgeEffectHidden(hasCover && !isPastCover, for: .top)
        // Soft, like the chat's: a fade under the bar, never a line.
        .scrollEdgeEffectStyle(.soft, for: .top)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > PageCover.height - 8
        } action: { _, passed in
            isPastCover = passed
        }
        #endif
        .onChange(of: editor.focusedBlockID) {
            guard let id = editor.focusedBlockID else { return }
            withAnimation(Theme.Motion.quick) {
                proxy.scrollTo(id)
            }
        }
        .onChange(of: editor.agentScroll) {
            guard let id = editor.agentScroll else { return }
            editor.agentScroll = nil
            withAnimation(Theme.Motion.standard) { proxy.scrollTo(id, anchor: UnitPoint(x: 0.5, y: 0.42)) }
        }
        .onChange(of: editor.findScroll) {
            guard let id = editor.findScroll?.blockID else { return }
            withAnimation(Theme.Motion.standard) {
                proxy.scrollTo(id, anchor: .center)
            }
        }
        }
        // A page that's all sheet, table, drawing or code has no title to stand by.
        .overlay(alignment: .top) { if isWhole { Color.clear.frame(height: 90).agentPlace(.page(page.uuid)).allowsHitTesting(false) } }
        .background(Theme.page)
        #if os(iOS)
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { topInset = $0 }
        .toolbarBackgroundVisibility(hasCover ? .hidden : .automatic, for: .navigationBar)
        #endif
        .safeAreaInset(edge: .top) {
            if editor.isFinding {
                FindBar(editor: editor)
            }
        }
        .safeAreaInset(edge: .bottom) {
            Group {
                if editor.isSelecting {
                    SelectionBar(editor: editor)
                } else if !isWhole {
                    EditorToolbar(editor: editor)
                }
            }
            .animation(Theme.Motion.quick, value: editor.isEditing)
            .animation(Theme.Motion.quick, value: editor.tableCell == nil)
            .animation(Theme.Motion.quick, value: editor.isSelecting)
        }
        #if os(iOS)
        .toolbar(.hidden, for: .tabBar)
        #endif
        .navigationTitle(page.displayTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        // What its ⋯ menu offers, where the menu is.
        .overlay(alignment: .topTrailing) { Color.clear.frame(width: 44, height: 44).agentButtons(menuCommands).offset(x: -16, y: -48).allowsHitTesting(false) }
        #endif
        .toolbar { toolbar }
        #if os(iOS)
        // Every icon, from the mark in the bar.
        .sheet(isPresented: $isPickingIcon) {
            PageIconPicker(page: page) { isPickingIcon = false }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        #endif
        .sheet(item: $moving) { page in
            MovePageSheet(pages: [page])
        }
        .sheet(isPresented: $isShowingTemplates) {
            TemplatesSheet(page: page)
        }
        #if DEBUG
        .onAppear { openForScreenshots() }
        #endif
        .sheet(isPresented: $isShowingHistory) {
            PageHistorySheet(page: page)
        }
        .sheet(isPresented: $isPublishing) {
            PublishPageSheet(page: page)
        }
        .sheet(isPresented: $isSharing) {
            SharePageSheet(page: page)
        }
        .sheet(item: $editor.commentRequest) { request in
            CommentsSheet(page: page, start: request)
        }
        .alert("Rename", isPresented: $isRenaming) {
            TextField("Name", text: $newTitle)
            Button("Cancel", role: .cancel) {}
            Button("Save") { repository.rename(page, to: newTitle.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        .modifier(EditorSheets(editor: editor, photoItem: $photoItem))
        .focusedSceneValue(\.pageEditor, page.kind == .database ? nil : editor)
        .focusedSceneValue(\.pageActions, page.kind == .document ? PageCommandActions(
            duplicatePage: { duplicatePage() },
            newSubpage: {
                let child = repository.createPage(parent: page)
                appModel.expandedPages.insert(page.uuid)
                appModel.open(child)
            },
            showHistory: { isShowingHistory = true }
        ) : nil)
        .onAppear {
            // A meeting is there to be recorded: it takes its name by itself.
            if page.title.isEmpty, !isWhole, page.meetingBlock == nil { isTitleFocused = true }
        }
        .task(id: page.uuid) {
            backlinks = repository.backlinks(to: page)
        }
        .task(id: projectPlace.fileMode) {
            prepareFile(projectPlace)
        }
        .onChange(of: isList, initial: true) { _, isList in editor.isList = isList }
        .task(id: projectPlace.isCode) {
            editor.isCodeFile = projectPlace.isCode
        }
    }

    /// Everything that scrolls: cover, header, blocks, subpages and links here.
    private var scrollContent: some View {
        VStack(spacing: 0) {
        if let cover = repository.cover(of: page) {
            PageCover(
                page: page,
                asset: cover,
                extraHeight: coverExtraHeight,
                isPickingPhoto: $isPickingCoverPhoto,
                onPreset: { repository.setCover(page, preset: $0.rawValue) },
                onRemove: { withAnimation(Theme.Motion.quick) { repository.removeCover(page) } }
            )
            // Up under the status bar and the bar: the scroll view runs beneath them.
            .padding(.top, -coverExtraHeight)
            .transition(.opacity)
        }
        VStack(alignment: .leading, spacing: 0) {
            breadcrumb
            #if os(iOS)
            // Once it has gone up, the bar says it, with the page's mark.
            titleField
                .padding(.top, page.coverAssetUUID == nil ? Theme.Space.l : Theme.Space.m)
                .jfArrival(entrance(1), rise: 8, blur: false)
                .disabled(!canEdit)
                .onGeometryChange(for: Bool.self) { $0.frame(in: .global).maxY < topInset + 6 } action: { isTitlePast = $0 }
            #else
            iconButton
                .padding(.top, page.coverAssetUUID == nil ? Theme.Space.xl : Theme.Space.l)
                .padding(.bottom, Theme.Space.m)
                .jfArrival(0, rise: 6)
                .disabled(!canEdit)
            titleField
                .jfArrival(entrance(1), rise: 8, blur: false)
                .disabled(!canEdit)
            #endif
            metaLine
                .jfArrival(entrance(2), rise: 6)
            let place = projectPlace
            if place.isFolder, page.kind == .document {
                ProjectLink(count: repository.projectFiles(page).count) { showsAsPage = false }
                    .padding(.top, Theme.Space.l)
            }
            if let mode = place.fileMode {
                ProjectFileHeader(page: page, mode: mode, isSplit: place.isSplit) {
                    withAnimation(Theme.Motion.standard) { repository.mergeIntoOneFile(page) }
                }
                .padding(.top, Theme.Space.xl)
                .jfArrival(entrance(3), rise: 6)
            }
            if let share, !share.role.canEdit {
                SharedPageBanner(share: share)
                    .padding(.top, Theme.Space.m)
            }
            Group {
            if page.kind == .row, page.isTemplate, let database = page.rowOf {
                TemplateBanner(template: page, database: database)
                    .padding(.top, Theme.Space.m)
            }
            if page.kind == .row, let database = page.rowOf {
                RowProperties(row: page, database: database)
                    .padding(.top, Theme.Space.l)
            }
            content(place)
                .codeFileSheet(place.isCode)
                .padding(.top, place.fileMode != nil ? Theme.Space.s : (place.isFolder ? Theme.Space.l : Theme.Space.m))
                .jfArrival(entrance(3), rise: 12, blur: false)
            // A project's files are its panel; a file has no subpages.
            if page.kind == .document, !place.isFolder, place.fileMode == nil {
                subpages
                    .padding(.top, Theme.Space.xxl)
            }
            }
            .disabled(!canEdit)
            if !backlinks.isEmpty {
                linkedFrom
                    .padding(.top, Theme.Space.xl)
            }
        }
        .frame(maxWidth: Theme.readingWidth, alignment: .leading)
        .padding(.horizontal, Theme.Space.edge)
        .padding(.bottom, Theme.Space.xxxl)
        .frame(maxWidth: .infinity)
        }
        .coordinateSpace(.named(Self.space))
    }

    /// On the phone a page grows out of its card or slides in, and that's its entrance: its words
    /// are already there. Where it's simply shown, they come in one after another.
    private func entrance(_ place: Int) -> Int { appModel.usesTabs ? Theme.Motion.staggerLimit + 1 : place }

    /// Leaves the page, and only then does it go: it shrinks back to its card while that's still
    /// there, and it can be taken back from where one lands.
    private func moveToTrash() {
        let page = page, repository = repository, appModel = appModel
        Sounds.delete()
        appModel.leave(pageIDs: page.subtreeIDs)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            // One left blank goes by itself.
            guard !page.isDeleted else { return }
            withAnimation(Theme.Motion.standard) { repository.trash(page) }
            appModel.undo.offer("Moved to the trash") { repository.restore(page) }
        }
    }

    /// What the bell or a reminder came here for: the page's comments, or one of its to-dos. Once
    /// the page is in place, so one movement ends before the next begins.
    private func takePending() {
        let wantsComments = appModel.pendingCommentsPageID == page.uuid
        let block = appModel.pendingBlock.flatMap { $0.page == page.uuid ? $0.block : nil }
        guard wantsComments || block != nil else { return }
        if wantsComments { appModel.pendingCommentsPageID = nil }
        if block != nil { appModel.pendingBlock = nil }
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            if wantsComments { editor.commentRequest = .init() }
            if let block { editor.agentScroll = block }
        }
    }

    #if DEBUG
    /// Screenshots: `-pageSheet templates|history|comments|share|publish|move` opens that sheet.
    private func openForScreenshots() {
        let arguments = ProcessInfo.processInfo.arguments
        // `-pageWriting` puts the caret at the end, with the bar above the keyboard;
        // `-pageSlash` also opens the `/` menu there.
        if arguments.contains("-pageWriting") || arguments.contains("-pageSlash") {
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                editor.continueAtEnd()
                if arguments.contains("-pageSlash") {
                    try? await Task.sleep(for: .seconds(0.6))
                    editor.debugOpenSlash()
                }
            }
        }
        // `-pageSelect`: picking blocks, with the second and third picked.
        if arguments.contains("-pageSelect") {
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                let blocks = editor.blocks
                guard blocks.count > 2 else { return }
                editor.beginSelecting(with: blocks[1])
                editor.toggleSelected(blocks[2])
            }
        }
        guard let index = arguments.firstIndex(of: "-pageSheet"), index + 1 < arguments.count else { return }
        switch arguments[index + 1] {
        case "templates": isShowingTemplates = true
        case "history": Task { try? await Task.sleep(for: .seconds(1)); isShowingHistory = true }
        case "comments": editor.commentRequest = .init()
        case "share": isSharing = true
        case "publish": isPublishing = true
        case "move": moving = page
        default: break
        }
    }
    #endif

    // MARK: - Header

    private static let space = "page.content"

    /// The pages this one sits in, small and quiet above its icon: the title below already
    /// names this page, so the path stops at its parent.
    @ViewBuilder
    private var breadcrumb: some View {
        let ancestors = page.ancestors
        if !ancestors.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(Array(ancestors.enumerated()), id: \.element.id) { index, ancestor in
                        if index > 0 {
                            ChatSymbol("chevron.right", size: 11.25, weight: .semibold)
                                .foregroundStyle(Theme.graphite.opacity(0.6))
                        }
                        Button(ancestor.displayTitle) { appModel.leaveFolder(to: ancestor) }
                            .buttonStyle(.pressable)
                    }
                }
                .font(.footnote)
                .foregroundStyle(Theme.graphite)
                .lineLimit(1)
            }
            .scrollClipDisabled()
            .padding(.top, Theme.Space.m)
        }
    }

    /// Who else has it open, comments, the web mark and saving; nothing of it, no line. When it was
    /// edited is in its menu.
    private var metaLine: some View {
        HStack(spacing: Theme.Space.s) {
            if let live, let share, case let people = live.people(on: page.uuid, share: share.id, me: myUserID), !people.isEmpty {
                HereNow(people: people)
                    .transition(.opacity)
            } else if let live, !live.devices(on: page.uuid).isEmpty {
                AlsoOpen(devices: live.devices(on: page.uuid))
                    .transition(.opacity)
            }
            if let sync = AccountSpaces.shared.current?.sync {
                if case let count = sync.comments.openCount(on: page.uuid), count > 0 {
                    CommentCount(count: count) { editor.commentRequest = .init() }
                }
                if isOwnPage, sync.published.slugs[page.uuid] != nil {
                    PublishedMark { isPublishing = true }
                        .transition(.opacity)
                }
                SavedMark(sync: sync)
            }
        }
        .font(.footnote)
        .foregroundStyle(Theme.graphite)
        .padding(.top, Theme.Space.xs)
        .animation(Theme.Motion.gentle, value: live?.devices(on: page.uuid))
    }

    /// A cover of its own, drawn edge to edge from the top of the screen.
    private var hasCover: Bool { page.coverAssetUUID != nil && page.kind != .database }

    /// How much taller the cover is than its own height: the part under the status bar and
    /// the bar, so what shows below them stays the same.
    private var coverExtraHeight: CGFloat {
        #if os(iOS)
        topInset
        #else
        0
        #endif
    }

    private var iconButton: some View {
        Button {
            isPickingIcon = true
        } label: {
            // The page's mark, bare on the paper: nothing painted behind it, so an icon or an
            // emoji always reads crisp and true. A new icon settles in with a small spring.
            PageGlyph(page: page, size: 40)
                .foregroundStyle(Theme.ink)
                .id(page.icon)
                .transition(AnyTransition.scale(scale: 0.7).combined(with: .opacity).animation(Theme.Motion.lively))
                .frame(width: 48, height: 48, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .help(Text("Change Icon"))
        .accessibilityLabel(Text("Change Icon"))
        .popover(isPresented: $isPickingIcon) {
            PageIconPicker(page: page) { isPickingIcon = false }
            .presentationCompactAdaptation(.popover)
        }
    }

    /// The page's own commands that open something for the person to see or finish: agents have
    /// tools of their own for the rest.
    private var menuCommands: [AgentCommand] {
        var all = [
            AgentCommand("Share…") { isSharing = true },
            AgentCommand("Comments") { editor.commentRequest = .init() },
        ]
        if isOwnPage { all.append(AgentCommand("Publish to Web…") { isPublishing = true }) }
        #if os(iOS)
        if project != nil {
            all += [AgentCommand("History") { projectRequest = .history }, AgentCommand("Export") { projectRequest = .archive }, AgentCommand("Write the README") { projectRequest = .readme }]
        }
        #endif
        guard !isWhole else { return all }
        all += [
            AgentCommand("Find in Page") { withAnimation(Theme.Motion.quick) { editor.beginFinding() } },
            AgentCommand("PDF") { export(.pdf) },
            AgentCommand("Markdown") { export(.markdown) },
        ]
        if canEdit {
            all += [
                AgentCommand("Page History") { isShowingHistory = true },
                AgentCommand("Use a Template…") { isShowingTemplates = true },
                AgentCommand("Change Icon") { isPickingIcon = true },
            ]
        }
        return all
    }

    private var titleField: some View {
        TextField("Untitled", text: titleBinding, axis: .vertical)
            .jfText(.pageTitle)
            .agentPlace(.page(page.uuid))
            .foregroundStyle(Theme.ink)
            .textFieldStyle(.plain)
            .focused($isTitleFocused)
            .onSubmit {
                isTitleFocused = false
                editor.startWriting()
            }
    }

    /// Titles are single-line: a typed return ends editing instead of adding a line.
    private var titleBinding: Binding<String> {
        Binding(
            get: { page.title },
            set: { newValue in
                if newValue.contains("\n") {
                    repository.rename(page, to: newValue.replacingOccurrences(of: "\n", with: ""))
                    isTitleFocused = false
                    editor.startWriting()
                } else {
                    repository.rename(page, to: newValue)
                }
            }
        )
    }

    // MARK: - Content

    @ViewBuilder
    private func content(_ place: ProjectPlace) -> some View {
        let rows = editor.visibleRows
        VStack(alignment: .leading, spacing: 0) {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(rows) { row in
                BlockRow(block: row.block, number: row.number, editor: editor)
                    .agentPlace(.block(row.block.uuid, in: page.uuid))
                    .transition(.jfBlock)
            }
        }
        // New blocks unfold into place and the ones below slide down to make room.
        .animation(reduceMotion ? nil : Theme.Motion.standard, value: rows.map(\.id))
        // While picking blocks, the text steps aside to give the circles their own column,
        // as a list does in Mail.
        .padding(.leading, editor.isSelecting ? 30 : 0)
        .animation(Theme.Motion.standard, value: editor.isSelecting)
        // Tapping below the text keeps writing at the end, like a sheet of paper.
        ZStack(alignment: .topLeading) {
            Color.clear.agentPlace(.end(of: page.uuid))
            if rows.isEmpty, !place.isCode {
                Group {
                    if place.isFolder {
                        Text("Notes about this project")
                    } else {
                        Text("Start writing, or type # for a heading")
                    }
                }
                .font(.jfBody)
                .foregroundStyle(Theme.graphite.opacity(0.7))
            }
        }
        .frame(maxWidth: .infinity, minHeight: place.isCode ? 28 : (rows.isEmpty ? (place.isFolder ? 60 : 120) : 80))
        .contentShape(.rect)
        .onTapGesture {
            guard !editor.isSelecting else { return }
            // In a code file a tap below the code goes on writing at its end.
            if place.isCode, let code = editor.blocks.last(where: { $0.type == .code }) {
                editor.focus(code, caret: code.plainText.utf16.count)
            } else {
                editor.continueAtEnd()
            }
        }
        if isBlank, page.kind == .document, place.root == nil, place.fileMode == nil {
            TemplateSuggestions(page: page) { isShowingTemplates = true }
                .transition(.opacity)
        }
        }
    }

    /// Where the page sits among code projects: the project itself or one of its folders (the
    /// panel shows), or a file (its code is the page).
    struct ProjectPlace {
        var root: Page?
        var isFolder = false
        var fileMode: PageFileMode?
        var isSplit = false

        var isCode: Bool {
            if case .code = fileMode, !isSplit { return true }
            return false
        }
    }

    private var projectPlace: ProjectPlace {
        guard page.kind == .document, !page.isTrashed else { return ProjectPlace() }
        let repository = repository
        let root = repository.projectRoot(of: page)
        var place = ProjectPlace(root: root)
        if let type = repository.fileType(of: page) {
            switch type.kind {
            case .markdown:
                place.fileMode = .document(type)
            case .image:
                break
            case .code, .text:
                // Outside a project, a page named like a file is a file only while it's just code.
                if root != nil || repository.isSingleFile(page) {
                    place.fileMode = .code(type)
                    place.isSplit = !repository.isSingleFile(page)
                }
            }
        } else if let root, root.uuid == page.uuid || !page.visibleChildren.isEmpty {
            place.isFolder = true
        }
        return place
    }

    /// An empty code file starts as one code block in its language, ready to type into.
    private func prepareFile(_ place: ProjectPlace) {
        guard case .code(let type)? = place.fileMode, canEdit, place.root != nil || place.isCode || place.isSplit else { return }
        var blocks = page.orderedBlocks
        // Empty lines left under the code (a tap below it, before files were files) go away.
        let code = blocks.filter { $0.type == .code }
        if code.count == 1, blocks.count > 1, blocks.allSatisfy({ $0.type == .code || ($0.type == .paragraph && $0.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }) {
            for block in blocks where block.type != .code { repository.deleteBlock(block) }
            blocks = code
        }
        if blocks.isEmpty || repository.hasNoContent(page) {
            repository.setText(ofFile: page, "")
        } else if blocks.count == 1, blocks[0].type == .code, blocks[0].codeLanguage == nil, let language = type.language {
            repository.setCodeLanguage(blocks[0], language)
        }
    }

    /// A project's ZIP or Swift Playgrounds package, ready to share or save.
    private func share(_ archive: ProjectArchive) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Export-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(archive.filename)
        guard (try? archive.data.write(to: url)) != nil else { return }
        exported = ExportedFile(url: url)
        Sounds.play(.create)
        #if os(macOS)
        isSavingExport = true
        #endif
    }

    /// A new page left without writing anything is removed, once it's no longer on screen
    /// or in a stack to go back to (switching tabs keeps it).
    private func removeIfLeftBlank() {
        let page = page
        let context = modelContext
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !page.isDeleted, !appModel.isShowing(pageID: page.uuid) else { return }
            if PageRepository(context: context).removeIfBlank(page) {
                appModel.expandedPages.remove(page.uuid)
            }
        }
    }

    /// No content yet (at most one empty line), so templates are worth offering.
    private var isBlank: Bool {
        let blocks = editor.blocks
        return blocks.count <= 1 && blocks.allSatisfy { $0.type == .paragraph && $0.plainText.isEmpty }
    }

    @ViewBuilder
    private var subpages: some View {
        // Databases and subpages shown in the page already appear in place, as in Notion.
        let embedded = Set(editor.blocks.filter { $0.type == .databaseEmbed || $0.type == .pageLink }.compactMap(\.linkedPageID))
        let children = page.visibleChildren.filter { !embedded.contains($0.uuid) }
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if !children.isEmpty {
                // Quiet lines on the page, as in Pages, not cards.
                HStack {
                    InkSectionLabel("Subpages", paint: .sky)
                    Spacer()
                    if page.isFolder {
                        Button { appModel.openFolder(page) } label: {
                            HStack(spacing: 6) {
                                FolderFace(paint: page.gouache, size: 20)
                                Text("Open as Folder").font(.jfSecondary).foregroundStyle(Theme.graphite)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.pressable)
                    }
                }
                PageLines(pages: children) { appModel.open($0) }
            }
            Button {
                let child = repository.createPage(parent: page)
                appModel.expandedPages.insert(page.uuid)
                appModel.open(child)
            } label: {
                Label("Add a subpage", glyph: .plus)
                    .foregroundStyle(Theme.graphite)
            }
            .buttonStyle(.pressable)
            .padding(.top, Theme.Space.xs)
        }
    }

    private func export(_ format: PageExport.Format) {
        editor.dismissKeyboard()
        Task {
            guard let url = try? await PageExport.file(for: page, format: format, repository: repository) else { return }
            exported = ExportedFile(url: url)
            #if os(macOS)
            isSavingExport = true
            #endif
        }
    }

    /// Every page that links to this one, to go back the way a link came.
    private var linkedFrom: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            InkSectionLabel("Linked from", paint: .sky)
            PageLines(pages: backlinks) { appModel.open($0) }
        }
    }

    /// A copy of this page (with its subpages) right after it, opened.
    func duplicatePage() {
        let copy = repository.duplicate(page, title: String(localized: "\(page.displayTitle) (copy)"))
        appModel.open(copy)
    }

    private var barTitle: String {
        guard page.title.isEmpty, isWhole else { return page.displayTitle }
        if wholeDrawing != nil { return String(localized: "New Drawing") }
        if isList { return String(localized: "New List") }
        return page.kind == .database ? String(localized: "New Database") : String(localized: "New Spreadsheet")
    }

    private func rename() {
        newTitle = page.title
        isRenaming = true
    }

    @ViewBuilder
    private var pageMenu: some View {
        // What's reached for most, side by side; then writing, the page itself, and where it goes.
        ControlGroup {
            Button { isSharing = true } label: { Label("Share", glyph: .users) }
            Button { editor.commentRequest = .init() } label: { Label("Comments", glyph: .message) }
            if canEdit, !isSharedWithMeRoot {
                Button { repository.setFavorite(page, !page.isFavorite) } label: { 
                    if page.isFavorite { Label("Favorite", systemImage: "star.fill") } else { Label("Favorite", glyph: .star) }
                }
                .accessibilityLabel(Text(page.isFavorite ? "Remove from Favorites" : "Add to Favorites"))
            }
        }
        Section {
            if canEdit {
                Button {
                    let child = repository.createPage(parent: page)
                    appModel.expandedPages.insert(page.uuid)
                    appModel.open(child)
                } label: { Label("New Subpage", glyph: .plus) }
            }
            Button { withAnimation(Theme.Motion.quick) { editor.beginFinding() } } label: { Label("Find in Page", glyph: .searchSoft) }
            if canEdit, page.kind == .document {
                Button { withAnimation(Theme.Motion.quick) { editor.beginSelecting() } } label: { Label("Select Blocks", glyph: .lasso) }
                    .disabled(editor.blocks.isEmpty)
            }
            // Only when some block still shows "## " or "**" as text, as older answers from
            // Jot or pasted notes can leave it.
            if canEdit, page.kind == .document, repository.hasMarkdown(in: page) {
                Button { withAnimation(Theme.Motion.quick) { _ = repository.convertMarkdown(in: page) } } label: { Label("Fix Markdown Formatting", glyph: .pilcrow) }
            }
        }
        Section {
            if canEdit, page.coverAssetUUID == nil {
                Menu {
                    CoverMenuItems(isPickingPhoto: $isPickingCoverPhoto) { preset in
                        withAnimation(Theme.Motion.quick) { repository.setCover(page, preset: preset.rawValue) }
                    }
                } label: { Label("Add Cover", glyph: .image) }
            }
            // On a page already begun a template would only pile up under it.
            if canEdit, page.kind == .document, isBlank {
                Button { isShowingTemplates = true } label: { Label("Use a Template…", glyph: .layout) }
            }
            // When it was edited goes with its history: the system drops a title over buttons in a row.
            let edited = Text("Edited \(page.updatedAt, format: .relative(presentation: .named))")
            if canEdit {
                Button { isShowingHistory = true } label: {
                    Label("History", glyph: .clock)
                    edited
                }
            } else {
                edited
            }
        }
        Section {
            if isOwnPage {
                Button { isPublishing = true } label: { Label("Publish to Web…", glyph: .globe) }
            }
            Menu {
                Button { export(.pdf) } label: { Label("PDF", glyph: .fileText) }
                Button { export(.docx) } label: { Label("Word", glyph: .paperSheet) }
                Button { export(.markdown) } label: { Label("Markdown", glyph: .code) }
            } label: { Label("Export", glyph: .upload) }
            if canEdit, page.kind == .document {
                Button { duplicatePage() } label: { Label("Duplicate", glyph: .copy) }
                #if os(iOS)
                // Its blocks stay as they are, laid on sheets.
                if !projectPlace.isFolder, projectPlace.fileMode == nil {
                    Button { withAnimation(Theme.Motion.standard) { _ = repository.layOnPaper(page); showsAsPage = nil } } label: { Label("Turn into a Document", glyph: .paperSheet) }
                }
                #endif
            }
            // The top of a page shared with this account stays where its owner put it; leaving it is
            // in Share.
            if canEdit, !isSharedWithMeRoot {
                Button { moving = page } label: { Label("Move To…", glyph: .arrowRight) }
                Button(role: .destructive, action: moveToTrash) { Label("Move to Trash", glyph: .trash) }
            }
        }
    }

    @ViewBuilder
    private var sharingMenu: some View {
        Button { isSharing = true } label: { Label("Share…", glyph: .users) }
        if isOwnPage {
            Button { isPublishing = true } label: { Label("Publish to Web…", glyph: .globe) }
        }
        Button { editor.commentRequest = .init() } label: { Label("Comments", glyph: .message) }
    }

    /// What's done with any page that's shown whole, whatever is in it.
    @ViewBuilder
    private var keepingMenu: some View {
        if canEdit {
            Section {
                if !isSharedWithMeRoot {
                    Button { repository.setFavorite(page, !page.isFavorite) } label: {
                        Label(page.isFavorite ? "Remove from Favorites" : "Add to Favorites", glyph: .star)
                    }
                }
                Button { duplicatePage() } label: { Label("Duplicate", glyph: .copy) }
                Button { isShowingHistory = true } label: { Label("Page History", glyph: .clock) }
                if !isSharedWithMeRoot {
                    Button { moving = page } label: { Label("Move To…", glyph: .arrowRight) }
                    Button(role: .destructive) {
                        moveToTrash()
                    } label: { Label("Move to Trash", glyph: .trash) }
                }
            }
        }
    }

    /// What a code project offers, besides what's on its screen.
    @ViewBuilder
    private func projectMenu(_ root: Page) -> some View {
        #if os(iOS)
        Section {
            Button { projectRequest = .map } label: { Label("What's in Each File", glyph: .list) }
            Button { projectRequest = .history } label: { Label("History", glyph: .clock) }
            Menu {
                Button { projectRequest = .archive } label: { Label("ZIP Archive", glyph: .archive) }
                if repository.projectFiles(root).contains(where: { $0.fileType?.language == .swift }) {
                    Button { projectRequest = .playground } label: { Label("Swift Playgrounds", glyph: .code) }
                }
            } label: { Label("Export", glyph: .upload) }
            if canEdit { Button { projectRequest = .readme } label: { Label("Write the README", glyph: .book) } }
        }
        if canEdit {
            Section {
                Button { rename() } label: { Label("Rename", glyph: .type) }
                Button { isPickingIcon = true } label: { Label("Change Icon", glyph: .image) }
                Button { showsAsPage = true } label: { Label("Notes About It", glyph: .fileText) }
            }
        }
        #endif
        Section { sharingMenu }
        if canEdit, !isSharedWithMeRoot {
            Section {
                Button { repository.setFavorite(page, !page.isFavorite) } label: { Label(page.isFavorite ? "Remove from Favorites" : "Add to Favorites", glyph: .star) }
                Button { duplicatePage() } label: { Label("Duplicate", glyph: .copy) }
                Button { moving = page } label: { Label("Move To…", glyph: .arrowRight) }
                Button(role: .destructive) {
                    moveToTrash()
                } label: { Label("Move to Trash", glyph: .trash) }
            }
        }
    }

    /// What a list offers.
    @ViewBuilder
    private var listMenu: some View {
        #if os(iOS)
        if canEdit {
            let tally = Checklist.tally(editor.blocks.map(\.checklistItem))
            Section {
                Button { listRequest = .newSection } label: { Label("New Section", glyph: .plus) }
                Menu {
                    Button { listRequest = .sort(.date) } label: { Label("Date", glyph: .calendar) }
                    Button { listRequest = .sort(.priority) } label: { Label("Priority", glyph: .flag) }
                    Button { listRequest = .sort(.name) } label: { Label("Name", glyph: .type) }
                } label: { Label("Sort By", glyph: .sort) }
                if tally.done > 0 {
                    Button { listRequest = .startOver } label: { Label("Start Over", glyph: .sync) }
                    Button(role: .destructive) { listRequest = .clearDone } label: { Label("Delete What's Done", glyph: .trash) }
                }
            }
            Section {
                Button { rename() } label: { Label("Rename", glyph: .type) }
                Button { isPickingIcon = true } label: { Label("Change Icon", glyph: .image) }
                Button { showsAsPage = true } label: { Label("Open as Page", glyph: .fileText) }
            }
        }
        #endif
        Section {
            Menu {
                Button { export(.pdf) } label: { Label("PDF", glyph: .fileText) }
                Button { export(.markdown) } label: { Label("Markdown", glyph: .code) }
            } label: {
                Label("Export", glyph: .upload)
            }
            sharingMenu
        }
        keepingMenu
    }

    /// What a spreadsheet offers: nothing about blocks, covers or subpages.
    @ViewBuilder
    private func sheetMenu(_ sheet: Block) -> some View {
        Button { sheetRequest = .find } label: { Label("Find in Sheet", glyph: .searchSoft) }
        if canEdit {
            Button { rename() } label: { Label("Rename", glyph: .type) }
            Button { isPickingIcon = true } label: { Label("Change Icon", glyph: .image) }
        }
        Section {
            if canEdit {
                Button { sheetRequest = .importFile } label: { Label("Import Excel or CSV…", glyph: .filePlus) }
            }
            Menu {
                Button { exportSheet(sheet, as: "xlsx") } label: { Label("Excel", glyph: .spreadsheet) }
                Button { exportSheet(sheet, as: "csv") } label: { Label("CSV", glyph: .table) }
                Button { export(.pdf) } label: { Label("PDF", glyph: .fileText) }
                Button { export(.markdown) } label: { Label("Markdown", glyph: .code) }
            } label: {
                Label("Export", glyph: .upload)
            }
            let sheets = sheet.workbook.sheets
            if sheets.count == 1 {
                Button { makeDatabase(from: sheet, sheet: 0) } label: { Label("Make a Database", glyph: .layoutList) }
            } else {
                Menu {
                    ForEach(sheets.indices, id: \.self) { index in
                        Button { makeDatabase(from: sheet, sheet: index) } label: { Text(verbatim: sheets[index].name) }
                    }
                } label: { Label("Make a Database", glyph: .layoutList) }
            }
        }
        Section { sharingMenu }
        keepingMenu
    }

    #if os(iOS)
    /// What a document on paper offers.
    @ViewBuilder
    private var paperMenu: some View {
        Button { paperRequest = .find } label: { Label("Find in Document", glyph: .searchSoft) }
        if canEdit {
            Button { paperRequest = .setup } label: { Label("Paper and Margins…", glyph: .settings) }
            Button { rename() } label: { Label("Rename", glyph: .type) }
            Button { isPickingIcon = true } label: { Label("Change Icon", glyph: .image) }
        }
        Section {
            if canEdit {
                Button { paperRequest = .importFile } label: { Label("Import from Word…", glyph: .filePlus) }
            }
            Menu {
                Button { export(.docx) } label: { Label("Word", glyph: .paperSheet) }
                Button { export(.pdf) } label: { Label("PDF", glyph: .fileText) }
                Button { export(.markdown) } label: { Label("Markdown", glyph: .code) }
            } label: { Label("Export", glyph: .upload) }
            Button { paperRequest = .print } label: { Label("Print…", glyph: .file) }
            if canEdit {
                Button { repository.takeOffPaper(page) } label: { Label("Turn into a Page", glyph: .fileText) }
            }
        }
        Section { sharingMenu }
        keepingMenu
    }

    /// What a presentation offers.
    @ViewBuilder
    private var deckMenu: some View {
        Button { deckRequest = .present } label: { Label("Present", glyph: .play) }
        if canEdit {
            Button { deckRequest = .setup } label: { Label("Theme and Size…", glyph: .palette) }
            Button { rename() } label: { Label("Rename", glyph: .type) }
            Button { isPickingIcon = true } label: { Label("Change Icon", glyph: .image) }
        }
        Section {
            if canEdit {
                Button { deckRequest = .importFile } label: { Label("Import from PowerPoint…", glyph: .filePlus) }
            }
            Menu {
                Button { export(.pptx) } label: { Label("PowerPoint", glyph: .slides) }
                Button { export(.pdf) } label: { Label("PDF", glyph: .fileText) }
                Button { export(.markdown) } label: { Label("Markdown", glyph: .code) }
            } label: { Label("Export", glyph: .upload) }
        }
        Section { sharingMenu }
        keepingMenu
    }

    /// What a file of code offers.
    @ViewBuilder
    private func codeMenu(_ block: Block) -> some View {
        CodeMenuItems(canEdit: canEdit, isNote: [.javascript, .python].contains(block.effectiveCodeLanguage) && projectPlace.root == nil) { codeRequest = $0 }
        Section {
            Button { Clipboard.copy(block.plainText) } label: { Label("Copy All", glyph: .copy) }
            if canEdit { Button { rename() } label: { Label("Rename", glyph: .type) } }
            Button { isSharing = true } label: { Label("Share…", glyph: .users) }
            if isOwnPage {
                Button { isPublishing = true } label: { Label("Publish to Web…", glyph: .globe) }
            }
            Button { editor.commentRequest = .init() } label: { Label("Comments", glyph: .message) }
        }
        keepingMenu
    }

    /// What a drawing offers: its paper, and ways to take it elsewhere.
    @ViewBuilder
    private func drawingMenu(_ block: Block) -> some View {
        Button { boardRequest = .fit } label: { Label("Show Everything", glyph: .maximize) }
        if canEdit {
            Button { boardRequest = .selectAll } label: { Label("Select All", glyph: .lasso) }
            Menu {
                PaperMenuItems(paper: block.canvas?.paper ?? .dots) { boardRequest = .paper($0) }
                Divider()
                ForEach(BoardTone.allCases, id: \.self) { tone in
                    Button { boardRequest = .tone(tone) } label: {
                        if block.board.tone == tone { Label { Text(tone.name) } icon: { Glyph.check.image } } else { Text(tone.name) }
                    }
                }
            } label: { Label("Paper", glyph: .grid) }
            Button { rename() } label: { Label("Rename", glyph: .type) }
            Button { isPickingIcon = true } label: { Label("Change Icon", glyph: .image) }
        }
        Section {
            Menu {
                Button { exportDrawing(block, asPDF: false) } label: { Label("Image", glyph: .image) }
                Button { exportDrawing(block, asPDF: true) } label: { Label("PDF", glyph: .fileText) }
            } label: {
                Label("Export", glyph: .upload)
            }
            Button { isSharing = true } label: { Label("Share…", glyph: .users) }
            if isOwnPage {
                Button { isPublishing = true } label: { Label("Publish to Web…", glyph: .globe) }
            }
            Button { editor.commentRequest = .init() } label: { Label("Comments", glyph: .message) }
        }
        keepingMenu
    }

    /// All of the drawing as one file, whatever part of it is on screen.
    private func exportDrawing(_ block: Block, asPDF: Bool) {
        guard let data = asPDF ? BoardPicture.pdf(of: block) : BoardPicture.image(of: block, dark: false, longest: 4096)?.pngData() else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Export-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = page.title.isEmpty ? String(localized: "Drawing") : page.title.map { "/:\\".contains($0) ? "-" : String($0) }.joined()
        let url = folder.appendingPathComponent("\(name.prefix(80)).\(asPDF ? "pdf" : "png")")
        guard (try? data.write(to: url)) != nil else { return }
        exported = ExportedFile(url: url)
    }
    #endif

    /// What a database offers: its tools are on the screen itself.
    @ViewBuilder
    private func databaseMenu(_ database: Database) -> some View {
        Button { databaseRequest = .find } label: { Label("Find in Database", glyph: .searchSoft) }
        if canEdit {
            Button { rename() } label: { Label("Rename", glyph: .type) }
            Button { isPickingIcon = true } label: { Label("Change Icon", glyph: .image) }
        }
        Section {
            if canEdit {
                Button { databaseRequest = .importFile } label: { Label("Import Excel or CSV…", glyph: .filePlus) }
            }
            Menu {
                Button { exportWorkbook(workbook(of: database), as: "xlsx") } label: { Label("Excel", glyph: .spreadsheet) }
                Button { exportWorkbook(workbook(of: database), as: "csv") } label: { Label("CSV", glyph: .table) }
                Button { export(.pdf) } label: { Label("PDF", glyph: .fileText) }
                Button { export(.markdown) } label: { Label("Markdown", glyph: .code) }
            } label: {
                Label("Export", glyph: .upload)
            }
            Button {
                let copy = repository.createPage(title: page.title, icon: Glyph.spreadsheet.rawValue)
                repository.setWorkbook(repository.insertSheet(in: copy, after: nil, sheetName: String(localized: "Sheet 1")), workbook(of: database))
                Sounds.play(.create)
                appModel.open(copy)
            } label: { Label("Copy to a Spreadsheet", glyph: .spreadsheet) }
        }
        Section { sharingMenu }
        if canEdit, !isSharedWithMeRoot {
            Section {
                Button { repository.setFavorite(page, !page.isFavorite) } label: {
                    Label(page.isFavorite ? "Remove from Favorites" : "Add to Favorites", glyph: .star)
                }
                Button { moving = page } label: { Label("Move To…", glyph: .arrowRight) }
                Button(role: .destructive) {
                    moveToTrash()
                } label: { Label("Move to Trash", glyph: .trash) }
            }
        }
    }

    private func workbook(of database: Database) -> Workbook {
        repository.workbook(of: database, titleColumn: String(localized: "Name"), sheetName: String(localized: "Sheet 1"))
    }

    /// A database with a sheet's rows, its columns typed from what's in them.
    private func makeDatabase(from sheet: Block, sheet index: Int) {
        let book = sheet.workbook
        guard let plan = TableFile.plan(book, sheet: index) else { return }
        let name = book.sheets.count > 1 ? book.sheets[index].name : page.title
        let made = repository.createDatabase(from: plan, title: name, names: .localized)
        Sounds.play(.create)
        appModel.open(made)
    }

    /// The spreadsheet as a file: all its sheets for Excel, the first for CSV.
    private func exportSheet(_ sheet: Block, as kind: String) { exportWorkbook(sheet.workbook, as: kind) }

    private func exportWorkbook(_ book: Workbook, as kind: String) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Export-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = page.title.isEmpty ? barTitle : page.title.map { "/:\\".contains($0) ? "-" : String($0) }.joined()
        let url = folder.appendingPathComponent("\(name.prefix(80)).\(kind)")
        let data = kind == "xlsx" ? book.xlsx() : Data(book.csv(sheet: 0).utf8)
        guard (try? data.write(to: url)) != nil else { return }
        exported = ExportedFile(url: url)
        #if os(macOS)
        isSavingExport = true
        #endif
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        #if os(iOS)
        // The page's mark and name on glass, once its title has gone up, so it's never said twice; a
        // tap on it chooses another icon.
        ToolbarItem(placement: .principal) {
            Button {
                // A spreadsheet has no title to write in below, so its name is changed here.
                if isWhole { rename() } else { isPickingIcon = true }
            } label: {
                HStack(spacing: Theme.Space.s) {
                    PageGlyph(page: page, size: 20, weight: GlyphStroke.control)
                        .foregroundStyle(Theme.ink)
                        .id(page.icon)
                        .transition(AnyTransition.scale(scale: 0.6).combined(with: .opacity))
                    Text(verbatim: barTitle)
                        .font(.jfSecondary.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                }
                .modifier(CappedWidth(max: 220))
                .modifier(BarTitleCapsule())
            }
            .buttonStyle(.plain)
            .disabled(!canEdit)
            .opacity(showsName ? 1 : 0)
            .offset(y: showsName ? 0 : 8)
            .allowsHitTesting(showsName)
            .accessibilityHidden(!showsName)
            .animation(Theme.Motion.quick, value: showsName)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityHint(canEdit ? (isWhole ? Text("Rename") : Text("Change Icon")) : Text(verbatim: ""))
        }
        .sharedBackgroundVisibility(.hidden)
        #endif
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                if let spreadsheet { sheetMenu(spreadsheet) } else if paper != nil {
                    #if os(iOS)
                    paperMenu
                    #endif
                } else if deck != nil {
                    #if os(iOS)
                    deckMenu
                    #endif
                } else if let wholeDrawing {
                    #if os(iOS)
                    drawingMenu(wholeDrawing)
                    #endif
                } else if let wholeCode {
                    #if os(iOS)
                    codeMenu(wholeCode)
                    #endif
                } else if page.kind == .database, let database = page.database { databaseMenu(database) } else if isList { listMenu } else if let project { projectMenu(project) } else {
                if canBeList {
                    Button {
                        editor.dismissKeyboard()
                        showsAsPage = false
                    } label: { Label("Open as List", glyph: .listTodo) }
                }
                pageMenu
                }
            } label: {
                Label("More", glyph: .moreHorizontal)
            }
            // In ink, like the back button: the bar's blue is kept for what is active.
            .tint(Theme.ink)
        }
    }
}

/// The sheets the editor asks for: link a page, pick or take a photo, organize blocks, pick a due
/// date or a reminder time; and the note shown when notifications are off.
private struct EditorSheets: ViewModifier {
    @Bindable var editor: PageEditor
    @Binding var photoItem: PhotosPickerItem?
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content
            .sheet(item: $editor.linkRequest) { request in
                PageLinkPicker(editor: editor, request: request)
            }
            .sheet(isPresented: $editor.isPickingRecipe) {
                RecipesSheet(editor: editor)
            }
            .sheet(isPresented: $editor.isOrganizing) {
                BlockOrganizer(editor: editor)
            }
            .sheet(item: $editor.dueDateRequest) { request in
                let block = editor.blocks.first { $0.uuid == request.blockID }
                DayPicker(title: Text(verbatim: block.map(CalendarTaskRow.text(of:)) ?? ""), day: block?.dueDay) { day in
                    if let block { editor.setDue(day, for: block) }
                }
            }
            .sheet(item: $editor.reminderRequest) { request in
                ReminderPicker(editor: editor, request: request)
            }
            .alert("Notifications Are Off", isPresented: $editor.showsNotificationsOff) {
                #if os(iOS)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                        openURL(url)
                    }
                }
                #endif
                Button("Not Now", role: .cancel) {}
            } message: {
                Text("Turn on notifications for Jotfolk in Settings to get reminders.")
            }
            .alert("Alarms Are Off", isPresented: $editor.showsAlarmsOff) {
                #if os(iOS)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
                #endif
                Button("Not Now", role: .cancel) {}
            } message: {
                Text("Turn on alarms for Jotfolk in Settings to ring to-dos as alarms. Until then, they arrive as notifications.")
            }
            .fileImporter(isPresented: $editor.isPickingPDF, allowedContentTypes: [.pdf]) { result in
                guard case .success(let url) = result else { return }
                let isScoped = url.startAccessingSecurityScopedResource()
                defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else { return }
                editor.insertPDF(data, filename: url.lastPathComponent)
            }
            .photosPicker(isPresented: $editor.isPickingPhoto, selection: $photoItem, matching: .images)
            .onChange(of: photoItem) {
                guard let item = photoItem else { return }
                photoItem = nil
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let prepared = ImageData.prepared(data) {
                        editor.insertImage(prepared)
                    }
                }
            }
            #if os(iOS)
            .fullScreenCover(isPresented: $editor.isTakingPhoto) {
                CameraPicker { image in
                    if let data = ImageData.prepared(image) {
                        editor.insertImage(data)
                    }
                }
                .ignoresSafeArea()
            }
            #endif
    }
}

/// Pages as quiet lines on the page, like the Pages tab: each one's badge, title and when it
/// was edited, with a hairline between them that starts where the words do.
private struct PageLines: View {
    let pages: [Page]
    let open: (Page) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(pages) { page in
                Button {
                    open(page)
                } label: {
                    ProjectsRow(page: page) {
                        GlyphIcon(.chevronRight, size: Theme.Icon.s)
                            .foregroundStyle(Theme.graphite.opacity(0.6))
                    }
                    .padding(.vertical, Theme.Space.xs + 2)
                }
                .buttonStyle(.pressable)
                if page.id != pages.last?.id {
                    Rectangle()
                        .fill(Theme.line)
                        .frame(height: 0.5)
                        .padding(.leading, ProjectsRowMetrics.textInset(depth: 0))
                }
            }
        }
    }
}

/// "Also open on your iPad": the account's other devices that show this page now.
private struct AlsoOpen: View {
    let devices: [LiveSync.Device]

    var body: some View {
        let kinds = Array(Set(devices.map(\.kind))).sorted()
        HStack(spacing: Theme.Space.xs) {
            LivePulse()
            Text("Also open on your \(kinds.formatted(.list(type: .and)))")
        }
        .accessibilityElement(children: .combine)
    }
}

/// The people who have this shared page open now: their initials and names.
private struct HereNow: View {
    let people: [SharePresence]

    private func firstName(_ person: SharePresence) -> String {
        person.name.split(separator: " ").first.map(String.init) ?? String(localized: "Someone")
    }

    private var sentence: String {
        let names = people.map(firstName)
        switch names.count {
        case 1: return String(localized: "\(names[0]) is here")
        case 2: return String(localized: "\(names[0]) and \(names[1]) are here")
        default: return String(localized: "\(names[0]) and \(names.count - 1) others are here")
        }
    }

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            LivePulse()
            HStack(spacing: -5) {
                ForEach(people.prefix(3)) { person in
                    AccountAvatar(name: person.name, size: 18, userID: person.userID)
                        .overlay(Circle().strokeBorder(Theme.page, lineWidth: 1.5))
                }
            }
            Text(sentence)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(sentence))
    }
}

/// A small accent dot with a ring that slowly spreads from it and fades, like something alive
/// on the other side. Still with Reduce Motion on.
private struct LivePulse: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if !reduceMotion {
                PhaseAnimator([false, true]) { spread in
                    Circle()
                        .fill(Theme.accent)
                        .scaleEffect(spread ? 2.6 : 1)
                        .opacity(spread ? 0 : 0.35)
                } animation: { spread in
                    spread ? Theme.Motion.beacon : .linear(duration: 0.01).delay(0.6)
                }
            }
            Circle().fill(Theme.accent)
        }
        .frame(width: 6, height: 6)
        .accessibilityHidden(true)
    }
}
