#if os(iOS)
import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftData
import SwiftUI

/// The signs a phone's keyboard hides, on glass over it.
struct CodeKeys: View {
    let model: CodeModel

    private static func signs(_ language: CodeLanguage) -> [String] {
        let all = switch language {
        case .sql: "( ) , ' \" = * . < > ; % _ - +"
        case .html: "< > / = \" ' - ! # & ; :"
        case .css: "{ } : ; # . , ( ) - % @ ! \""
        case .python: "( ) : [ ] { } \" ' = , . _ # + - * / < > %"
        case .json: "{ } [ ] \" : , . -"
        case .shell: "$ | > < \" ' / - & ; ( ) { } [ ] = # * ~"
        case .yaml: ": - \" # [ ] { } , | >"
        case .plain: ". , : ; - ( ) \" ' / # * _"
        default: "( ) { } [ ] \" ' = > < ; : , . + - * / ! & | ` $ _ ? %"
        }
        return all.split(separator: " ").map(String.init)
    }

    var body: some View {
        HStack(spacing: 0) {
            key("Indent", .indent) { model.edit { CodeTyping.indent(in: $0, selection: $1, language: $2) } }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(Self.signs(model.language), id: \.self) { sign in
                        Button { model.type(sign) } label: {
                            Text(verbatim: sign)
                                .font(.system(size: Theme.Size.title, weight: .medium, design: .monospaced))
                                .foregroundStyle(Theme.ink)
                                .frame(width: 34, height: 48)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.pressable)
                    }
                    Capsule().fill(Theme.ink.opacity(0.12)).frame(width: 1, height: 24).padding(.horizontal, 6)
                    key("Outdent", .outdent) { model.edit { CodeTyping.outdent(in: $0, selection: $1, language: $2) } }
                    if model.language != .plain, model.language != .json { key("Comment Lines", .message) { model.take(.comment) } }
                    key("Duplicate Line", .duplicate) { model.edit { code, range, _ in CodeTyping.duplicate(in: code, selection: range) } }
                    key("Move Line Up", .arrowUp) { model.edit { code, range, _ in CodeTyping.move(in: code, selection: range, down: false) } }
                    key("Move Line Down", .arrowDown) { model.edit { code, range, _ in CodeTyping.move(in: code, selection: range, down: true) } }
                }
                .padding(.horizontal, 4)
            }
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 8)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 14)
                }
            }
            key("Undo", .undo, isAvailable: model.canUndo) { model.undo() }
            key("Hide Keyboard", .chevronDown) { model.view?.resignFirstResponder() }
        }
        .padding(.horizontal, 5)
        .frame(height: 48)
        .glassEffect(.regular, in: .capsule)
        .sensoryFeedback(.selection, trigger: model.block.plainText.utf16.count)
    }

    private func key(_ title: LocalizedStringKey, _ glyph: Glyph, isAvailable: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            GlyphIcon(glyph, size: 20, weight: GlyphStroke.control)
                .foregroundStyle(Theme.ink.opacity(isAvailable ? 1 : 0.28))
                .frame(width: 38, height: 48)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .disabled(!isAvailable)
        .accessibilityLabel(Text(title))
    }
}

extension CodeSuggestion.Kind {
    var glyph: Glyph {
        switch self {
        case .function: .function
        case .word: .code
        case .name: .tag
        case .data: .table
        case .column: .layoutList
        }
    }

    var color: Color {
        switch self {
        case .function: Theme.accent
        case .word: CodeColors.keyword
        case .name: Theme.graphite
        case .data: CodeColors.string
        case .column: CodeColors.number
        }
    }
}

/// On a phone, what could finish the word, in a row over the signs.
struct CodeSuggestionStrip: View {
    let model: CodeModel
    let found: CodeSuggestions

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(found.items) { item in
                    Button { model.accept(item) } label: {
                        HStack(spacing: 6) {
                            GlyphIcon(item.kind.glyph, size: 15, weight: GlyphStroke.control).foregroundStyle(item.kind.color)
                            Text(verbatim: item.label).font(.system(.subheadline, design: .monospaced, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                        }
                        .padding(.horizontal, 13)
                        .frame(height: 38)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(item.detail.map { Text(verbatim: $0) } ?? Text(verbatim: ""))
                }
            }
        }
        .scrollClipDisabled()
        .id(found.range.lowerBound)
    }
}

/// With room, they hang from the caret with what each is for.
struct CodeSuggestionList: View {
    let model: CodeModel
    let found: CodeSuggestions

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(found.items.enumerated()), id: \.element.id) { index, item in
                        Button { model.accept(item) } label: {
                            HStack(spacing: 10) {
                                GlyphIcon(item.kind.glyph, size: 16, weight: GlyphStroke.control).foregroundStyle(item.kind.color).frame(width: 20)
                                Text(verbatim: item.label).font(.system(size: Theme.Size.label, weight: .medium, design: .monospaced)).foregroundStyle(Theme.ink).lineLimit(1)
                                Spacer(minLength: 10)
                                if let detail = item.detail { Text(verbatim: detail).font(.caption).foregroundStyle(Theme.graphite).lineLimit(1) }
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .background { if index == model.chosen { RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.accent.opacity(0.14)) } }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .id(index)
                    }
                }
                .padding(6)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: model.chosen) { proxy.scrollTo(model.chosen) }
        }
        .frame(width: 330, height: min(CGFloat(found.items.count) * 36 + 12, 228))
        .glassEffect(.regular, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
    }
}

