import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// A database row's properties, under its title: name on the left, value on the right.
struct RowProperties: View {
    let row: Page
    let database: Database
    @State private var editing: PropertyDefinition?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(database.orderedProperties) { property in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
                    Group {
                        if property.type.hasSettings {
                            // Formulas, rollups, relations and IDs open their settings from here.
                            Button { editing = property } label: {
                                Label(verbatim: property.name, glyph: property.type.glyph)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.pressable)
                        } else {
                            Label(verbatim: property.name, glyph: property.type.glyph)
                        }
                    }
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(1)
                    .frame(width: 130, alignment: .leading)
                    PropertyValueEditor(property: property, row: row)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 34)
            }
            AddPropertyMenu(database: database) {
                Label("Add a Property", glyph: .plus)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .frame(minHeight: 34)
            }
            .buttonStyle(.pressable)
            .fixedSize()
        }
        .padding(.bottom, Theme.Space.s)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
        .sheet(item: $editing) { property in
            PropertySettingsSheet(property: property, row: row)
        }
    }
}

/// A database shown inside another page: its title (tap to open it full page) and its views.
struct DatabaseEmbedBlockView: View {
    let block: Block
    let editor: PageEditor
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let target = block.linkedPageID.flatMap { PageRepository(context: modelContext).page(with: $0) }
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if let target, target.trashedAt == nil, target.database != nil {
                Button { appModel.open(target) } label: {
                    HStack(spacing: Theme.Space.s) {
                        PageGlyph(page: target, size: 20)
                            .foregroundStyle(Theme.graphite)
                        Text(target.displayTitle)
                            .jfText(.heading3)
                            .foregroundStyle(target.title.isEmpty ? Theme.graphite : Theme.ink)
                        GlyphIcon(.chevronRight, size: Theme.Icon.s)
                            .foregroundStyle(Theme.graphite)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                DatabaseView(page: target, compact: true)
            } else {
                HStack(spacing: Theme.Space.s) {
                    GlyphIcon(.table, size: Theme.Icon.m)
                    Text("This database was moved to the trash.")
                        .font(.jfSecondary)
                }
                .foregroundStyle(Theme.graphite)
                .padding(Theme.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card))
            }
        }
        .padding(.vertical, Theme.Space.s)
        .contextMenu {
            if let target {
                Button { appModel.open(target) } label: { Label("Open", glyph: .fileText) }
            }
            Button(role: .destructive) { editor.delete(block) } label: { Label("Remove from Page", glyph: .trash) }
        }
    }
}
