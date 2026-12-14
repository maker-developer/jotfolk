import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Details of the open conversation with Jot, from tapping its name: the name, with buttons to
/// rename, pin, start anew and see every conversation; what's left of today's allowance; and how
/// much Jot read and wrote. From the account, only the allowance and the usage.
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
                    if showsConversation {
                        conversation
                            .jfArrival(0)
                    }
                    allowanceCard
                        .jfArrival(1)
                    usageCard
                        .jfArrival(2)
                }
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.s)
                .padding(.bottom, Theme.Space.xxl)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Theme.page)
            .navigationTitle(Text(showsConversation ? "Details" : "Jot"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Label("Done", glyph: .chevronDown)
                    }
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
        .presentationBackground(Theme.page)
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 520)
        #endif
    }

    // MARK: - Conversation

    private var conversation: some View {
        VStack(spacing: Theme.Space.l) {
            VStack(spacing: Theme.Space.xs) {
                JotCat(mood: assistant.isThinking ? .thinking : .idle, size: 44)
                    .foregroundStyle(Theme.ink2)
                Text(assistant.conversationTitle ?? String(localized: "New Conversation"))
                    .jfText(.heading3)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .contentTransition(.opacity)
            }
            HStack(alignment: .top, spacing: Theme.Space.l) {
                action(.pencil, "Rename", isEnabled: hasConversation && !assistant.isThinking) {
                    nameDraft = assistant.customTitle ?? assistant.conversationTitle ?? ""
                    isRenaming = true
                }
                action(.pin, assistant.isPinned ? "Unpin" : "Pin",
                       isOn: assistant.isPinned, isEnabled: hasConversation && !assistant.isThinking) {
                    withAnimation(Theme.Motion.pop) { assistant.togglePin() }
                }
                action(.plus, "New", isEnabled: hasConversation) {
                    withAnimation(Theme.Motion.standard) { assistant.startNewConversation() }
                    dismiss()
                }
                action(.clock, "History") {
                    isShowingConversations = true
                }
            }
        }
        .animation(Theme.Motion.standard, value: assistant.conversationTitle)
    }

    /// A round glass button with its name below, like the actions under a contact.
    private func action(_ glyph: Glyph, _ title: LocalizedStringKey, isOn: Bool = false, isEnabled: Bool = true,
                        perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            VStack(spacing: Theme.Space.xs) {
                GlyphIcon(glyph, size: Theme.Icon.m)
                    .foregroundStyle(isOn ? Theme.accent : Theme.ink)
                    .frame(width: 52, height: 52)
                    .contentShape(.circle)
                    .glassEffect(isOn ? .regular.tint(Theme.accent.opacity(0.18)).interactive() : .regular.interactive(), in: .circle)
                Text(title)
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                    .contentTransition(.opacity)
            }
            .frame(minWidth: 60)
        }
        .buttonStyle(.pressable)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .sensoryFeedback(.jfSelect, trigger: isOn)
    }

    // MARK: - Allowance

    private var allowanceCard: some View {
        card {
            if let allowance = account.allowance {
                HStack(spacing: Theme.Space.m) {
                    ZStack {
                        Circle().stroke(Theme.well, lineWidth: 4)
                        Circle()
                            .trim(from: 0, to: 1 - allowance.fractionUsed)
                            .stroke(allowance.fractionUsed > 0.9 ? Theme.overdue : Theme.accent,
                                    style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Left Today")
                            .font(.jfBody)
                            .foregroundStyle(Theme.ink)
                        if let resets = allowance.resetsAt {
                            Text("Renews at \(resets.formatted(date: .omitted, time: .shortened)).")
                                .font(.jfLabel)
                                .foregroundStyle(Theme.graphite)
                        }
                    }
                    Spacer(minLength: Theme.Space.s)
                    Text(verbatim: "\(Int(((1 - allowance.fractionUsed) * 100).rounded()))%")
                        .font(.jfBody.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                        .contentTransition(.numericText(value: allowance.fractionUsed))
                }
                .animation(Theme.Motion.gentle, value: allowance.remaining)
            } else {
                HStack {
                    Text("Left Today").foregroundStyle(Theme.ink)
                    Spacer()
                    ProgressView()
                }
                .font(.jfBody)
            }
        }
    }

    // MARK: - Usage

    private var usageCard: some View {
        card {
            VStack(spacing: 0) {
                if showsConversation {
                    usageRow("This Conversation", assistant.conversationUsage)
                    Divider().overlay(Theme.line).padding(.vertical, Theme.Space.m)
                }
                usageRow("Today", assistant.usageToday)
                Divider().overlay(Theme.line).padding(.vertical, Theme.Space.m)
                usageRow("Last 7 Days", assistant.usageThisWeek)
            }
        }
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
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(Theme.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
    }
}
