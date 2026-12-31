import Foundation

/// What Jot and the agents think with, as the server names it (supabase/functions/_shared/
/// models.ts). The person picks one for all of them; the keys are the platform's.
public enum AgentModel: String, CaseIterable, Identifiable, Sendable {
    case ember, luna, haiku, sonnet, opus

    public var id: String { rawValue }

    /// Its maker's name for it, when the server doesn't say.
    public var name: String {
        switch self {
        case .ember: "Muse Ember 1.1"
        case .luna: "GPT-6 Luna"
        case .haiku: "Claude Haiku 5.5"
        case .sonnet: "Claude Sonnet 5.6"
        case .opus: "Claude Opus 5.6"
        }
    }
}

public struct AgentModels: Equatable, Sendable {
    public struct Offer: Equatable, Identifiable, Sendable {
        public var model: AgentModel
        /// As the server names it, so a new version needs no new app.
        public var name: String
        public var isAvailable: Bool
        public var id: AgentModel { model }

        public init(_ model: AgentModel, name: String? = nil, isAvailable: Bool = true) {
            self.model = model
            self.name = name ?? model.name
            self.isAvailable = isAvailable
        }
    }

    /// The ones this version knows, in the server's order.
    public var offered: [Offer]
    /// The one in use.
    public var picked: AgentModel?
    /// The server can draw pictures too.
    public var draws: Bool

    public init(offered: [Offer], picked: AgentModel?, draws: Bool = false) {
        self.offered = offered
        self.picked = picked
        self.draws = draws
    }

    public init?(data: Data) {
        guard let json = try? JSONValue(data: data), let models = json["models"]?.arrayValue else { return nil }
        offered = models.compactMap { row in
            row["id"]?.stringValue.flatMap(AgentModel.init(rawValue:)).map { Offer($0, name: row["name"]?.stringValue, isAvailable: row["available"]?.boolValue ?? false) }
        }
        picked = json["picked"]?.stringValue.flatMap(AgentModel.init(rawValue:))
        draws = json["pictures"]?.boolValue ?? false
    }

    public static func fetch(_ config: CloudConfig, accessToken: String) -> URLRequest {
        var request = URLRequest(url: config.jotEndpoint, timeoutInterval: 20)
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    /// Asks for a picture: `{"image": <base64>, "model"}` comes back.
    public static func draw(_ prompt: String, shape: String, _ config: CloudConfig, accessToken: String) -> URLRequest {
        var request = fetch(config, accessToken: accessToken)
        request.url = config.jotEndpoint.appendingPathComponent("images")
        request.httpMethod = "POST"
        // It takes its time to draw.
        request.timeoutInterval = 150
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? (["prompt": .string(prompt), "shape": .string(shape)] as JSONValue).data()
        return request
    }

    public static func pick(_ model: AgentModel, _ config: CloudConfig, accessToken: String, userID: String) -> URLRequest {
        var request = CloudProfile.setName("", config, accessToken: accessToken, userID: userID)
        request.httpBody = try? (["ai_model": .string(model.rawValue)] as JSONValue).data()
        return request
    }
}
