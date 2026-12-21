import JotfolkCore
import JotfolkDesign
import SwiftUI

/// Every function, by what it's for, with what goes in its brackets. Tapping one starts it in
/// the cell.
struct SheetFunctionsSheet: View {
    let model: SheetModel
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        let spanish = SheetWords.isSpanish
        let found = SheetFunctionGuide.search(search, spanish: spanish)
        NavigationStack {
            List {
                ForEach(SheetFunction.Category.allCases, id: \.self) { category in
                    let functions = found.filter { $0.category == category }
                    if !functions.isEmpty {
                        Section {
                            ForEach(functions) { function in
                                Button {
                                    dismiss()
                                    // Once the sheet is away, so the keyboard can come up.
                                    Task {
                                        try? await Task.sleep(for: .milliseconds(350))
                                        model.insert(function)
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        (Text(verbatim: function.title(spanish: spanish)).fontWeight(.semibold).foregroundStyle(Theme.ink)
                                            + Text(verbatim: "(\(function.arguments(spanish: spanish)))").foregroundStyle(Theme.accent))
                                            .font(.system(size: 15))
                                        Text(verbatim: function.purpose(spanish: spanish))
                                            .font(.footnote)
                                            .foregroundStyle(Theme.graphite)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .listRowBackground(Theme.page)
                            }
                        } header: {
                            Text(name(category))
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.page)
            .overlay { if found.isEmpty { ContentUnavailableView.search(text: search) } }
            .searchable(text: $search, prompt: Text("What do you want to work out?"))
            .navigationTitle("Functions")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        #if os(macOS)
        .frame(width: 460, height: 560)
        #endif
    }

    private func name(_ category: SheetFunction.Category) -> LocalizedStringKey {
        switch category {
        case .everyday: "Everyday"
        case .conditions: "Conditions"
        case .lookup: "Find and Rank"
        case .maths: "Maths"
        case .text: "Words"
        case .dates: "Dates"
        case .money: "Loans and Savings"
        }
    }
}