/// Under the caret, or over it when there's no room.
struct ByCaret: ViewModifier {
    let caret: CGRect
    let room: CGSize
    @State private var size = CGSize(width: 330, height: 200)

    func body(content: Content) -> some View {
        let isBelow = caret.maxY + size.height + 12 < room.height
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .offset(x: min(max(caret.minX - 40, 8), max(room.width - size.width - 8, 8)), y: isBelow ? caret.maxY + 6 : max(caret.minY - size.height - 6, 0))
    }
}

/// The files of a project, or the pieces of code of a note.
struct CodeFiles: View {
    let model: CodeModel
    let root: Page?
    let onPage: (Page) -> Void
    let onBlock: (Block) -> Void
    @Environment(\.modelContext) private var context
    @State private var isNaming = false
    @State private var name = ""
    @State private var problem: String?

    private var repository: PageRepository { PageRepository(context: context) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                if let root {
                    Text(verbatim: root.displayTitle).font(.jfLabel).foregroundStyle(Theme.graphite).padding(.horizontal, 10).padding(.vertical, 6)
                    ForEach(repository.projectTree(root).flatMap(\.flattened)) { node in
                        row(isOn: node.id == model.editor.page.uuid, isFolder: node.isFolder) { if node.id != model.editor.page.uuid { onPage(node.page) } } label: {
                            FileSymbol(type: node.fileType, isFolder: node.isFolder, size: 14)
                            FileNameText(name: node.name, type: node.fileType).font(.system(.subheadline)).lineLimit(1).truncationMode(.middle)
                        }
                        .padding(.leading, CGFloat(node.depth) * 14)
                    }
                    if model.canEdit { add("New File") { name = ""; isNaming = true } }
                } else {
                    let pieces = model.editor.blocks.filter { $0.type == .code }
                    ForEach(pieces, id: \.uuid) { block in
                        row(isOn: block.uuid == model.block.uuid) { onBlock(block) } label: {
                            GlyphIcon(block.codeRun?.recipe.flatMap(CodeRecipe.init(rawValue:))?.glyph ?? .code, size: 17, weight: GlyphStroke.control).foregroundStyle(Theme.ink2).frame(width: 20)
                            VStack(alignment: .leading, spacing: 0) {
                                title(of: block).font(.system(.subheadline)).foregroundStyle(Theme.ink).lineLimit(1)
                                Text(verbatim: block.effectiveCodeLanguage.displayTitle).font(.caption).foregroundStyle(Theme.graphite)
                            }
                        }
                    }
                    if model.canEdit {
                        add("New Code") { if let block = model.editor.addCode(after: pieces.last, language: model.language) { onBlock(block) } }
                    }
                }
            }
            .padding(Theme.Space.s)
        }
        .alert("New File", isPresented: $isNaming) {
            TextField("Name.swift", text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Create") { create() }
        } message: {
            Text("A name with its extension. Folders go before it, like Views/Detail.swift.")
        }
        .alert("Couldn't Create the File", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(verbatim: problem ?? "") }
    }

    /// What it says first, or the name of the ready-made function it was.
    private func title(of block: Block) -> Text {
        if let recipe = block.codeRun?.recipe.flatMap(CodeRecipe.init(rawValue:)) { return Text(recipe.name) }
        let line = block.plainText.split(separator: "\n").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "/#-*<! \t")) }.first { !$0.isEmpty }
        return line.map { Text(verbatim: $0) } ?? Text("Empty")
    }

    private func row(isOn: Bool, isFolder: Bool = false, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.s) { label(); Spacer(minLength: 0) }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(minHeight: 40)
                .background(isOn ? Theme.accentWash : .clear, in: .rect(cornerRadius: Theme.Radius.control, style: .continuous))
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func add(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.s) {
                GlyphIcon(.plus, size: 17, weight: GlyphStroke.control).frame(width: 20)
                Text(title).font(.system(.subheadline))
            }
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 10)
            .frame(minHeight: 40)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
    }

    private func create() {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let root else { return }
        do {
            let made = try repository.writeFile(at: name, text: "", in: root).page
            Sounds.play(.create)
            onPage(made)
        } catch { problem = error.localizedDescription }
    }
}

/// What a note's code can call, each with a line to try it: a tap writes it.
struct CodeGuide: View {
    var language: CodeLanguage = .javascript
    let onPick: (CodeFunction) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Space.s) {
                    ForEach(CodeFunction.all(for: language)) { function in
                        Button { dismiss(); onPick(function) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(verbatim: function.purpose(spanish: SheetWords.isSpanish)).font(.system(.headline)).foregroundStyle(Theme.ink)
                                Text(CodeColors.attributed(function.example(spanish: SheetWords.isSpanish), language: language))
                                    .font(.system(.footnote, design: .monospaced)).foregroundStyle(Theme.ink2)
                            }
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .jfCard(radius: Theme.Radius.card)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.pressableCard)
                    }
                }
                .padding(Theme.Space.l)
            }
            .background(Theme.page)
            .navigationTitle("What I Can Write")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
#endif
