import SwiftUI
import JotfolkCore
import JotfolkDesign

// MARK: - Plan

/// Jot's plan for a big job, ticked off as it goes.
struct PlanCard: View {
    let plan: JotPlan
    var isLive = false
    /// Done, it folds into its own line until it's asked for.
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Button { isOpen.toggle() } label: {
                HStack(spacing: Theme.Space.s) {
                    Text("Plan")
                        .font(.jfSecondary.weight(.medium))
                        .foregroundStyle(Theme.ink)
                    Text("\(plan.doneCount) of \(plan.steps.count)")
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                        .contentTransition(.numericText())
                    Spacer(minLength: 0)
                    if !isLive {
                        GlyphIcon(.chevronDown, size: 11)
                            .foregroundStyle(Theme.graphite)
                            .rotationEffect(.degrees(isOpen ? 180 : 0))
                            .transition(.opacity)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(isLive)
            if isLive || isOpen { ForEach(plan.steps) { step in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    mark(step.status)
                        .frame(width: 14)
                    Text(step.text)
                        .font(.jfSecondary)
                        .foregroundStyle(step.status == .doing || step.status == .pending ? Theme.ink : Theme.graphite)
                        .strikethrough(step.status == .skipped)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue(Text(label(step.status)))
                .transition(AnyTransition.opacity.combined(with: .offset(y: -4)).jfMotion())
            } }
        }
        .padding(.horizontal, MadeRow.inset)
        .padding(.vertical, Theme.Space.m)
        .background(ChatInk.bubble, in: .rect(cornerRadius: MadeRow.radius, style: .continuous))
        .animation(Theme.Motion.standard, value: plan)
        .animation(Theme.Motion.standard, value: isLive)
        .animation(Theme.Motion.standard, value: isOpen)
    }

    @ViewBuilder
    private func mark(_ status: JotPlan.Status) -> some View {
        switch status {
        case .done:
            ChatSymbol("checkmark", size: Theme.Icon.s, weight: .medium)
                .foregroundStyle(Theme.graphite)
        case .skipped:
            ChatSymbol("minus", size: Theme.Icon.s)
                .foregroundStyle(Theme.graphite)
        case .doing:
            Circle()
                .fill(isLive ? Theme.accent : Theme.graphite)
                .frame(width: 7, height: 7)
        case .pending:
            Circle()
                .stroke(Theme.graphite, lineWidth: 1.2)
                .frame(width: 7, height: 7)
        }
    }

    private func label(_ status: JotPlan.Status) -> LocalizedStringKey {
        switch status {
        case .done: "Done"
        case .skipped: "Skipped"
        case .doing: "In progress"
        case .pending: "To do"
        }
    }
}

// MARK: - Review

/// Old and new words of a block: the new ones marked, the old ones struck through.
enum EditDiffText {
    static func attributed(before: String, after: String?) -> AttributedString {
        guard let after else {
            var removed = AttributedString(before)
            removed.foregroundColor = Theme.graphite
            removed.strikethroughStyle = .single
            return removed
        }
        var result = AttributedString()
        for piece in WordDiff.pieces(from: before, to: after) {
            var part = AttributedString(piece.text)
            switch piece.kind {
            case .same:
                part.foregroundColor = Theme.ink
            case .removed:
                part.foregroundColor = Theme.graphite
                part.strikethroughStyle = .single
            case .added:
                part.foregroundColor = Theme.ink
                part.backgroundColor = Theme.paper
                part.font = .jfSecondary.weight(.semibold)
            }
            result += part
        }
        return result
    }
}

/// Jot's suggestions for a page, where the person types: each one to keep or leave out, then
/// Apply. All start chosen.
struct ReviewPanel: View {
    let review: EditReview
    let onReply: (AssistantModel.RequestReply) -> Void
    @State private var accepted: Set<Int>

    init(review: EditReview, onReply: @escaping (AssistantModel.RequestReply) -> Void) {
        self.review = review
        self.onReply = onReply
        _accepted = State(initialValue: Set(review.suggestions.map(\.id)))
    }

    var body: some View {
        RequestCard(
            title: Text("Suggestions for “\(title)”"),
            subtitle: review.summary.isEmpty ? nil : Text(verbatim: review.summary)
        ) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    ForEach(review.suggestions) { suggestion in
                        row(suggestion)
                    }
                }
            }
            .frame(maxHeight: 300)
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        } actions: {
            RequestButton("Discard All", kind: .quiet) { onReply(.reviewed([])) }
            RequestButton(verbatim: accepted.count == review.suggestions.count ? String(localized: "Apply All") : String(localized: "Apply \(accepted.count)"),
                          isEnabled: !accepted.isEmpty) {
                onReply(.reviewed(accepted))
            }
            .keyboardShortcut(.return, modifiers: .command)
        }
        .jfFeedback(.jfSelect, trigger: accepted)
    }

    private var title: String { review.pageTitle.isEmpty ? String(localized: "Untitled") : review.pageTitle }

    private func row(_ suggestion: EditReview.Suggestion) -> some View {
        let isOn = accepted.contains(suggestion.id)
        return Button {
            if isOn { accepted.remove(suggestion.id) } else { accepted.insert(suggestion.id) }
        } label: {
            HStack(alignment: .top, spacing: Theme.Space.s) {
                GlyphIcon(isOn ? .checkSquare : .minus, size: Theme.Icon.s)
                    .foregroundStyle(isOn ? Theme.ink : Theme.graphite)
                    .padding(.top, Theme.Space.xxs)
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    if !suggestion.reason.isEmpty || suggestion.after == nil {
                        Text(suggestion.after == nil ? String(localized: "Remove · \(suggestion.reason)") : suggestion.reason)
                            .font(.jfLabel)
                            .foregroundStyle(Theme.graphite)
                    }
                    Text(EditDiffText.attributed(before: suggestion.before, after: suggestion.after))
                        .font(.jfSecondary)
                        .opacity(isOn ? 1 : 0.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(Theme.Space.m)
            .background(Theme.paper.opacity(isOn ? 1 : 0.4), in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A review in the conversation, once shown: what it was about and how it went.
struct ReviewRecord: View {
    let review: EditReview
    let outcome: AssistantModel.RequestOutcome?
    let accepted: [Int]?

    var body: some View {
        // Settled, one line of how it went.
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            ChatSymbol("pencil", size: 13, weight: .medium)
            (Text("Suggestions for “\(review.pageTitle.isEmpty ? String(localized: "Untitled") : review.pageTitle)”") + Text(verbatim: " · " + status))
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.jfSecondary)
        .foregroundStyle(Theme.graphite)
        .accessibilityElement(children: .combine)
    }

    private var status: String {
        let total = review.suggestions.count
        switch outcome {
        case .answered: return String(localized: "Applied \(accepted?.count ?? 0) of \(total)")
        case .declined: return String(localized: "None applied")
        default: return String(localized: "\(total) suggestions")
        }
    }
}
