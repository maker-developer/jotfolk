import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The glass bar over the page for finding words in it, and replacing them.
struct FindBar: View {
    @Bindable var editor: PageEditor
    @FocusState private var focus: Field?
    /// How many were just replaced, shown for a moment in place of the count.
    @State private var replaced: Int?

    private enum Field { case find, replace }

    var body: some View {
        let matches = editor.matches
        let hasMatches = !matches.isEmpty
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.xs) {
                ControlSymbol(.searchSoft, size: Theme.Icon.m)
                    .foregroundStyle(Theme.graphite)
                    .padding(.leading, Theme.Space.m)
                TextField("Find in Page", text: $editor.findQuery)
                    .textFieldStyle(.plain)
                    .font(.jfBody)
                    .focused($focus, equals: .find)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit {
                        editor.nextMatch()
                        focus = .find
                    }
                    .onChange(of: editor.findQuery) { editor.showCurrentMatch() }
                counter(matches.count)
                button(.arrowUp, "Previous") { editor.previousMatch() }
                    .disabled(!hasMatches)
                button(.arrowDown, "Next") { editor.nextMatch() }
                    .disabled(!hasMatches)
                button(.textCursor, "Replace", isOn: editor.showsReplace) {
                    withAnimation(Theme.Motion.quick) { editor.showsReplace.toggle() }
                    if editor.showsReplace { focus = .replace }
                }
                Button {
                    withAnimation(Theme.Motion.quick) { editor.endFinding() }
                } label: {
                    Text("Done")
                        .font(.jfBody.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, Theme.Space.s)
                        .frame(height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .keyboardShortcut(.cancelAction)
            }
            .frame(height: 48)
            if editor.showsReplace {
                Divider().padding(.horizontal, Theme.Space.m)
                HStack(spacing: Theme.Space.s) {
                    ControlSymbol(.textCursor, size: Theme.Icon.m)
                        .foregroundStyle(Theme.graphite)
                        .padding(.leading, Theme.Space.m)
                    TextField("Replace With", text: $editor.replacement)
                        .textFieldStyle(.plain)
                        .font(.jfBody)
                        .focused($focus, equals: .replace)
                        .autocorrectionDisabled()
                        .onSubmit {
                            editor.replaceCurrent()
                            focus = .replace
                        }
                    Button("Replace") { editor.replaceCurrent() }
                        .disabled(!hasMatches)
                    Button("All") {
                        let count = editor.replaceAll()
                        withAnimation(Theme.Motion.quick) { replaced = count }
                    }
                    .disabled(!hasMatches)
                    .padding(.trailing, Theme.Space.m)
                }
                .font(.jfBody.weight(.medium))
                .buttonStyle(.pressable)
                .tint(Theme.accent)
                .frame(height: 48)
                .transition(AnyTransition.move(edge: .top).combined(with: .opacity).jfMotion())
            }
        }
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
        .padding(.horizontal, Theme.Space.m)
        .padding(.top, Theme.Space.xs)
        .frame(maxWidth: Theme.readingWidth + 2 * Theme.Space.m)
        .frame(maxWidth: .infinity)
        .onAppear { focus = .find }
        .task(id: replaced) {
            guard replaced != nil else { return }
            try? await Task.sleep(for: .seconds(2))
            withAnimation(Theme.Motion.quick) { replaced = nil }
        }
        .jfFeedback(.jfSuccess, trigger: replaced) { _, new in new != nil }
        .transition(AnyTransition.move(edge: .top).combined(with: .opacity).jfMotion())
    }

    @ViewBuilder
    private func counter(_ count: Int) -> some View {
        Group {
            if let replaced {
                Text("\(replaced) replaced")
            } else if editor.findQuery.isEmpty {
                EmptyView()
            } else if count == 0 {
                Text("None")
            } else {
                Text("\(min(editor.currentMatchIndex, count - 1) + 1) of \(count)")
            }
        }
        .font(.jfSecondary.monospacedDigit())
        .foregroundStyle(Theme.graphite)
        .lineLimit(1)
        .fixedSize()
        .contentTransition(.numericText())
    }

    private func button(_ glyph: Glyph, _ title: LocalizedStringKey, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ControlSymbol(glyph, size: Theme.Icon.l)
                .foregroundStyle(isOn ? Theme.accent : Theme.ink)
                .frame(width: Theme.Control.regular, height: Theme.Control.touch)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(title))
    }
}
