import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Details of the open conversation, from tapping its title: the assistant's bulb, the
/// conversation's name, quiet rows to rename, pin, share, see every conversation and delete, a
/// fine line for what's left of today's allowance, and how much was read and written. From the
/// account, only the bulb, the allowance and the usage. The bulb's portrait and the allowance
/// line are in `JotDetailsInk.swift`.
struct JotDetailsSheet: View {
    /// False when opened from the account, where there is no conversation in view.
    var showsConversation = true

    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @State private var isRenaming = false
    @State private var nameDraft = ""
    @State private var isShowingConversations = false
    @State private var isConfirmingDelete = false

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

    /// The bulb and, with a conversation in view, the conversation's name.
    private var header: some View {
        VStack(spacing: Theme.Space.xs) {
            BulbPortrait(size: showsConversation ? 60 : 56, isThinking: assistant.isThinking)
            if showsConversation {
                Text(assistant.conversationTitle ?? String(localized: "New Conversation"))
                    .jfText(.heading3)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .contentTransition(.opacity)
                    .padding(.horizontal, Theme.Space.l)
                if !assistant.messages.isEmpty {
                    Text("\(assistant.messages.count) messages")
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .contentTransition(.numericText(value: Double(assistant.messages.count)))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .animation(Theme.Motion.standard, value: assistant.conversationTitle)
        .animation(Theme.Motion.standard, value: assistant.messages.count)
    }

    // MARK: - Actions

    /// What can be done with the conversation, as quiet rows with outline symbols, the same
    /// as the drawer's menu: rename, pin, share, every conversation, and delete at the end.
    private var actions: some View {
        let canChange = hasConversation && !assistant.isThinking
        return VStack(spacing: 0) {
            actionRow("Rename", symbol: "pencil", isEnabled: canChange) {
                nameDraft = assistant.customTitle ?? assistant.conversationTitle ?? ""
                isRenaming = true
            }
            hairline
            actionRow(assistant.isPinned ? "Unpin" : "Pin", symbol: assistant.isPinned ? "pin.slash" : "pin", isEnabled: canChange) {
                withAnimation(Theme.Motion.pop) { assistant.togglePin() }
            }
            if hasConversation, let text = assistant.transcript(of: assistant.conversationID) {
                hairline
                ShareLink(item: text, subject: Text(verbatim: assistant.conversationTitle ?? "")) {
                    actionLabel("Share Conversation", symbol: "square.and.arrow.up")
                }
                .buttonStyle(.pressableRow)
            }
            hairline
            actionRow("All Conversations", symbol: "text.alignleft") {
                // The drawer behind the chat holds them all.
                dismiss()
                appModel.isAssistantDrawerOpen = true
            }
            if hasConversation {
                hairline
                actionRow("Delete Conversation", symbol: "trash", role: .destructive, isEnabled: !assistant.isThinking) {
                    isConfirmingDelete = true
                }
            }
        }
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .confirmationDialog("Delete this conversation?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete Conversation", role: .destructive) {
                Sounds.delete()
                let id = assistant.conversationID
                dismiss()
                withAnimation { assistant.deleteConversation(id) }
            }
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
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .regular))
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
