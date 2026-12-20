import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// A spreadsheet in a page, like Excel or Numbers, kept quiet: a formula bar on top, the
/// grid with its letters and numbers held in place while it scrolls, the sheets as tabs
/// below, and, while a cell is chosen, a strip to format it. Tap a cell to choose it, tap it
/// again (or the bar) to write; Return writes and moves down. While writing a formula, a tap
/// on another cell puts its name in the formula, as in Excel.
struct SheetBlockView: View {
    let block: Block
    let editor: PageEditor
    /// The page holds only this spreadsheet: the grid takes the screen.
    var fillsPage = false

    @Environment(\.locale) private var locale
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var sheetIndex = 0
    @State private var selection: CellAddress?
    @State private var draft = ""
    @FocusState private var isWriting: Bool
    @State private var offset: CGPoint = .zero
    @State private var viewport: CGSize = .zero
    @State private var position = ScrollPosition()
    @State private var renaming: Int?
    @State private var newName = ""
    @State private var deleting: Int?

    /// Screenshots: a cell chosen from the start (`-sheetDemo`).
    static var debugSelection: CellAddress?

    static let rowHeight: CGFloat = 34
    static let headerHeight: CGFloat = 26
    static let rowHeaderWidth: CGFloat = 40
    static let columnWidth: CGFloat = 104

