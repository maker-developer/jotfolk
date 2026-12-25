import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// What a page's menu asks of the spreadsheet it shows.
enum SheetRequest: Equatable { case find, importFile }

/// The files a table comes from: Excel, and tables as text.
enum SheetFileTypes {
    static let all: [UTType] = [.commaSeparatedText, .tabSeparatedText, .plainText] + [UTType("org.openxmlformats.spreadsheetml.sheet")].compactMap { $0 }
}

/// A spreadsheet, whole: the line to write in on top, the cells in all the room there is, and
/// the tools and sheets below. No page around it.
struct SheetScreen: View {
    let block: Block
    let editor: PageEditor
    var canEdit = true
    @Binding var request: SheetRequest?
    @State private var model: SheetModel?

    var body: some View {
        ZStack {
            Theme.page
            if let model { SheetWorkspace(model: model, canEdit: canEdit, request: $request) }
        }
        .onAppear { if model == nil { model = SheetModel(block: block, editor: editor) } }
        .onChange(of: block.payload) { model?.refresh() }
        .onDisappear { model?.stopWriting() }
    }
}

private struct SheetWorkspace: View {
    @Bindable var model: SheetModel
    let canEdit: Bool
    @Binding var request: SheetRequest?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.modelContext) private var modelContext
    @State private var scale: CGFloat = 1
    @State private var isImporting = false
    @State private var importFailed = false
    @State private var showsFunctions = false
    @State private var showsColors = false
    @State private var chartShown: ChartShown?
    @State private var showsNoNumbers = false
    @State private var renaming: Int?
    @State private var newName = ""
    @State private var deleting: Int?
    @AppStorage("sheet.summary") private var summaryKind = 0
    @FocusState private var isFinding: Bool

    private struct ChartShown: Identifiable { let id: String }

    var body: some View {
        VStack(spacing: 0) {
            if model.isFinding { findBar } else { formulaBar }
            Theme.line.frame(height: 0.5)
            SheetGrid(model: model, canEdit: canEdit, scale: $scale) { chartShown = ChartShown(id: $0.id) }
                .overlay(alignment: .bottom) {
                    if canEdit, model.isEmpty, !model.isWriting {
                        SheetStartersCard(onPick: start) { isImporting = true }
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .clipped()
            Theme.line.frame(height: 0.5)
            if canEdit {
                if model.isWriting { writingKeys } else { tools }
            }
            if !model.isWriting { footer }
        }
        .background(Theme.page)
        .animation(reduceMotion ? nil : Theme.Motion.standard, value: model.isEmpty)
        .animation(reduceMotion ? nil : Theme.Motion.quick, value: model.isFinding)
        .jfFeedback(.jfSelect, trigger: model.selection)
        .onChange(of: request) { _, new in
            switch new {
            case .find: model.stopWriting(); model.isFinding = true; isFinding = true
            case .importFile: isImporting = true
            case nil: return
            }
            request = nil
        }
        .sheet(isPresented: $showsFunctions) { SheetFunctionsSheet(model: model).presentationDragIndicator(.visible) }
        .sheet(item: $chartShown) { SheetChartEditor(model: model, id: $0.id).presentationDetents([.large]).presentationDragIndicator(.visible) }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: SheetFileTypes.all) { result in
            guard case .success(let url) = result else { return }
            bring(url)
        }
        .alert("That file couldn't be read", isPresented: $importFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Jotfolk opens Excel files (.xlsx) and tables as text (.csv, .tsv).")
        }
        .alert("There are no numbers to draw", isPresented: $showsNoNumbers) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Choose some cells with numbers, or one next to them.")
        }
        .alert("Rename Sheet", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Rename") {
                if let renaming { model.apply { $0.renameSheet(at: renaming, to: newName) } }
                renaming = nil
            }
        }
        .alert("Delete this sheet?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Cancel", role: .cancel) { deleting = nil }
            Button("Delete", role: .destructive) {
                if let deleting { delete(deleting) }
                deleting = nil
            }
        } message: {
            Text("Its cells go with it, and formulas that use them show #REF!.")
        }
        #if DEBUG
        .onAppear { openForScreenshots() }
        #endif
    }

    // MARK: - The line on top

    private var formulaBar: some View {
        HStack(spacing: Theme.Space.s) {
            Text(verbatim: model.selection.isSingle ? model.active.description : "\(model.selection.rows.count) × \(model.selection.columns.count)")
                .font(.system(size: Theme.Size.label, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(minWidth: 46, minHeight: 28)
                .background(Theme.paper, in: .capsule)
                .fixedSize()
                .contentTransition(.numericText())
                .animation(Theme.Motion.quick, value: model.selection)
            Button { showsFunctions = true } label: {
                GlyphIcon(.function, size: 18, weight: GlyphStroke.control)
                    .foregroundStyle(model.draft.hasPrefix("=") ? Theme.accent : Theme.graphite)
                    .frame(width: 32, height: 40)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!canEdit)
            .accessibilityLabel(Text("Functions"))
            SheetFormulaField(model: model)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .disabled(!canEdit)
            if model.isWriting {
                barButton(.close, "Cancel", Theme.graphite) { model.stopWriting(saving: false) }
                barButton(.check, "Done", Theme.accent) { model.stopWriting() }
            }
        }
        .padding(.horizontal, Theme.Space.m)
        .frame(height: 48)
        .animation(reduceMotion ? nil : Theme.Motion.quick, value: model.isWriting)
    }

    private func barButton(_ glyph: Glyph, _ name: LocalizedStringKey, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            GlyphIcon(glyph, size: 19, weight: GlyphStroke.control)
                .foregroundStyle(color)
                .frame(width: 36, height: 40)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(name))
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }

    private var findBar: some View {
        HStack(spacing: Theme.Space.xs) {
            GlyphIcon(.searchSoft, size: 18, weight: GlyphStroke.control).foregroundStyle(Theme.graphite)
            TextField("Find in Sheet", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: Theme.Size.control))
                .focused($isFinding)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { model.findNext(1); isFinding = true }
            if !model.query.isEmpty {
                Text(verbatim: model.found.isEmpty ? "0" : "\(model.foundIndex + 1)/\(model.found.count)")
                    .font(.footnote).monospacedDigit().foregroundStyle(Theme.graphite)
            }
            barButton(.arrowUp, "Previous", Theme.ink2) { model.findNext(-1) }.disabled(model.found.isEmpty)
            barButton(.arrowDown, "Next", Theme.ink2) { model.findNext(1) }.disabled(model.found.isEmpty)
            Button("Done") { model.isFinding = false; model.query = "" }
                .font(.system(size: Theme.Size.control, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .buttonStyle(.plain)
        }
        .padding(.horizontal, Theme.Space.m)
        .frame(height: 48)
    }

    // MARK: - Over the keyboard

    private var writingKeys: some View {
        VStack(spacing: 0) {
            let suggestions = model.suggestions
            let spanish = SheetWords.isSpanish
            if !suggestions.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: Theme.Space.s) {
                        ForEach(suggestions) { function in
                            Button { model.insert(function) } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(verbatim: function.title(spanish: spanish)).font(.system(size: Theme.Size.label, weight: .semibold)).foregroundStyle(Theme.accent)
                                    Text(verbatim: function.purpose(spanish: spanish)).font(.system(size: Theme.Size.note)).foregroundStyle(Theme.graphite)
                                }
                                .padding(.horizontal, 12)
                                .frame(height: 42)
                                .background(Theme.accentWash, in: .rect(cornerRadius: Theme.Radius.control))
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                    .padding(.horizontal, Theme.Space.m)
                    .padding(.top, Theme.Space.s)
                }
                .scrollIndicators(.hidden)
            } else if let function = model.openFunction, !function.arguments(spanish: spanish).isEmpty {
                HStack(spacing: 6) {
                    Text("\(Text(verbatim: function.title(spanish: spanish)).fontWeight(.semibold).foregroundStyle(Theme.ink))\(Text(verbatim: "(\(function.arguments(spanish: spanish)))").foregroundStyle(Theme.accent))")
                        .font(.system(size: Theme.Size.label))
                    Spacer(minLength: 0)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.s)
            }
            HStack(spacing: 0) {
                Button { model.usesNumberPad.toggle() } label: {
                    Text(verbatim: model.usesNumberPad ? "abc" : "123")
                        .font(.system(size: Theme.Size.label, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 46, height: 36)
                        .background(Theme.paper, in: .capsule)
                }
                .buttonStyle(.pressable)
                .padding(.leading, Theme.Space.m)
                .accessibilityLabel(model.usesNumberPad ? Text("Letters") : Text("Numbers"))
                ScrollView(.horizontal) {
                    HStack(spacing: 2) {
                        ForEach(["=", "+", "-", "*", "/", "(", ")", ":", SheetWords.separator, "%", "$", "<", ">", "\"", "&"], id: \.self) { mark in
                            Button { model.type(mark) } label: {
                                Text(verbatim: mark == "*" ? "×" : mark == "/" ? "÷" : mark == "-" ? "−" : mark)
                                    .font(.system(size: Theme.Size.title, weight: .medium, design: .rounded))
                                    .foregroundStyle(Theme.ink)
                                    .frame(width: 38, height: 44)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                    .padding(.horizontal, Theme.Space.xs)
                }
                .scrollIndicators(.hidden)
                nextButton(.arrowRight, "Next Column") { model.next(columns: 1, rows: 0) }
                nextButton(.arrowDown, "Next Row") { model.next(columns: 0, rows: 1) }
                    .padding(.trailing, Theme.Space.m)
            }
            .frame(height: 50)
        }
        .background(Theme.page)
    }

    private func nextButton(_ glyph: Glyph, _ name: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            GlyphIcon(glyph, size: 18, weight: GlyphStroke.control)
                .foregroundStyle(Theme.onAccent)
                .frame(width: 40, height: 36)
                .background(Theme.accent, in: .capsule)
                .padding(.leading, 6)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(name))
    }

    // MARK: - Tools

    private var tools: some View {
        let cell = model.cell
        return ScrollView(.horizontal) {
            HStack(spacing: 2) {
                tool(.undo, "Undo") { model.undo() }
                tool(.redo, "Redo") { model.redo() }
                divider
                tool(.bold, "Bold", isOn: cell.bold) { model.edit { $0.bold = !cell.bold } }
                colorTool(cell)
                formatTool(cell)
                alignTool(cell)
                divider
                totalTool
                tool(.barChart, "Chart") { addChart() }
                rulesTool
                divider
                copyTool
                linesTool
                sortTool
                divider
                tool(.italic, "Italic", isOn: cell.italic) { model.edit { $0.italic = !cell.italic } }
                tool(.strikethrough, "Strikethrough", isOn: cell.strike) { model.edit { $0.strike = !cell.strike } }
                tool(.eraser, "Clear Format") {
                    model.edit { $0 = SheetCell(input: $0.input) }
                }
            }
            .padding(.horizontal, Theme.Space.s)
        }
        .scrollIndicators(.hidden)
        .frame(height: 48)
    }

    private var divider: some View { Theme.line.frame(width: 1, height: 20).padding(.horizontal, 5) }

    private func face(_ glyph: Glyph, isOn: Bool = false) -> some View {
        GlyphIcon(glyph, size: 20, weight: GlyphStroke.control)
            .foregroundStyle(isOn ? Theme.accent : Theme.ink2)
            .frame(width: 42, height: 40)
            .background(isOn ? Theme.accentWash : .clear, in: .rect(cornerRadius: Theme.Radius.control))
            .contentShape(.rect)
    }

    private func tool(_ glyph: Glyph, _ name: LocalizedStringKey, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { face(glyph, isOn: isOn) }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text(name))
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func colorTool(_ cell: SheetCell) -> some View {
        Button { showsColors = true } label: {
            ZStack {
                InkBlob(variant: 1)
                    .fill((cell.fill?.chart ?? OptionColor.orange.chart).opacity(0.34))
                    .frame(width: 28, height: 26)
                GlyphIcon(.highlighter, size: 19, weight: GlyphStroke.control)
                    .foregroundStyle(cell.ink?.ink ?? Theme.ink2)
            }
            .frame(width: 42, height: 40)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("Colors"))
        .popover(isPresented: $showsColors) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Text("Cell").font(.footnote.weight(.semibold)).foregroundStyle(Theme.graphite)
                swatches(chosen: cell.fill) { color in model.edit { $0.fill = color } } paint: { $0.fill } rim: { $0.chart }
                Text("Words").font(.footnote.weight(.semibold)).foregroundStyle(Theme.graphite)
                swatches(chosen: cell.ink) { color in model.edit { $0.ink = color } } paint: { $0.ink } rim: { $0.ink }
            }
            .padding(Theme.Space.l)
            .presentationCompactAdaptation(.popover)
        }
    }

    private func swatches(chosen: OptionColor?, pick: @escaping (OptionColor?) -> Void, paint: @escaping (OptionColor) -> Color, rim: @escaping (OptionColor) -> Color) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(40), spacing: 8), count: 5), spacing: 8) {
            Button { pick(nil) } label: {
                Circle().strokeBorder(chosen == nil ? Theme.accent : Theme.line, lineWidth: chosen == nil ? 2.5 : 1.5)
                    .overlay { GlyphIcon(.close, size: 14, weight: GlyphStroke.control).foregroundStyle(Theme.graphite) }
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel(Text("No Color"))
            ForEach(OptionColor.allCases, id: \.self) { color in
                Button { pick(color) } label: {
                    Circle().fill(paint(color))
                        .overlay { Circle().strokeBorder(chosen == color ? Theme.accent : rim(color).opacity(0.45), lineWidth: chosen == color ? 2.5 : 1) }
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel(Text(color.name))
                .accessibilityAddTraits(chosen == color ? .isSelected : [])
            }
        }
        .buttonStyle(.pressable)
    }

    private func formatTool(_ cell: SheetCell) -> some View {
        let format = model.calculator.format(sheet: model.index, model.active)
        func set(_ format: SheetCell.Format, _ currency: String? = nil) { model.edit { $0.format = format; $0.currency = currency } }
        return Menu {
            Section {
                check("Automatic", format == .automatic) { model.edit { $0.format = .automatic; $0.currency = nil; $0.decimals = nil } }
                check("Number", format == .number) { set(.number) }
                check("Percent", format == .percent) { set(.percent) }
                check("Date", format == .date) { set(.date) }
            }
            Section {
                ForEach(currencies, id: \.self) { code in
                    Button { set(.currency, code) } label: {
                        Text(verbatim: "\(SheetNumber.formatted(1234.5, .currency, currency: code))  \(Locale.current.localizedString(forCurrencyCode: code) ?? code)")
                    }
                }
            }
            Section {
                Button { decimals(1) } label: { Label("More Decimals", glyph: .plus) }
                Button { decimals(-1) } label: { Label("Fewer Decimals", glyph: .minus) }
            }
        } label: {
            Text(verbatim: mark(format, cell))
                .font(.system(size: Theme.Size.control, weight: .semibold, design: .rounded))
                .foregroundStyle(format == .automatic ? Theme.ink2 : Theme.accent)
                .frame(minWidth: 44, minHeight: 40)
                .contentShape(.rect)
        }
        .accessibilityLabel(Text("Number Format"))
    }

    private var currencies: [String] {
        var codes = ["EUR", "USD", "GBP"]
        if let own = Locale.current.currency?.identifier {
            codes.removeAll { $0 == own }
            codes.insert(own, at: 0)
        }
        return codes
    }

    private func check(_ name: LocalizedStringKey, _ isOn: Bool, action: @escaping () -> Void) -> some View {
        Toggle(name, isOn: Binding(get: { isOn }, set: { _ in action() }))
    }

    private func decimals(_ step: Int) {
        let shown = model.face(model.active).text
        let mark = Locale.current.decimalSeparator ?? "."
        let now = model.cell.decimals ?? shown.range(of: mark, options: .backwards).map { shown[$0.upperBound...].prefix(while: \.isNumber).count } ?? 0
        model.edit { $0.decimals = min(max(now + step, 0), 8) }
    }

    private func mark(_ format: SheetCell.Format, _ cell: SheetCell) -> String {
        switch format {
        case .automatic: "123"
        case .number: "0,0"
        case .percent: "%"
        case .date: "31/1"
        case .currency:
            ["EUR": "€", "USD": "$", "GBP": "£"][cell.currency ?? SheetNumber.currency(in: cell.input) ?? ""] ?? Locale.current.currencySymbol ?? "$"
        }
    }

    private func alignTool(_ cell: SheetCell) -> some View {
        let glyph: Glyph = cell.align == .center ? .alignCenter : cell.align == .right ? .alignRight : .alignLeft
        return Menu {
            Button { model.edit { $0.align = .left } } label: { Label("Left", glyph: .alignLeft) }
            Button { model.edit { $0.align = .center } } label: { Label("Center", glyph: .alignCenter) }
            Button { model.edit { $0.align = .right } } label: { Label("Right", glyph: .alignRight) }
            Button("Automatic") { model.edit { $0.align = nil } }
        } label: { face(glyph, isOn: cell.align != nil) }
            .accessibilityLabel(Text("Alignment"))
    }

    private var totalTool: some View {
        Menu {
            Button { model.total("SUM") } label: { Label("Sum", glyph: .sigma) }
            Button("Average") { model.total("AVERAGE") }
            Button("Count") { model.total("COUNT") }
            Button("Highest") { model.total("MAX") }
            Button("Lowest") { model.total("MIN") }
            Divider()
            Button { showsFunctions = true } label: { Label("All Functions…", glyph: .function) }
        } label: { face(.sigma) } primaryAction: { model.total("SUM") }
            .accessibilityLabel(Text("Sum"))
    }

    private var rulesTool: some View {
        Menu {
            Section("Bars in Cells") {
                Button("Blue") { model.setRule(.bars, .blue) }
                Button("Green") { model.setRule(.bars, .green) }
                Button("Orange") { model.setRule(.bars, .orange) }
            }
            Section("Color by Value") {
                Button("Green") { model.setRule(.heat, .green) }
                Button("Red") { model.setRule(.heat, .red) }
                Button("Blue") { model.setRule(.heat, .blue) }
            }
            if model.sheet.rules.contains(where: { $0.range.contains(model.active) }) {
                Button(role: .destructive) { model.setRule(nil) } label: { Label("Remove", glyph: .trash) }
            }
        } label: { face(.chartGantt, isOn: model.sheet.rules.contains { $0.range.contains(model.active) }) }
            .accessibilityLabel(Text("Color by Value"))
    }

    private var copyTool: some View {
        Menu {
            Button { model.copy() } label: { Label("Copy", glyph: .copy) }
            Button { model.copy(cut: true) } label: { Label("Cut", glyph: .scissors) }
            Button { model.paste() } label: { Label("Paste", glyph: .clipboardList) }
            Divider()
            Button(role: .destructive) { model.clear() } label: { Label("Clear", glyph: .eraser) }
        } label: { face(.copy) }
            .accessibilityLabel(Text("Copy and Paste"))
    }

    private var linesTool: some View {
        let range = model.selection, sheet = model.sheet
        return Menu {
            Section {
                Button { model.insertRows(below: false) } label: { Label("Insert Row Above", glyph: .arrowUp) }
                Button { model.insertRows(below: true) } label: { Label("Insert Row Below", glyph: .arrowDown) }
                Button { model.insertColumns(after: false) } label: { Label("Insert Column Left", glyph: .chevronLeft) }
                Button { model.insertColumns(after: true) } label: { Label("Insert Column Right", glyph: .chevronRight) }
            }
            Section {
                Button {
                    model.commit()
                    for column in range.columns { model.setWidth(SheetFit.width(of: column, in: model), of: column...column) }
                } label: { Label("Fit Column Width", glyph: .maximize) }
                if sheet.frozenRows > 0 || sheet.frozenColumns > 0 {
                    Button { model.apply { $0.sheets[model.index].frozenRows = 0; $0.sheets[model.index].frozenColumns = 0 } } label: { Label("Unfreeze", glyph: .pin) }
                }
                if range.high.row < 5, range.high.row + 1 != sheet.frozenRows {
                    Button { model.apply { $0.sheets[model.index].frozenRows = range.high.row + 1 } } label: { Label("Freeze up to Row \(range.high.row + 1)", glyph: .pin) }
                }
                if range.high.column < 2, range.high.column + 1 != sheet.frozenColumns {
                    Button { model.apply { $0.sheets[model.index].frozenColumns = range.high.column + 1 } } label: { Label("Freeze up to Column \(CellAddress.columnName(range.high.column))", glyph: .pin) }
                }
            }
            Section {
                Button(role: .destructive) { model.deleteRows() } label: { Label("Delete Row", glyph: .trash) }
                Button(role: .destructive) { model.deleteColumns() } label: { Label("Delete Column", glyph: .trash) }
            }
        } label: { face(.table) }
            .accessibilityLabel(Text("Rows and Columns"))
    }

    private var sortTool: some View {
        let column = CellAddress.columnName(model.active.column)
        return Menu {
            Button { model.sort(ascending: true) } label: { Label("Sort by \(column), Rising", glyph: .sort) }
            Button { model.sort(ascending: false) } label: { Label("Sort by \(column), Falling", glyph: .sortDesc) }
        } label: { face(.sort) }
            .accessibilityLabel(Text("Sort"))
    }

    private func addChart() {
        let range = model.region
        let layout = SheetLayout(sheet: model.sheet, columns: model.columnCount, rows: model.rowCount, scale: 1)
        let rect = layout.rect(range)
        // Under its cells, past any chart already there.
        var y = rect.maxY + 18
        while model.sheet.charts.contains(where: { abs($0.y - y) < 40 && abs($0.x - rect.minX) < 200 }) { y += SheetChartCard.size.height + 18 }
        guard model.addChart(origin: CGPoint(x: rect.minX + 8, y: y)) != nil else {
            showsNoNumbers = true
            return
        }
        Sounds.play(.create)
        model.reveal = CellAddress(column: range.low.column, row: min(layout.row(at: y + SheetChartCard.size.height), model.rowCount - 1))
    }

    // MARK: - Sheets and the sum

    private var footer: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Space.xs) {
                    ForEach(Array(model.workbook.sheets.enumerated()), id: \.element.id) { index, sheet in
                        tab(index, sheet)
                    }
                    if canEdit {
                        Button(action: addSheet) {
                            GlyphIcon(.plus, size: 17, weight: GlyphStroke.control)
                                .foregroundStyle(Theme.graphite)
                                .frame(width: 36, height: 34)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(Text("Add Sheet"))
                    }
                }
                .padding(.horizontal, Theme.Space.s)
            }
            .scrollIndicators(.hidden)
            summary
        }
        .frame(height: 42)
        .animation(reduceMotion ? nil : Theme.Motion.quick, value: model.workbook.sheets.map(\.id))
    }

    private func tab(_ index: Int, _ sheet: Sheet) -> some View {
        let isCurrent = index == model.index
        return Button {
            if isCurrent, canEdit {
                newName = sheet.name
                renaming = index
            } else {
                withAnimation(Theme.Motion.quick) { model.show(sheet: index) }
            }
        } label: {
            Text(verbatim: sheet.name)
                .font(.system(size: Theme.Size.label, weight: isCurrent ? .semibold : .regular))
                .foregroundStyle(isCurrent ? Theme.ink : Theme.graphite)
                .padding(.horizontal, 13)
                .frame(height: 32)
                .background(isCurrent ? Theme.paper : .clear, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if canEdit {
                Button { newName = sheet.name; renaming = index } label: { Label("Rename", glyph: .type) }
                Button {
                    model.apply { book in
                        var copy = book.sheets[index]
                        copy.id = UUID().uuidString
                        copy.name = book.freshSheetName(base: sheet.name)
                        book.sheets.insert(copy, at: index + 1)
                    }
                } label: { Label("Duplicate", glyph: .copy) }
                if model.workbook.sheets.count > 1 {
                    Button(role: .destructive) { deleting = index } label: { Label("Delete", glyph: .trash) }
                }
            }
        }
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    /// What the chosen numbers come to; a tap shows another way of adding them up.
    @ViewBuilder
    private var summary: some View {
        let summary = model.selection.isSingle ? SheetSummary() : model.calculator.summary(sheet: model.index, model.selection)
        if summary.numbers > 1 {
            let format = model.calculator.format(sheet: model.index, model.active)
            let currency = SheetNumber.currency(in: model.cell.input) ?? model.cell.currency
            let (name, value): (LocalizedStringKey, String) = switch summaryKind % 5 {
            case 1: ("Average", SheetNumber.formatted(summary.average, format == .automatic ? .number : format, currency: currency))
            case 2: ("Count", String(summary.numbers))
            case 3: ("Lowest", SheetNumber.formatted(summary.low, format, currency: currency))
            case 4: ("Highest", SheetNumber.formatted(summary.high, format, currency: currency))
            default: ("Sum", SheetNumber.formatted(summary.sum, format, currency: currency))
            }
            Button { withAnimation(Theme.Motion.quick) { summaryKind = (summaryKind + 1) % 5 } } label: {
                HStack(spacing: 6) {
                    Text(name).foregroundStyle(Theme.graphite)
                    Text(verbatim: value).fontWeight(.semibold).foregroundStyle(Theme.accent).monospacedDigit().contentTransition(.numericText())
                }
                .font(.system(size: Theme.Size.label))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(Theme.accentWash, in: .capsule)
            }
            .buttonStyle(.pressable)
            .padding(.trailing, Theme.Space.m)
            .transition(.scale(scale: 0.9, anchor: .trailing).combined(with: .opacity))
        }
    }

    private func addSheet() {
        model.commit()
        let base = String(localized: "Sheet")
        model.apply { $0.sheets.append(Sheet(name: $0.freshSheetName(base: base))) }
        withAnimation(Theme.Motion.quick) { model.show(sheet: model.workbook.sheets.count - 1) }
    }

    private func delete(_ index: Int) {
        guard model.workbook.sheets.count > 1 else { return }
        if index == model.index { model.show(sheet: index == 0 ? 1 : index - 1) }
        let shown = model.sheet.id
        model.apply { $0.sheets.remove(at: index) }
        if let now = model.workbook.sheets.firstIndex(where: { $0.id == shown }) { model.show(sheet: now) }
    }

    // MARK: - Starting

    private func start(_ starter: SheetStarter) {
        withAnimation(reduceMotion ? nil : Theme.Motion.standard) { model.bring(Workbook(sheets: [starter.sheet()])) }
        let page = model.editor.page
        if page.title.isEmpty { PageRepository(context: modelContext).rename(page, to: starter.title) }
        Sounds.play(.create)
    }

    private func bring(_ url: URL) {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { importFailed = true; return }
        let name = url.deletingPathExtension().lastPathComponent
        if url.pathExtension.lowercased() == "xlsx" {
            guard let book = try? Workbook(xlsx: data, inflate: ZipExportFiles.inflate) else { importFailed = true; return }
            model.bring(book)
        } else {
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) else { importFailed = true; return }
            var book = Workbook.blank(sheetName: name)
            book.paste(rows: SheetText.rows(text), sheet: 0, at: CellAddress(column: 0, row: 0))
            model.bring(book)
        }
        let page = model.editor.page
        if page.title.isEmpty { PageRepository(context: modelContext).rename(page, to: name) }
        Sounds.play(.create)
    }

    #if DEBUG
    /// `-sheetState writing|range|functions|budget|expenses|grades|stock`.
    private func openForScreenshots() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let place = arguments.firstIndex(of: "-sheetState"), place + 1 < arguments.count else { return }
        switch arguments[place + 1] {
        case "writing":
            model.select(SheetRange(CellAddress(column: 1, row: 9)))
            model.write(starting: "=SUMA(B3:B5;C2)-PRO")
        case "range": model.select(SheetRange("B2:D5")!)
        case "functions": showsFunctions = true
        case "budget": start(.budget)
        case "expenses": start(.expenses)
        case "grades": start(.grades)
        case "stock": start(.stock)
        default: break
        }
    }
    #endif
}
