import PhotosUI
import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// A folder about to be made, or a page, or a folder that fills itself, whose look is about to
/// change.
struct FolderDraft: Identifiable {
    let id = UUID()
    var page: Page?
    var parent: Page?
    var saved: SavedFolder?
    /// Just made, to be named.
    var isNew = false
}

/// Makes a folder, or changes how a page looks: its name, its paint, what its front is printed
/// with and its sign, with the folder itself on top changing as they're chosen.
struct FolderSheet: View {
    let draft: FolderDraft
    var made: (Page) -> Void = { _ in }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @State private var name: String
    @State private var paint: Gouache
    @State private var sign: String?
    @State private var pattern: FolderPattern?
    /// The photo on its front now, and the one just picked, to be kept with the rest.
    @State private var photo: UIImage?
    @State private var picked: Data?
    @State private var item: PhotosPickerItem?
    @State private var isPickingSign = false
    @State private var isOpen = false
    @FocusState private var isNaming: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let signs = ["star", "heart", "book", "graduation-cap", "briefcase", "home", "brain", "bulb", "camera", "globe", "gift", "flag", "target", "leaf", "users"]

    init(draft: FolderDraft, made: @escaping (Page) -> Void = { _ in }) {
        self.draft = draft
        self.made = made
        let mark = draft.page?.mark ?? PageMark(draft.saved?.icon)
        // Made a moment ago, it waits for its name.
        _name = State(initialValue: draft.isNew && draft.page != nil ? "" : draft.page?.title ?? draft.saved?.name ?? "")
        _paint = State(initialValue: draft.page?.gouache ?? Gouache(named: mark.paint) ?? Gouache.born.randomElement() ?? .sky)
        _sign = State(initialValue: mark.sign)
        _pattern = State(initialValue: mark.pattern)
        _photo = State(initialValue: draft.page.flatMap(FolderPhotos.kept))
    }

    private var isFolder: Bool { draft.page?.isFolder ?? true }
    private var makes: Bool { draft.page == nil && draft.saved == nil }

    /// Its own pages, or some for show in one that's new.
    private var papers: [FolderPaper] {
        if let page = draft.page { return FolderPapers.shared.papers(Array(page.visibleChildren.filter { $0.kind != .row }.prefix(3))) }
        return [FolderPaper(kind: .doc, tint: PageFormat.document.paint), FolderPaper(kind: .sheet, tint: PageFormat.sheet.paint), FolderPaper(kind: .check, tint: PageFormat.checklist.paint, ticks: [true, false, false])]
    }

