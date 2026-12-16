import SwiftUI
import JotfolkCore
import JotfolkDesign

// MARK: - Plan

/// Jot's plan for a big job, ticked off as it goes.
struct PlanCard: View {
    let plan: JotPlan
    var isLive = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack {
                Text("Plan")
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text("\(plan.doneCount) of \(plan.steps.count)")
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                    .contentTransition(.numericText())
            }
            ForEach(plan.steps) { step in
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
            }
        }
        .padding(Theme.Space.m)
        .jfCard(radius: Theme.Radius.control)
        .animation(Theme.Motion.standard, value: plan)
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
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text("Suggestions for “\(title)”")
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(Theme.ink)
                if !review.summary.isEmpty {
                    Text(review.summary)
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    ForEach(review.suggestions) { suggestion in
                        row(suggestion)
                    }
                }
            }
            .frame(maxHeight: 340)
            .scrollBounceBehavior(.basedOnSize)
            HStack(spacing: Theme.Space.m) {
                Button("Discard All") { onReply(.reviewed([])) }
                    .buttonStyle(.glass)
                Spacer()
                Button {
                    onReply(.reviewed(accepted))
                } label: {
                    Text(accepted.count == review.suggestions.count ? String(localized: "Apply All") : String(localized: "Apply \(accepted.count)"))
                }
                .buttonStyle(.glassProminent)
                .disabled(accepted.isEmpty)
                .keyboardShortcut(.return, modifiers: .command)
            }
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
            .padding(Theme.Space.s)
            .background(Theme.paper.opacity(isOn ? 1 : 0.4), in: .rect(cornerRadius: Theme.Radius.control))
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
        HStack(alignment: .top, spacing: Theme.Space.m) {
            ChatSymbol("pencil", size: Theme.Icon.m)
                .foregroundStyle(Theme.graphite)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text("Suggestions for “\(review.pageTitle.isEmpty ? String(localized: "Untitled") : review.pageTitle)”")
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(Theme.ink)
                Text(status)
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
            }
            Spacer(minLength: 0)
        }
        .padding(Theme.Space.m)
        .jfCard(radius: Theme.Radius.control)
    }

    private var status: String {
        let total = review.suggestions.count
        switch outcome {
        case .waiting: return String(localized: "\(total) suggestions, decide below")
        case .answered: return String(localized: "Applied \(accepted?.count ?? 0) of \(total)")
        case .declined: return String(localized: "None applied")
        default: return String(localized: "\(total) suggestions")
        }
    }
}
