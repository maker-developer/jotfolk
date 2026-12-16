import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Details of the open conversation with Jot, from tapping Jot: Jot on a patch of peach paint,
/// the conversation's name, buttons to rename, pin and see every conversation, a brush stroke for
/// what's left of today's allowance, and how much Jot read and wrote. From the account, only Jot,
/// the allowance and the usage. The watercolor touches are in `JotDetailsInk.swift`.
struct JotDetailsSheet: View {
    /// False when opened from the account, where there is no conversation in view.
    var showsConversation = true

    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @State private var isRenaming = false
    @State private var nameDraft = ""
    @State private var isShowingConversations = false

    private var assistant: AssistantModel { appModel.assistant }
    private var account: CloudAccount { CloudAccount.shared }
    private var hasConversation: Bool { !assistant.messages.isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Space.xl) {
                    header
                        .jfArrival(0)
                    if showsConversation {
                        actions
                            .jfArrival(1)
                    }
                    allowanceGroup
                        .jfArrival(2)
                    usageGroup
                        .jfArrival(3)
                }
                .padding(.horizontal, Theme.Space.l)
                .padding(.bottom, Theme.Space.xxl)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Theme.page)
            .navigationTitle(Text(showsConversation ? "Details" : "Assistant"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
            .alert("Rename Conversation", isPresented: $isRenaming) {
                TextField("Name", text: $nameDraft)
                Button("Rename") { assistant.renameConversation(nameDraft) }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(isPresented: $isShowingConversations) {
                ConversationsSheet()
            }
            .task { await account.refreshAllowance() }
        }
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 560)
        #endif
    }

    // MARK: - Header

    /// Jot on its patch of paint and, with a conversation in view, the conversation's name.
    private var header: some View {
        VStack(spacing: Theme.Space.xs) {
            JotInkPortrait(size: showsConversation ? 104 : 96)
            if showsConversation {
                Text(assistant.conversationTitle ?? String(localized: "New Conversation"))
                    .jfText(.heading3)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .contentTransition(.opacity)
                    .padding(.horizontal, Theme.Space.l)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(Theme.Motion.standard, value: assistant.conversationTitle)
    }

    // MARK: - Actions

    /// Rename in honey, pin in sky (filled in while pinned), history in sage.
    private var actions: some View {
        HStack(alignment: .top, spacing: Theme.Space.l) {
            InkActionButton(glyph: .pencil, title: "Rename", paint: .honey, variant: 1,
                            isEnabled: hasConversation && !assistant.isThinking) {
                nameDraft = assistant.customTitle ?? assistant.conversationTitle ?? ""
                isRenaming = true
            }
            InkActionButton(glyph: .pin, title: assistant.isPinned ? "Unpin" : "Pin", paint: .sky,
                            isOn: assistant.isPinned, isEnabled: hasConversation && !assistant.isThinking) {
                withAnimation(Theme.Motion.pop) { assistant.togglePin() }
            }
            InkActionButton(glyph: .clock, title: "History", paint: .sage, variant: 2) {
                isShowingConversations = true
            }
        }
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
            SectionLabel("Usage")
                .padding(.leading, Theme.Space.xs)
            VStack(spacing: 0) {
                if showsConversation {
                    usageRow("This Conversation", assistant.conversationUsage)
                    hairline
                }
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

    private func usageRow(_ title: LocalizedStringKey, _ usage: TokenUsage) -> some View {
        HStack {
            Text(title)
                .font(.jfBody)
                .foregroundStyle(Theme.ink)
            Spacer()
            Text("\(usage.total.formatted(.number.notation(.compactName))) tokens")
                .font(.jfBody)
                .monospacedDigit()
                .foregroundStyle(Theme.graphite)
                .contentTransition(.numericText(value: Double(usage.total)))
        }
        .padding(.horizontal, Theme.Space.l)
        .frame(minHeight: 48)
    }
}
