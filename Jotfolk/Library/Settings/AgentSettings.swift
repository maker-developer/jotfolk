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
            models = AgentModels(offered: AgentModel.allCases.map { ($0, true) }, picked: models?.picked ?? .opus)
            return
        }
        guard CloudAccount.shared.isSignedIn,
              let data = try? await SharingClient.send({ AgentModels.fetch($0, accessToken: $1) }), let read = AgentModels(data: data) else {
            isUnavailable = models == nil
            return
        }
        isUnavailable = false
        models = read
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

/// Account › Settings › Agents: what Jot and the agents think with, who there is, and what they've
/// used.
struct AgentSettings: View {
    @State private var store = AgentModelStore.shared
    @State private var agents = AgentsStore.shared
    @State private var showsUsage = false

    var body: some View {
        SettingsPage("Agents", summary: "What Jot and your agents think with, the same for all of them.", ink: .peach, glyph: .users) {
            SettingsGroup("Model", footer: Text("It changes from their next message on. Your pages reach the maker of the model you pick only when Jot or an agent works with them.")) {
                if let models = store.models {
                    ForEach(models.offered, id: \.model) { offer in
                        row(offer.model, isAvailable: offer.isAvailable, isPicked: models.picked == offer.model)
                    }
                } else if store.isUnavailable {
                    SettingsRow(Text("Couldn't read the models"), subtitle: Text("Check your connection and open this again.")) { EmptyView() }
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 64)
                }
            }
            .jfFeedback(.jfSelect, trigger: store.models?.picked)

            SettingsGroup("Who They Are") {
                member(.jot, "Jot", Text("With you all over the app"))
                ForEach(agents.agents) { agent in
                    member(agent.look, agent.name, Text(verbatim: AgentText.schedule(agent.schedule)))
                }
            }

            SettingsGroup {
                Button { showsUsage = true } label: {
                    SettingsRow(Text("Usage"), subtitle: Text("What's left today, and what's been read and written.")) {
                        GlyphIcon(.chevronRight, size: 15).foregroundStyle(Theme.graphite)
                    }
                }
                .buttonStyle(.pressableRow)
            }
        }
        .task {
            await store.load()
            if !agents.isLoaded { await agents.refresh() }
        }
        .sheet(isPresented: $showsUsage) { JotDetailsSheet(showsConversation: false) }
        .alert("Agents", isPresented: Binding(get: { store.failure != nil }, set: { if !$0 { store.failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(verbatim: store.failure ?? "") }
    }

    private func row(_ model: AgentModel, isAvailable: Bool, isPicked: Bool) -> some View {
        Button { Task { await store.pick(model) } } label: {
            SettingsRow(Text(verbatim: model.name), subtitle: isAvailable ? Text(model.about) : Text("Not on the server yet")) {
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
        .disabled(!isAvailable)
        .opacity(isAvailable ? 1 : 0.45)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    private func member(_ look: CursorLook, _ name: String, _ line: Text) -> some View {
        HStack(spacing: Theme.Space.m) {
            AgentFace(look, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: name).font(.jfBody).foregroundStyle(Theme.ink).lineLimit(1)
                line.font(.footnote).foregroundStyle(Theme.graphite).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 58)
        .accessibilityElement(children: .combine)
    }
}

extension AgentModel {
    /// What it's good for, in a line.
    var about: LocalizedStringKey {
        switch self {
        case .luna: "Light and quick, for everyday things."
        case .haiku: "The quickest Claude, for short tasks."
        case .sonnet: "Thinks well and doesn't take long."
        case .opus: "The most capable, for long and hard work. It takes more time."
        }
    }
}
