import SwiftUI
import SwiftData
import JotfolkData
import JotfolkDesign

/// A page: icon, title, content and subpages.
///
/// Blocks are shown read-only for now; the block editor comes in the next part.
struct PageView: View {
    @Bindable var page: Page
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext

    @State private var isPickingIcon = false
    @State private var moving: Page?
    @FocusState private var isTitleFocused: Bool

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                breadcrumb
                iconButton
                    .padding(.top, Theme.Space.xl)
                    .padding(.bottom, Theme.Space.m)
                titleField
                Text("Edited \(page.updatedAt, format: .relative(presentation: .named))")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .padding(.top, Theme.Space.xs)
                content
                    .padding(.top, Theme.Space.xl)
                subpages
                    .padding(.top, Theme.Space.xxl)
            }
            .frame(maxWidth: Theme.readingWidth, alignment: .leading)
            .padding(.horizontal, Theme.Space.xl)
            .padding(.bottom, Theme.Space.xxxl)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.page)
        .navigationTitle(page.displayTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar { toolbar }
        .sheet(item: $moving) { page in
            MovePageSheet(page: page)
        }
        .onAppear {
            if page.title.isEmpty { isTitleFocused = true }
        }
    }

    // MARK: - Header

    @ViewBuilder
    private var breadcrumb: some View {
        let ancestors = page.ancestors
        if !ancestors.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Space.xs) {
                    ForEach(ancestors) { ancestor in
                        Button(ancestor.displayTitle) { appModel.open(ancestor) }
                            .buttonStyle(.plain)
                        GlyphIcon(.chevronRight, size: 12)
                    }
                    Text(page.displayTitle)
                        .foregroundStyle(Theme.ink)
                }
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .lineLimit(1)
            }
            .padding(.top, Theme.Space.l)
        }
    }

    private var iconButton: some View {
        Button {
            isPickingIcon = true
        } label: {
            PageIconView(page.icon, size: 28)
                .foregroundStyle(Theme.ink2)
                .frame(width: 52, height: 52)
                .background(page.cardColor.background, in: .rect(cornerRadius: 13))
        }
        .buttonStyle(.plain)
        .help(Text("Change Icon"))
        .accessibilityLabel(Text("Change Icon"))
        .popover(isPresented: $isPickingIcon) {
            IconPicker(selection: page.icon) { icon in
                repository.setIcon(page, to: icon)
                isPickingIcon = false
            }
            .presentationCompactAdaptation(.popover)
        }
    }

    private var titleField: some View {
        TextField("Untitled", text: titleBinding, axis: .vertical)
            .font(.jfPageTitle)
            .foregroundStyle(Theme.ink)
            .textFieldStyle(.plain)
            .focused($isTitleFocused)
            .onSubmit { isTitleFocused = false }
    }

    /// Titles are single-line: a typed return ends editing instead of adding a line.
    private var titleBinding: Binding<String> {
        Binding(
            get: { page.title },
            set: { newValue in
                if newValue.contains("\n") {
                    repository.rename(page, to: newValue.replacingOccurrences(of: "\n", with: ""))
                    isTitleFocused = false
                } else {
                    repository.rename(page, to: newValue)
                }
            }
        )
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        let blocks = page.orderedBlocks
        if blocks.isEmpty {
            Text("Writing inside pages arrives in the next update.")
                .font(.jfBody)
                .foregroundStyle(Theme.graphite)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(blocks) { block in
                    BlockPreview(block: block)
                }
            }
        }
    }

    @ViewBuilder
    private var subpages: some View {
        let children = page.visibleChildren
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if !children.isEmpty {
                Text("Subpages")
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                ForEach(children) { child in
                    Button {
                        appModel.open(child)
                    } label: {
                        HStack(spacing: Theme.Space.m) {
                            PageIconView(child.icon, size: 18)
                                .foregroundStyle(Theme.graphite)
                            Text(child.displayTitle)
                                .foregroundStyle(Theme.ink)
                            Spacer()
                            GlyphIcon(.chevronRight, size: 14)
                                .foregroundStyle(Theme.graphite)
                        }
                        .padding(.horizontal, Theme.Space.m)
                        .padding(.vertical, 10)
                        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            Button {
                let child = repository.createPage(parent: page)
                appModel.expandedPages.insert(page.uuid)
                appModel.open(child)
            } label: {
                Label("Add a subpage", glyph: .plus)
                    .foregroundStyle(Theme.graphite)
            }
            .buttonStyle(.plain)
            .padding(.top, Theme.Space.xs)
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                repository.setFavorite(page, !page.isFavorite)
            } label: {
                Label(page.isFavorite ? "Remove from Favorites" : "Add to Favorites", glyph: .star)
            }
            .tint(page.isFavorite ? Theme.accent : Theme.graphite)

            Menu {
                Button {
                    let child = repository.createPage(parent: page)
                    appModel.expandedPages.insert(page.uuid)
                    appModel.open(child)
                } label: {
                    Label("New Subpage", glyph: .plus)
                }
                Button { moving = page } label: { Label("Move To…", glyph: .arrowRight) }
                Divider()
                Button(role: .destructive) {
                    appModel.leave(pageIDs: page.subtreeIDs)
                    repository.trash(page)
                } label: {
                    Label("Move to Trash", glyph: .trash)
                }
            } label: {
                Label("More", glyph: .moreHorizontal)
            }
        }
    }
}
