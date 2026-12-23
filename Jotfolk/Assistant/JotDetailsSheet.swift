import SwiftUI
import JotfolkCore
import JotfolkDesign

/// About Jot, from tapping its name: to share or forget what's been said, what's left of today's
/// allowance, and how much was read and written. The allowance line is in `JotDetailsInk.swift`.
struct JotDetailsSheet: View {
    /// False when opened from the account, where there is no conversation in view.
    var showsConversation = true

    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirming = false

    private var assistant: AssistantModel { appModel.assistant }
    private var account: CloudAccount { CloudAccount.shared }
    private var hasConversation: Bool { !assistant.messages.isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Space.xl) {
                    if showsConversation {
                        actions
                            .jfArrival(1)
                    }
                    voiceGroup
                        .jfArrival(2)
                    allowanceGroup
                        .jfArrival(3)
                    usageGroup
                        .jfArrival(4)
                }
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.s)
                .padding(.bottom, Theme.Space.xxl)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Theme.page)
            // No word on the bar: the name is the title, on glass.
            .navigationTitle(Text(verbatim: ""))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
                // On glass, as tall as the close button beside it.
                ToolbarItem(placement: .principal) { nameTitle }
                    .sharedBackgroundVisibility(.hidden)
            }
            .task { await account.refreshAllowance() }
        }
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 560)
        #endif
    }

    // MARK: - Title

    private var nameTitle: some View {
        HStack(spacing: 7) {
            AgentCursor(.jot, size: 22, hasShadow: false)
            Text(verbatim: "Jot").font(.jfSecondary.weight(.semibold)).foregroundStyle(Theme.ink)
        }
        .modifier(BarTitleCapsule())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Actions

    /// What can be done with all that's been said.
    @ViewBuilder
    private var actions: some View {
        if hasConversation {
            VStack(spacing: 0) {
                if let text = assistant.transcript {
                    ShareLink(item: text, subject: Text(verbatim: "Jot")) { actionLabel("Share What We've Said", symbol: "square.and.arrow.up") }
                        .buttonStyle(.pressableRow)
                    hairline
                }
                actionRow("Start Afresh", symbol: "trash", role: .destructive, isEnabled: !assistant.isThinking) { isConfirming = true }
            }
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            .confirmationDialog("Start afresh?", isPresented: $isConfirming, titleVisibility: .visible) {
                Button("Forget What We've Said", role: .destructive) {
                    Sounds.delete()
                    dismiss()
                    withAnimation { assistant.clearThread() }
                }
            } message: { Text("Jot forgets this thread on all your devices. What it made stays in your pages.") }
        }
    }

    private func actionRow(_ title: LocalizedStringKey, symbol: String, role: ButtonRole? = nil,
                           isEnabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            actionLabel(title, symbol: symbol, isDestructive: role == .destructive)
        }
        .buttonStyle(.pressableRow)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
    }

    private func actionLabel(_ title: LocalizedStringKey, symbol: String, isDestructive: Bool = false) -> some View {
        HStack(spacing: Theme.Space.m) {
            ChatSymbol(symbol, size: 20, weight: .regular)
                .frame(width: 24)
                .contentTransition(.symbolEffect(.replace))
            Text(title)
                .font(.jfBody)
            Spacer(minLength: 0)
        }
        .foregroundStyle(isDestructive ? Theme.overdue : Theme.ink)
        .padding(.horizontal, Theme.Space.l)
        .frame(minHeight: 48)
        .contentShape(.rect)
    }

    // MARK: - Voice

    /// How it sounds on a call.
    private var voiceGroup: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Its Voice on Calls")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .padding(.leading, Theme.Space.xs)
                .accessibilityAddTraits(.isHeader)
            VoicePicker(voice: Binding(get: { appModel.jot.voice }, set: { new in Task { try? await AgentsStore.shared.setJotVoice(new) } }))
                .padding(.horizontal, -Theme.Space.l)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Allowance

    /// What's left today as a brush stroke, with when it renews. No ring and no count: the stroke
    /// says how much, and VoiceOver reads the share.
    private var allowanceGroup: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("Left Today")
                .font(.jfBody)
                .foregroundStyle(Theme.ink)
            if let allowance = account.allowance, allowance.isUnlimited {
                Text("No daily limit for now.")
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
            } else if let allowance = account.allowance {
                let remaining = max(0, min(1, 1 - allowance.fractionUsed))
                InkAllowanceStroke(remaining: remaining, isLow: allowance.fractionUsed > 0.9)
                if let resets = allowance.resetsAt {
                    Text("Renews at \(resets.formatted(date: .omitted, time: .shortened)).")
                        .font(.jfLabel)
                        .foregroundStyle(allowance.fractionUsed >= 1 ? Theme.overdue : Theme.graphite)
                }
            } else {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, minHeight: 18, alignment: .leading)
            }
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityValue(allowanceValue)
    }

    private var allowanceValue: Text {
        guard let allowance = account.allowance, !allowance.isUnlimited else { return Text(verbatim: "") }
        return Text(verbatim: "\(Int(((1 - allowance.fractionUsed) * 100).rounded()))%")
    }

    // MARK: - Usage

    /// How much Jot read and wrote, as quiet rows on paper under a small label.
    private var usageGroup: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            // A plain gray heading, like the drawer's.
            Text("Usage")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .padding(.leading, Theme.Space.xs)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                usageRow("Today", assistant.usageToday)
                hairline
                usageRow("Last 7 Days", assistant.usageThisWeek)
            }
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        }
    }

    private var hairline: some View {
        Rectangle()
            .fill(Theme.line)
            .frame(height: 0.5)
            .padding(.leading, Theme.Space.l)
    }


    /// - Parameter detail: A gray line under the title, like the conversation's message count.
    private func usageRow(_ title: LocalizedStringKey, _ usage: TokenUsage, detail: LocalizedStringKey? = nil) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                if let detail {
                    Text(detail)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .contentTransition(.numericText(value: Double(assistant.messages.count)))
                }
            }
            Spacer()
            Text("\(usage.total.formatted(.number.notation(.compactName))) tokens")
                .font(.jfBody)
                .monospacedDigit()
                .foregroundStyle(Theme.graphite)
                .contentTransition(.numericText(value: Double(usage.total)))
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.xs)
        .frame(minHeight: 48)
    }
}
