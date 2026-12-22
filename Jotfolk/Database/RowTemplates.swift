import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI
import SwiftData

extension PageRepository {
    /// A new row as `view` makes it: from the view's default template when it still has one.
    @discardableResult
    func newRow(in database: Database, view: ViewDefinition?, values: [UUID: CellValue] = [:]) -> Page {
        if let id = view?.settings.defaultTemplate, let template = database.templates.first(where: { $0.uuid == id }) {
            return addRow(from: template, to: database, values: values)
        }
        return addRow(to: database, values: values)
    }

    /// What a new row needs to meet the view's filters where it can, so it doesn't vanish as
    /// it's made.
    func startingValues(in database: Database, view: ViewDefinition?) -> [UUID: CellValue] {
        var values: [UUID: CellValue] = [:]
        // With "any", one filter is enough, so none of them says what a new row must be.
        let filters = view?.settings.filterMatch == .any ? [] : view?.settings.filters ?? []
        for filter in filters {
            guard let property = database.property(filter.property) else { continue }
            switch (property.type, filter.op) {
            case (.select, .equals), (.status, .equals), (.multiSelect, .contains):
                if let id = filter.optionID { values[property.uuid] = CellValue(optionIDs: [id]) }
            case (.person, .contains):
                // "Me": the new row is the person's own, and they become one of its people.
                if filter.optionID == People.me, let me = PeopleDirectory.shared.me {
                    addPeople([(me.id, me.name)], to: property)
                    values[property.uuid] = CellValue(optionIDs: [me.id])
                } else if let id = filter.optionID {
                    values[property.uuid] = CellValue(optionIDs: [id])
                }
            case (.checkbox, .checked):
                values[property.uuid] = CellValue(bool: true)
            default:
                break
            }
        }
        return values
    }
}

/// The database's "New": a tap makes a row (from the view's default template, if any); the
/// arrow next to it picks a template, or an empty row, and manages templates.
struct NewRowButton: View {
    let database: Database
    let view: ViewDefinition?
    /// Makes a row from a template (`nil` = empty) and opens it.
    let create: (Page?) -> Void
    /// The usual "New".
    let createDefault: () -> Void
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel
    @State private var isManaging = false

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        HStack(spacing: 1) {
            Button(action: createDefault) {
                Text("New")
                    .font(.jfLabel)
                    .foregroundStyle(Theme.onAccent)
                    .padding(.leading, Theme.Space.m)
                    .padding(.trailing, 9)
                    .padding(.vertical, Theme.Space.rowCompact)
                    .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            Menu {
                let templates = database.templates
                let preferred = view?.settings.defaultTemplate
                if !templates.isEmpty {
                    Section("Templates") {
                        ForEach(templates) { template in
                            Button { create(template) } label: {
                                if template.uuid == preferred {
                                    Label { Text(verbatim: template.displayTitle) } icon: { Glyph.check.image }
                                } else {
                                    Text(verbatim: template.displayTitle)
                                }
                            }
                        }
                    }
                }
                Button { create(nil) } label: { Label("Empty Row", glyph: .fileText) }
                Divider()
                Button {
                    let template = repository.addTemplate(to: database)
                    appModel.open(template)
                } label: { Label("New Template", glyph: .plus) }
                if !templates.isEmpty {
                    Button { isManaging = true } label: { Label("Manage Templates…", glyph: .layout) }
                }
            } label: {
                GlyphIcon(.chevronDown, size: Theme.Icon.xs)
                    .foregroundStyle(Theme.onAccent)
                    .padding(.leading, 6)
                    .padding(.trailing, 9)
                    .padding(.vertical, Theme.Space.s)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(Theme.onAccent.opacity(0.35)).frame(width: 1, height: 14)
                    }
                    .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.pressable)
            .accessibilityLabel(Text("Templates"))
        }
        .background(Theme.accent, in: .capsule)
        .sheet(isPresented: $isManaging) {
            RowTemplatesSheet(database: database, view: view)
        }
    }
}

/// A database's row templates: open one to edit it, pick the one "New" uses, copy or delete.
struct RowTemplatesSheet: View {
    let database: Database
    let view: ViewDefinition?
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(database.templates) { template in
                        row(template)
                    }
                } footer: {
                    if view != nil {
                        Text("“New” in this view starts from the default template.")
                    }
                }
                Section {
                    Button {
                        let template = repository.addTemplate(to: database)
                        dismiss()
                        appModel.open(template)
                    } label: {
                        Label("New Template", glyph: .plus)
                    }
                }
            }
            .jfGroupedBackground()
            .navigationTitle(Text("Templates"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ template: Page) -> some View {
        let isDefault = view?.settings.defaultTemplate == template.uuid
        return Button {
            dismiss()
            appModel.open(template)
        } label: {
            HStack(spacing: Theme.Space.s) {
                PageIconView(template.icon, size: 16)
                    .foregroundStyle(Theme.graphite)
                Text(template.displayTitle)
                    .foregroundStyle(template.title.isEmpty ? Theme.graphite : Theme.ink)
                Spacer(minLength: 0)
                if isDefault {
                    Text("Default")
                        .font(.jfLabel)
                        .foregroundStyle(Theme.accent)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(Theme.paper)
        .contextMenu { actions(template, isDefault: isDefault) }
        .swipeActions {
            Button(role: .destructive) { delete(template) } label: { Label("Delete", glyph: .trash) }
        }
    }

    @ViewBuilder
    private func actions(_ template: Page, isDefault: Bool) -> some View {
        if let view {
            Button {
                var config = view.settings
                config.defaultTemplate = isDefault ? nil : template.uuid
                repository.setSettings(config, of: view)
            } label: {
                Label(isDefault ? "Stop Using as Default" : "Use as Default", glyph: .check)
            }
        }
        Button { repository.duplicateTemplate(template) } label: { Label("Duplicate", glyph: .copy) }
        Button(role: .destructive) { delete(template) } label: { Label("Delete", glyph: .trash) }
    }

    private func delete(_ template: Page) {
        Sounds.delete()
        withAnimation(Theme.Motion.quick) { repository.deleteRow(template) }
    }
}

/// Shown on a template's page: what it is, and a way to try it.
struct TemplateBanner: View {
    let template: Page
    let database: Database
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            GlyphIcon(.layout, size: Theme.Icon.s)
                .foregroundStyle(Theme.accent)
            Text("Template of \(database.hostPage?.displayTitle ?? "")")
                .font(.jfSecondary)
                .foregroundStyle(Theme.ink2)
                .lineLimit(2)
            Spacer(minLength: Theme.Space.s)
            Button("Use") {
                let row = repository.addRow(from: template, to: database)
                appModel.open(row)
            }
            .font(.jfSecondary.weight(.medium))
            .buttonStyle(.pressable)
        }
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, Theme.Space.s)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
    }
}
