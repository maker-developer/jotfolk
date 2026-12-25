#if DEBUG
import Foundation
import JotfolkCore

/// The agents' server without a server, to see an agent at work with all its hands in the app: it asks
/// of it the same things, one by one, that `JotScript` has Jot do. `-agentPlay -openJot agents -jotScript
/// trash`, and with `-callDemo -callSays "Sí"` on a call.
@MainActor
final class PretendAgents {
    static let shared = PretendAgents()
    nonisolated static let isOn = ProcessInfo.processInfo.arguments.contains("-agentPlay")

    private var agents: [[String: JSONValue]] = [["Doctor", "cursor/leaf/green"], ["Casa", "cursor/gem/violet"], ["Notas", "cursor/pencil/pink"]].map {
        ["id": .string(UUID().uuidString.lowercased()), "name": .string($0[0]), "icon": .string($0[1]), "instructions": "Cuida de lo mío y dime qué hacer.", "web": true, "can_write": true]
    }
    private var runs: [[String: JSONValue]] = []
    private var steps: [(run: String, row: JSONValue)] = []
    private var calls: [JSONValue] = []
    private var waiting: [String: [JSONValue]] = [:]

    func answer(_ request: URLRequest) async throws -> Data {
        try? await Task.sleep(for: .milliseconds(60))
        let url = request.url!, name = url.lastPathComponent
        let query = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        func only(_ key: String) -> String? { query[key].map { $0.replacingOccurrences(of: "eq.", with: "").lowercased() } }
        let body = request.httpBody.flatMap { try? JSONValue(data: $0) } ?? [:]
        let run = body["p_run"]?.stringValue?.lowercased() ?? "", at = runs.firstIndex { $0["id"]?.stringValue == run }
        switch name {
        case "agents": return try JSONValue.array(agents.map { .object($0) }).data()
        case "agent_runs":
            return try JSONValue.array(runs.reversed().filter { row in (only("id") ?? row["id"]!.stringValue) == row["id"]!.stringValue && (only("agent_id") ?? row["agent_id"]!.stringValue) == row["agent_id"]!.stringValue }.map { .object($0) }).data()
        case "agent_steps":
            let after = Int(query["id"]?.replacingOccurrences(of: "gt.", with: "") ?? "") ?? 0
            return try JSONValue.array(steps.filter { $0.run == only("run_id") && $0.row["id"]!.intValue! > after }.map(\.row)).data()
        case "agent_calls":
            if request.httpMethod == "POST", case .object(var row) = body {
                row["created_at"] = .string(SyncDates.string(.now))
                calls.insert(.object(row), at: 0)
                print("PLAY call kept, \(row["lines"]?.arrayValue?.count ?? 0) lines")
                return Data("[]".utf8)
            }
            return try JSONValue.array(calls.filter { $0["agent_id"]?.stringValue == only("agent_id") }).data()
        case "agent_run":
            let id = UUID().uuidString.lowercased(), agent = body["p_agent"]?.stringValue?.lowercased() ?? ""
            runs.append(["id": .string(id), "agent_id": .string(agent), "trigger": body["p_trigger"] ?? "manual", "request": body["p_request"] ?? "", "status": "running", "created_at": .string(SyncDates.string(.now))])
            print("PLAY run \(body["p_request"]?.stringValue?.replacingOccurrences(of: "\n", with: " ").suffix(700) ?? "")")
            // Put to work by Jot, it does a thing of its own, the first one asked for taking longer.
            if body["p_trigger"] == "chat" { let first = runs.count == 1; Task { await help(id, first) } } else { Task { try? await Task.sleep(for: .seconds(1)); await go(id) } }
            return try (["id": .string(id)] as JSONValue).data()
        case "agent_answer":
            guard let at, runs[at]["status"] == "waiting" else { throw SyncFailure.server(400, "This run isn't waiting for an answer.") }
            let text = body["p_text"]?.stringValue ?? ""
            print("PLAY answer \(text.count): \(text.prefix(400))")
            JotScript.told += text
            step(run, ["kind": "answer", "detail": .string(text)])
            runs[at]["status"] = "running"
            Task { try? await Task.sleep(for: .milliseconds(600)); await go(run) }
            return Data("null".utf8)
        case "agent_stop":
            if let at { runs[at]["status"] = "stopped"; print("PLAY stopped") }
            return Data("null".utf8)
        case "agent_set_voice", "agent_save":
            if let at = agents.firstIndex(where: { $0["id"]?.stringValue == body["p_id"]?.stringValue?.lowercased() }) {
                for key in ["name", "icon", "voice"] { if let new = body["p_" + key] { agents[at][key] = new } }
                return try JSONValue.object(agents[at]).data()
            }
            throw SyncFailure.server(404, "There's no such agent.")
        default: return Data("[]".utf8)
        }
    }

    private func step(_ run: String, _ row: [String: JSONValue]) {
        steps.append((run, .object(row.merging(["id": .number(Double(steps.count + 1)), "created_at": .string(SyncDates.string(.now))]) { a, _ in a })))
    }

    private func help(_ run: String, _ isSlow: Bool) async {
        try? await Task.sleep(for: .seconds(1.5))
        step(run, ["kind": "tool", "tool": "search_pages", "subject": .string(isSlow ? "mudanza" : "compra"), "detail": "2"])
        try? await Task.sleep(for: .seconds(isSlow ? 11 : 4))
        guard let at = runs.firstIndex(where: { $0["id"]?.stringValue == run }), runs[at]["status"] == "running" else { return }
        let text = isSlow ? "Para la mudanza falta reservar la **furgoneta** y pedir cajas. Lo demás ya está en tus notas." : "Leche, pan, huevos y tomates."
        runs[at]["status"] = "done"
        runs[at]["summary"] = .string(text)
        runs[at]["finished_at"] = .string(SyncDates.string(.now))
        print("PLAY helped \(text)")
    }

    /// Its next turn: what it asks of the app, or its last words.
    private func go(_ run: String) {
        guard let at = runs.firstIndex(where: { $0["id"]?.stringValue == run }), runs[at]["status"] == "running" else { return }
        if waiting[run]?.isEmpty != false {
            var parts = JotScript.next()
            #if os(iOS)
            parts = JotScript.named(parts, hand: UUID(uuidString: runs[at]["agent_id"]?.stringValue ?? "").map { JotBrowser.shared.hand(forAgent: $0) })
            #endif
            waiting[run] = parts
        }
        while let part = waiting[run]?.first {
            waiting[run]?.removeFirst()
            guard let call = part["functionCall"], let name = call["name"]?.stringValue else {
                if waiting[run]?.isEmpty == true, let text = part["text"]?.stringValue {
                    step(run, ["kind": "done", "detail": .string(text)])
                    runs[at]["status"] = "done"
                    runs[at]["summary"] = .string(text)
                    runs[at]["finished_at"] = .string(SyncDates.string(.now))
                    print("PLAY done \(text)")
                }
                continue
            }
            let detail = (try? (call["args"] ?? [:]).data()).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
            step(run, ["kind": "question", "tool": .string("app." + name), "detail": .string(detail)])
            runs[at]["status"] = "waiting"
            print("PLAY asks \(name) \(detail.prefix(160))")
            return
        }
    }
}
#endif
