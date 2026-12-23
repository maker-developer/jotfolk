import Foundation

/// A project the person talks to Jot from. What's said there is about it and nothing else: Jot
/// hears only what was said there before, not the rest of the thread, and works only in it.
public struct JotRoom: Codable, Hashable, Sendable {
    /// The project's page.
    public var id: UUID
    public var title: String

    public init(id: UUID, title: String) {
        self.id = id
        self.title = title
    }

    // The thread's history is one. Each turn said in a room carries its mark, so that what goes to
    // the model is either the room's own or, out of it, the thread with the rooms told in short.

    private static let mark = "room"
    /// How many things asked in a room are still heard whole.
    public static let kept = 6

    /// Marks the turns from `start` on as said in the room.
    public static func marked(_ history: [JSONValue], from start: Int, as room: UUID) -> [JSONValue] {
        history.enumerated().map { index, turn in
            guard index >= start, case .object(var object) = turn else { return turn }
            object[mark] = .string(room.uuidString)
            return .object(object)
        }
    }

    static func room(of turn: JSONValue) -> UUID? { turn[mark]?.stringValue.flatMap(UUID.init(uuidString:)) }

    /// What the model is sent: `start` is where what's being answered now begins, always sent whole.
    public static func contents(_ history: [JSONValue], from start: Int, in room: UUID?) -> [JSONValue] {
        let start = min(max(start, 0), history.count)
        let now = history[start...].map(unmarked)
        guard let room else {
            let before = history[..<start].compactMap { Self.room(of: $0) == nil ? $0 : told($0) }
            return joined(before + now)
        }
        var before = history[..<start].filter { Self.room(of: $0) == room }.map(unmarked)
        if let cut = ConversationBrief.cut(before, keeping: kept) { before = Array(before[cut...]) }
        return joined(ConversationBrief.lighten(before) + now)
    }

    /// The history without what no room will hear again: old turns said in one keep only their
    /// words, or files written long ago would be carried for ever.
    public static func settled(_ history: [JSONValue]) -> [JSONValue] {
        var asked: [UUID: Int] = [:], result: [JSONValue] = []
        for turn in history.reversed() {
            guard let room = room(of: turn) else { result.append(turn); continue }
            let isOld = asked[room, default: 0] >= kept
            if isTyped(turn) { asked[room, default: 0] += 1 }
            if !isOld { result.append(turn) } else if case .object(var object)? = told(turn) {
                object[mark] = .string(room.uuidString)
                result.append(.object(object))
            }
        }
        return result.reversed()
    }

    /// Something the person typed, not a tool's result.
    private static func isTyped(_ turn: JSONValue) -> Bool {
        guard turn["role"]?.stringValue == "user", let parts = turn["parts"]?.arrayValue, !parts.isEmpty else { return false }
        return parts.allSatisfy { $0["functionResponse"] == nil }
    }

    /// Only its words: no calls, no results, no thoughts. Nil when it had none.
    private static func told(_ turn: JSONValue) -> JSONValue? {
        let words = (turn["parts"]?.arrayValue ?? []).compactMap { part -> JSONValue? in
            guard part["thought"]?.boolValue != true, part["functionCall"] == nil, part["functionResponse"] == nil,
                  let text = part["text"]?.stringValue, !text.isEmpty else { return nil }
            return ["text": .string(text)]
        }
        guard !words.isEmpty, let role = turn["role"] else { return nil }
        return ["role": role, "parts": .array(words)]
    }

    private static func unmarked(_ turn: JSONValue) -> JSONValue {
        guard case .object(var object) = turn else { return turn }
        object[mark] = nil
        return .object(object)
    }

    /// Two turns in a row by the same one are one: every service wants them to alternate. It
    /// begins with the person.
    private static func joined(_ turns: [JSONValue]) -> [JSONValue] {
        var result: [JSONValue] = []
        for turn in turns {
            if let last = result.last, last["role"] == turn["role"], case .object(var object) = last {
                object["parts"] = .array((last["parts"]?.arrayValue ?? []) + (turn["parts"]?.arrayValue ?? []))
                result[result.count - 1] = .object(object)
            } else {
                result.append(turn)
            }
        }
        while let first = result.first, first["role"]?.stringValue != "user" { result.removeFirst() }
        return result
    }
}
