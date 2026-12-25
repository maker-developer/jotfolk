import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI
import SwiftData

/// A database, whole: its rows in all the room there is, with the tools and its views below.
/// No page around it.
struct DatabaseScreen: View {
    let page: Page
    let database: Database
    var canEdit = true
    @Binding var request: DatabaseRequest?
    @Environment(\.modelContext) private var modelContext
    @State private var model: DatabaseModel?

    var body: some View {
        ZStack {
            Theme.page
            if let model { DatabaseWorkspace(model: model, canEdit: canEdit, request: $request) }
        }
        .onAppear {
            if model == nil { model = DatabaseModel(page: page, database: database, repository: PageRepository(context: modelContext)) }
        }
        .onDisappear { model?.stopWriting() }
        // Answers sent through a form's link become rows when its database is opened.
        .task(id: page.uuid) {
            guard database.orderedViews.contains(where: { $0.type == .form }) else { return }
            await AccountSpaces.shared.current?.sync.forms.importAnswers()
        }
    }
}

private struct DatabaseWorkspace: View {
    @Bindable var model: DatabaseModel
    let canEdit: Bool
    @Binding var request: DatabaseRequest?

    @Environment(AppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var choosing: ValueRequest?
    @State private var editing: PropertyDefinition?
    @State private var showsFields = false
    @State private var showsFilters = false
    @State private var showsTemplates = false
    @State private var isImporting = false
    @State private var importFailed = false
    @State private var renaming: ViewDefinition?
    @State private var newName = ""
    @State private var deleting: ViewDefinition?
    @FocusState private var isFinding: Bool

    var body: some View {
        let view = model.view
        let rows = model.rows(in: view)
        let isUntouched = canEdit && model.repository.isUntouched(model.database)
        VStack(spacing: 0) {
            if model.isFinding {
                findBar(rows.count)
                Theme.line.frame(height: 0.5)
            }
            content(view, rows)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay { if rows.isEmpty, !isUntouched, view?.type != .form { nothing(view) } }
                .overlay(alignment: .bottom) {
                    if isUntouched, !model.isCapturing {
                        DatabaseStartersCard(onPick: start) { isImporting = true }
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .clipped()
            Theme.line.frame(height: 0.5)
            if model.spot != nil {
                CellWritingBar(model: model, rows: written(rows, view), columns: columns(view))
            } else if model.isCapturing {
                CaptureBar(model: model, onOpen: open)
            } else if model.isPicking {
                PickedBar(model: model, rows: rows) { choosing = $0 }
            } else {
                if canEdit { tools(view) }
                tabs(view)
            }
        }
        .background(Theme.page)
        .animation(reduceMotion ? nil : Theme.Motion.standard, value: isUntouched)
        .animation(reduceMotion ? nil : Theme.Motion.quick, value: model.isFinding)
        .animation(reduceMotion ? nil : Theme.Motion.quick, value: model.isCapturing)
        .onChange(of: request) { _, new in
            switch new {
            case .find: find()
            case .importFile: isImporting = true
            case nil: return
            }
            request = nil
        }
        .sheet(item: $choosing) { ValueSheet(model: model, request: $0) }
        .sheet(item: $editing) { FieldSheet(model: model, property: $0) }
        .sheet(isPresented: $showsFields) { if let view { FieldsSheet(model: model, view: view) } }
        .sheet(isPresented: $showsFilters) { if let view { ViewSettingsSheet(database: model.database, view: view) } }
        .sheet(isPresented: $showsTemplates) { RowTemplatesSheet(database: model.database, view: view) }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: SheetFileTypes.all) { result in
            guard case .success(let url) = result else { return }
            guard let plan = TableFile.workbook(url).flatMap({ TableFile.plan($0) }) else { importFailed = true; return }
            model.bring(plan, named: url.deletingPathExtension().lastPathComponent)
        }
        .alert("That file couldn't be read", isPresented: $importFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Jotfolk opens Excel files (.xlsx) and tables as text (.csv, .tsv).")
        }
        .alert("Rename View", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                if let renaming, !name.isEmpty { model.repository.renameView(renaming, to: name) }
            }
        }
        .alert("Delete this view?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                guard let deleting else { return }
                if model.viewID == deleting.uuid { model.viewID = nil }
                Sounds.delete()
                withAnimation(Theme.Motion.quick) { model.repository.deleteView(deleting) }
            }
        } message: {
            Text("The rows stay in the other views.")
        }
        #if DEBUG
        .onAppear { openForScreenshots() }
        #endif
    }

