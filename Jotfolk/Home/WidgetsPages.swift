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

// MARK: - Recent

struct RecentWidget: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink

    var body: some View {
        let pages = data.written
        if pages.isEmpty {
            WidgetNote(sign: .fileText, text: Text("What you write will be here"), size: space.size)
        } else {
            switch space.size {
            case .small:
                sheet(pages[0], size: CGSize(width: space.inner.width, height: space.inner.height - 42))
            case .medium:
                sheets(Array(pages.prefix(3)), height: space.inner.height - 42, across: 3)
            case .large:
                VStack(alignment: .leading, spacing: 12) {
                    WidgetHeading(Text("Recent"), sign: .history)
                    sheets(Array(pages.prefix(3)), height: space.inner.height * 0.36, across: 3)
                    Spacer(minLength: 0)
                    rows(Array(pages.dropFirst(3)), height: space.inner.height * 0.64 - 82)
                }
            case .extraLarge:
                HStack(alignment: .top, spacing: 26) {
                    VStack(alignment: .leading, spacing: 12) {
                        WidgetHeading(Text("Recent"), sign: .history)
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
            PageMiniature(page: page, size: size, radius: 11, scale: min(0.72, max(0.42, size.width / 260)))
                .shadow(color: .black.opacity(0.07), radius: 5, y: 2)
                .pageZoomSource(id)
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

    /// The one chosen, else the last written.
    private var page: Page? { data.page(widget.target) ?? (widget.target == nil ? data.written.first : nil) }

    var body: some View {
        if let page {
            let id = "\(widget.id)-\(page.uuid)"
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
                            if let words = page.homePreview(limit: 220) {
                                Text(verbatim: words).font(.footnote).foregroundStyle(ink.soft).lineLimit(5)
                            }
                            Spacer(minLength: 0)
                        }
                        Spacer(minLength: 0)
                        PageMiniature(page: page, size: CGSize(width: space.inner.width * 0.34, height: space.inner.height), radius: 11, scale: 0.46)
                            .shadow(color: .black.opacity(0.07), radius: 5, y: 2)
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
                        PageMiniature(page: page, size: CGSize(width: space.inner.width, height: space.inner.height - 48), radius: 14, scale: 0.82)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(.rect)
            .onTapGesture { actions.open(page, id) }
            .pageZoomSource(id, radius: 4)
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
                    folder.folderPicture(width: min(space.inner.width, 104))
                    Spacer(minLength: 4)
                    name(folder, inside.count)
                }
                .contentShape(.rect)
                .onTapGesture { actions.folder(folder) }
            case .medium:
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 0) {
                        folder.folderPicture(width: 104)
                        Spacer(minLength: 4)
                        name(folder, inside.count)
                    }
                    .frame(width: 112, alignment: .leading)
                    .contentShape(.rect)
                    .onTapGesture { actions.folder(folder) }
                    rows(inside, limit: 3, dates: false)
                }
            default:
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 14) {
                        folder.folderPicture(width: 84)
                        name(folder, inside.count)
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                    .onTapGesture { actions.folder(folder) }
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
                    .onTapGesture { page.isFolder ? actions.folder(page) : actions.open(page, nil) }
            }
            if pages.isEmpty { Text("Empty").font(.subheadline).foregroundStyle(ink.soft) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Favorites

struct FavoritesWidget: View {
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink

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
                                    let page = data.favorites[index]
                                    VStack(spacing: 3) {
                                        PageGlyph(page: page, size: face)
                                        Text(page.displayTitle).font(.system(size: 11, weight: .medium)).lineLimit(1)
                                    }
                                    .contentShape(.rect)
                                    .onTapGesture { page.isFolder ? actions.folder(page) : actions.open(page, nil) }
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
    let space: WidgetSpace
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink
    @Environment(\.isWidgetStill) private var isStill
    @State private var text = ""
    @State private var isKept = false
    @FocusState private var isFocused: Bool

    private var hasWords: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeading(isKept ? Text("Saved") : Text("Quick Note"), sign: isKept ? .check : .pencil)
                .contentTransition(.opacity)
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Jot something down…").foregroundStyle(ink.soft).allowsHitTesting(false)
                }
                if !isStill {
                    TextField("", text: $text, axis: .vertical)
                        .textFieldStyle(.plain)
                        .focused($isFocused)
                        .tint(ink.accent)
                        .lineLimit(space.size == .small ? 3 : 4)
                        .accessibilityLabel(Text("Jot something down…"))
                }
            }
            .font(.system(space.size == .small ? .subheadline : .body, weight: .medium))
            Spacer(minLength: 0)
            HStack {
                Spacer()
                if hasWords {
                    Button {
                        actions.jot(text)
                        text = ""
                        isFocused = false
                        withAnimation(Theme.Motion.quick) { isKept = true }
                        Task {
                            try? await Task.sleep(for: .seconds(2))
                            withAnimation(Theme.Motion.standard) { isKept = false }
                        }
                    } label: {
                        GlyphIcon(.check, size: 18, weight: 2.6)
                            .foregroundStyle(ink.paint?.under ?? PageFormat.cream)
                            .frame(width: 34, height: 34)
                            .background(ink.accent, in: .circle)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text("Save"))
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
        }
        .animation(Theme.Motion.quick, value: hasWords)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(.rect)
        .onTapGesture { isFocused = true }
        .jfFeedback(.jfSuccess, trigger: isKept)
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
            WidgetHeading(Text("Assistant"), sign: .bulbLit)
            if space.size == .small {
                Spacer(minLength: 0)
                Text(verbatim: questions[0]).font(.subheadline.weight(.semibold)).lineLimit(4).minimumScaleFactor(0.85)
            } else {
                Spacer(minLength: 0)
                ForEach(questions.prefix(3), id: \.self) { question in
                    HStack(spacing: 8) {
                        Text(verbatim: question).font(.subheadline.weight(.medium)).lineLimit(1)
                        Spacer(minLength: 0)
                        GlyphIcon(.arrowUpRight, size: 14, weight: 2.2).foregroundStyle(ink.accent)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 31)
                    .background(ink.paint == nil ? ink.accent.opacity(0.11) : ink.faint.opacity(0.75), in: .capsule)
                    .contentShape(.capsule)
                    .onTapGesture { actions.ask(question) }
                    .accessibilityAddTraits(.isButton)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(.rect)
        .onTapGesture { actions.ask(space.size == .small ? questions[0] : "") }
    }
}
