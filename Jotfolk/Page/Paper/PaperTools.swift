#if os(iOS)
import JotfolkCore
import JotfolkDesign
import SwiftUI

/// What opens over the row of tools: the styles, the colors or the faces, each seen as it is.
enum PaperPanel { case styles, colors, faces }

/// The tools for writing, in one quiet row that goes sideways: over the keyboard on iPhone, on top where
/// there's room. With a table or a picture in hand, the ones for that.
struct PaperTools: View {
    @Bindable var model: PaperModel
    @Binding var panel: PaperPanel?
    let isOnTop: Bool
    /// What the sheet lies on, for the words to go into under the row.
    let ground: Color
    let onLook: () -> Void

    private var caret: PaperCaret { model.caret }

    var body: some View {
        Group { if isOnTop { onTop } else { atFoot } }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .jfFeedback(.jfSelect, trigger: caret.marks)
    }

    /// Over the keyboard, on glass: the words go on behind it.
    private var atFoot: some View {
        PageFoot(ground: ground) {
            opened
            GlassRow { inHand } pinned: {
                GlassRowLine()
                tool(.undo, "Undo") { model.undo.undo() }.disabled(!model.canUndo).opacity(model.canUndo ? 1 : 0.35)
                if model.isWriting { tool(.keyboard, "Hide Keyboard") { hide() } }
                Color.clear.frame(width: 5)
            }
        }
    }