    var body: some View {
        let workbook = block.workbook
        let index = min(sheetIndex, workbook.sheets.count - 1)
        let sheet = workbook.sheets[index]
        let calculator = SheetCalculator(workbook)
        VStack(spacing: 0) {
            formulaBar(sheet)
            Theme.line.frame(height: 1)
            grid(sheet, index: index, calculator: calculator)
            Theme.line.frame(height: 1)
            if selection != nil, isEnabled {
                formatStrip(sheet)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                Theme.line.frame(height: 1)
            }
            tabs(workbook, current: index)
        }
        .background(Theme.page)
        .clipShape(.rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.line, lineWidth: 1) }
        .padding(.vertical, Theme.Space.xs)
        .animation(reduceMotion ? nil : Theme.Motion.standard, value: selection == nil)
        .onChange(of: isWriting) { _, writing in
            if !writing { commit() }
        }
        .alert("Rename Sheet", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Rename") {
                if let renaming { editor.editSheet(block) { $0.renameSheet(at: renaming, to: newName) } }
                renaming = nil
            }
        }
        .alert("Delete this sheet?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Cancel", role: .cancel) { deleting = nil }
            Button("Delete", role: .destructive) {
                if let deleting { deleteSheet(deleting) }
                deleting = nil
            }
        } message: {
            Text("Its cells go with it, and formulas that use them show #REF!.")
        }
        .sensoryFeedback(.selection, trigger: selection)
        .onAppear {
            if let chosen = Self.debugSelection, selection == nil {
                selection = chosen
                draft = workbook.sheets[index][chosen].input
            }
        }
    }

    // MARK: - Formula bar

    private func formulaBar(_ sheet: Sheet) -> some View {
        HStack(spacing: Theme.Space.s) {
            Text(verbatim: selection?.description ?? "–")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(selection == nil ? Theme.graphite : Theme.ink)
                .frame(minWidth: 44)
                .padding(.vertical, 5)
                .background(Theme.paper, in: .capsule)
                .contentTransition(.numericText())
                .animation(Theme.Motion.quick, value: selection)
            GlyphIcon(.function, size: 17, weight: GlyphStroke.control)
                .foregroundStyle(Theme.graphite)
            TextField("Write a value, or = for a formula", text: $draft)
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
                .focused($isWriting)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .submitLabel(.next)
                .onSubmit { commit(thenMoveDown: true) }
                .disabled(selection == nil)
            if isWriting {
                Button {
                    isWriting = false
                } label: {
                    GlyphIcon(.check, size: 18, weight: GlyphStroke.control)
                        .foregroundStyle(Theme.ink)
                        .frame(width: 30, height: 30)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Done"))
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .padding(.horizontal, Theme.Space.m)
        .frame(height: 46)
        .animation(Theme.Motion.quick, value: isWriting)
    }

    // MARK: - Grid

    private func grid(_ sheet: Sheet, index: Int, calculator: SheetCalculator) -> some View {
        let widths = (0..<sheet.columns).map { width(of: $0, in: sheet) }
        var lefts: [CGFloat] = []
        var x: CGFloat = 0
        for width in widths {
            lefts.append(x)
            x += width
        }
        return ZStack(alignment: .topLeading) {
            ScrollView([.horizontal, .vertical]) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<sheet.rows, id: \.self) { row in
                        HStack(spacing: 0) {
                            ForEach(0..<sheet.columns, id: \.self) { column in
                                cell(CellAddress(column: column, row: row), width: widths[column], sheet: sheet, index: index, calculator: calculator)
                            }
                        }
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let selection, selection.row < sheet.rows, selection.column < sheet.columns {
                        RoundedRectangle(cornerRadius: 3)
                            .strokeBorder(Theme.accent, lineWidth: 2)
                            .frame(width: widths[selection.column] + 1, height: Self.rowHeight + 1)
                            .offset(x: lefts[selection.column] - 0.5, y: CGFloat(selection.row) * Self.rowHeight - 0.5)
                            .allowsHitTesting(false)
                            .animation(reduceMotion ? nil : Theme.Motion.quick, value: selection)
                    }
                }
                .padding(.leading, Self.rowHeaderWidth)
                .padding(.top, Self.headerHeight)
            }
            .scrollPosition($position)
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: CGRect.self) { geometry in
                CGRect(origin: CGPoint(x: geometry.contentOffset.x + geometry.contentInsets.leading,
                                       y: geometry.contentOffset.y + geometry.contentInsets.top),
                       size: geometry.containerSize)
            } action: { _, frame in
                offset = frame.origin
                viewport = frame.size
            }
            columnHeaders(widths: widths)
            rowHeaders(rows: sheet.rows)
            // The corner, over both.
            Theme.paper
                .frame(width: Self.rowHeaderWidth, height: Self.headerHeight)
                .overlay(alignment: .trailing) { Theme.line.frame(width: 0.5) }
                .overlay(alignment: .bottom) { Theme.line.frame(height: 0.5) }
        }
        .containerRelativeFrame(.vertical) { length, _ in fillsPage ? max(length - 300, 380) : gridHeight }
        .clipped()
    }

    private var gridHeight: CGFloat { Self.headerHeight + Self.rowHeight * 9 }

    private func width(of column: Int, in sheet: Sheet) -> CGFloat {
        sheet.widths[CellAddress.columnName(column)].map { CGFloat($0) } ?? Self.columnWidth
    }

    private func cell(_ address: CellAddress, width: CGFloat, sheet: Sheet, index: Int, calculator: SheetCalculator) -> some View {
        let stored = sheet[address]
        let isLive = isWriting && address == selection
        let value = isLive ? SheetValue.text(draft) : calculator.value(sheet: index, address)
        let text = isLive ? draft : calculator.display(sheet: index, address, locale: locale)
        let alignment: Alignment = switch stored.align {
        case .left: .leading
        case .center: .center
        case .right: .trailing
        case nil: value.number != nil ? .trailing : (value.isError || isBool(value) ? .center : .leading)
        }
        return Text(verbatim: text)
            .font(.system(size: 14, weight: stored.bold ? .semibold : .regular))
            .italic(stored.italic)
            .monospacedDigit()
            .foregroundStyle(value.isError ? Theme.overdue : Theme.ink)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 7)
            .frame(width: width, height: Self.rowHeight, alignment: alignment)
            .background(isLive ? Theme.accentWash : .clear)
            .overlay(alignment: .trailing) { Theme.line.frame(width: 0.5) }
            .overlay(alignment: .bottom) { Theme.line.frame(height: 0.5) }
            .contentShape(.rect)
            .onTapGesture { tap(address, in: sheet) }
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: "\(address.description), \(text)"))
            .accessibilityAddTraits(address == selection ? [.isButton, .isSelected] : .isButton)
    }

    private func isBool(_ value: SheetValue) -> Bool {
        if case .bool = value { true } else { false }
    }

    /// The letters on top, moving with the grid sideways and staying put going down.
    private func columnHeaders(widths: [CGFloat]) -> some View {
        Theme.paper
            .frame(height: Self.headerHeight)
            .overlay(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(widths.indices, id: \.self) { column in
                        let isChosen = selection?.column == column
                        Text(verbatim: CellAddress.columnName(column))
                            .font(.system(size: 11, weight: isChosen ? .bold : .medium, design: .rounded))
                            .foregroundStyle(isChosen ? Theme.accent : Theme.graphite)
                            .frame(width: widths[column], height: Self.headerHeight)
                            .background(isChosen ? Theme.accentWash : .clear)
                            .overlay(alignment: .trailing) { Theme.line.frame(width: 0.5) }
                    }
                }
                .offset(x: -offset.x)
            }
            .overlay(alignment: .bottom) { Theme.line.frame(height: 0.5) }
            .clipped()
            .padding(.leading, Self.rowHeaderWidth)
            .allowsHitTesting(false)
    }

    /// The row numbers on the left, only those in view, moving with the grid up and down.
    private func rowHeaders(rows: Int) -> some View {
        let first = max(0, Int(offset.y / Self.rowHeight))
        let count = Int((viewport.height == 0 ? gridHeight : viewport.height) / Self.rowHeight) + 2
        let shown = first..<min(rows, first + count)
        return Theme.paper
            .frame(width: Self.rowHeaderWidth)
            .overlay(alignment: .topLeading) {
                VStack(spacing: 0) {
                    ForEach(shown, id: \.self) { row in
                        let isChosen = selection?.row == row
                        Text(verbatim: "\(row + 1)")
                            .font(.system(size: 11, weight: isChosen ? .bold : .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(isChosen ? Theme.accent : Theme.graphite)
                            .frame(width: Self.rowHeaderWidth, height: Self.rowHeight)
                            .background(isChosen ? Theme.accentWash : .clear)
                            .overlay(alignment: .bottom) { Theme.line.frame(height: 0.5) }
                    }
                }
                .offset(y: CGFloat(first) * Self.rowHeight - offset.y)
            }
            .overlay(alignment: .trailing) { Theme.line.frame(width: 0.5) }
            .clipped()
            .padding(.top, Self.headerHeight)
            .allowsHitTesting(false)
    }

    // MARK: - Format strip

    private func formatStrip(_ sheet: Sheet) -> some View {
        let address = selection ?? CellAddress(column: 0, row: 0)
        let stored = sheet[address]
        return ScrollView(.horizontal) {
            HStack(spacing: 2) {
                stripButton(.bold, label: "Bold", on: stored.bold) { format { $0.bold.toggle() } }
                stripButton(.italic, label: "Italic", on: stored.italic) { format { $0.italic.toggle() } }
                stripButton(alignGlyph(stored.align), label: "Alignment", on: stored.align != nil) {
                    format { cell in
                        cell.align = switch cell.align {
                        case nil: .left
                        case .left: .center
                        case .center: .right
                        case .right: nil
                        }
                    }
                }
                Menu {
                    Picker("Number Format", selection: Binding(get: { stored.format }, set: { new in format { $0.format = new } })) {
                        Text("Automatic").tag(SheetCell.Format.automatic)
                        Text("Number").tag(SheetCell.Format.number)
                        Text("Currency").tag(SheetCell.Format.currency)
                        Text("Percent").tag(SheetCell.Format.percent)
                    }
                } label: {
                    Text(verbatim: formatMark(stored.format))
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(stored.format == .automatic ? Theme.ink2 : Theme.accent)
                        .frame(minWidth: 40, minHeight: 38)
                        .contentShape(.rect)
                }
                .accessibilityLabel(Text("Number Format"))
                divider
                stripButton(.sigma, label: "Sum", on: false) { autoSum(in: sheet) }
                Menu {
                    Section {
                        Button { change { $0.insertRows(sheet: sheetIndex, at: address.row) } } label: { Label("Insert Row Above", glyph: .arrowUp) }
                        Button { change { $0.insertRows(sheet: sheetIndex, at: address.row + 1) } } label: { Label("Insert Row Below", glyph: .arrowDown) }
                        Button { change { $0.insertColumns(sheet: sheetIndex, at: address.column) } } label: { Label("Insert Column Left", glyph: .chevronLeft) }
                        Button { change { $0.insertColumns(sheet: sheetIndex, at: address.column + 1) } } label: { Label("Insert Column Right", glyph: .chevronRight) }
                    }
                    Section {
                        Button { resize(address.column, by: 32, in: sheet) } label: { Label("Wider Column", glyph: .maximize) }
                        Button { resize(address.column, by: -32, in: sheet) } label: { Label("Narrower Column", glyph: .minus) }
                    }
                    Section {
                        Button(role: .destructive) { change { $0.deleteRows(sheet: sheetIndex, at: address.row) } } label: { Label("Delete Row", glyph: .trash) }
                        Button(role: .destructive) { change { $0.deleteColumns(sheet: sheetIndex, at: address.column) } } label: { Label("Delete Column", glyph: .trash) }
                    }
                } label: {
                    GlyphIcon(.table, size: 19, weight: GlyphStroke.control)
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 40, height: 38)
                        .contentShape(.rect)
                }
                .accessibilityLabel(Text("Rows and Columns"))
                stripButton(.eraser, label: "Clear Cell", on: false) {
                    draft = ""
                    edit(address) { $0 = SheetCell() }
                }
            }
            .padding(.horizontal, Theme.Space.s)
        }
        .scrollIndicators(.hidden)
        .frame(height: 44)
    }

    private var divider: some View {
        Theme.line.frame(width: 1, height: 20).padding(.horizontal, 4)
    }

    private func stripButton(_ glyph: Glyph, label: LocalizedStringKey, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            GlyphIcon(glyph, size: 19, weight: GlyphStroke.control)
                .foregroundStyle(on ? Theme.accent : Theme.ink2)
                .frame(width: 40, height: 38)
                .background(on ? Theme.accentWash : .clear, in: .rect(cornerRadius: 10))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func alignGlyph(_ align: SheetCell.Align?) -> Glyph {
        switch align {
        case .center: .alignCenter
        case .right: .alignRight
        default: .alignLeft
        }
    }

    private func formatMark(_ format: SheetCell.Format) -> String {
        switch format {
        case .automatic: "123"
        case .number: "0.00"
        case .currency: Locale.current.currencySymbol ?? "$"
        case .percent: "%"
        }
    }

    // MARK: - Tabs

    private func tabs(_ workbook: Workbook, current: Int) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Space.xs) {
                ForEach(workbook.sheets.indices, id: \.self) { index in
                    let isCurrent = index == current
                    Button {
                        guard index != current else { return }
                        commit()
                        withAnimation(Theme.Motion.quick) {
                            sheetIndex = index
                            selection = nil
                            draft = ""
                        }
                    } label: {
                        Text(verbatim: workbook.sheets[index].name)
                            .font(.system(size: 13, weight: isCurrent ? .semibold : .regular))
                            .foregroundStyle(isCurrent ? Theme.ink : Theme.graphite)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(isCurrent ? Theme.paper : .clear, in: .capsule)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            newName = workbook.sheets[index].name
                            renaming = index
                        } label: { Label("Rename", glyph: .type) }
                        Button {
                            editor.editSheet(block) { book in
                                var copy = book.sheets[index]
                                copy.id = UUID().uuidString
                                copy.name = book.freshSheetName(base: workbook.sheets[index].name)
                                book.sheets.insert(copy, at: index + 1)
                            }
                        } label: { Label("Duplicate", glyph: .copy) }
                        if workbook.sheets.count > 1 {
                            Button(role: .destructive) { deleting = index } label: { Label("Delete", glyph: .trash) }
                        }
                    }
                }
                if isEnabled {
                    Button(action: addSheet) {
                        GlyphIcon(.plus, size: 17, weight: GlyphStroke.control)
                            .foregroundStyle(Theme.graphite)
                            .frame(width: 32, height: 30)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Add Sheet"))
                }
            }
            .padding(.horizontal, Theme.Space.s)
        }
        .scrollIndicators(.hidden)
        .frame(height: 44)
        .animation(Theme.Motion.quick, value: workbook.sheets.map(\.id))
    }

    private func addSheet() {
        commit()
        let base = String(localized: "Sheet")
        var added = 0
        editor.editSheet(block) { book in
            book.sheets.append(Sheet(name: book.freshSheetName(base: base)))
            added = book.sheets.count - 1
        }
        withAnimation(Theme.Motion.quick) {
            sheetIndex = added
            selection = nil
            draft = ""
        }
    }

    private func deleteSheet(_ index: Int) {
        editor.editSheet(block) { book in
            guard book.sheets.count > 1, book.sheets.indices.contains(index) else { return }
            book.sheets.remove(at: index)
        }
        sheetIndex = max(0, min(sheetIndex, block.workbook.sheets.count - 1) - (index < sheetIndex ? 1 : 0))
        selection = nil
        draft = ""
    }

    // MARK: - Choosing and writing

    private func tap(_ address: CellAddress, in sheet: Sheet) {
        guard isEnabled else { return }
        // Writing a formula: the cell's name goes into it.
        if isWriting, address != selection, draft.hasPrefix("="), let last = draft.last, "=(+-*/,;:&^<>".contains(last) {
            draft += address.description
            return
        }
        if address == selection {
            isWriting = true
            return
        }
        commit()
        selection = address
        draft = sheet[address].input
    }

    /// Writes what's in the bar to the chosen cell, if it changed.
    private func commit(thenMoveDown: Bool = false) {
        guard let address = selection else { return }
        let sheet = block.workbook.sheets[min(sheetIndex, block.workbook.sheets.count - 1)]
        if sheet[address].input != draft {
            let text = draft
            edit(address) { $0.input = text }
        }
        guard thenMoveDown else { return }
        let next = CellAddress(column: address.column, row: min(address.row + 1, Sheet.maxRows - 1))
        selection = next
        draft = block.workbook.sheets[min(sheetIndex, block.workbook.sheets.count - 1)][next].input
        reveal(next)
        // Keep writing down the column, as in Excel.
        DispatchQueue.main.async { isWriting = true }
    }

    /// Scrolls so the cell shows, if it's below or above what's in view.
    private func reveal(_ address: CellAddress) {
        guard viewport.height > 0 else { return }
        let top = CGFloat(address.row) * Self.rowHeight
        let visibleTop = offset.y
        let visibleBottom = offset.y + viewport.height - Self.headerHeight
        if top + Self.rowHeight > visibleBottom {
            withAnimation(Theme.Motion.quick) {
                position.scrollTo(point: CGPoint(x: offset.x, y: top + Self.rowHeight - viewport.height + Self.headerHeight + Self.rowHeight))
            }
        } else if top < visibleTop {
            withAnimation(Theme.Motion.quick) { position.scrollTo(point: CGPoint(x: offset.x, y: top)) }
        }
    }

    private func edit(_ address: CellAddress, _ change: (inout SheetCell) -> Void) {
        let index = sheetIndex
        editor.editSheet(block) { book in
            guard book.sheets.indices.contains(index) else { return }
            var cell = book.sheets[index][address]
            change(&cell)
            book.sheets[index][address] = cell
        }
    }

    private func format(_ change: (inout SheetCell) -> Void) {
        guard let address = selection else { return }
        commit()
        edit(address, change)
    }

    private func change(_ apply: (inout Workbook) -> Void) {
        commit()
        editor.editSheet(block, apply)
        if let selection {
            draft = block.workbook.sheets[min(sheetIndex, block.workbook.sheets.count - 1)][selection].input
        }
    }

    private func resize(_ column: Int, by delta: CGFloat, in sheet: Sheet) {
        let index = sheetIndex
        let letters = CellAddress.columnName(column)
        let width = min(max(self.width(of: column, in: sheet) + delta, 56), 320)
        editor.editSheet(block) { book in
            guard book.sheets.indices.contains(index) else { return }
            book.sheets[index].widths[letters] = width == Self.columnWidth ? nil : Double(width)
        }
    }

    /// Σ: sums the numbers just above (or to the left), or starts a SUM to fill in.
    private func autoSum(in sheet: Sheet) {
        guard let address = selection else { return }
        let calculator = SheetCalculator(block.workbook)
        func isNumber(_ cell: CellAddress) -> Bool { calculator.value(sheet: sheetIndex, cell).number != nil }
        var top = address.row
        while top > 0, isNumber(CellAddress(column: address.column, row: top - 1)) { top -= 1 }
        if top < address.row {
            draft = "=SUM(\(CellAddress(column: address.column, row: top)):\(CellAddress(column: address.column, row: address.row - 1)))"
            commit()
            return
        }
        var left = address.column
        while left > 0, isNumber(CellAddress(column: left - 1, row: address.row)) { left -= 1 }
        if left < address.column {
            draft = "=SUM(\(CellAddress(column: left, row: address.row)):\(CellAddress(column: address.column - 1, row: address.row)))"
            commit()
            return
        }
        draft = "=SUM("
        isWriting = true
    }
}
