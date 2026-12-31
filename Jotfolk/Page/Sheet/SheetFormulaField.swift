import JotfolkCore
import JotfolkDesign
import SwiftUI

/// The line a cell is written in. The cells a formula names take the colours they have on the
/// sheet, and the caret can be moved from outside to put functions and cells where it is.
#if os(iOS)
struct SheetFormulaField: UIViewRepresentable {
    let model: SheetModel

    func makeCoordinator() -> Coordinator { Coordinator(model) }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.delegate = context.coordinator
        field.font = Self.font
        field.textColor = UIColor(Theme.ink)
        field.tintColor = UIColor(Theme.accent)
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.spellCheckingType = .no
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.returnKeyType = .next
        field.attributedPlaceholder = NSAttributedString(string: String(localized: "Write a value, or = for a formula"),
                                                         attributes: [.foregroundColor: UIColor(Theme.graphite).withAlphaComponent(0.75), .font: Self.font])
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.isUpdating = true
        defer { coordinator.isUpdating = false }
        let pad: UIKeyboardType = model.usesNumberPad ? .decimalPad : .default
        if field.keyboardType != pad {
            field.keyboardType = pad
            if field.isFirstResponder { field.reloadInputViews() }
        }
        // Letters being composed (accents, other scripts) are left alone.
        if field.markedTextRange == nil {
            let isOther = field.text != model.draft
            if isOther || model.draft.hasPrefix("=") || coordinator.wasFormula {
                field.attributedText = Self.coloured(model.draft)
                coordinator.wasFormula = model.draft.hasPrefix("=")
            }
            if model.isWriting, let caret = field.position(from: field.beginningOfDocument, offset: min(model.caret, field.text?.utf16.count ?? 0)),
               field.selectedTextRange?.isEmpty != false || isOther {
                field.selectedTextRange = field.textRange(from: caret, to: caret)
            }
        }
        if model.isWriting, !field.isFirstResponder {
            DispatchQueue.main.async { if model.isWriting { field.becomeFirstResponder(); Self.placeCaret(field, model.caret) } }
        } else if !model.isWriting, field.isFirstResponder {
            DispatchQueue.main.async { if !model.isWriting { field.resignFirstResponder() } }
        }
    }

    private static func placeCaret(_ field: UITextField, _ place: Int) {
        guard let caret = field.position(from: field.beginningOfDocument, offset: min(place, field.text?.utf16.count ?? 0)) else { return }
        field.selectedTextRange = field.textRange(from: caret, to: caret)
    }

    private static let font = UIFont.monospacedDigitSystemFont(ofSize: 16, weight: .regular)

    private static func coloured(_ text: String) -> NSAttributedString {
        let out = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: UIColor(Theme.ink)])
        for (place, mention) in SheetFormula.mentions(in: text).enumerated() where mention.place.upperBound <= out.length {
            out.addAttributes([.foregroundColor: UIColor(SheetGrid.mentionColor(place)), .font: UIFont.monospacedDigitSystemFont(ofSize: 16, weight: .semibold)], range: mention.place)
        }
        return out
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        let model: SheetModel
        var isUpdating = false
        var wasFormula = false

        init(_ model: SheetModel) { self.model = model }

        @objc func changed(_ field: UITextField) {
            model.pointEnded()
            model.draft = field.text ?? ""
            model.caret = caret(field)
        }

        func textFieldDidChangeSelection(_ field: UITextField) {
            guard !isUpdating, field.isFirstResponder, field.text == model.draft else { return }
            let place = caret(field)
            if place != model.caret { model.caret = place }
        }

        func textFieldDidBeginEditing(_ field: UITextField) {
            guard !model.isWriting else { return }
            // Tapped in the line itself.
            model.write()
            model.caret = caret(field)
        }

        func textFieldDidEndEditing(_ field: UITextField) {
            if model.isWriting { model.stopWriting() }
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            model.next(columns: 0, rows: 1)
            return false
        }

        private func caret(_ field: UITextField) -> Int {
            field.selectedTextRange.map { field.offset(from: field.beginningOfDocument, to: $0.end) } ?? 0
        }
    }
}
#else
struct SheetFormulaField: View {
    @Bindable var model: SheetModel
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Write a value, or = for a formula", text: Binding(
            get: { model.draft },
            set: { text in
                guard text != model.draft else { return }
                model.pointEnded()
                model.draft = text
                model.caret = text.utf16.count
            }
        ))
        .textFieldStyle(.plain)
        .font(.system(size: Theme.Size.control).monospacedDigit())
        .foregroundStyle(Theme.ink)
        .autocorrectionDisabled()
        .focused($isFocused)
        .onSubmit { model.next(columns: 0, rows: 1) }
        .onExitCommand { model.stopWriting(saving: false) }
        .onChange(of: model.isWriting) { _, writing in isFocused = writing }
        .onChange(of: isFocused) { _, focused in
            if focused, !model.isWriting { model.write() }
            if !focused, model.isWriting { model.stopWriting() }
        }
    }
}
#endif
