import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// What a page is when it's a file: a code file shows its code as the page itself, with line
/// numbers; a Markdown file stays a page of rich text with a quiet line saying what it is.
enum PageFileMode: Equatable {
    case code(FileType)
    case document(FileType)

    var type: FileType {
        switch self {
        case .code(let type), .document(let type): type
        }
    }
}

/// Above a file: its language's symbol and name, how many lines it has, and copying all of it.
/// A file the assistant wrote in several pieces offers to join them into one.
struct ProjectFileHeader: View {
    let page: Page
    let mode: PageFileMode
    let isSplit: Bool
    let onMerge: () -> Void

    @Environment(\.modelContext) private var modelContext
    @State private var copied = false
    @State private var isPreviewing = false

    private var repository: PageRepository { PageRepository(context: modelContext) }

    private var isWebPage: Bool {
        ["html", "htm"].contains(mode.type.fileExtension)
    }

    var body: some View {
        let text = repository.text(ofFile: page)
        let lines = text.isEmpty ? 0 : ProjectIndex.lineCount(text)
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.s) {
                FileSymbol(type: mode.type, size: 13)
                Text(verbatim: mode.type.label)
                    .foregroundStyle(Theme.ink2)
                Text(verbatim: "·")
                Text("\(lines) lines")
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Spacer(minLength: Theme.Space.s)
                if isWebPage, let root = repository.projectRoot(of: page) {
                    Button { isPreviewing = true } label: {
                        HStack(spacing: 4) {
                            ChatSymbol("play", size: 15)
                            Text("Preview")
                        }
                        .foregroundStyle(Theme.accent)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .padding(.trailing, Theme.Space.s)
                    .webPreview(isPresented: $isPreviewing, root: root, path: repository.projectPath(of: page, in: root))
                }
                Button {
                    Clipboard.copy(text)
                    withAnimation(Theme.Motion.quick) { copied = true }
                    Task {
                        try? await Task.sleep(for: .seconds(1.6))
                        withAnimation(Theme.Motion.quick) { copied = false }
                    }
                } label: {
                    HStack(spacing: 4) {
                        ChatSymbol(copied ? "checkmark" : "doc.on.doc", size: 15)
                            .id(copied)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                        Text(copied ? "Copied" : "Copy")
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .disabled(text.isEmpty)
                .jfFeedback(.success, trigger: copied) { _, new in new }
            }
            .font(.jfSecondary)
            .foregroundStyle(Theme.graphite)
            .animation(Theme.Motion.quick, value: lines)

            if isSplit {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    ChatSymbol("square.stack.3d.up", size: 15)
                    Text("This file is written in several pieces.")
                    Spacer(minLength: Theme.Space.s)
                    Button("Join into One", action: onMerge)
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .tint(Theme.ink)
                }
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .transition(.opacity)
            }
        }
    }
}

extension View {
    /// A file's code on a sheet of paper, the line numbers running down its left.
    func codeFileSheet(_ isOn: Bool) -> some View {
        modifier(CodeFileSheet(isOn: isOn))
    }
}

private struct CodeFileSheet: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content
                .environment(\.isCodeFile, true)
                .padding(.leading, 4)
                .padding(.trailing, 14)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        } else {
            content
        }
    }
}
