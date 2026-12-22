import Foundation

/// What Jot and the agents think with, as the server names it (supabase/functions/_shared/
/// models.ts). The person picks one for all of them; the keys are the platform's.
public enum AgentModel: String, CaseIterable, Identifiable, Sendable {
    case luna, haiku, sonnet, opus

    public var id: String { rawValue }

    /// Its maker's name for it.
    public var name: String {
        switch self {
        case .luna: "GPT-6 Luna"
        case .haiku: "Claude Haiku 5.5"
        case .sonnet: "Claude Sonnet 5.5"
        case .opus: "Claude Opus 5.5"
        }
    }
}

public struct AgentModels: Equatable, Sendable {
    /// The ones this version knows, in the server's order, and whether each can be used now.
    public var offered: [(model: AgentModel, isAvailable: Bool)]
    /// The one in use.
    public var picked: AgentModel?

    public init(offered: [(model: AgentModel, isAvailable: Bool)], picked: AgentModel?) {
        self.offered = offered
        self.picked = picked
    }

    public init?(data: Data) {
        guard let json = try? JSONValue(data: data), let models = json["models"]?.arrayValue else { return nil }
        offered = models.compactMap { row in
            row["id"]?.stringValue.flatMap(AgentModel.init(rawValue:)).map { ($0, row["available"]?.boolValue ?? false) }
        }
        picked = json["picked"]?.stringValue.flatMap(AgentModel.init(rawValue:))
    }

    public static func == (a: AgentModels, b: AgentModels) -> Bool {
        a.picked == b.picked && a.offered.map(\.model) == b.offered.map(\.model) && a.offered.map(\.isAvailable) == b.offered.map(\.isAvailable)
    }

    public static func fetch(_ config: CloudConfig, accessToken: String) -> URLRequest {
        var request = URLRequest(url: config.jotEndpoint, timeoutInterval: 20)
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    public static func pick(_ model: AgentModel, _ config: CloudConfig, accessToken: String, userID: String) -> URLRequest {
        var request = CloudProfile.setName("", config, accessToken: accessToken, userID: userID)
        request.httpBody = try? (["ai_model": .string(model.rawValue)] as JSONValue).data()
        return request
    }
}
