import Foundation

// The live channel with Jotfolk's server (Supabase Realtime, protocol 1.0.0: JSON text frames
// over a WebSocket). Each account has a private channel, "user:<id>", that only its signed-in
// devices can join. The server says on it when changes were stored ("changed"), so the other
// devices pull at once, and where the account's agents are working ("agent"); and each device
// shares which page it shows (presence).
//
// Messages are built and read here, free of networking, so they can be tested anywhere.

/// One message of the protocol.
public struct RealtimeMessage: Equatable, Sendable {
    public var topic: String
    public var event: String
    public var payload: JSONValue
    public var ref: String?
    public var joinRef: String?

    public init(topic: String, event: String, payload: JSONValue, ref: String? = nil, joinRef: String? = nil) {
        self.topic = topic
        self.event = event
        self.payload = payload
        self.ref = ref
        self.joinRef = joinRef
    }

    public init?(text: String) {
        guard let json = try? JSONValue(data: Data(text.utf8)),
              let topic = json["topic"]?.stringValue,
              let event = json["event"]?.stringValue
        else { return nil }
        self.init(topic: topic, event: event, payload: json["payload"] ?? .null,
                  ref: json["ref"]?.stringValue, joinRef: json["join_ref"]?.stringValue)
    }

    public var text: String {
        let json: JSONValue = [
            "topic": .string(topic),
            "event": .string(event),
            "payload": payload,
            "ref": ref.map(JSONValue.string) ?? .null,
            "join_ref": joinRef.map(JSONValue.string) ?? .null,
        ]
        return (try? json.data()).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}

/// The account's live channel.
public enum LiveChannel {
    /// The channel's name for the server's rules ("user:<id>").
    public static func name(userID: String) -> String { "user:\(userID.lowercased())" }

    /// The topic devices join.
    public static func topic(userID: String) -> String { "realtime:\(name(userID: userID))" }

    /// Where the WebSocket connects.
    public static func url(_ config: CloudConfig) -> URL {
        var components = URLComponents(url: config.url.appendingPathComponent("realtime/v1/websocket"), resolvingAgainstBaseURL: false)!
        components.scheme = config.url.scheme == "http" ? "ws" : "wss"
        components.queryItems = [
            URLQueryItem(name: "apikey", value: config.publishableKey),
            URLQueryItem(name: "vsn", value: "1.0.0"),
        ]
        return components.url!
    }

    /// Joins the private channel, with the device's id as its presence key.
    public static func join(userID: String, accessToken: String, device: String, ref: String) -> RealtimeMessage {
        RealtimeMessage(topic: topic(userID: userID), event: "phx_join", payload: [
            "config": [
                "broadcast": ["ack": false, "self": false],
                "presence": ["enabled": true, "key": .string(device)],
                "postgres_changes": [],
                "private": true,
            ],
            "access_token": .string(accessToken),
        ], ref: ref, joinRef: ref)
    }

    /// Keeps the connection open: at least every 25 seconds.
    public static func heartbeat(ref: String) -> RealtimeMessage {
        RealtimeMessage(topic: "phoenix", event: "heartbeat", payload: [:], ref: ref)
    }

    /// A renewed token, so the channel stays open past the old one's expiry.
    public static func accessToken(userID: String, token: String, ref: String, joinRef: String) -> RealtimeMessage {
        RealtimeMessage(topic: topic(userID: userID), event: "access_token", payload: ["access_token": .string(token)],
                        ref: ref, joinRef: joinRef)
    }

    /// What this device shares: what it is ("iPhone", "iPad", "Mac") and the page it shows.
    public static func track(userID: String, kind: String, page: UUID?, ref: String, joinRef: String) -> RealtimeMessage {
        RealtimeMessage(topic: topic(userID: userID), event: "presence", payload: [
            "type": "presence",
            "event": "track",
            "payload": [
                "kind": .string(kind),
                "page": page.map { .string($0.uuidString.lowercased()) } ?? .null,
            ],
        ], ref: ref, joinRef: joinRef)
    }

    /// What a message from the server means to this device.
    public enum Signal: Equatable, Sendable {
        /// The join was accepted.
        case joined
        /// The join was refused; `expired` when the token was too old.
        case refused(reason: String, expired: Bool)
        /// Another device's changes were stored.
        case changed(device: String)
        /// The account's shared pages changed (added to one, removed, another role...).
        case sharesChanged
        /// A page's comments changed.
        case comments(page: UUID?)
        /// The account has new activity (named in a comment, answered...).
        case activity
        /// One of the account's agents is doing something, somewhere in the app.
        case agent(AgentSignal)
        /// The list of devices here.
        case presenceState(JSONValue)
        /// Devices that came or went.
        case presenceDiff(JSONValue)
        /// The server closed the channel: join again (after a pause).
        case closed
        /// Nothing to do.
        case other
    }

