import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Jot's settings: which AI service it uses. Jotfolk (the default) needs nothing; the others
/// take the person's own key and model, kept in the Keychain on this device only.
struct AssistantKeySheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    @State private var provider: AssistantProvider = .jotfolk
    @State private var keys: [AssistantProvider: String] = [:]
    @State private var models: [AssistantProvider: String] = [:]
    @State private var accountIDs: [AssistantProvider: String] = [:]
    @State private var removed: Set<AssistantProvider> = []
    @State private var didFail = false

    private var assistant: AssistantModel { appModel.assistant }

    private var isSaved: Bool {
        assistant.keyIsSaved(for: provider) && !removed.contains(provider)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Service", selection: $provider) {
                        ForEach(AssistantProvider.allCases) { provider in
                            Text(verbatim: provider.name).tag(provider)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(Theme.graphite)
                } footer: {
                    Text("Jotfolk is included and needs no key. Pick another service to use your own key with it. Switching starts a new conversation.")
                }

                if provider.needsKey {
                    keySections
                } else {
                    AllowanceSection()
                }

                UsageSection(assistant: assistant)

                if isSaved && provider.needsKey {
                    Section {
                        Button("Remove Key", role: .destructive) {
                            removed.insert(provider)
                            keys[provider] = ""
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(Text("Jot Settings"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                }
            }
            .animation(Theme.Motion.quick, value: provider)
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 460)
        #endif
        .onAppear {
            provider = assistant.provider
            for provider in AssistantProvider.allCases {
                let current = assistant.model(for: provider)
                models[provider] = current == provider.defaultModel ? "" : current
                if provider.needsAccountID { accountIDs[provider] = assistant.accountID(for: provider) }
            }
        }
    }

    /// The key, account ID and model of a service that uses the person's own key.
    @ViewBuilder private var keySections: some View {
                Section {
                    SecureField(isSaved ? LocalizedStringKey("Paste a new key to replace it") : LocalizedStringKey("Paste your API key"), text: keyBinding)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                    if isSaved {
                        Text("A key is saved.")
                            .foregroundStyle(Theme.graphite)
                    }
                    if didFail {
                        Text("The key couldn't be saved in the Keychain.")
                            .foregroundStyle(Theme.graphite)
                    }
                } header: {
                    Text("\(provider.name) Key")
                } footer: {
                    if provider == .cloudflare {
                        Text("In the Cloudflare dashboard, open Workers AI, choose Use REST API and create a Workers AI API token. The token stays in this device's Keychain. It never goes into the app's files, its code or the repository.")
                    } else {
                        Text("Make one at \(provider.keysPage). The key stays in this device's Keychain. It never goes into the app's files, its code or the repository.")
                    }
                }

                if provider.needsAccountID {
                    Section {
                        TextField("Paste your account ID", text: accountIDBinding)
                            .font(.jfBody.monospaced())
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            #endif
                    } header: {
                        Text("Account ID")
                    } footer: {
                        Text("It's on the same Use REST API page, under Get Account ID. The free plan includes 10,000 Neurons a day, renewed at midnight UTC.")
                    }
                }

                Section {
                    TextField(provider.defaultModel, text: modelBinding)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                    // A few models that handle Jot's tools well; any other id can be typed above.
                    if provider.suggestedModels.count > 1 {
                        ForEach(provider.suggestedModels, id: \.self) { id in
                            Button {
                                models[provider] = id == provider.defaultModel ? "" : id
                            } label: {
                                HStack {
                                    Text(verbatim: id)
                                        .font(.jfSecondary.monospaced())
                                        .foregroundStyle(Theme.ink)
                                    if id == provider.defaultModel {
                                        Text("Default")
                                            .font(.jfLabel)
                                            .foregroundStyle(Theme.graphite)
                                    }
                                    Spacer()
                                    if id == currentModel {
                                        GlyphIcon(.check, size: Theme.Icon.m)
                                            .foregroundStyle(Theme.accent)
                                    }
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                } header: {
                    Text("Model")
                } footer: {
                    Text("Leave it empty to use \(provider.defaultModel).")
                }
    }

    private var currentModel: String {
        let typed = (models[provider] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? provider.defaultModel : typed
    }

    private var keyBinding: Binding<String> {
        Binding { keys[provider] ?? "" } set: { keys[provider] = $0 }
    }

    private var accountIDBinding: Binding<String> {
        Binding { accountIDs[provider] ?? "" } set: { accountIDs[provider] = $0 }
    }

    private var modelBinding: Binding<String> {
        Binding { models[provider] ?? "" } set: { models[provider] = $0 }
    }

    private func save() {
        for provider in AssistantProvider.allCases {
            assistant.setModel(models[provider] ?? "", for: provider)
            if removed.contains(provider) {
                _ = assistant.saveKey("", for: provider)
            }
            if provider.needsAccountID, let id = accountIDs[provider],
               id.trimmingCharacters(in: .whitespacesAndNewlines) != assistant.accountID(for: provider),
               !assistant.saveAccountID(id, for: provider) {
                didFail = true
                return
            }
            let trimmed = (keys[provider] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !assistant.saveKey(trimmed, for: provider) {
                didFail = true
                return
            }
        }
        assistant.provider = provider
        dismiss()
    }
}

/// Jotfolk's own service: what's left of today's allowance, and how to get more.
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
            } else {
                LabeledContent("Daily Allowance") {
                    Text("Included").foregroundStyle(Theme.graphite)
                }
            }
        } header: {
            Text(verbatim: "Jotfolk")
        } footer: {
            if account.isSignedIn {
                Text("Included with your account. Tokens are what Jot reads and writes; the allowance renews every day.")
            } else {
                Text("As a guest, Jot has a smaller daily allowance. Sign in from Account to get more.")
            }
        }
        .task { await account.refreshAllowance() }
    }
}

/// How many tokens Jot used: today, this week and in the open conversation, as each service
/// reports them. To learn what Jot costs before setting the limits of each plan.
private struct UsageSection: View {
    let assistant: AssistantModel
    @State private var isConfirmingReset = false

    var body: some View {
        Section {
            row("Today", assistant.usageToday)
            row("Last 7 Days", assistant.usageThisWeek)
            row("This Conversation", assistant.conversationUsage)
            let services = assistant.usageLedger.services(on: .today())
            if services.count > 1 {
                ForEach(services.indices, id: \.self) { index in
                    let entry = services[index]
                    row(LocalizedStringKey(AssistantProvider(rawValue: entry.service)?.name ?? entry.service), entry.usage, isDetail: true)
                }
            }
            Button("Reset Counter", role: .destructive) { isConfirmingReset = true }
                .disabled(assistant.usageThisWeek.isEmpty && assistant.usageLedger.days.isEmpty)
                .confirmationDialog("Reset the token counter?", isPresented: $isConfirmingReset) {
                    Button("Reset Counter", role: .destructive) { assistant.resetUsage() }
                }
        } header: {
            Text("Usage")
        } footer: {
            Text("Tokens as each service reports them: what Jot reads (your notes and the conversation) and what it writes, thinking included. Counted on this device only.")
        }
    }

    private func row(_ title: LocalizedStringKey, _ usage: TokenUsage, isDetail: Bool = false) -> some View {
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
                .foregroundStyle(isDetail ? Theme.graphite : Theme.ink)
                .padding(.leading, isDetail ? Theme.Space.l : 0)
        }
    }
}