    private var onTop: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 2) { inHand }
                    .padding(.horizontal, Theme.Space.s)
                    .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .frame(height: 48)
            opened
            Theme.line.frame(height: 0.5)
        }
        .background(Theme.page)
    }

    @ViewBuilder
    private var inHand: some View {
        if let cell = model.cell, let table = model.table { tableTools(cell, table) } else if let picked { pickedTools(picked) } else { writingTools }
    }

    private var picked: PaperLine? { model.picked.flatMap { id in model.lines.first { $0.id == id } } }

    private func hide() {
        if model.cell != nil { model.endCell() }
        model.view?.resignFirstResponder()
    }

    // MARK: - Its pieces

    /// What's chosen is a capsule in the capsule of glass; on top, where the row is flat, a square one.
    private var corner: CGFloat { isOnTop ? Theme.Radius.control : 20 }

    private var divider: some View { GlassRowLine() }

    private func face(_ glyph: Glyph, isOn: Bool = false) -> some View {
        // Three dots are points, not lines: at the fine line they'd be specks.
        GlyphIcon(glyph, size: 20, weight: glyph == .moreHorizontal ? 3.2 : GlyphStroke.control)
            .foregroundStyle(isOn ? Theme.accent : Theme.ink2)
            .frame(width: 42, height: 40)
            .background(isOn ? Theme.accentWash : .clear, in: .rect(cornerRadius: corner))
            .contentShape(.rect)
    }

    private func tool(_ glyph: Glyph, _ name: LocalizedStringKey, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { face(glyph, isOn: isOn) }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text(name))
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func turn(_ new: PaperPanel) { panel = panel == new ? nil : new }

    // MARK: - Writing

    @ViewBuilder
    private var writingTools: some View {
        if isOnTop {
            tool(.undo, "Undo") { model.undo.undo() }.disabled(!model.canUndo).opacity(model.canUndo ? 1 : 0.35)
            tool(.redo, "Redo") { model.undo.redo() }.disabled(!model.canRedo).opacity(model.canRedo ? 1 : 0.35)
            divider
        }
        addTool
        styleTool
        divider
        tool(.bold, "Bold", isOn: caret.marks.contains(.bold)) { model.toggle(.bold) }
        tool(.italic, "Italic", isOn: caret.marks.contains(.italic)) { model.toggle(.italic) }
        underlineTool
        colorTool
        divider
        sizeTool
        divider
        listTool
        alignTool
        spacingTool
        divider
        faceTool
        tool(.palette, "Look", action: onLook)
        if !isOnTop { tool(.redo, "Redo") { model.undo.redo() }.disabled(!model.canRedo).opacity(model.canRedo ? 1 : 0.35) }
    }

    private var addTool: some View {
        Menu {
            Button { model.asks = .photos(replacing: nil) } label: { Label("Photo Library", glyph: .image) }
            if CameraPicker.isAvailable { Button { model.asks = .camera } label: { Label("Camera", glyph: .camera) } }
            Button { model.add(.table(.empty())) } label: { Label("Table", glyph: .table) }
            Button { model.add(.formula("")) } label: { Label("Formula", glyph: .function) }
            Divider()
            Button { model.breakPage() } label: { Label("Page Break", glyph: .filePlus) }
            Button { model.add(.rule) } label: { Label("Line Across", glyph: .minus) }
            Button { model.add(.contents) } label: { Label("Table of Contents", glyph: .listOrdered) }
        } label: { face(.plus) }
            .accessibilityLabel(Text("Insert"))
    }

    private var styleTool: some View {
        Button { turn(.styles) } label: {
            HStack(spacing: 4) {
                Text(caret.role.name).font(.system(size: Theme.Size.control, weight: .medium)).lineLimit(1).fixedSize()
                GlyphIcon(.chevronDown, size: 12, weight: 2.2).rotationEffect(.degrees(panel == .styles ? 180 : 0))
            }
            .foregroundStyle(panel == .styles ? Theme.accent : Theme.ink)
            .padding(.horizontal, isOnTop ? 10 : 14)
            .frame(height: 36)
            .background(panel == .styles ? Theme.accentWash : isOnTop ? Theme.paper : Theme.inGlass, in: .rect(cornerRadius: corner))
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("Paragraph Style"))
        .accessibilityValue(Text(caret.role.name))
    }

    private var underlineTool: some View {
        Button { model.toggle(.underline) } label: {
            let isOn = caret.marks.contains(.underline)
            Text(verbatim: "U").font(.system(size: Theme.Size.title, weight: .medium, design: .rounded)).underline()
                .foregroundStyle(isOn ? Theme.accent : Theme.ink2)
                .frame(width: 42, height: 40)
                .background(isOn ? Theme.accentWash : .clear, in: .rect(cornerRadius: corner))
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("Underline"))
        .accessibilityAddTraits(caret.marks.contains(.underline) ? .isSelected : [])
    }

    private var colorTool: some View {
        Button { turn(.colors) } label: {
            ZStack {
                InkBlob(variant: 1).fill((caret.marks.background?.chart ?? OptionColor.yellow.chart).opacity(0.34)).frame(width: 28, height: 26)
                GlyphIcon(.highlighter, size: 19, weight: GlyphStroke.control).foregroundStyle(caret.marks.color?.ink ?? Theme.ink2)
            }
            .frame(width: 42, height: 40)
            .background(panel == .colors ? Theme.accentWash : .clear, in: .rect(cornerRadius: corner))
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("Colors"))
    }

    private var sizeTool: some View {
        HStack(spacing: 0) {
            Button { model.resize(by: -1) } label: { GlyphIcon(.minus, size: 16, weight: 2).frame(width: 34, height: 40).contentShape(.rect) }
                .accessibilityLabel(Text("Smaller Text"))
            Menu {
                ForEach([8, 9, 10, 11, 12, 14, 16, 18, 24, 28, 36, 48, 72], id: \.self) { size in
                    Toggle(isOn: Binding(get: { caret.size == Double(size) }, set: { _ in model.resize(to: Double(size)) })) { Text(verbatim: String(size)) }
                }
            } label: {
                Text(verbatim: caret.size.formatted(.number.precision(.fractionLength(0...1))))
                    .font(.system(size: Theme.Size.control, weight: .semibold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText())
                    .frame(minWidth: 26, minHeight: 40)
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text("Text Size"))
            .accessibilityValue(Text(verbatim: caret.size.formatted()))
            Button { model.resize(by: 1) } label: { GlyphIcon(.plus, size: 16, weight: 2).frame(width: 34, height: 40).contentShape(.rect) }
                .accessibilityLabel(Text("Bigger Text"))
        }
        .foregroundStyle(Theme.ink2)
        .buttonStyle(.pressable)
    }

    private var isList: Bool { [.bulleted, .numbered, .todo].contains(caret.type) && caret.role == .body }

    private var listTool: some View {
        Menu {
            Section {
                check("Bulleted List", .list, caret.type == .bulleted) { model.list(.bulleted) }
                check("Numbered List", .listOrdered, caret.type == .numbered) { model.list(.numbered) }
                check("Checklist", .listTodo, caret.type == .todo) { model.list(.todo) }
            }
            Section {
                Button { model.indent(by: 1) } label: { Label("More Indent", glyph: .indent) }
                Button { model.indent(by: -1) } label: { Label("Less Indent", glyph: .outdent) }.disabled(caret.indent == 0)
            }
        } label: { face(caret.type == .numbered ? .listOrdered : caret.type == .todo ? .listTodo : .list, isOn: isList) }
            .accessibilityLabel(Text("List"))
    }

    private func check(_ name: LocalizedStringKey, _ glyph: Glyph, _ isOn: Bool, action: @escaping () -> Void) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: { _ in action() })) { Label(name, glyph: glyph) }
    }

    private var alignTool: some View {
        let glyph: Glyph = caret.align == .center ? .alignCenter : caret.align == .right ? .alignRight : .alignLeft
        return Menu {
            check("Left", .alignLeft, caret.align == .left) { model.align(.left) }
            check("Center", .alignCenter, caret.align == .center) { model.align(.center) }
            check("Right", .alignRight, caret.align == .right) { model.align(.right) }
            check("Justified", .menu, caret.align == .justify) { model.align(.justify) }
        } label: { face(caret.align == .justify ? .menu : glyph) }
            .accessibilityLabel(Text("Alignment"))
    }

    private var spacingTool: some View {
        Menu {
            Section("Line Spacing") {
                ForEach([1, 1.15, 1.25, 1.5, 2], id: \.self) { value in
                    Toggle(isOn: Binding(get: { abs(caret.spacing - value) < 0.01 }, set: { _ in model.space(value) })) { Text(verbatim: value.formatted()) }
                }
            }
        } label: { face(.sort) }
            .accessibilityLabel(Text("Line Spacing"))
    }

    private var faceTool: some View {
        Button { turn(.faces) } label: {
            Text(verbatim: "Aa")
                .font(Font(PaperInk.font(caret.face, 18, bold: false, italic: false)))
                .foregroundStyle(panel == .faces ? Theme.accent : Theme.ink2)
                .frame(width: 42, height: 40)
                .background(panel == .faces ? Theme.accentWash : .clear, in: .rect(cornerRadius: corner))
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("Font"))
        .accessibilityValue(Text(verbatim: caret.face.name))
    }

    // MARK: - What opens over it

    @ViewBuilder
    private var opened: some View {
        if model.cell == nil, picked == nil, let panel {
            Group {
                switch panel {
                case .styles: styles
                case .colors: colors
                case .faces: faces
                }
            }
            .transition(.opacity.combined(with: .offset(y: isOnTop ? -8 : 8)).jfMotion())
        }
    }

    private var styles: some View {
        strip {
            ForEach(PaperRole.shown, id: \.self) { role in
                chip(isOn: caret.role == role) { model.style(role) } label: {
                    let style = model.setup.style(role), size = min(max(style.size * 1.25, 13), 23)
                    Text(role.name)
                        .font(Font(PaperInk.font(style.face, size, bold: style.isBold, italic: style.isItalic, onScreen: true)))
                        .foregroundStyle(Color(uiColor: PaperInk.adapting(style.color)))
                }
                .accessibilityAddTraits(caret.role == role ? .isSelected : [])
            }
        }
    }

    private var faces: some View {
        strip {
            ForEach(PaperFace.offered, id: \.self) { face in
                chip(isOn: caret.face == face) { model.face(face) } label: {
                    Text(verbatim: face.name).font(Font(PaperInk.font(face, 17, bold: false, italic: false))).foregroundStyle(Theme.ink)
                }
                .accessibilityAddTraits(caret.face == face ? .isSelected : [])
            }
        }
    }

    private var colors: some View {
        strip {
            swatches(isOn: caret.marks.color, name: "Text Color") { model.color($0, background: false) } paint: { color in
                Text(verbatim: "A").font(.system(size: Theme.Size.title, weight: .semibold)).foregroundStyle(color.ink)
            }
            divider
            swatches(isOn: caret.marks.background, name: "Highlight") { model.color($0, background: true) } paint: { color in
                Text(verbatim: "A").font(.system(size: Theme.Size.title, weight: .medium)).foregroundStyle(Theme.ink)
                    .frame(width: 26, height: 26).background(color.fill, in: .rect(cornerRadius: Theme.Radius.small))
            }
        }
    }

    private func swatches(isOn: OptionColor?, name: LocalizedStringKey, pick: @escaping (OptionColor?) -> Void, @ViewBuilder paint: @escaping (OptionColor) -> some View) -> some View {
        HStack(spacing: 0) {
            Button { pick(nil) } label: {
                GlyphIcon(.close, size: 14, weight: GlyphStroke.control).foregroundStyle(Theme.graphite).frame(width: 34, height: 44).contentShape(.rect)
            }
            .accessibilityLabel(Text("No Color"))
            ForEach(OptionColor.allCases, id: \.self) { color in
                Button { pick(isOn == color ? nil : color) } label: {
                    paint(color)
                        .frame(width: 36, height: 38)
                        .background(isOn == color ? Theme.accentWash : .clear, in: .rect(cornerRadius: Theme.Radius.control))
                        .contentShape(.rect)
                }
                .accessibilityLabel(Text(color.name))
                .accessibilityAddTraits(isOn == color ? .isSelected : [])
            }
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(name))
    }

    @ViewBuilder
    private func strip(@ViewBuilder _ content: () -> some View) -> some View {
        if isOnTop {
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Space.s) { content() }.padding(.horizontal, Theme.Space.m).frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .frame(height: 54)
        } else { GlassRow(height: 50) { content() } }
    }

    private func chip(isOn: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            label()
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(isOn ? Theme.accentWash : isOnTop ? Theme.paper : .clear, in: .rect(cornerRadius: corner))
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
    }

    // MARK: - A table

    @ViewBuilder
    private func tableTools(_ cell: PaperCell, _ table: TableContent) -> some View {
        Menu {
            Button { model.rearrange { $0.insertRow(at: cell.row) } } label: { Label("Insert Row Above", glyph: .arrowUp) }
            Button { model.rearrange(row: cell.row + 1) { $0.insertRow(at: cell.row + 1) } } label: { Label("Insert Row Below", glyph: .arrowDown) }
            Divider()
            Button { model.rearrange(row: cell.row - 1) { $0.moveRow(from: cell.row, to: cell.row - 1) } } label: { Label("Move Row Up", glyph: .arrowUp) }.disabled(cell.row == 0)
            Button { model.rearrange(row: cell.row + 1) { $0.moveRow(from: cell.row, to: cell.row + 1) } } label: { Label("Move Row Down", glyph: .arrowDown) }.disabled(cell.row >= table.rowCount - 1)
            Divider()
            Button(role: .destructive) { model.rearrange { $0.removeRow(at: cell.row) } } label: { Label("Delete Row", glyph: .trash) }.disabled(table.rowCount <= 1)
        } label: { word("Row") }
        Menu {
            Button { model.rearrange { $0.insertColumn(at: cell.column) } } label: { Label("Insert Column Left", glyph: .chevronLeft) }
            Button { model.rearrange(column: cell.column + 1) { $0.insertColumn(at: cell.column + 1) } } label: { Label("Insert Column Right", glyph: .chevronRight) }
            Divider()
            Button { model.rearrange(column: cell.column - 1) { $0.moveColumn(from: cell.column, to: cell.column - 1) } } label: { Label("Move Column Left", glyph: .chevronLeft) }.disabled(cell.column == 0)
            Button { model.rearrange(column: cell.column + 1) { $0.moveColumn(from: cell.column, to: cell.column + 1) } } label: { Label("Move Column Right", glyph: .chevronRight) }.disabled(cell.column >= table.columnCount - 1)
            Divider()
            Button(role: .destructive) { model.rearrange { $0.removeColumn(at: cell.column) } } label: { Label("Delete Column", glyph: .trash) }.disabled(table.columnCount <= 1)
        } label: { word("Column") }
        Menu {
            Toggle("Header Row", isOn: Binding(get: { table.hasHeaderRow }, set: { on in model.rearrange { $0.hasHeaderRow = on } }))
            Toggle("Header Column", isOn: Binding(get: { table.hasHeaderColumn }, set: { on in model.rearrange { $0.hasHeaderColumn = on } }))
            Divider()
            Button(role: .destructive) { model.remove(cell.line) } label: { Label("Delete Table", glyph: .trash) }
        } label: { face(.moreHorizontal) }
            .accessibilityLabel(Text("More"))
    }

    private func word(_ name: LocalizedStringKey) -> some View {
        HStack(spacing: 3) {
            Text(name).font(.system(size: Theme.Size.control, weight: .medium))
            GlyphIcon(.chevronDown, size: 12, weight: 2.2)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, Theme.Space.s)
        .frame(height: 44)
        .contentShape(.rect)
    }

    // MARK: - A picture, or a line, chosen

    @ViewBuilder
    private func pickedTools(_ line: PaperLine) -> some View {
        if case .picture = line.object {
            ForEach([25, 50, 75, 100], id: \.self) { share in
                let isOn = line.look.width.map { Int(($0 * 100).rounded()) } == share
                Button { model.change(line.id) { $0.look.width = Double(share) / 100 } } label: {
                    Text(verbatim: "\(share) %")
                        .font(.system(size: Theme.Size.label, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(isOn ? Theme.accent : Theme.ink2)
                        .padding(.horizontal, 8)
                        .frame(height: 40)
                        .background(isOn ? Theme.accentWash : .clear, in: .rect(cornerRadius: Theme.Radius.control))
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text("Width: \(share)%"))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
            divider
            pictureAlign(line)
            tool(.type, "Caption") { model.addCaption(to: line.id) }
            tool(.sync, "Replace") { model.asks = .photos(replacing: line.id) }
        }
        tool(.trash, "Delete") { model.remove(line.id) }
    }

    @ViewBuilder
    private func pictureAlign(_ line: PaperLine) -> some View {
        let now = line.look.align ?? .center
        tool(.alignLeft, "Left", isOn: now == .left) { model.align(.left) }
        tool(.alignCenter, "Center", isOn: now == .center) { model.align(.center) }
        tool(.alignRight, "Right", isOn: now == .right) { model.align(.right) }
    }
}

extension PaperRole {
    /// The ones offered, in the order they're found on a page.
    static let shown: [PaperRole] = [.body, .title, .subtitle, .heading1, .heading2, .heading3, .quote, .callout, .caption, .code]

    var name: LocalizedStringKey {
        switch self {
        case .title: "Title"
        case .subtitle: "Subtitle"
        case .heading1: "Heading 1"
        case .heading2: "Heading 2"
        case .heading3: "Heading 3"
        case .body: "Text"
        case .quote: "Quote"
        case .caption: "Caption"
        case .code: "Code"
        case .callout: "Callout"
        }
    }
}

// MARK: - Finding

/// The bar over the document to look for words in it, and put others in their place.
struct PaperFindBar: View {
    @Bindable var model: PaperModel
    @State private var other = ""
    @State private var replaces = false
    @State private var replaced: Int?
    @FocusState private var focus: Field?

    private enum Field { case find, replace }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.xs) {
                GlyphIcon(.searchSoft, size: 18, weight: GlyphStroke.control).foregroundStyle(Theme.graphite)
                TextField("Find in Document", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: Theme.Size.control))
                    .focused($focus, equals: .find)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit { model.step(1); focus = .find }
                    .onChange(of: model.query) { model.showFound() }
                Group {
                    if let replaced { Text("\(replaced) replaced") } else if !model.query.isEmpty {
                        Text(verbatim: model.found.isEmpty ? "0" : "\(model.foundIndex + 1)/\(model.found.count)")
                    }
                }
                .font(.footnote).monospacedDigit().foregroundStyle(Theme.graphite).lineLimit(1).fixedSize()
                button(.arrowUp, "Previous") { model.step(-1) }.disabled(model.found.isEmpty)
                button(.arrowDown, "Next") { model.step(1) }.disabled(model.found.isEmpty)
                if model.canEdit { button(.textCursor, "Replace", isOn: replaces) { replaces.toggle(); if replaces { focus = .replace } } }
                Button("Done") { model.isFinding = false; model.query = "" }
                    .font(.system(size: Theme.Size.control, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, Theme.Space.m)
            .frame(height: 48)
            if replaces {
                HStack(spacing: Theme.Space.m) {
                    TextField("Replace With", text: $other)
                        .textFieldStyle(.plain)
                        .font(.system(size: Theme.Size.control))
                        .focused($focus, equals: .replace)
                        .autocorrectionDisabled()
                        .onSubmit { model.replaceFound(with: other); focus = .replace }
                        .padding(.leading, 26)
                    Button("Replace") { model.replaceFound(with: other) }
                    Button("All") { replaced = model.replaceAll(with: other) }
                }
                .font(.system(size: Theme.Size.control, weight: .medium))
                .foregroundStyle(model.found.isEmpty ? Theme.graphite : Theme.accent)
                .buttonStyle(.plain)
                .disabled(model.found.isEmpty)
                .padding(.horizontal, Theme.Space.m)
                .frame(height: 44)
                .transition(.opacity)
            }
            Theme.line.frame(height: 0.5)
        }
        .background { Theme.page.ignoresSafeArea() }
        .animation(jfPrefersReducedMotion ? nil : Theme.Motion.quick, value: replaces)
        .onAppear { focus = .find }
        .task(id: replaced) {
            guard replaced != nil else { return }
            try? await Task.sleep(for: .seconds(2))
            replaced = nil
        }
        .jfFeedback(.jfSuccess, trigger: replaced) { _, new in new != nil }
    }

    private func button(_ glyph: Glyph, _ name: LocalizedStringKey, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            GlyphIcon(glyph, size: 19, weight: GlyphStroke.control)
                .foregroundStyle(isOn ? Theme.accent : Theme.ink2)
                .frame(width: 34, height: 40)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(name))
    }
}

