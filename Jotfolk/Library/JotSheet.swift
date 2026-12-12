import SwiftUI
import SwiftData
import JotfolkData
import JotfolkDesign

/// Quick capture: the first line becomes the page title, the rest its first paragraph.
enum Jot {
    /// Creates a top-level page from jotted text. Returns `nil` for blank text.
    @discardableResult
    static func create(from text: String, in context: ModelContext) -> Page? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lines = text.split(separator: "\n", maxSplits: 1).map(String.init)
        let repository = PageRepository(context: context)
        let page = repository.createPage(title: lines[0])
        if lines.count > 1 {
            let rest = lines[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if !rest.isEmpty { repository.appendBlock(to: page, text: rest) }
        }
        return page
    }
}

/// The sheet behind the iPhone jot bar.
struct JotSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var isBlank: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            TextField("Jot something down…", text: $text, axis: .vertical)
                .font(.jfBody)
                .lineLimit(3...12)
                .focused($isFocused)
                .padding(.horizontal, Theme.Space.xl)
                .padding(.top, Theme.Space.m)
                .frame(maxHeight: .infinity, alignment: .top)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .cancel) { dismiss() } label: { Label("Cancel", glyph: .chevronDown) }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Jot") {
                            Jot.create(from: text, in: modelContext)
                            dismiss()
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(isBlank)
                    }
                }
        }
        .presentationDetents([.height(220), .medium])
        .presentationBackground(.regularMaterial)
        .onAppear { isFocused = true }
    }
}