    /// Reads a message, given the ref of the join this device sent.
    public static func signal(of message: RealtimeMessage, joinRef: String?) -> Signal {
        switch message.event {
        case "phx_reply":
            guard message.ref != nil, message.ref == joinRef else { return .other }
            if message.payload["status"]?.stringValue == "ok" { return .joined }
            let reason = message.payload["response"]?["reason"]?.stringValue ?? "Refused."
            return .refused(reason: reason, expired: reason.localizedCaseInsensitiveContains("expired"))
        case "broadcast":
            switch message.payload["event"]?.stringValue {
            case "changed": return .changed(device: message.payload["payload"]?["device"]?.stringValue ?? "")
            case "shares": return .sharesChanged
            case "comments": return .comments(page: message.payload["payload"]?["page"]?.stringValue.flatMap(UUID.init(uuidString:)))
            case "activity": return .activity
            case "agent": return AgentSignal(json: message.payload["payload"]).map(Signal.agent) ?? .other
            default: return .other
            }
        case "presence_state":
            return .presenceState(message.payload)
        case "presence_diff":
            return .presenceDiff(message.payload)
        case "phx_close", "phx_error":
            return .closed
        case "system":
            return message.payload["status"]?.stringValue == "error" ? .closed : .other
        default:
            return .other
        }
    }
}

/// Who is on the channel, from the server's presence messages. Each device (key) can have
/// several entries (metas); the latest one says what it does now.
public struct PresenceRoster: Equatable, Sendable {
    /// Device key → its entries, each with the server's `phx_ref`.
    private var entries: [String: [JSONValue]] = [:]

    public init() {}

    /// The full list, as `presence_state` sends it.
    public mutating func replace(with state: JSONValue) {
        entries = [:]
        for (key, value) in state.objectValue ?? [:] {
            entries[key] = value["metas"]?.arrayValue ?? []
        }
    }

    /// Changes, as `presence_diff` sends them.
    public mutating func apply(diff: JSONValue) {
        for (key, value) in diff["leaves"]?.objectValue ?? [:] {
            let gone = Set((value["metas"]?.arrayValue ?? []).compactMap { $0["phx_ref"]?.stringValue })
            entries[key]?.removeAll { gone.contains($0["phx_ref"]?.stringValue ?? "") }
            if entries[key]?.isEmpty == true { entries[key] = nil }
        }
        for (key, value) in diff["joins"]?.objectValue ?? [:] {
            entries[key, default: []].append(contentsOf: value["metas"]?.arrayValue ?? [])
        }
    }

    /// What each device shares now, without `except` (this device), sorted by key.
    public func devices(except: String? = nil) -> [(key: String, meta: JSONValue)] {
        entries.compactMap { key, metas in
            guard key != except, let latest = metas.last else { return nil }
            return (key, latest)
        }
        .sorted { $0.key < $1.key }
    }
}

/// The live channel of a shared page ("share:<id>"): its changes as they're stored, and who
/// has it open. Joined on the same connection as the account's own channel.
public enum ShareChannel {
    public static func name(share: UUID) -> String { "share:\(share.uuidString.lowercased())" }

    public static func topic(share: UUID) -> String { "realtime:\(name(share: share))" }

    /// The share a topic is for, or `nil` for any other topic.
    public static func share(ofTopic topic: String) -> UUID? {
        let prefix = "realtime:share:"
        guard topic.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(topic.dropFirst(prefix.count)))
    }

    /// Joins, with the device's id as its presence key.
    public static func join(share: UUID, accessToken: String, device: String, ref: String) -> RealtimeMessage {
        var message = LiveChannel.join(userID: "", accessToken: accessToken, device: device, ref: ref)
        message.topic = topic(share: share)
        return message
    }

    public static func leave(share: UUID, ref: String, joinRef: String) -> RealtimeMessage {
        RealtimeMessage(topic: topic(share: share), event: "phx_leave", payload: [:], ref: ref, joinRef: joinRef)
    }

    public static func accessToken(share: UUID, token: String, ref: String, joinRef: String) -> RealtimeMessage {
        RealtimeMessage(topic: topic(share: share), event: "access_token", payload: ["access_token": .string(token)],
                        ref: ref, joinRef: joinRef)
    }

    /// Who this is (account and name) and the page they show (`nil`: none of this share's).
    public static func track(share: UUID, userID: String, name: String, page: UUID?, ref: String, joinRef: String) -> RealtimeMessage {
        RealtimeMessage(topic: topic(share: share), event: "presence", payload: [
            "type": "presence",
            "event": "track",
            "payload": [
                "user": .string(userID.lowercased()),
                "name": .string(name),
                "page": page.map { .string($0.uuidString.lowercased()) } ?? .null,
            ],
        ], ref: ref, joinRef: joinRef)
    }
}

/// Someone with a shared page open.
public struct SharePresence: Equatable, Sendable, Identifiable {
    public var userID: String
    public var name: String
    public var page: UUID?

    public var id: String { userID }

    public init(userID: String, name: String, page: UUID?) {
        self.userID = userID
        self.name = name
        self.page = page
    }

    /// The people on a share's channel with `page` open, once each (whatever devices they
    /// use), leaving out `except` (this account), sorted by name.
    public static func people(in roster: PresenceRoster, on page: UUID, except: String) -> [SharePresence] {
        var byUser: [String: SharePresence] = [:]
        for (_, meta) in roster.devices() {
            guard let user = meta["user"]?.stringValue?.lowercased(), user != except.lowercased(),
                  meta["page"]?.stringValue.flatMap(UUID.init(uuidString:)) == page
            else { continue }
            byUser[user] = SharePresence(userID: user, name: meta["name"]?.stringValue ?? "", page: page)
        }
        return byUser.values.sorted { ($0.name.lowercased(), $0.userID) < ($1.name.lowercased(), $1.userID) }
    }
}
