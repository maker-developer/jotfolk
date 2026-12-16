import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The colors of highlighted code: muted inks that sit well on the paper fill, in light and
/// dark. Plain code keeps the block's ink.
enum CodeColors {
    static let keyword = Color.dynamic(light: 0x8E3B86, dark: 0xDDA0D5)
    static let string = Color.dynamic(light: 0x2E7550, dark: 0x8ACFA1)
    static let number = Color.dynamic(light: 0xA8551C, dark: 0xF0AA72)
    static let type = Color.dynamic(light: 0x2F5B8C, dark: 0x8FB4E0)
    static let attribute = Color.dynamic(light: 0x86650F, dark: 0xE0C270)

    static func color(_ kind: CodeTokenKind) -> Color {
        switch kind {
        case .keyword: keyword
        case .string: string
        case .number: number
        case .comment: Theme.graphite
        case .type, .tag: type
        case .attribute: attribute
        }
    }

    /// The code as styled text, for views that only show it (the Mac's idle code block, Jot's
    /// answers).
    static func attributed(_ code: String, language: CodeLanguage) -> AttributedString {
        var result = AttributedString(code)
        for token in CodeHighlighter.tokens(in: code, language: language) {
            let lower = String.Index(utf16Offset: token.range.lowerBound, in: code)
            let upper = String.Index(utf16Offset: token.range.upperBound, in: code)
            guard lower < upper, let range = Range(lower..<upper, in: result) else { continue }
            result[range].foregroundColor = color(token.kind)
        }
        return result
    }
}

extension CodeLanguage {
    /// The name in the menu, with "Plain Text" in the person's language.
    var displayTitle: String {
        self == .plain ? String(localized: "Plain Text") : title
    }
}

/// The small bar on top of a code block: its language, to pick another, and a copy button.
struct CodeBlockHeader: View {
    let block: Block
    let editor: PageEditor

    @State private var copied = false

    var body: some View {
        let language = block.effectiveCodeLanguage
        HStack(spacing: Theme.Space.s) {
            Menu {
                Button { editor.setCodeLanguage(nil, for: block) } label: {
                    if block.codeLanguage == nil {
                        Label("Automatic", glyph: .check)
                    } else {
                        Text("Automatic")
                    }
                }
                Divider()
                ForEach(CodeLanguage.allCases, id: \.self) { option in
                    Button { editor.setCodeLanguage(option, for: block) } label: {
                        if block.codeLanguage == option {
                            Label { Text(verbatim: option.displayTitle) } icon: { Glyph.check.image }
                        } else {
                            Text(verbatim: option.displayTitle)
                        }
                    }
                }
            } label: {
                HStack(spacing: Theme.Space.xxs) {
                    Text(verbatim: language.displayTitle)
                    ControlSymbol(.chevronDown, size: Theme.Icon.xs)
                }
                .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel(Text("Language"))
            .accessibilityValue(Text(verbatim: language.displayTitle))

            Spacer(minLength: 0)

            Button(action: copy) {
                ControlSymbol(copied ? .check : .copy, size: Theme.Icon.s)
                    .frame(width: 24, height: 20)
                    .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .jfFeedback(.jfSuccess, trigger: copied) { _, copied in copied }
            .disabled(block.plainText.isEmpty)
            .accessibilityLabel(Text(copied ? "Copied" : "Copy Code"))
        }
        .font(.jfLabel)
        .foregroundStyle(Theme.graphite)
    }

    private func copy() {
        Clipboard.copy(block.plainText)
        withAnimation(.snappy) { copied = true }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation(.snappy) { copied = false }
        }
    }
}
