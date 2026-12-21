import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// A folder about to be made, or a page whose icon and paint are about to change.
struct FolderDraft: Identifiable {
    let id = UUID()
    var page: Page?
    var parent: Page?
}

/// Makes a folder, or changes how a page looks: its name, its paint and its sign, with the folder
/// itself on top changing as they're chosen.
struct FolderSheet: View {
    let draft: FolderDraft
    var made: (Page) -> Void = { _ in }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var paint: Gouache
    @State private var sign: String?
    @State private var isPickingSign = false
    @State private var isOpen = false
    @FocusState private var isNaming: Bool

    private static let signs = ["star", "heart", "book", "graduation-cap", "briefcase", "home", "brain", "bulb", "camera", "globe", "gift", "flag", "target", "leaf", "users"]

    init(draft: FolderDraft, made: @escaping (Page) -> Void = { _ in }) {
        self.draft = draft
        self.made = made
        _name = State(initialValue: draft.page?.title ?? "")
        _paint = State(initialValue: draft.page?.gouache ?? Gouache.allCases.randomElement() ?? .sky)
        _sign = State(initialValue: draft.page?.mark.sign)
    }

    private var isFolder: Bool { draft.page?.isFolder ?? true }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Space.xl) {
                    Group {
                        if isFolder {
                            FolderPicture(paint: paint, sign: sign == Glyph.fileText.rawValue ? nil : sign,
                                          papers: draft.page?.visibleChildren.prefix(3).map(\.faceColor) ?? [Gouache.sky.paint, Gouache.coral.paint, Gouache.leaf.paint], isOpen: isOpen, width: 168)
                        } else {
                            SignFace(sign: sign, paint: paint, size: 116)
                        }
                    }
                    .frame(height: 136)
                    .padding(.top, Theme.Space.s)
                    TextField(isFolder ? "Folder Name" : "Untitled", text: $name)
                        .font(.title2.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .textFieldStyle(.plain)
                        .focused($isNaming)
                        .submitLabel(.done)
                        .onSubmit(keep)
                        .padding(.vertical, Theme.Space.m)
                        .background(Theme.paper, in: .capsule)
                    PaintJars(paint: Binding(get: { paint.rawValue }, set: { paint = Gouache(named: $0) ?? paint }), hasPaper: false, jar: 32)
                    signs
                }
                .padding(.horizontal, Theme.Space.l)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.page)
            .navigationTitle(draft.page == nil ? "New Folder" : "Icon and Color")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(draft.page == nil ? "Create" : "Done", action: keep) }
            }
            .sheet(isPresented: $isPickingSign) {
                IconPicker(selection: sign, paint: paint) { picked in
                    sign = picked
                    isPickingSign = false
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
        .presentationDetents([.large])
        .presentationBackground(Theme.page)
        .task {
            if draft.page == nil { isNaming = true }
            try? await Task.sleep(for: .milliseconds(350))
            isOpen = true
            try? await Task.sleep(for: .milliseconds(650))
            isOpen = false
        }
    }

    private var signs: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 52, maximum: 60), spacing: 8)], spacing: 8) {
            if isFolder { cell(nil) }
            ForEach(sign.map { Self.signs.contains($0) ? Self.signs : [$0] + Self.signs } ?? Self.signs, id: \.self) { cell($0) }
            Button { isPickingSign = true } label: {
                GlyphIcon(.moreHorizontal, size: 24, weight: GlyphStroke.control)
                    .foregroundStyle(Theme.graphite)
                    .frame(width: 50, height: 50)
                    .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text("All Icons"))
        }
    }

    private func cell(_ option: String?) -> some View {
        Button { withAnimation(Theme.Motion.lively) { sign = option } } label: {
            Group {
                if sign == option {
                    if let option { SignFace(sign: option, paint: paint, size: 46) } else { FolderFace(paint: paint, size: 44) }
                } else if let option {
                    PageIconView(option, size: 26, weight: GlyphStroke.control)
                } else {
                    GlyphIcon(.folder, size: 26, weight: GlyphStroke.control)
                }
            }
            .foregroundStyle(Theme.ink)
            .frame(width: 50, height: 50)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(option.map { Text(verbatim: $0) } ?? Text("No Icon"))
        .accessibilityAddTraits(sign == option ? .isSelected : [])
    }

    private func keep() {
        let repository = PageRepository(context: modelContext)
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        withAnimation(Theme.Motion.standard) {
            if let page = draft.page {
                if title != page.title { repository.rename(page, to: title) }
                let mark = PageMark(sign: sign, paint: paint == .of(page.uuid) && page.mark.paint == nil ? nil : paint.rawValue, isFolder: page.mark.isFolder)
                if mark != page.mark { repository.setIcon(page, to: mark.icon) }
            } else {
                let folder = repository.createPage(title: title.isEmpty ? String(localized: "New Folder") : title,
                                                   icon: PageMark(sign: sign, paint: paint.rawValue, isFolder: true).icon, parent: draft.parent)
                Sounds.play(.create)
                made(folder)
            }
        }
        dismiss()
    }
}
