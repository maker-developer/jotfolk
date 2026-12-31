import SwiftUI
import JotfolkCore
import JotfolkDesign

/// The model picked for Jot and every agent, as the account keeps it, so it's the same on every
/// device and for the agents that work with the app closed.
@MainActor
@Observable
final class AgentModelStore {
    static let shared = AgentModelStore()

    private(set) var models: AgentModels?
    private(set) var isUnavailable = false
    var failure: String?

    func load() async {
        if AgentsStore.isSample {
            models = AgentModels(offered: AgentModel.allCases.map { AgentModels.Offer($0) }, picked: models?.picked ?? .ember)
            return
        }
        let before = models?.picked
        guard CloudAccount.shared.isSignedIn,
              let data = try? await SharingClient.send({ AgentModels.fetch($0, accessToken: $1) }), let read = AgentModels(data: data) else {
            isUnavailable = models == nil
            return
        }
        isUnavailable = false
        AssistantWeb.draws = read.draws
        // One picked while the server answered stands.
        guard models?.picked == before else { return }
        models = read
    }

    func forget() {
        models = nil
        isUnavailable = false
        failure = nil
    }

    func pick(_ model: AgentModel) async {
        guard let before = models, before.picked != model else { return }
        withAnimation(Theme.Motion.quick) { models?.picked = model }
        if AgentsStore.isSample { return }
        guard let user = CloudAccount.shared.session?.userID else { return }
        do {
            _ = try await SharingClient.send { AgentModels.pick(model, $0, accessToken: $1, userID: user) }
        } catch {
            withAnimation(Theme.Motion.quick) { models = before }
            failure = AgentsStore.message(error)
        }
    }
}

/// Account › Settings › Agents: what Jot and the agents think with, the same for all of them, and
/// what they've read and written, and whether they may tell the person with the app closed.
struct AgentSettings: View {
    @Environment(AppModel.self) private var appModel
    @State private var store = AgentModelStore.shared
    @State private var agents = AgentsStore.shared
    @AppStorage(Preferences.Key.agentNotices) private var agentNotices = true
    @AppStorage(Preferences.Key.agentsSeeCalendar) private var seesCalendar = false

    var body: some View {
        SettingsPage("Agents") {
            faces

            SettingsGroup(footer: Text("Your pages and the photos you send reach the maker of the model only when Jot or an agent works with them.")) {
                if let models = store.models {
                    ForEach(models.offered) { offer in
                        row(offer, isPicked: models.picked == offer.model)
                    }
                    .transition(.opacity)
                } else if store.isUnavailable {
                    SettingsRow(Text("Couldn't read the models"), subtitle: Text("Check your connection and open this again.")) { EmptyView() }
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 64)
                }
            }
            .jfFeedback(.jfSelect, trigger: store.models?.picked)

            SettingsGroup {
                NavigationLink { KnownSettings() } label: {
                    SettingsRow(Text("About You"), subtitle: Text("What they know of you, to change or erase."), opens: true)
                }
                .buttonStyle(.pressableRow)
                SettingsToggle(Text("Notices from Your Agents"), subtitle: Text("When they finish or need you, with the app closed."), isOn: $agentNotices)
                SettingsToggle(Text("Your Calendar"), subtitle: Text("They look at the days you ask about on this device. What's on them goes to the AI."), isOn: $seesCalendar)
            }
            if agentNotices { NoticePermissionRow("Your agents can't reach you") }

            SettingsGroup("Used") {
                if let allowance = CloudAccount.shared.allowance, !allowance.isUnlimited {
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        SettingsRow(Text("Left Today"), detail: allowance.resetsAt.map { String(localized: "Renews at \($0.formatted(date: .omitted, time: .shortened))") })
                        InkAllowanceStroke(remaining: max(0, min(1, 1 - allowance.fractionUsed)), isLow: allowance.fractionUsed > 0.9)
                    }
                    .transition(.opacity)
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(Text((1 - allowance.fractionUsed).formatted(.percent.precision(.fractionLength(0)))))
                }
                used("Today", appModel.assistant.usageToday)
                used("Last 7 Days", appModel.assistant.usageThisWeek)
            }
        }
        .animation(Theme.Motion.standard, value: store.models == nil)
        .task {
            await store.load()
            if !agents.isLoaded { await agents.refresh() }
            await CloudAccount.shared.refreshAllowance()
        }
        .alert("Agents", isPresented: Binding(get: { store.failure != nil }, set: { if !$0 { store.failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(verbatim: store.failure ?? "") }
    }

    /// Everyone who thinks with it, side by side.
    private var faces: some View {
        HStack(spacing: Theme.Space.m) {
            HStack(spacing: -8) {
                if Crew.shared.hasJot { AgentCursor(Crew.shared.jotLook, size: 38) }
                ForEach(agents.agents.prefix(4)) { agent in
                    AgentCursor(agent.look, size: 38)
                }
            }
            Text(agents.agents.isEmpty ? "What \(Crew.shared.front.name) thinks with" : "They all think with the same")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
        }
        .accessibilityElement(children: .combine)
    }

    private func used(_ title: LocalizedStringKey, _ usage: TokenUsage) -> some View {
        SettingsRow(Text(title), detail: String(localized: "\(usage.total.formatted(.number.notation(.compactName))) tokens"))
    }

    private func row(_ offer: AgentModels.Offer, isPicked: Bool) -> some View {
        Button { Task { await store.pick(offer.model) } } label: {
            SettingsRow(Text(verbatim: offer.name), subtitle: offer.isAvailable ? Text(offer.model.about) : Text("Not on the server yet")) {
                ZStack {
                    Circle().strokeBorder(Theme.line, lineWidth: 1.5).opacity(isPicked ? 0 : 1)
                    if isPicked {
                        Circle().fill(Theme.accent)
                        GlyphIcon(.check, size: 13, weight: 2.4).foregroundStyle(Theme.onAccent)
                    }
                }
                .frame(width: 24, height: 24)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.pressableRow)
        .disabled(!offer.isAvailable)
        .opacity(offer.isAvailable ? 1 : 0.45)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

extension AgentModel {
    /// What it's good for, in a line.
    var about: LocalizedStringKey {
        switch self {
        case .ember: "The everyday one: talks, organizes and gets things done."
        case .luna: "Light and quick, for everyday things."
        case .haiku: "The quickest Claude, for short tasks."
        case .sonnet: "Thinks well and doesn't take long."
        case .opus: "The most capable, for long and hard work. It takes more time."
        }
    }
}