    private func open(_ row: Page) {
        model.stopWriting()
        appModel.open(row)
    }

    private func columns(_ view: ViewDefinition?) -> [UUID] {
        let hidden = Set(view?.settings.hidden ?? [])
        return [DatabaseField.title] + model.database.orderedProperties.map(\.uuid).filter { !hidden.contains($0) }
    }

    /// The rows in the order they're seen, group by group.
    private func written(_ rows: [Page], _ view: ViewDefinition?) -> [Page] {
        guard let view, let grouping = view.grouping(in: model.database) else { return rows }
        return model.repository.grouped(rows, by: grouping, dates: view.settings.dateGrouping ?? .week).flatMap { group in
            model.folded.contains("\(view.uuid.uuidString)|\(group.key.id)") ? [] : group.rows
        }
    }

    // MARK: - The rows

    @ViewBuilder
    private func content(_ view: ViewDefinition?, _ rows: [Page]) -> some View {
        switch view?.type {
        case .board:
            DatabaseFullBoard(model: model, view: view!, rows: rows, canEdit: canEdit, onOpen: open)
        case .calendar:
            DatabaseMonth(model: model, view: view!, rows: rows, canEdit: canEdit, onOpen: open)
        case nil, .table:
            DatabaseGrid(model: model, view: view, rows: rows, canEdit: canEdit, onOpen: open, onChoose: { choosing = $0 }, onField: { editing = $0 }, onFilter: { showsFilters = true })
        case .form:
            around { DatabaseFormView(database: model.database, view: view!, onOpen: open) }
        case .chart:
            around { DatabaseChart(database: model.database, view: view!, rows: rows, onOpen: open) }
        case .timeline:
            around { DatabaseTimeline(database: model.database, view: view!, rows: rows, onOpen: open) }
        case .gallery:
            around { DatabaseGallery(database: model.database, view: view!, rows: rows, onOpen: open) }
        case .list:
            around { DatabaseList(database: model.database, view: view!, rows: rows, onOpen: open) }
        }
    }

