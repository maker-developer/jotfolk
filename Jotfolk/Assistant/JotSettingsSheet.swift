import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Jot's settings: what's left of today's allowance. Jot talks only to Jotfolk's server, so
/// there is nothing to set up. (A per-device token counter, `UsageSection`, is kept but not
/// shown: the allowance is what counts.)
struct JotSettingsSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    AllowanceSection()
                }
                .listRowBackground(Theme.paper)
            }
            .jfGroupedBackground()
            .formStyle(.grouped)
            .navigationTitle(Text("Jot Settings"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 420)
        #endif
    }
}

/// What's left of today's allowance.
private struct AllowanceSection: View {
    private var account: CloudAccount { CloudAccount.shared }

    var body: some View {
        Section {
            if let allowance = account.allowance {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Left Today").foregroundStyle(Theme.ink)
                        Spacer()
                        Text(verbatim: "\(allowance.remaining.formatted()) / \(allowance.limit.formatted())")
                            .monospacedDigit()
                            .foregroundStyle(Theme.graphite)
                            .contentTransition(.numericText(value: Double(allowance.remaining)))
                    }
                    ProgressView(value: 1 - allowance.fractionUsed)
                        .tint(allowance.fractionUsed > 0.9 ? Theme.overdue : Theme.accent)
                    if let resets = allowance.resetsAt {
                        Text("Renews at \(resets.formatted(date: .omitted, time: .shortened)).")
                            .font(.jfLabel)
                            .foregroundStyle(Theme.graphite)
                    }
                }
                .padding(.vertical, Theme.Space.xs)
                .animation(Theme.Motion.gentle, value: allowance.remaining)
            } else {
                LabeledContent("Left Today") {
                    ProgressView()
                }
            }
        } header: {
            Text("Daily Allowance")
        }
        .task { await account.refreshAllowance() }
    }
}

/// How many tokens Jot used: today, this week and in the open conversation, as the server
/// reports them.
private struct UsageSection: View {
    let assistant: AssistantModel
    @State private var isConfirmingReset = false

    var body: some View {
        Section {
            row("Today", assistant.usageToday)
            row("Last 7 Days", assistant.usageThisWeek)
            row("This Conversation", assistant.conversationUsage)
            Button("Reset Counter", role: .destructive) { isConfirmingReset = true }
                .disabled(assistant.usageThisWeek.isEmpty && assistant.usageLedger.days.isEmpty)
                .confirmationDialog("Reset the token counter?", isPresented: $isConfirmingReset) {
                    Button("Reset Counter", role: .destructive) { assistant.resetUsage() }
                }
        } header: {
            Text("Usage")
        } footer: {
            Text("Tokens are what Jot reads (your notes and the conversation) and what it writes, thinking included. Counted on this device only.")
        }
    }

    private func row(_ title: LocalizedStringKey, _ usage: TokenUsage) -> some View {
        LabeledContent {
            VStack(alignment: .trailing, spacing: Theme.Space.xxs) {
                Text(usage.total.formatted())
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                if !usage.isEmpty {
                    Text("\(usage.input.formatted()) in · \(usage.output.formatted()) out")
                        .font(.jfLabel)
                        .monospacedDigit()
                        .foregroundStyle(Theme.graphite)
                }
            }
        } label: {
            Text(title)
                .foregroundStyle(Theme.ink)
        }
    }
}
