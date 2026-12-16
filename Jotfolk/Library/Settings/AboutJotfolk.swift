import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Account › About Jotfolk: Jot on a patch of peach (tap it), the version, and a colophon of
/// the person's own time in Jotfolk, like the last page of a well-made notebook.
struct AboutJotfolk: View {
    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }) private var pages: [Page]
    @Query(filter: #Predicate<Block> { $0.typeRaw == "todo" && $0.isChecked }) private var doneTasks: [Block]
    @State private var pets = 0
    @State private var isHappy = false

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Space.xl) {
                Button(action: pet) {
                    ZStack {
                        InkPatch(color: AccountInk.peach.paint.opacity(0.85))
                            .frame(width: 150, height: 104)
                            .scaleEffect(isHappy ? 1.06 : 1)
                        JotCat(mood: isHappy ? .celebrating : .idle, size: 82, form: .lying)
                            .offset(y: -6)
                    }
                    .frame(height: 140)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "Jot"))
                .jfFeedback(.jfDone, trigger: pets)
                .jfArrival(0)

                VStack(spacing: Theme.Space.xs) {
                    Text(verbatim: "Jotfolk")
                        .jfText(.heading1)
                        .foregroundStyle(Theme.ink)
                    Text("Notes, tasks and handwriting, on one page.")
                        .font(.jfBody)
                        .foregroundStyle(Theme.ink2)
                        .multilineTextAlignment(.center)
                    Text(verbatim: AccountView.version)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Theme.graphite)
                        .padding(.top, Theme.Space.xxs)
                }
                .jfArrival(1)

                colophon
                    .jfArrival(2)

                Text("Made by hand, with ink and a little watercolor.")
                    .font(.footnote)
                    .italic()
                    .foregroundStyle(Theme.graphite)
                    .multilineTextAlignment(.center)
                    .jfArrival(3)
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.xl)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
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
        return VStack(spacing: Theme.Space.m) {
            HeadingStroke()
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
        .padding(.vertical, Theme.Space.l)
        .padding(.horizontal, Theme.Space.m)
        .frame(maxWidth: .infinity)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
    }

    private func figure(_ value: Int, _ label: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            Text(value, format: .number.notation(.compactName))
                .font(.system(.title2, design: .serif).weight(.semibold))
                .foregroundStyle(Theme.ink)
                .contentTransition(.numericText())
            Text(label)
                .font(.caption)
                .foregroundStyle(Theme.graphite)
        }
        .frame(maxWidth: .infinity)
    }

    /// Tapping Jot: it cheers, the patch blooms, and (with sounds on) it says mrrp.
    private func pet() {
        pets += 1
        Sounds.play(.wake)
        withAnimation(Theme.Motion.standard) { isHappy = true }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(Theme.Motion.gentle) { isHappy = false }
        }
    }
}