    private func around<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView { content().padding(Theme.Space.l).frame(maxWidth: 900).frame(maxWidth: .infinity) }
    }

    /// Why there's nothing to see, when it isn't that nothing was written.
    @ViewBuilder
    private func nothing(_ view: ViewDefinition?) -> some View {
        if model.isFinding, !model.query.isEmpty {
            Text("Nothing with “\(model.query)”").font(.system(size: Theme.Size.control)).foregroundStyle(Theme.graphite)
        } else if let view, view.settings.filterCount > 0, !model.database.liveRows.isEmpty {
            VStack(spacing: Theme.Space.m) {
                Text("The filters hide every row").font(.system(size: Theme.Size.control)).foregroundStyle(Theme.graphite)
                Button("Edit Filters") { showsFilters = true }.font(.system(size: Theme.Size.control, weight: .medium)).foregroundStyle(Theme.accent).buttonStyle(.pressable)
            }
        }
    }

    // MARK: - Finding

    private func find() {
        model.stopWriting()
        model.isCapturing = false
        model.isFinding = true
        isFinding = true
    }

    private func findBar(_ count: Int) -> some View {
        HStack(spacing: Theme.Space.s) {
            GlyphIcon(.searchSoft, size: 18, weight: GlyphStroke.control).foregroundStyle(Theme.graphite)
            TextField("Find in Database", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: Theme.Size.control))
                .focused($isFinding)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onAppear { isFinding = true }
            if !model.query.isEmpty {
                Text(verbatim: "\(count)").font(.footnote).monospacedDigit().foregroundStyle(Theme.graphite).contentTransition(.numericText())
            }
            Button("Done") { model.isFinding = false; model.query = "" }
                .font(.system(size: Theme.Size.control, weight: .semibold)).foregroundStyle(Theme.accent).buttonStyle(.plain)
        }
        .padding(.horizontal, Theme.Space.l)
        .frame(height: 48)
    }

    // MARK: - Tools

    private func tools(_ view: ViewDefinition?) -> some View {
        let config = view?.settings ?? ViewConfig()
        let type = view?.type ?? .table
        return HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    tool(.undo, "Undo") { model.undo() }.disabled(!model.canUndo).opacity(model.canUndo ? 1 : 0.35)
                    tool(.redo, "Redo") { model.redo() }.disabled(!model.canRedo).opacity(model.canRedo ? 1 : 0.35)
                    divider
                    if type == .form {
                        tool(.settings, "Form Settings") { showsFilters = true }
                    } else {
                        tool(.filter, "Filter", count: config.filterCount) { showsFilters = true }
                        sortTool(view, config)
                        if [.table, .board, .list].contains(type) { groupTool(view, config) }
                        tool(.list, "Properties", count: config.hidden.count) { showsFields = true }
                        divider
                        tool(.searchSoft, "Find") { find() }
                        if [.table, .board, .calendar].contains(type) { tool(.checkCircle, "Select") { model.pick() } }
                        if [.table, .calendar].contains(type) { tintTool(view, config) }
                        if type == .table {
                            tool(.menu, "Tall Rows", isOn: config.isTall == true) { model.update(view) { $0.isTall = config.isTall == true ? nil : true } }
                        }
                    }
                }
                .padding(.horizontal, Theme.Space.s)
            }
            .scrollIndicators(.hidden)
            if type != .form { newButton(view) }
        }
        .frame(height: 50)
    }

    private var divider: some View { Theme.line.frame(width: 1, height: 20).padding(.horizontal, 5) }

    private func face(_ glyph: Glyph, isOn: Bool = false, count: Int = 0) -> some View {
        GlyphIcon(glyph, size: 20, weight: GlyphStroke.control)
            .foregroundStyle(isOn || count > 0 ? Theme.accent : Theme.ink2)
            .frame(width: 42, height: 40)
            .background(isOn || count > 0 ? Theme.accentWash : .clear, in: .rect(cornerRadius: Theme.Radius.control))
            .overlay(alignment: .topTrailing) {
                if count > 0 {
                    Text(verbatim: "\(count)").font(.system(size: Theme.Size.micro, weight: .bold)).monospacedDigit().foregroundStyle(Theme.accent).padding(4)
                }
            }
            .contentShape(.rect)
    }

    private func tool(_ glyph: Glyph, _ name: LocalizedStringKey, isOn: Bool = false, count: Int = 0, action: @escaping () -> Void) -> some View {
        Button(action: action) { face(glyph, isOn: isOn, count: count) }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text(name))
            .accessibilityValue(count > 0 ? Text(verbatim: "\(count)") : Text(verbatim: ""))
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func sortTool(_ view: ViewDefinition?, _ config: ViewConfig) -> some View {
        Menu {
            let fields = [(DatabaseField.title, String(localized: "Name"), Glyph.type)] + model.database.orderedProperties.map { ($0.uuid, $0.name, $0.type.glyph) }
            ForEach(fields, id: \.0) { id, name, glyph in
                let sort = config.sorts.first { $0.property == id }
                // The same one again turns it around.
                Button { model.update(view) { $0.sorts = [ViewSort(property: id, ascending: sort.map { !$0.ascending } ?? true)] } } label: {
                    if let sort { Label(verbatim: name, glyph: sort.ascending ? .arrowUp : .arrowDown) } else { Label(verbatim: name, glyph: glyph) }
                }
            }
            if !config.sorts.isEmpty {
                Divider()
                Button { model.update(view) { $0.sorts = [] } } label: { Label("Remove Sort", glyph: .close) }
            }
        } label: { face(.sort, count: config.sorts.count) }
            .menuActionDismissBehavior(.disabled)
            .accessibilityLabel(Text("Sort"))
    }

    private func groupTool(_ view: ViewDefinition?, _ config: ViewConfig) -> some View {
        Menu {
            ForEach(model.database.orderedProperties.filter { view?.type == .board ? DatabaseBoard.canGroup(by: $0.type) : DatabaseGrouping.canGroup(by: $0.type) }) { property in
                Button { model.update(view) { $0.groupBy = property.uuid } } label: {
                    Label(verbatim: property.name, glyph: config.groupBy == property.uuid ? .check : property.type.glyph)
                }
            }
            if view?.type != .board, config.groupBy != nil {
                Divider()
                Button { model.update(view) { $0.groupBy = nil } } label: { Label("Ungroup", glyph: .close) }
            }
        } label: { face(.layoutList, isOn: view?.type != .board && config.groupBy != nil) }
            .accessibilityLabel(Text("Group"))
    }

    private func tintTool(_ view: ViewDefinition?, _ config: ViewConfig) -> some View {
        Menu {
            Button { model.update(view) { $0.tint = nil } } label: { Label("No Color", glyph: config.tint == nil ? .check : .close) }
            ForEach(model.database.orderedProperties.filter { $0.type == .status || $0.type == .select }) { property in
                Button { model.update(view) { $0.tint = property.uuid } } label: {
                    Label(verbatim: property.name, glyph: config.tint == property.uuid ? .check : property.type.glyph)
                }
            }
        } label: {
            ZStack {
                InkBlob(variant: 1).fill(OptionColor.orange.chart.opacity(config.tint == nil ? 0.2 : 0.45)).frame(width: 28, height: 26)
                GlyphIcon(.highlighter, size: 19, weight: GlyphStroke.control).foregroundStyle(Theme.ink2)
            }
            .frame(width: 42, height: 40)
            .contentShape(.rect)
        }
        .accessibilityLabel(Text("Color Rows"))
    }

    /// A tap writes rows; held, it offers the templates and a row opened as a page.
    private func newButton(_ view: ViewDefinition?) -> some View {
        Menu {
            Button { make(nil) } label: { Label("New Row, Opened", glyph: .fileText) }
            let templates = model.database.templates
            if !templates.isEmpty {
                Section("Templates") {
                    ForEach(templates) { template in Button { make(template) } label: { Label(verbatim: template.displayTitle, glyph: .layout) } }
                }
            }
            Section {
                Button { appModel.open(model.repository.addTemplate(to: model.database)) } label: { Label("New Template", glyph: .plus) }
                if !templates.isEmpty { Button { showsTemplates = true } label: { Label("Manage Templates…", glyph: .settings) } }
            }
        } label: {
            GlyphIcon(.plus, size: 21, weight: 2)
                .foregroundStyle(Theme.onAccent)
                .frame(width: 48, height: 38)
                .background(Theme.accent, in: .capsule)
                .contentShape(.capsule)
        } primaryAction: {
            model.capture()
        }
        .padding(.leading, Theme.Space.xs)
        .padding(.trailing, Theme.Space.m)
        .accessibilityLabel(Text("New"))
    }

    private func make(_ template: Page?) {
        let values = model.repository.startingValues(in: model.database, view: model.view)
        let made = model.change([]) {
            [template.map { model.repository.addRow(from: $0, to: model.database, values: values) } ?? model.repository.addRow(to: model.database, values: values)]
        }
        Sounds.play(.create)
        made.first.map(open)
    }

    // MARK: - Views

    private func tabs(_ current: ViewDefinition?) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Space.xs) {
                    ForEach(model.views) { view in tab(view, isOn: view.uuid == current?.uuid).id(view.uuid) }
                    if canEdit {
                        Menu {
                            ForEach(DatabaseViewType.allCases, id: \.self) { type in
                                Button { add(type) } label: { Label(type.title, glyph: type.glyph) }
                            }
                        } label: {
                            GlyphIcon(.plus, size: 18, weight: GlyphStroke.control).foregroundStyle(Theme.graphite).frame(width: 40, height: 36).contentShape(.rect)
                        }
                        .accessibilityLabel(Text("Add View"))
                    }
                }
                .padding(.horizontal, Theme.Space.m)
            }
            .scrollIndicators(.hidden)
            .onChange(of: current?.uuid) { _, id in if let id { withAnimation(Theme.Motion.quick) { proxy.scrollTo(id) } } }
        }
        .frame(height: 44)
        .jfFeedback(.jfSelect, trigger: current?.uuid)
    }

    private func tab(_ view: ViewDefinition, isOn: Bool) -> some View {
        let name = view.name.isEmpty ? String(localized: "Untitled") : view.name
        let label = HStack(spacing: 6) {
            GlyphIcon(view.type.glyph, size: 16, weight: GlyphStroke.control)
            Text(verbatim: name).font(.system(size: Theme.Size.label, weight: isOn ? .semibold : .regular)).lineLimit(1)
            if isOn, canEdit { GlyphIcon(.chevronDown, size: 11, weight: 2).opacity(0.5) }
        }
        .foregroundStyle(isOn ? Theme.ink : Theme.graphite)
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(isOn ? Theme.paper : .clear, in: .capsule)
        .contentShape(.capsule)
        return Group {
            if isOn, canEdit {
                Menu { tabMenu(view) } label: { label }.buttonStyle(.plain)
            } else {
                Button { withAnimation(Theme.Motion.quick) { model.viewID = view.uuid } } label: { label }.buttonStyle(.pressable)
            }
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder
    private func tabMenu(_ view: ViewDefinition) -> some View {
        Button { newName = view.name; renaming = view } label: { Label("Rename", glyph: .pencil) }
        Button {
            withAnimation(Theme.Motion.quick) { model.viewID = model.repository.duplicateView(view, name: String(localized: "\(view.name) copy"))?.uuid ?? model.viewID }
        } label: { Label("Duplicate", glyph: .copy) }
        if let index = model.views.firstIndex(where: { $0.uuid == view.uuid }) {
            let views = model.views
            if index > 0 { Button { withAnimation(Theme.Motion.quick) { model.repository.moveView(view, before: views[index - 1]) } } label: { Label("Move Left", glyph: .chevronLeft) } }
            if index + 1 < views.count {
                Button { withAnimation(Theme.Motion.quick) { model.repository.moveView(view, before: index + 2 < views.count ? views[index + 2] : nil) } } label: { Label("Move Right", glyph: .chevronRight) }
            }
            if views.count > 1 { Button(role: .destructive) { deleting = view } label: { Label("Delete", glyph: .trash) } }
        }
    }

    private func add(_ type: DatabaseViewType) {
        withAnimation(Theme.Motion.quick) {
            let view = model.repository.addView(type.defaultName, type: type, to: model.database)
            if type == .board { model.repository.settleBoards(of: model.database) }
            // A board nothing could make columns for doesn't stay.
            if !view.isDeleted, model.views.contains(where: { $0.uuid == view.uuid }) { model.viewID = view.uuid }
        }
    }

    // MARK: - Starting

    private func start(_ starter: DatabaseStarter) {
        withAnimation(reduceMotion ? nil : Theme.Motion.standard) {
            starter.fill(model.database, with: model.repository)
            model.viewID = nil
        }
        if model.page.title.isEmpty { model.repository.rename(model.page, to: starter.title) }
        Sounds.play(.create)
    }

    #if DEBUG
    /// `-dbView <type>`, `-dbSettings` and `-dbState clients|tasks|stock|subjects|capture|writing|pick|fields|field|choice|date|find|tint|group|many`.
    private static var didOpen = false
    private func openForScreenshots() {
        // Once: coming back from a row would fill it again.
        guard !Self.didOpen else { return }
        Self.didOpen = true
        let arguments = ProcessInfo.processInfo.arguments
        func after(_ name: String) -> [String] {
            arguments.indices.filter { arguments[$0] == name && $0 + 1 < arguments.count }.map { arguments[$0 + 1] }
        }
        let states = after("-dbState")
        for state in states { if let starter = DatabaseStarter(rawValue: state) { start(starter) } }
        if let type = after("-dbView").first.flatMap(DatabaseViewType.init(rawValue:)), let match = model.views.first(where: { $0.type == type }) { model.viewID = match.uuid }
        if arguments.contains("-dbSettings") { showsFilters = true }
        let rows = model.rows(in: model.view)
        for state in states {
            switch state {
            case "capture": model.capture()
            case "writing": if rows.count > 2, let property = model.database.orderedProperties.first(where: { $0.type == .number }) { model.write(rows[2], property.uuid) }
            case "pick": model.pick(); model.picked = Set(rows.prefix(3).map(\.uuid))
            case "many":
                // Two thousand rows, for how it scrolls and types.
                let properties = model.database.orderedProperties
                let start = ContinuousClock.now
                model.change([]) {
                    model.repository.addRows((0..<2000).map { index in
                        var values: [UUID: CellValue] = [:]
                        for property in properties {
                            switch property.type {
                            case .number: values[property.uuid] = CellValue(number: Double(index * 37 % 1000))
                            case .select, .status: values[property.uuid] = CellValue(optionIDs: [property.settings.options[index % property.settings.options.count].id])
                            case .date: values[property.uuid] = CellValue(date: Calendar.current.date(byAdding: .day, value: index % 60 - 30, to: .now))
                            default: break
                            }
                        }
                        return ("Fila \(index)", values)
                    }, to: model.database)
                }
                print("many: \(ContinuousClock.now - start)")
            case "fields": showsFields = true
            case "field": editing = model.database.orderedProperties.first { $0.type == .number }
            case "choice": if let row = rows.first, let property = model.database.orderedProperties.first(where: { $0.type == .status }) { choosing = ValueRequest(property: property, rows: [row]) }
            case "date": if let row = rows.first, let property = model.database.orderedProperties.first(where: { $0.type == .date }) { choosing = ValueRequest(property: property, rows: [row]) }
            case "find": model.query = "an"; find()
            case "tint": model.update(model.view) { config in config.tint = model.database.orderedProperties.first { $0.type == .status || $0.type == .select }?.uuid }
            case "group": model.update(model.view) { config in config.groupBy = model.database.orderedProperties.first { $0.type == .status || $0.type == .select }?.uuid }
            default: break
            }
        }
    }
    #endif
}
