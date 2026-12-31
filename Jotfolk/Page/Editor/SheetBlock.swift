import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI

/// A spreadsheet among a page's other blocks: a look at its first cells. A tap opens it whole,
/// to work in (`SheetScreen`). A page that holds only a spreadsheet shows that directly.
struct SheetBlockView: View {
    @Bindable var block: Block
    let editor: PageEditor
    @Environment(\.isEnabled) private var isEnabled
    @State private var model: SheetModel?
    @State private var scale: CGFloat = 0.86
    @State private var isOpen = false
    @State private var request: SheetRequest?
    @Namespace private var zoom

    private static let rows: CGFloat = 7

    var body: some View {
        Button { isOpen = true } label: {
            VStack(spacing: 0) {
                HStack(spacing: Theme.Space.s) {
                    GlyphIcon(.spreadsheet, size: 18, weight: GlyphStroke.control).foregroundStyle(Theme.ink2)
                    Text(verbatim: model?.workbook.sheets.map(\.name).joined(separator: " · ") ?? "")
                        .font(.system(size: Theme.Size.label, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    GlyphIcon(.maximize, size: 16, weight: GlyphStroke.control).foregroundStyle(Theme.graphite)
                }
                .padding(.horizontal, Theme.Space.m)
                .frame(height: 42)
                Theme.line.frame(height: 0.5)
                Group {
                    if let model { SheetGrid(model: model, isStill: true, scale: $scale).allowsHitTesting(false) } else { Theme.page }
                }
                .frame(height: SheetLayout.header + (SheetLayout.rowHeight * 0.86).rounded() * Self.rows)
            }
            .background(Theme.page)
            .clipShape(.rect(cornerRadius: Theme.Radius.card))
            .overlay { RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.line, lineWidth: 1) }
            .contentShape(.rect(cornerRadius: Theme.Radius.card))
            .cardZoomSource(zoom, radius: Theme.Radius.card)
        }
        .buttonStyle(.pressableCard)
        .padding(.vertical, Theme.Space.xs)
        .accessibilityLabel(Text("Spreadsheet"))
        .accessibilityHint(Text("Opens it whole"))
        .onAppear { if model == nil { model = SheetModel(block: block, editor: editor) } }
        .onChange(of: block.payload) { model?.refresh() }
        #if os(iOS)
        .opensWhole($isOpen, from: zoom, canPullDown: false) { whole }
        #else
        .sheet(isPresented: $isOpen) { whole.frame(minWidth: 860, minHeight: 600) }
        #endif
    }

    private var whole: some View {
        NavigationStack {
            SheetScreen(block: block, editor: editor, canEdit: isEnabled, request: $request)
                .navigationTitle(editor.page.displayTitle)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { isOpen = false } }
                    ToolbarItem(placement: .cancellationAction) {
                        Menu {
                            Button { request = .find } label: { Label("Find in Sheet", glyph: .searchSoft) }
                            if isEnabled { Button { request = .importFile } label: { Label("Import Excel or CSV…", glyph: .upload) } }
                        } label: { Label("More", glyph: .moreHorizontal) }
                            .tint(Theme.ink)
                    }
                }
        }
    }
}
