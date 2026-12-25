import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The widgets about pages: the recent ones, a page, a folder, the favorites, a quick note and
// what to ask the assistant.

/// A page as a line in a widget: its face, its name and when it was edited.
struct WidgetPageRow: View {
    let page: Page
    var showsDate = true
    @Environment(\.widgetInk) private var ink

    var body: some View {
        HStack(spacing: 10) {
            PageGlyph(page: page, size: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(page.displayTitle).font(.subheadline.weight(.medium)).lineLimit(1)
                if showsDate {
                    Text(page.updatedAt, format: .relative(presentation: .named)).font(.caption).foregroundStyle(ink.soft).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// A box of a page, to tick from outside it.
struct WidgetCheckRow: View {
    let block: Block
    let toggle: () -> Void
    @Environment(\.widgetInk) private var ink

    var body: some View {
        let isDone = block.isChecked
        HStack(spacing: 9) {
            Button(action: toggle) { WidgetTick(isDone: isDone).contentShape(.rect.inset(by: -6)) }
            .buttonStyle(.pressable)
            .jfFeedback(.jfDone, trigger: isDone)
            .accessibilityLabel(isDone ? Text("Mark as not done") : Text("Mark as done"))
            Text(CalendarTaskRow.text(of: block)).font(.subheadline).strikethrough(isDone).foregroundStyle(isDone ? ink.soft : ink.ink).lineLimit(1)
            Spacer(minLength: 0)
        }
        .animation(Theme.Motion.quick, value: isDone)
    }
}

/// A page seen from Home: the page itself in small, or its sign where small print says nothing.
struct PageSight: View {
    let page: Page
    let size: CGSize
    var scale: CGFloat = 0.5

    var body: some View {
        if page.isCodeProject || page.fileType != nil {
            PageGlyph(page: page, size: min(size.width, size.height) * 0.46)
                .frame(width: size.width, height: size.height)
                .background(Theme.well, in: .rect(cornerRadius: Theme.Radius.control, style: .continuous))
        } else {
            PageMiniature(page: page, size: size, radius: Theme.Radius.control, scale: scale)
        }
    }
}

extension Page {
    /// "3 files", for a code project: all of them, in its folders too, as the project itself counts.
    var madeOf: String? {
        func files(in page: Page, depth: Int) -> Int {
            guard depth < 12 else { return 0 }
            return page.visibleChildren.reduce(0) { $0 + ($1.fileType == nil ? 0 : 1) + files(in: $1, depth: depth + 1) }
        }
        let count = files(in: self, depth: 0)
        return count == 0 ? nil : String(localized: "\(count) files")
    }
}

// MARK: - Recent

struct RecentWidget: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink
    @Environment(\.widgetPart) private var part
    /// Which page is in front, in a small one.
    @State private var front: UUID?

    var body: some View {
        let pages = data.written
        if pages.isEmpty {
            WidgetNote(sign: .fileText, text: Text("What you write will be here"), size: space.size)
                .padding(space.size == .small || space.size == .medium ? WidgetMetrics.padding : 0)
        } else {
            switch space.size {
            case .small:
                WidgetPager(items: pages.prefix(part == nil ? 5 : 1).map(\.uuid), space: space, front: $front) { _ in ink.ink } one: { id in
                    if let page = pages.first(where: { $0.uuid == id }) {
                        sheet(page, size: CGSize(width: space.inner.width, height: space.inner.height - 42))
                    }
                }
            case .medium:
                // One at a time, whole: three in a row were too small to be read.
                WidgetPager(items: pages.prefix(part == nil ? 5 : 1).map(\.uuid), space: space, front: $front) { _ in ink.ink } one: { id in
                    if let page = pages.first(where: { $0.uuid == id }) { goOn(page) }
                }
            case .large:
                VStack(alignment: .leading, spacing: 12) {
                    WidgetHeading(Text("Recent"))
                    sheets(Array(pages.prefix(3)), height: space.inner.height * 0.36, across: 3)
                    Spacer(minLength: 0)
                    rows(Array(pages.dropFirst(3)), height: space.inner.height * 0.64 - 82)
                }
            case .extraLarge:
                HStack(alignment: .top, spacing: 26) {
                    VStack(alignment: .leading, spacing: 12) {
                        WidgetHeading(Text("Recent"))
                        sheets(Array(pages.prefix(4)), height: space.inner.height - 76, across: 4)
                    }
                    .frame(width: space.inner.width * 0.62)
                    VStack(alignment: .leading, spacing: 12) {
                        WidgetHeading(Text("Before"))
                        rows(Array(pages.dropFirst(4)), height: space.inner.height - 34)
                    }
                }
            }
        }
    }

    /// Where it was left: what it's called, how it goes and the page itself.
    private func goOn(_ page: Page) -> some View {
        let id = "\(widget.id)-\(page.uuid)", picture = CGSize(width: space.inner.width * 0.36, height: space.inner.height)
        return HStack(alignment: .top, spacing: WidgetMetrics.padding) {
            VStack(alignment: .leading, spacing: 3) {
                WidgetHeading(Text("Pick Up Where You Left Off"))
                Spacer(minLength: 0)
                Text(page.displayTitle).font(.title3.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.85)
                if let words = page.isCodeProject ? page.madeOf : page.homePreview(limit: 120) {
                    Text(verbatim: words).font(.footnote).foregroundStyle(ink.soft).lineLimit(2)
                }
                Text(page.updatedAt, format: .relative(presentation: .named)).font(.caption).foregroundStyle(ink.soft).lineLimit(1).padding(.top, 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            PageSight(page: page, size: picture, scale: 0.5).pageZoomSource(id, radius: Theme.Radius.control)
        }
        .padding(WidgetMetrics.padding)
        .contentShape(.rect)
        .onTapGesture { actions.open(page, id) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func sheets(_ pages: [Page], height: CGFloat, across: Int) -> some View {
        let room = space.size == .extraLarge ? space.inner.width * 0.62 : space.inner.width
        let width = (room - CGFloat(across - 1) * 12) / CGFloat(across)
        return HStack(alignment: .top, spacing: 12) {
            ForEach(pages, id: \.uuid) { sheet($0, size: CGSize(width: width, height: height)) }
        }
    }

    private func sheet(_ page: Page, size: CGSize) -> some View {
        let id = "\(widget.id)-\(page.uuid)"
        return VStack(alignment: .leading, spacing: 6) {
            PageSight(page: page, size: size, scale: min(0.72, max(0.42, size.width / 260)))
                .pageZoomSource(id, radius: Theme.Radius.control)
            HStack(spacing: 6) {
                if space.size == .small { PageGlyph(page: page, size: 26) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(page.displayTitle).font(.footnote.weight(.semibold)).lineLimit(1)
                    Text(page.updatedAt, format: .relative(presentation: .named)).font(.caption2).foregroundStyle(ink.soft).lineLimit(1)
                }
            }
        }
        .frame(width: size.width, alignment: .leading)
        .contentShape(.rect)
        .onTapGesture { actions.open(page, id) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func rows(_ pages: [Page], height: CGFloat) -> some View {
        VStack(spacing: 9) {
            ForEach(pages.prefix(max(1, Int(height / 42))), id: \.uuid) { page in
                WidgetPageRow(page: page).onTapGesture { actions.open(page, nil) }
            }
        }
    }
}

// MARK: - A page

struct PageWidget: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink

    /// Boxes ticked here, which stay in sight, crossed out, for now.
    @State private var ticked: Set<UUID> = []

    private func boxes(_ page: Page) -> [Block] {
        page.orderedBlocks.filter { $0.type == .todo && !$0.plainText.isEmpty && (!$0.isChecked || ticked.contains($0.uuid)) }
    }

    private func checklist(_ boxes: [Block], height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(boxes.prefix(max(1, Int(height / 30))), id: \.uuid) { block in
                WidgetCheckRow(block: block) {
                    ticked.insert(block.uuid)
                    actions.toggle(block)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The one chosen, else the last written.
    private var page: Page? { data.page(widget.target) ?? (widget.target == nil ? data.written.first : nil) }

    var body: some View {
        if let page {
            let id = "\(widget.id)-\(page.uuid)"
            let boxes = boxes(page)
            Group {
                switch space.size {
                case .small:
                    VStack(alignment: .leading, spacing: 0) {
                        PageGlyph(page: page, size: 52)
                        Spacer(minLength: 6)
                        Text(page.displayTitle).font(.headline).lineLimit(2).minimumScaleFactor(0.85)
                        Text(verbatim: page.updatedAt.formatted(.relative(presentation: .named))).font(.footnote).foregroundStyle(ink.soft).lineLimit(1).padding(.top, 1)
                    }
                case .medium:
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                PageGlyph(page: page, size: 30)
                                Text(page.displayTitle).font(.headline).lineLimit(2)
                            }
                            if boxes.isEmpty, let words = page.homePreview(limit: 220) {
                                Text(verbatim: words).font(.footnote).foregroundStyle(ink.soft).lineLimit(5)
                            }
                            Spacer(minLength: 0)
                        }
                        Spacer(minLength: 0)
                        if boxes.isEmpty {
                            PageMiniature(page: page, size: CGSize(width: space.inner.width * 0.34, height: space.inner.height), radius: Theme.Radius.control, scale: 0.46)
                                .jfShadow(.resting)
                        } else {
                            checklist(boxes, height: space.inner.height).frame(width: space.inner.width * 0.52)
                        }
                    }
                default:
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            PageGlyph(page: page, size: 34)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(page.displayTitle).font(.headline).lineLimit(1)
                                Text(page.updatedAt, format: .relative(presentation: .named)).font(.caption).foregroundStyle(ink.soft)
                            }
                        }
                        if boxes.isEmpty {
                            PageMiniature(page: page, size: CGSize(width: space.inner.width, height: space.inner.height - 48), radius: Theme.Radius.card, scale: 0.82)
                        } else {
                            checklist(boxes, height: space.inner.height - 48)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(.rect)
            .onTapGesture { actions.open(page, id) }
            .pageZoomSource(id, radius: Theme.Radius.mark)
        } else {
            WidgetNote(sign: .fileText, text: Text("Choose a page"), size: space.size)
                .contentShape(.rect)
                .onTapGesture { actions.configure(widget) }
        }
    }
}

// MARK: - A folder

struct FolderWidget: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink

    private var folder: Page? {
        data.page(widget.target) ?? (widget.target == nil ? data.pages.filter { $0.isFolder && $0.parent == nil }.max { $0.visibleChildren.count < $1.visibleChildren.count } : nil)
    }

    var body: some View {
        if let folder {
            let inside = folder.visibleChildren.filter { $0.kind != .row }
            switch space.size {
            case .small:
                VStack(alignment: .leading, spacing: 0) {
                    folder.folderPicture(width: min(space.inner.width, 104)).pageZoomSource(zoom(folder), radius: Theme.Radius.panel)
                    Spacer(minLength: 4)
                    name(folder, inside.count)
                }
                .contentShape(.rect)
                .onTapGesture { actions.folder(folder, zoom(folder)) }
            case .medium:
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 0) {
                        folder.folderPicture(width: 104).pageZoomSource(zoom(folder), radius: Theme.Radius.panel)
                        Spacer(minLength: 4)
                        name(folder, inside.count)
                    }
                    .frame(width: 112, alignment: .leading)
                    .contentShape(.rect)
                    .onTapGesture { actions.folder(folder, zoom(folder)) }
                    .overlay(alignment: .bottomTrailing) { plus(folder) }
                    rows(inside, limit: 3, dates: false)
                }
            default:
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 14) {
                        folder.folderPicture(width: 84).pageZoomSource(zoom(folder), radius: Theme.Radius.panel)
                        name(folder, inside.count)
                        Spacer(minLength: 0)
                        plus(folder)
                    }
                    .contentShape(.rect)
                    .onTapGesture { actions.folder(folder, zoom(folder)) }
                    if space.size == .extraLarge {
                        let half = Int((space.inner.height - 78) / 44)
                        HStack(alignment: .top, spacing: 26) {
                            rows(inside, limit: half, dates: true)
                            rows(Array(inside.dropFirst(half)), limit: half, dates: true)
                        }
                    } else {
                        rows(inside, limit: Int((space.inner.height - 78) / 44), dates: true)
                    }
                }
            }
        } else {
            WidgetNote(sign: .folder, text: Text("Choose a folder"), size: space.size)
                .contentShape(.rect)
                .onTapGesture { actions.configure(widget) }
        }
    }

    private func zoom(_ folder: Page) -> String { "\(widget.id)-\(folder.uuid)" }

    private func plus(_ folder: Page) -> some View {
        WidgetButton(glyph: .plus, label: Text("New Page Inside")) { actions.newPage(folder) }
    }

    private func name(_ folder: Page, _ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(folder.displayTitle).font(.subheadline.weight(.semibold)).lineLimit(space.size == .small ? 1 : 2)
            Text("\(count) pages").font(.caption).foregroundStyle(ink.soft)
        }
    }

    private func rows(_ pages: [Page], limit: Int, dates: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(pages.prefix(limit), id: \.uuid) { page in
                WidgetPageRow(page: page, showsDate: dates)
                    .onTapGesture { page.isFolder ? actions.folder(page, nil) : actions.open(page, nil) }
            }
            if pages.isEmpty { Text("Empty").font(.subheadline).foregroundStyle(ink.soft) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Favorites

struct FavoritesWidget: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions

    var body: some View {
        if data.favorites.isEmpty {
            WidgetNote(sign: .star, text: Text("Add a page to Favorites and it will be here"), size: space.size)
        } else {
            let across = space.size == .small ? 2 : 4
            let down = space.size == .large ? 4 : 2
            let gap: CGFloat = 10
            let cell = CGSize(width: (space.inner.width - gap * CGFloat(across - 1)) / CGFloat(across), height: (space.inner.height - gap * CGFloat(down - 1)) / CGFloat(down))
            let face = min(cell.width, cell.height - 17) * 0.92
            VStack(spacing: gap) {
                ForEach(0..<down, id: \.self) { row in
                    HStack(spacing: gap) {
                        ForEach(0..<across, id: \.self) { column in
                            let index = row * across + column
                            Group {
                                if index < data.favorites.count {
                                    let page = data.favorites[index], zoom = "\(widget.id)-\(page.uuid)"
                                    VStack(spacing: 3) {
                                        PageGlyph(page: page, size: face).pageZoomSource(zoom, radius: Theme.Radius.card)
                                        Text(page.displayTitle).font(.system(size: Theme.Size.note, weight: .medium)).lineLimit(1)
                                    }
                                    .contentShape(.rect)
                                    .onTapGesture { page.isFolder ? actions.folder(page, zoom) : actions.open(page, zoom) }
                                    .accessibilityElement(children: .combine)
                                    .accessibilityAddTraits(.isButton)
                                } else {
                                    Color.clear
                                }
                            }
                            .frame(width: cell.width, height: cell.height)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Quick note

struct JotWidget: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink
    @Environment(\.isWidgetStill) private var isStill
    @State private var text = ""
    @State private var isTask: Bool?
    @State private var isKept = false
    @State private var dictation = Dictation()
    @FocusState private var isFocused: Bool

    private var hasWords: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var makesTask: Bool { isTask ?? widget.keepsTasks ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeading(isKept ? Text("Saved") : makesTask ? Text("Quick Task") : Text("Quick Note"))
                .contentTransition(.opacity)
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text(dictation.isActive ? "Listening…" : makesTask ? "What do you have to do today?" : "Jot something down…").foregroundStyle(ink.soft).allowsHitTesting(false)
                }
                if !isStill {
                    TextField("", text: $text, axis: .vertical)
                        .textFieldStyle(.plain)
                        .focused($isFocused)
                        .tint(ink.accent)
                        .lineLimit(space.size == .small ? 2 : 3)
                        .accessibilityLabel(Text("Jot something down…"))
                }
            }
            .font(.system(space.size == .small ? .subheadline : .body, weight: .medium))
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                WidgetButton(glyph: makesTask ? .checkSquare : .fileText, label: makesTask ? Text("Task") : Text("Note")) {
                    withAnimation(Theme.Motion.quick) { isTask = !makesTask }
                }
                .contentTransition(.opacity)
                WidgetButton(glyph: dictation.isActive ? .waveform : .mic, label: Text("Dictate"), isFilled: dictation.isActive, action: dictate)
                Spacer(minLength: 0)
                if hasWords {
                    WidgetButton(glyph: .check, label: Text("Save"), isFilled: true, size: 34, action: keep)
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
        }
        .animation(Theme.Motion.quick, value: hasWords)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(.rect)
        .onTapGesture { isFocused = true }
        .jfFeedback(.jfSuccess, trigger: isKept)
        .onDisappear { dictation.stop() }
        .alert("Dictation", isPresented: Binding(get: { dictation.problem != nil }, set: { if !$0 { dictation.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: dictation.problem ?? "")
        }
    }

    private func dictate() {
        if dictation.isActive { dictation.stop() } else {
            isFocused = false
            Task { await dictation.start(after: text) { text = $0 } }
        }
    }

    private func keep() {
        dictation.stop()
        if makesTask { actions.addTask(text, widget.target) } else { actions.jot(text, widget.target) }
        text = ""
        isFocused = false
        withAnimation(Theme.Motion.quick) { isKept = true }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation(Theme.Motion.standard) { isKept = false }
        }
    }
}

// MARK: - Assistant

struct AssistantWidget: View {
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink

    /// Questions made from what the person has right now.
    private var questions: [String] {
        var list: [String] = []
        if data.open > 1 { list.append(String(localized: "Plan my day with my \(data.open) tasks")) }
        if let page = data.written.first { list.append(String(localized: "Summarize “\(page.displayTitle)”")) }
        if !data.ahead.isEmpty { list.append(String(localized: "What do I have this week?")) }
        list.append(String(localized: "Quiz me on what I've written"))
        return list
    }

    var body: some View {
        let questions = questions
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeading(Text(verbatim: Crew.shared.front.name))
            if space.size == .small {
                Spacer(minLength: 0)
                Text(verbatim: questions[0]).font(.subheadline.weight(.semibold)).lineLimit(4).minimumScaleFactor(0.85)
            } else {
                Spacer(minLength: 0)
                ForEach(questions.prefix(2), id: \.self) { question in
                    HStack(spacing: 8) {
                        Text(verbatim: question).font(.subheadline.weight(.medium)).lineLimit(1)
                        Spacer(minLength: 0)
                        GlyphIcon(.arrowUpRight, size: 14, weight: 2.2).foregroundStyle(ink.accent)
                    }
                    .padding(.horizontal, 4)
                    .frame(height: 26)
                    .contentShape(.capsule)
                    .onTapGesture { actions.send(question) }
                    .accessibilityAddTraits(.isButton)
                }
                WidgetField(prompt: "Ask anything") { actions.send($0) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(.rect)
        .onTapGesture { if space.size == .small { actions.send(questions[0]) } else { actions.ask("") } }
    }
}
