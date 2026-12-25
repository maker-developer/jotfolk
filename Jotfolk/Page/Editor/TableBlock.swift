import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// A table in a page, like Notion's simple table: plain text cells, an optional header row
/// and column. Tap a cell to write; Return moves down. While a cell is being edited, the glass
/// bar above the keyboard offers rows, columns and headers. The thin bars on the right and
/// below add a column or a row.
struct TableBlockView: View {
    let block: Block
    let editor: PageEditor

    @FocusState private var focus: Cell?
    @State private var width: CGFloat = 0

    static let minColumnWidth: CGFloat = 104
    private static let addBarThickness: CGFloat = 18
    private static let gap: CGFloat = 4

    struct Cell: Hashable {
        var row: Int
        var column: Int
    }

    /// The bars that add a row or a column show while the table is being written in; read,
    /// it spans the text's width like any block. VoiceOver always has them.
    private var showsAddBars: Bool {
        isEditingHere || voiceOver
    }

    private var isEditingHere: Bool { editor.tableBeingEdited?.uuid == block.uuid }
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        let table = block.table
        VStack(alignment: .leading, spacing: Self.gap) {
            HStack(alignment: .top, spacing: Self.gap) {
                ScrollView(.horizontal) {
                    grid(table, columnWidth: columnWidth(for: table))
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .scrollClipDisabled(false)
                if showsAddBars {
                    addBar(vertical: true) {
                        editor.addTableColumn(to: block)
                    }
                    .disabled(table.columnCount >= TableContent.maxColumns)
                    .accessibilityLabel(Text("Add Column"))
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if showsAddBars {
                addBar(vertical: false) {
                    editor.addTableRow(to: block)
                }
                .padding(.trailing, Self.addBarThickness + Self.gap)
                .disabled(table.rowCount >= TableContent.maxRows)
                .accessibilityLabel(Text("Add Row"))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(Theme.Motion.gentle, value: showsAddBars)
        .padding(.vertical, Theme.Space.xs)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: focus) { _, cell in
            editor.didFocusTableCell(cell.map { PageEditor.TableCell(blockID: block.uuid, row: $0.row, column: $0.column) }, in: block)
        }
        .onChange(of: editor.tableCellToFocus, initial: true) {
            guard let request = editor.tableCellToFocus, request.blockID == block.uuid else { return }
            editor.tableCellToFocus = nil
            // On the next pass, so a row or column that was just added has its field.
            DispatchQueue.main.async { focus = Cell(row: request.row, column: request.column) }
        }
        .onChange(of: editor.tableKeyboardDismissals) {
            if focus != nil { focus = nil }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Table"))
    }

    /// Columns share the page's width; past a few, they keep a readable width and scroll.
    private func columnWidth(for table: TableContent) -> CGFloat {
        let available = width - (showsAddBars ? Self.addBarThickness + Self.gap : 0)
        guard available > 0, table.columnCount > 0 else { return Self.minColumnWidth }
        return max(Self.minColumnWidth, (available / CGFloat(table.columnCount)).rounded(.down))
    }

    // MARK: - Grid

    private func grid(_ table: TableContent, columnWidth: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<table.rowCount, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<table.columnCount, id: \.self) { column in
                        cell(table, row: row, column: column, width: columnWidth)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .clipShape(.rect(cornerRadius: Theme.Radius.control, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .strokeBorder(Theme.line, lineWidth: 1)
        }
    }

    private func cell(_ table: TableContent, row: Int, column: Int, width: CGFloat) -> some View {
        let cell = Cell(row: row, column: column)
        let isHeader = (table.hasHeaderRow && row == 0) || (table.hasHeaderColumn && column == 0)
        let isFocused = focus == cell
        return TextField("", text: text(row: row, column: column, in: table), axis: .vertical)
            .font(isHeader ? .jfBody.weight(.semibold) : .jfBody)
            .foregroundStyle(Theme.ink)
            .tint(Theme.accent)
            .textFieldStyle(.plain)
            .focused($focus, equals: cell)
            .padding(.horizontal, Theme.Space.s + 2)
            .padding(.vertical, Theme.Space.s)
            .frame(width: width, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .background(isHeader ? Theme.paper : Color.clear)
            .overlay(alignment: .trailing) {
                if column < table.columnCount - 1 {
                    Rectangle().fill(Theme.line).frame(width: 1)
                }
            }
            .overlay(alignment: .bottom) {
                if row < table.rowCount - 1 {
                    Rectangle().fill(Theme.line).frame(height: 1)
                }
            }
            .overlay {
                if isFocused {
                    Rectangle()
                        .fill(Theme.accent.opacity(0.05))
                        .overlay { Rectangle().strokeBorder(Theme.accent, lineWidth: 1.5) }
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .animation(Theme.Motion.quick, value: isFocused)
            .contentShape(.rect)
            .onTapGesture { focus = cell }
            .accessibilityLabel(Text("Row \(row + 1), column \(column + 1)"))
    }

    /// A cell's text. Return doesn't break the line: it moves to the cell below, adding a row
    /// at the end if the last one has something in it.
    private func text(row: Int, column: Int, in table: TableContent) -> Binding<String> {
        Binding {
            table[row, column]
        } set: { newValue in
            guard newValue.contains("\n") else {
                editor.editTable(block) { $0[row, column] = newValue }
                return
            }
            let cleaned = newValue.replacingOccurrences(of: "\n", with: "")
            var next: Cell?
            editor.editTable(block) { table in
                table[row, column] = cleaned
                if row + 1 < table.rowCount {
                    next = Cell(row: row + 1, column: column)
                } else if !table.rows[row].allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                    table.insertRow(at: row + 1)
                    next = Cell(row: row + 1, column: column)
                }
            }
            if let next {
                DispatchQueue.main.async { focus = next }
            } else {
                focus = nil
            }
        }
    }

    // MARK: - Add bars

    /// A thin bar beside or under the table with a plus, to add a column or a row.
    private func addBar(vertical: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .fill(Theme.paper)
                .overlay {
                    ChatSymbol("plus", size: 12.5, weight: .semibold)
                        .foregroundStyle(Theme.graphite)
                }
                .frame(width: vertical ? Self.addBarThickness : nil, height: vertical ? nil : Self.addBarThickness)
                .frame(maxWidth: vertical ? nil : .infinity, maxHeight: vertical ? .infinity : nil)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
    }
}

/// The glass bar's tools while a table cell is being edited: the cell's row and column,
/// headers, and removing the table.
struct TableToolbarItems: View {
    let block: Block
    let cell: PageEditor.TableCell
    let editor: PageEditor

    var body: some View {
        let table = block.table
        ControlSymbol(.table, size: Theme.Icon.m)
            .foregroundStyle(Theme.graphite)
            .frame(width: Theme.Control.regular, height: Theme.Control.touch)
            .accessibilityHidden(true)

        Menu {
            Button { editor.insertTableRow(near: cell, below: false) } label: { Label("Insert Row Above", glyph: .arrowUp) }
            Button { editor.insertTableRow(near: cell, below: true) } label: { Label("Insert Row Below", glyph: .arrowDown) }
            Divider()
            Button { editor.moveTableRow(cell, by: -1) } label: { Label("Move Row Up", glyph: .arrowUp) }
                .disabled(cell.row == 0)
            Button { editor.moveTableRow(cell, by: 1) } label: { Label("Move Row Down", glyph: .arrowDown) }
                .disabled(cell.row >= table.rowCount - 1)
            Divider()
            Button(role: .destructive) { editor.deleteTableRow(cell) } label: { Label("Delete Row", glyph: .trash) }
                .disabled(table.rowCount <= 1)
        } label: {
            label("Row")
        }
        .accessibilityLabel(Text("Row"))

        Menu {
            Button { editor.insertTableColumn(near: cell, right: false) } label: { Label("Insert Column Left", glyph: .chevronLeft) }
            Button { editor.insertTableColumn(near: cell, right: true) } label: { Label("Insert Column Right", glyph: .chevronRight) }
            Divider()
            Button { editor.moveTableColumn(cell, by: -1) } label: { Label("Move Column Left", glyph: .chevronLeft) }
                .disabled(cell.column == 0)
            Button { editor.moveTableColumn(cell, by: 1) } label: { Label("Move Column Right", glyph: .chevronRight) }
                .disabled(cell.column >= table.columnCount - 1)
            Divider()
            Button(role: .destructive) { editor.deleteTableColumn(cell) } label: { Label("Delete Column", glyph: .trash) }
                .disabled(table.columnCount <= 1)
        } label: {
            label("Column")
        }
        .accessibilityLabel(Text("Column"))

        Menu {
            Toggle(isOn: Binding(get: { table.hasHeaderRow }, set: { on in editor.editTable(block) { $0.hasHeaderRow = on } })) {
                Text("Header Row")
            }
            Toggle(isOn: Binding(get: { table.hasHeaderColumn }, set: { on in editor.editTable(block) { $0.hasHeaderColumn = on } })) {
                Text("Header Column")
            }
            Divider()
            Button(role: .destructive) { editor.deleteTable(block) } label: { Label("Delete Table", glyph: .trash) }
        } label: {
            ControlSymbol(.moreHorizontal, size: Theme.Icon.l)
                .foregroundStyle(Theme.ink)
                .frame(width: Theme.Control.touch, height: Theme.Control.touch)
                .contentShape(.rect)
        }
        .accessibilityLabel(Text("More"))
    }

    private func label(_ title: LocalizedStringKey) -> some View {
        HStack(spacing: 3) {
            Text(title)
            ControlSymbol(.chevronDown, size: Theme.Icon.xs)
        }
        .font(.jfSecondary.weight(.medium))
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, Theme.Space.s)
        .frame(height: 44)
        .contentShape(.rect)
    }
}