// MARK: - The outline

/// The document's headings, to go to them, and how long it is.
struct PaperOutline: View {
    let model: PaperModel
    let go: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(Text("\(model.pages) pages")) · \(Text("\(model.words) words"))")
                .font(.jfSecondary).monospacedDigit()
                .foregroundStyle(Theme.graphite)
                .padding(.horizontal, Theme.Space.xl)
                .padding(.top, Theme.Space.xl)
                .padding(.bottom, Theme.Space.s)
            if model.headings.isEmpty {
                Text("The headings you write will be listed here")
                    .font(.jfBody)
                    .foregroundStyle(Theme.graphite)
                    .padding(.horizontal, Theme.Space.xl)
                    .padding(.vertical, Theme.Space.m)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(model.headings) { heading in
                            Button { go(heading.id) } label: {
                                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
                                    Text(verbatim: heading.text)
                                        .font(heading.level == 1 ? .jfBody.weight(.semibold) : heading.level == 2 ? .jfBody : .jfSecondary)
                                        .foregroundStyle(heading.level == 3 ? Theme.ink2 : Theme.ink)
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                    if let page = model.galley.headingPage(heading.id) {
                                        Text(verbatim: String(page + 1)).font(.footnote).monospacedDigit().foregroundStyle(Theme.graphite)
                                    }
                                }
                                .padding(.leading, CGFloat(heading.level - 1) * 18)
                                .padding(.horizontal, Theme.Space.xl)
                                .padding(.vertical, Theme.Space.row)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.pressableRow)
                        }
                    }
                    .padding(.bottom, Theme.Space.xl)
                }
            }
        }
        .frame(minWidth: 300, idealWidth: 340, minHeight: 200, idealHeight: 420, alignment: .top)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.page)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
#endif