    private func picture(_ pattern: FolderPattern?, width: CGFloat, papers: [FolderPaper] = [], open: CGFloat = 0, part: FolderPicture.Part = .whole) -> FolderPicture {
        FolderPicture(paint: paint, sign: sign == Glyph.fileText.rawValue ? nil : sign, pattern: pattern, photo: photo, papers: papers, open: open, fillsItself: draft.saved != nil, part: part, width: width)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Space.xl) {
                    Group {
                        if isFolder { picture(pattern, width: 210, papers: papers, open: isOpen ? 1 : 0) } else { SignFace(sign: sign, paint: paint, size: 116) }
                    }
                    .animation(Theme.Motion.lively, value: isOpen)
                    .frame(height: 186)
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
                    if isFolder { prints }
                    signs
                }
                .padding(.horizontal, Theme.Space.l)
                .padding(.bottom, Theme.Space.xl)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.page)
            .navigationTitle(makes || draft.isNew ? "New Folder" : isFolder ? "Name and Look" : "Icon and Color")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(makes || (draft.saved != nil && draft.isNew) ? "Create" : "Done", action: keep) }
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
        .onChange(of: item) {
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let small = await FolderPapers.shrink(data, to: 1400) {
                    picked = small.jpegData(compressionQuality: 0.82)
                    withAnimation(Theme.Motion.standard) {
                        photo = small
                        pattern = .photo
                    }
                }
                self.item = nil
            }
        }
        .task {
            if makes || draft.isNew { isNaming = true }
            if let page = draft.page, photo == nil { photo = await FolderPhotos.read(page) }
        }
        .task {
            guard !reduceMotion else { return }
            try? await Task.sleep(for: .milliseconds(350))
            isOpen = true
            try? await Task.sleep(for: .milliseconds(750))
            isOpen = false
        }
    }

    /// What the front can be printed with, each seen on it.
    private var prints: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Pattern").font(.jfSecondary).foregroundStyle(Theme.graphite)
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Space.m) {
                    ForEach([nil] + FolderPattern.allCases.filter { $0 != .photo }.map(Optional.some), id: \.self) { option in
                        Button { withAnimation(Theme.Motion.standard) { pattern = option } } label: { sample(option, title: option?.title ?? "Plain") }.buttonStyle(.pressable)
                    }
                    // A search has nowhere to keep a photo.
                    if draft.saved == nil {
                        if photo != nil, pattern != .photo {
                            Button { withAnimation(Theme.Motion.standard) { pattern = .photo } } label: { sample(.photo, title: "Photo") }.buttonStyle(.pressable)
                        }
                        PhotosPicker(selection: $item, matching: .images) {
                            if pattern == .photo, photo != nil { sample(.photo, title: "Change Photo") } else {
                                VStack(spacing: 6) {
                                    GlyphIcon(.image, size: 26, weight: GlyphStroke.control)
                                        .foregroundStyle(Theme.graphite)
                                        .frame(width: 78, height: 48)
                                        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
                                    Text("Your Photo").font(.caption).foregroundStyle(Theme.graphite)
                                }
                            }
                        }
                        .buttonStyle(.pressable)
                    }
                }
                .padding(.horizontal, Theme.Space.l)
                .padding(.vertical, 5)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -Theme.Space.l)
            if pattern == .photo { Text("The photo is also the cover of the folder's notes.").font(.footnote).foregroundStyle(Theme.graphite) }
        }
        .jfFeedback(.jfSelect, trigger: pattern)
    }

    private func sample(_ option: FolderPattern?, title: LocalizedStringKey) -> some View {
        let isOn = option == pattern
        return VStack(spacing: 6) {
            // Only the front of the folder, cut from the whole.
            picture(option, width: 78, part: .front)
                .frame(width: 78, height: 42, alignment: .bottom)
                .clipped()
                .padding(4)
                .overlay { RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.accent, lineWidth: isOn ? 2.4 : 0) }
            Text(title).font(.caption.weight(isOn ? .semibold : .regular)).foregroundStyle(isOn ? Theme.ink : Theme.graphite).lineLimit(1)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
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
        // Its other words stay as they were.
        var mark = draft.page?.mark ?? PageMark(draft.saved?.icon)
        mark.sign = sign
        mark.pattern = pattern == .photo && photo == nil ? nil : pattern
        if draft.page.map({ paint != .of($0.uuid) || mark.paint != nil }) ?? true { mark.paint = paint.rawValue }
        if var saved = draft.saved {
            if !title.isEmpty { saved.name = title }
            saved.icon = mark.icon
            let store = LibraryStore.shared
            withAnimation(Theme.Motion.standard) {
                if let index = store.kept.saved.firstIndex(where: { $0.id == saved.id }) { store.kept.saved[index] = saved } else { store.kept.saved.append(saved) }
            }
            if draft.isNew {
                Sounds.play(.create)
                appModel.show(.smart(saved.id))
            }
            dismiss()
            return
        }
        withAnimation(Theme.Motion.standard) {
            if let page = draft.page {
                let newCover = mark.pattern == .photo ? picked : nil
                // The cover it had goes for good when another takes its place: kept, to put back.
                let old = newCover == nil ? nil : repository.cover(of: page).map { (preset: PageRepository.coverPreset(of: $0), data: $0.data) }
                if !draft.isNew, title != page.title || mark != page.mark || newCover != nil {
                    let before = repository.remember([page]), id = page.uuid
                    appModel.undo.offer("Look changed") {
                        if newCover != nil, let page = repository.page(with: id) {
                            if let preset = old?.preset { repository.setCover(page, preset: preset) }
                            else if let data = old?.data, !data.isEmpty { repository.setCover(page, imageData: data) }
                            else { repository.removeCover(page) }
                        }
                        repository.putBack(before)
                    }
                }
                if title != page.title, !(draft.isNew && title.isEmpty) { repository.rename(page, to: title) }
                if mark != page.mark { page.icon = mark.icon }
                if let newCover { repository.setCover(page, imageData: newCover) }
            } else {
                mark.isFolder = true
                let folder = repository.createPage(title: title.isEmpty ? String(localized: "New Folder") : title, icon: mark.icon, parent: draft.parent)
                if let picked, mark.pattern == .photo { repository.setCover(folder, imageData: picked) }
                Sounds.play(.create)
                made(folder)
            }
        }
        dismiss()
    }
}

extension FolderPattern {
    var title: LocalizedStringKey {
        switch self {
        case .dots: "Dots"
        case .stripes: "Stripes"
        case .waves: "Waves"
        case .checks: "Checks"
        case .photo: "Photo"
        }
    }
}
