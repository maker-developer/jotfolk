import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Account › About Jotfolk: Jot (tap it), the version, and a colophon of the person's own time in
/// Jotfolk, like the last page of a well-made notebook.
struct AboutJotfolk: View {
    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }) private var pages: [Page]
    @Query(filter: #Predicate<Block> { $0.typeRaw == "todo" && $0.isChecked }) private var doneTasks: [Block]
    @State private var pets = 0
    @State private var isHappy = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Space.xxl) {
                VStack(spacing: Theme.Space.s) {
                    Button(action: pet) {
                        AgentCursor(.jot, mood: isHappy ? .happy : .calm, size: 96)
                            .rotationEffect(.degrees(isHappy && !reduceMotion ? -10 : 0), anchor: .topLeading)
                            .padding(Theme.Space.m)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: "Jot"))
                    .jfFeedback(.jfDone, trigger: pets)

                    Text(verbatim: "Jotfolk")
                        .jfText(.heading1)
                        .foregroundStyle(Theme.ink)
                    Text(verbatim: AccountView.version)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Theme.graphite)
                }

                colophon

                Text("Made by hand, with ink and a little watercolor.")
                    .font(.footnote)
                    .foregroundStyle(Theme.graphite)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.xl)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.page)
        .navigationTitle("About Jotfolk")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    /// The person's time in Jotfolk, set like a colophon: since when, pages, words, tasks done.
    private var colophon: some View {
        let mine = pages.filter { $0.kind != .row }
        let since = mine.map(\.createdAt).min() ?? .now
        let words = mine.reduce(0) { $0 + $1.plainTextCache.split(whereSeparator: \.isWhitespace).count }
        return VStack(spacing: Theme.Space.l) {
            Text("Your notebook, since \(since.formatted(.dateTime.day().month(.wide).year()))")
                .font(.jfSecondary)
                .foregroundStyle(Theme.ink2)
                .multilineTextAlignment(.center)
            HStack(spacing: 0) {
                figure(mine.count, "pages")
                figure(words, "words")
                figure(doneTasks.count, "tasks done")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func figure(_ value: Int, _ label: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            Text(value, format: .number.notation(.compactName))
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.ink)
                .contentTransition(.numericText())
            Text(label)
                .font(.footnote)
                .foregroundStyle(Theme.graphite)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// Tapping Jot: it cheers up for a moment.
    private func pet() {
        pets += 1
        withAnimation(Theme.Motion.lively) { isHappy = true }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(Theme.Motion.gentle) { isHappy = false }
        }
    }
}
