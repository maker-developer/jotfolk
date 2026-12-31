import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Agents: helpers the person makes (in the chat or by hand) that work on their own on the
// server, on a schedule or when asked, reading and writing their pages. The server keeps them
// and does the work; the app lists them, starts and stops runs, answers their questions and
// undoes what a run did. See the migration `agents.sql` and supabase/functions/agents.

/// When an agent works by itself.
public struct AgentSchedule: Equatable, Codable, Sendable {
    public enum Every: String, Codable, Sendable, CaseIterable { case hour, day, week }

    public var every: Every
    /// "HH:MM" in the person's time zone (not for every hour).
    public var at: String?
    /// For every week: the days, 1 for Monday to 7 for Sunday.
    public var days: [Int]?
    public var timeZone: String?

    public init(every: Every, at: String? = nil, days: [Int]? = nil, timeZone: String? = nil) {
        self.every = every
        self.at = at
        self.days = days
        self.timeZone = timeZone
    }

    init?(json: JSONValue?) {
        guard let json, let every = json["every"]?.stringValue.flatMap(Every.init(rawValue:)) else { return nil }
        self.init(
            every: every,
            at: json["at"]?.stringValue,
            days: json["days"]?.arrayValue?.compactMap(\.intValue),
            timeZone: json["tz"]?.stringValue
        )
    }

    var json: JSONValue {
        var object: [String: JSONValue] = ["every": .string(every.rawValue)]
        if every != .hour, let at { object["at"] = .string(at) }
        if every == .week, let days, !days.isEmpty { object["days"] = .array(days.sorted().map { .number(Double($0)) }) }
        if let timeZone { object["tz"] = .string(timeZone) }
        return .object(object)
    }

    /// "HH:MM" from words like "8", "8:30", "08:30", "20h".
    public static func time(_ text: String?) -> String? {
        guard let text else { return nil }
        let digits = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard let hour = digits.first, (0...23).contains(hour) else { return nil }
        let minute = digits.count > 1 ? digits[1] : 0
        guard (0...59).contains(minute) else { return nil }
        return String(format: "%02d:%02d", hour, minute)
    }
}

public struct Agent: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    /// The look of its cursor, as "cursor/drop/blue"; an icon's name on agents from before.
    public var icon: String?
    public var instructions: String
    public var schedule: AgentSchedule?
    public var nextRunAt: Date?
    public var canWrite: Bool
    public var writeRoot: UUID?
    public var web: Bool
    public var enabled: Bool
    public var timeZone: String
    public var memory: [String]
    public var lastRunAt: Date?
    public var createdAt: Date?
    /// How it sounds on a call, when the person has picked it.
    public var voice: CallVoice?
    /// The most tokens it may use in a day; `nil`, no limit.
    public var dailyTokens: Int?
    /// The server knows of limits.
    public var takesLimit = true

    public init(
        id: UUID = UUID(), name: String, icon: String? = nil, instructions: String, schedule: AgentSchedule? = nil,
        nextRunAt: Date? = nil, canWrite: Bool = true, writeRoot: UUID? = nil, web: Bool = true, enabled: Bool = true,
        timeZone: String = TimeZone.current.identifier, memory: [String] = [], lastRunAt: Date? = nil, createdAt: Date? = nil,
        voice: CallVoice? = nil
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.instructions = instructions
        self.schedule = schedule
        self.nextRunAt = nextRunAt
        self.canWrite = canWrite
        self.writeRoot = writeRoot
        self.web = web
        self.enabled = enabled
        self.timeZone = timeZone
        self.memory = memory
        self.lastRunAt = lastRunAt
        self.createdAt = createdAt
        self.voice = voice
    }

    public init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue.flatMap(UUID.init(uuidString:)),
              let name = row["name"]?.stringValue,
              let instructions = row["instructions"]?.stringValue
        else { return nil }
        self.init(
            id: id, name: name, icon: row["icon"]?.stringValue, instructions: instructions,
            schedule: AgentSchedule(json: row["schedule"]),
            nextRunAt: row["next_run_at"]?.stringValue.flatMap(SyncDates.date),
            canWrite: row["can_write"]?.boolValue ?? true,
            writeRoot: row["write_root"]?.stringValue.flatMap(UUID.init(uuidString:)),
            web: row["web"]?.boolValue ?? true,
            enabled: row["enabled"]?.boolValue ?? true,
            timeZone: row["time_zone"]?.stringValue ?? "UTC",
            memory: row["memory"]?.arrayValue?.compactMap(\.stringValue) ?? [],
            lastRunAt: row["last_run_at"]?.stringValue.flatMap(SyncDates.date),
            createdAt: row["created_at"]?.stringValue.flatMap(SyncDates.date),
            voice: row["voice"]?.stringValue.flatMap(CallVoice.init(rawValue:))
        )
        dailyTokens = row["daily_tokens"]?.intValue
        takesLimit = row["daily_tokens"] != nil
    }
}

public struct AgentRun: Identifiable, Equatable, Sendable {
    public enum Status: String, Sendable {
        case queued, running, waiting, done, failed, stopped

        /// Still working, or waiting to: the app keeps looking.
        public var isActive: Bool { self == .queued || self == .running }
        public var isOver: Bool { self == .done || self == .failed || self == .stopped }
    }

    public var id: UUID
    public var agent: UUID
    public var trigger: String
    public var request: String
    public var status: Status
    public var steps: Int
    public var inputTokens: Int
    public var outputTokens: Int
    public var summary: String?
    public var error: String?
    public var createdAt: Date?
    public var finishedAt: Date?
    /// A run on its schedule that found nothing new, or one by itself with nothing to do: it stays out of the chat and sends no notice.
    public var quiet = false
    /// The device the person wrote from with the app open, which carries out what's asked of the app.
    public var device: String?
    /// The files that went with what they said.
    public var files: [AgentFile] = []
    /// It was said on a call.
    public var isSpoken = false
    /// Nobody asked for it just then: something they'd told it to see to has happened.
    public var news: WatchNews?
    /// Set by the app while it carries out something for it: the server says it waits.
    public var isWithApp = false

    /// It brought something, or couldn't: the person is told, unless they saw it happen.
    public var isNews: Bool { (status == .done || status == .failed) && !quiet }

    public init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue.flatMap(UUID.init(uuidString:)),
              let agent = row["agent_id"]?.stringValue.flatMap(UUID.init(uuidString:)),
              let status = row["status"]?.stringValue.flatMap(Status.init(rawValue:))
        else { return nil }
        self.id = id
        self.agent = agent
        self.trigger = row["trigger"]?.stringValue ?? "manual"
        let sent = AgentApp.split(row["request"]?.stringValue ?? "")
        self.request = sent.words
        self.device = sent.device
        self.files = sent.files
        self.isSpoken = sent.isSpoken
        self.news = sent.news
        self.status = status
        self.steps = row["steps"]?.intValue ?? 0
        self.inputTokens = row["input_tokens"]?.intValue ?? 0
        self.outputTokens = row["output_tokens"]?.intValue ?? 0
        self.summary = row["summary"]?.stringValue
        self.error = row["error"]?.stringValue
        self.createdAt = row["created_at"]?.stringValue.flatMap(SyncDates.date)
        self.finishedAt = row["finished_at"]?.stringValue.flatMap(SyncDates.date)
        // One that went by itself and found nothing to do says so with a dash.
        self.quiet = row["quiet"]?.boolValue ?? false || (sent.news != nil && status == .done && self.summary.map(WatchNews.isNothing) ?? false)
    }
}

/// What goes between an agent on the server and the app the person has open: where they are, sent
/// with their words, and the calls the app carries out for it (supabase/functions/agents/app.ts).
public enum AgentApp {
    /// What was sent: the person's words, and what the app put with them.
    public struct Sent: Equatable, Sendable {
        public var words: String
        public var device: String?
        public var files: [AgentFile] = []
        public var isSpoken = false
        public var news: WatchNews?
    }

    /// What this app carries out: all that Jot does (LATER in app.ts), documents, what they all know, and CRAFTS.
    static let hands = 5
    /// What comes before what the agents know of the person, always the last thing in where they are.
    public static let known = "What you and all their agents know of them: "
    /// What's after it is the app's, not the person's: never shown.
    public static let mark = "\u{27E6}app\u{27E7}"
    /// What a request and the app's answer may measure on the server.
    static let requestLimit = 12_000, limit = 40_000

    /// The person's words with where they are, the files that go with them and those from before, and
    /// what's been said when it's on a call. Words too long to fit with it all lose their end.
    /// - Parameter news: why it goes, when nobody has asked for it just then.
    public static func request(_ words: String, device: String, place: String, news: WatchNews? = nil, files: [AgentFile] = [], before: [AgentFile] = [], call: String? = nil) -> String {
        var said: [String: JSONValue] = ["device": .string(device), "where": .string(String(place.prefix(2_000))), "map": true, "hands": .number(Double(hands))]
        if !files.isEmpty {
            said["files"] = .array(files.map { .string($0.line) })
            said["attached"] = .array(files.map(\.json))
            // Those it's given to look at.
            let photos = files.filter(\.isSeen).compactMap(\.file)
            if !photos.isEmpty { said["photos"] = .array(photos.map { .string($0) }) }
        }
        if !before.isEmpty { said["before"] = .array(before.map { .string($0.line) }) }
        if let call { said["call"] = .string(String(call.suffix(1500))) }
        if let news = news?.json { said["because"] = news }
        return joined(words, said)
    }

    /// The same when the app isn't there to carry anything out: only why.
    public static func request(_ words: String, news: WatchNews) -> String { news.json.map { joined(words, ["because": $0]) } ?? words }

    private static func joined(_ words: String, _ said: [String: JSONValue]) -> String {
        guard let data = try? JSONValue.object(said).data() else { return words }
        let tail = "\n" + mark + String(decoding: data, as: UTF8.self)
        return String(words.prefix(max(requestLimit - tail.unicodeScalars.count - 8, 0))) + tail
    }

    public static func split(_ request: String) -> Sent {
        guard let at = request.range(of: mark, options: .backwards) else { return Sent(words: request) }
        let said = try? JSONValue(data: Data(request[at.upperBound...].utf8))
        let news = WatchNews(json: said?["because"])
        // What it's told when nobody has asked for anything isn't the person's.
        return Sent(words: news == nil ? request[..<at.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines) : "", device: said?["device"]?.stringValue,
                    files: (said?["attached"]?.arrayValue ?? []).compactMap(AgentFile.init(json:)), isSpoken: said?["call"] != nil, news: news)
    }

    /// What came of a call, as the server takes it.
    public static func answer(_ response: JSONValue) -> String {
        let text = (try? response.data()).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        if text.unicodeScalars.count <= limit - 60 { return mark + text }
        // Cut inside a string of its own, so it stays something that can be read.
        var room = limit - 300
        while room > 200 {
            let cut: JSONValue = ["result": .string(String(text.prefix(room))), "note": "It was longer: this is the start. Ask for less at a time."]
            if let data = try? cut.data(), data.count < limit - 60 { return mark + String(decoding: data, as: UTF8.self) }
            room = room * 3 / 4
        }
        return mark + "{\"ok\":true}"
    }
}

/// A file sent to an agent, without what it says: that's on the device, and the agent reads it from
/// there with read_document.
public struct AgentFile: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: JotDocument.Kind
    public var pages: Int
    public var seconds: Double?
    /// The file itself in the account's files, by its SHA-256, and a photo's shape.
    public var file: String?
    public var aspect: Double?

    public init(_ document: JotDocument) {
        id = document.id
        name = String(document.name.prefix(120))
        kind = document.kind
        pages = document.pages.count
        seconds = document.seconds
        file = document.file
        aspect = document.aspect.map { ($0 * 100).rounded() / 100 }
    }

    /// A photo it sees with the message.
    public var isSeen: Bool { kind == .photo && file != nil }

    init?(json: JSONValue) {
        guard let id = json["id"]?.stringValue.flatMap(UUID.init(uuidString:)), let name = json["name"]?.stringValue,
              let kind = json["kind"]?.stringValue.flatMap(JotDocument.Kind.init(rawValue:)) else { return nil }
        self.id = id
        self.name = name
        self.kind = kind
        pages = json["pages"]?.intValue ?? 1
        seconds = json["seconds"]?.numberValue
        file = json["file"]?.stringValue
        aspect = json["aspect"]?.numberValue
    }

    var json: JSONValue {
        var row: [String: JSONValue] = ["id": .string(id.uuidString.lowercased()), "name": .string(name), "kind": .string(kind.rawValue), "pages": .number(Double(pages))]
        if let seconds { row["seconds"] = .number(seconds.rounded()) }
        if let file { row["file"] = .string(file) }
        if let aspect { row["aspect"] = .number(aspect) }
        return .object(row)
    }

    /// As the model is told of it.
    var line: String {
        if isSeen, let file { return "«\(name)» (a photo, which you see; its image for place_image: \(file))" }
        return JotDocument(id: id, name: name, kind: kind, pages: Array(repeating: "", count: max(pages, 1)), seconds: seconds).line
    }
}

/// A call with an agent, as its thread keeps it on every device.
public struct AgentCall: Identifiable, Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public var isPerson: Bool
        public var text: String
        public init(isPerson: Bool, text: String) {
            self.isPerson = isPerson
            self.text = text
        }
    }

    public var id: UUID
    public var agent: UUID
    public var seconds: Int
    public var lines: [Line]
    public var createdAt: Date?

    public init(id: UUID = UUID(), agent: UUID, seconds: Int, lines: [Line], createdAt: Date? = .now) {
        self.id = id
        self.agent = agent
        self.seconds = seconds
        self.lines = lines
        self.createdAt = createdAt
    }

    public init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue.flatMap(UUID.init(uuidString:)), let agent = row["agent_id"]?.stringValue.flatMap(UUID.init(uuidString:)) else { return nil }
        self.init(id: id, agent: agent, seconds: row["seconds"]?.intValue ?? 0,
                  lines: (row["lines"]?.arrayValue ?? []).compactMap { line in line["text"]?.stringValue.map { Line(isPerson: line["me"]?.boolValue ?? false, text: $0) } },
                  createdAt: row["created_at"]?.stringValue.flatMap(SyncDates.date))
    }

    var json: JSONValue {
        ["id": .string(id.uuidString.lowercased()), "agent_id": .string(agent.uuidString.lowercased()), "seconds": .number(Double(min(max(seconds, 0), 7200))),
         "lines": .array(lines.suffix(400).map { ["me": .bool($0.isPerson), "text": .string(String($0.text.prefix(2000)))] })]
    }
}

public struct AgentStep: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case thinking, tool, message, question, answer, error, done, undone
        /// It's on its way to a place, about to work there: for its cursor, not for the list of
        /// what it did.
        case going
        /// Places the app found on the map for it, to show in the thread.
        case found
        /// The last call to the app came to nothing: it failed, or the person said no.
        case refused
    }

    public var id: Int
    public var kind: Kind
    public var tool: String?
    public var subject: String?
    public var detail: String?
    public var failed: Bool
    /// Where in the app it worked; `nil` when nowhere, and on steps from before places.
    public var place: AgentPlace?
    /// What a call to the app carries; `nil` on everything else.
    public var args: JSONValue?
    /// The places the app found for it.
    public var found: PlaceGroup?
    /// What it found on the web, as the cards the app shows (`show_results`).
    public var shown: JSONValue?
    /// What it left for the person to take: files, pictures, messages ready to go, events.
    public var given: [Handout] = []
    public var createdAt: Date?

    /// It's for the app to carry out.
    public var isForApp: Bool { args != nil }

    public init?(row: JSONValue) {
        guard let id = row["id"]?.intValue, let kind = row["kind"]?.stringValue.flatMap(Kind.init(rawValue:)) else { return nil }
        // What the app answered by itself isn't something the person said.
        if kind == .answer, let detail = row["detail"]?.stringValue, detail.hasPrefix(AgentApp.mark) {
            // Only what it found, on the map or on the web, and what it leaves for them is something to see;
            // and what came to nothing isn't told as done.
            guard ["\"places\"", "\"cards\"", "\"given\"", "\"error\"", "\"declined\""].contains(where: detail.contains), let said = try? JSONValue(data: Data(detail.dropFirst(AgentApp.mark.count).utf8)) else { return nil }
            let group = PlaceGroup(response: said), cards = said["cards"], given = Handout.read(said), isRefused = said["error"] != nil || said["declined"]?.boolValue == true
            guard group != nil || cards?["cards"]?.arrayValue?.isEmpty == false || !given.isEmpty || isRefused else { return nil }
            self.id = id
            self.kind = isRefused ? .refused : .found
            self.failed = false
            self.found = group
            self.shown = cards
            self.given = given
            self.createdAt = row["created_at"]?.stringValue.flatMap(SyncDates.date)
            return
        }
        if kind == .question, let tool = row["tool"]?.stringValue, tool.hasPrefix("app.") {
            // Something for the app to do: one more thing it did, not a question.
            self.id = id
            self.kind = .tool
            self.tool = String(tool.dropFirst(4))
            self.subject = row["subject"]?.stringValue
            self.detail = nil
            self.failed = false
            self.place = nil
            self.args = row["detail"]?.stringValue.flatMap { try? JSONValue(data: Data($0.utf8)) } ?? [:]
            self.createdAt = row["created_at"]?.stringValue.flatMap(SyncDates.date)
            return
        }
        self.id = id
        self.kind = kind
        self.tool = row["tool"]?.stringValue
        self.subject = row["subject"]?.stringValue
        self.detail = row["detail"]?.stringValue
        self.failed = row["failed"]?.boolValue ?? false
        self.place = AgentPlace(json: row["place"])
        self.createdAt = row["created_at"]?.stringValue.flatMap(SyncDates.date)
    }
}

/// What the server says on the live channel as an agent works: a step it just made, or its run
/// starting, waiting or ending. Only where and what kind, never the words: those are in the steps.
public struct AgentSignal: Equatable, Sendable {
    public var agent: UUID
    public var run: UUID
    /// The step's id, kind and tool; `nil` when only the run's status changed.
    public var step: Int?
    public var kind: AgentStep.Kind?
    public var tool: String?
    public var place: AgentPlace?
    public var status: AgentRun.Status?

    public init(agent: UUID, run: UUID, step: Int? = nil, kind: AgentStep.Kind? = nil, tool: String? = nil, place: AgentPlace? = nil, status: AgentRun.Status? = nil) {
        self.agent = agent
        self.run = run
        self.step = step
        self.kind = kind
        self.tool = tool
        self.place = place
        self.status = status
    }

    /// A kind, a place or a status this app doesn't know is left out.
    public init?(json: JSONValue?) {
        guard let json,
              let agent = json["agent"]?.stringValue.flatMap(UUID.init(uuidString:)),
              let run = json["run"]?.stringValue.flatMap(UUID.init(uuidString:))
        else { return nil }
        self.init(
            agent: agent, run: run,
            step: json["step"]?.intValue,
            kind: json["kind"]?.stringValue.flatMap(AgentStep.Kind.init(rawValue:)),
            tool: json["tool"]?.stringValue,
            place: AgentPlace(json: json["place"]),
            status: json["status"]?.stringValue.flatMap(AgentRun.Status.init(rawValue:))
        )
    }
}

public enum AgentsAPI {
    /// `quiet` and a step's `place` came later: a server that doesn't give them yet refuses the
    /// whole request, so they can be left out.
    static func runColumns(_ withQuiet: Bool) -> String {
        "id,agent_id,trigger,request,status,steps,input_tokens,output_tokens,summary,error,created_at,finished_at" + (withQuiet ? ",quiet" : "")
    }

    public static func agents(_ config: CloudConfig, accessToken: String) -> URLRequest {
        select(config, accessToken: accessToken, "agents", "select=*&order=created_at.asc")
    }

    /// The latest runs, of one agent or of all.
    public static func runs(_ config: CloudConfig, accessToken: String, agent: UUID? = nil, limit: Int = 30, withQuiet: Bool = true) -> URLRequest {
        var query = "select=\(runColumns(withQuiet))&order=created_at.desc&limit=\(limit)"
        if let agent { query += "&agent_id=eq.\(agent.uuidString.lowercased())" }
        return select(config, accessToken: accessToken, "agent_runs", query)
    }

    /// Runs where a word was said by either, the newest first. The server minds accents and this doesn't, so what
    /// may carry one is left open: what comes has to be looked at again.
    public static func search(_ config: CloudConfig, accessToken: String, word: String, limit: Int = 100) -> URLRequest {
        let open = word.lowercased().map { "aeiou".contains($0) || !$0.isASCII ? "_" : String($0) }.joined()
        let pattern = "*\(open)*".addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "*_"))) ?? ""
        return select(config, accessToken: accessToken, "agent_runs",
                      "select=\(runColumns(false))&or=(request.ilike.\(pattern),summary.ilike.\(pattern))&order=created_at.desc&limit=\(limit)")
    }

    /// The last calls with any of them.
    public static func recentCalls(_ config: CloudConfig, accessToken: String, limit: Int = 60) -> URLRequest {
        select(config, accessToken: accessToken, "agent_calls", "select=id,agent_id,seconds,lines,created_at&order=created_at.desc&limit=\(limit)")
    }

    /// What its runs have read and written since a day, without anything they said.
    public static func spent(_ config: CloudConfig, accessToken: String, agent: UUID, since: Date) -> URLRequest {
        select(config, accessToken: accessToken, "agent_runs",
               "select=input_tokens,output_tokens,created_at&agent_id=eq.\(agent.uuidString.lowercased())&created_at=gte.\(SyncDates.string(since))&order=created_at.desc&limit=1000")
    }

    public static func spent(from data: Data) throws -> [(date: Date, tokens: Int)] {
        try rows(data).compactMap { row in
            row["created_at"]?.stringValue.flatMap(SyncDates.date).map { ($0, (row["input_tokens"]?.intValue ?? 0) + (row["output_tokens"]?.intValue ?? 0)) }
        }
    }

    public static func run(_ config: CloudConfig, accessToken: String, id: UUID, withQuiet: Bool = true) -> URLRequest {
        select(config, accessToken: accessToken, "agent_runs", "select=\(runColumns(withQuiet))&id=eq.\(id.uuidString.lowercased())")
    }

    /// A run's steps after `after` (the last one the app has), in order.
    public static func steps(_ config: CloudConfig, accessToken: String, run: UUID, after: Int = 0, withPlace: Bool = true) -> URLRequest {
        select(config, accessToken: accessToken, "agent_steps",
               "select=id,kind,tool,subject,detail,failed,\(withPlace ? "place," : "")created_at&run_id=eq.\(run.uuidString.lowercased())&id=gt.\(after)&order=id.asc&limit=500")
    }

    public static func save(_ config: CloudConfig, accessToken: String, _ agent: Agent, isNew: Bool) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "agent_save", [
            "p_id": isNew ? .null : SyncFields.uuid(agent.id),
            "p_name": .string(agent.name),
            "p_instructions": .string(agent.instructions),
            "p_icon": SyncFields.optional(agent.icon),
            "p_schedule": agent.schedule?.json ?? .null,
            "p_can_write": .bool(agent.canWrite),
            "p_write_root": SyncFields.uuid(agent.writeRoot),
            "p_web": .bool(agent.web),
            "p_enabled": .bool(agent.enabled),
            "p_time_zone": .string(agent.timeZone),
        ])
    }

    public static func setVoice(_ config: CloudConfig, accessToken: String, agent: UUID, voice: CallVoice) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "agent_set_voice", ["p_id": SyncFields.uuid(agent), "p_voice": .string(voice.rawValue)])
    }

    /// The most it may use in a day, in tokens; `nil` takes the limit off.
    public static func setLimit(_ config: CloudConfig, accessToken: String, agent: UUID, tokens: Int?) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "agent_set_limit", ["p_id": SyncFields.uuid(agent), "p_tokens": tokens.map { .number(Double($0)) } ?? .null])
    }

    /// Jot's own voice, which the account keeps.
    public static func jotVoice(_ config: CloudConfig, accessToken: String, userID: String) -> URLRequest {
        select(config, accessToken: accessToken, "profiles", "select=jot_voice&id=eq.\(userID.lowercased())")
    }

    public static func setJotVoice(_ config: CloudConfig, accessToken: String, userID: String, voice: CallVoice) -> URLRequest {
        var request = CloudProfile.setName("", config, accessToken: accessToken, userID: userID)
        request.httpBody = try? (["jot_voice": .string(voice.rawValue)] as JSONValue).data()
        return request
    }

    public static func jotVoice(from data: Data) throws -> CallVoice? { try rows(data).first?["jot_voice"]?.stringValue.flatMap(CallVoice.init(rawValue:)) }

    /// The last calls with an agent, the newest first.
    public static func calls(_ config: CloudConfig, accessToken: String, agent: UUID) -> URLRequest {
        select(config, accessToken: accessToken, "agent_calls", "select=id,agent_id,seconds,lines,created_at&agent_id=eq.\(agent.uuidString.lowercased())&order=created_at.desc&limit=20")
    }

    public static func calls(from data: Data) throws -> [AgentCall] { try rows(data).compactMap(AgentCall.init(row:)) }

    public static func keep(_ config: CloudConfig, accessToken: String, _ call: AgentCall) -> URLRequest {
        var request = select(config, accessToken: accessToken, "agent_calls", "columns=id,agent_id,seconds,lines")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try? call.json.data()
        return request
    }

    public static func delete(_ config: CloudConfig, accessToken: String, agent: UUID) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "agent_delete", ["p_id": SyncFields.uuid(agent)])
    }

    public static func start(_ config: CloudConfig, accessToken: String, agent: UUID, request: String, fromChat: Bool) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "agent_run", [
            "p_agent": SyncFields.uuid(agent), "p_request": .string(request), "p_trigger": .string(fromChat ? "chat" : "manual"),
        ])
    }

    public static func stop(_ config: CloudConfig, accessToken: String, run: UUID) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "agent_stop", ["p_run": SyncFields.uuid(run)])
    }

    public static func answer(_ config: CloudConfig, accessToken: String, run: UUID, text: String) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "agent_answer", ["p_run": SyncFields.uuid(run), "p_text": .string(text)])
    }

    public static func undo(_ config: CloudConfig, accessToken: String, run: UUID) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "agent_undo", ["p_run": SyncFields.uuid(run)])
    }

    public static func agents(from data: Data) throws -> [Agent] {
        try rows(data).compactMap(Agent.init(row:))
    }

    public static func agent(from data: Data) throws -> Agent {
        guard let agent = Agent(row: try JSONValue(data: data)) else { throw SyncFailure.server(200, "Unexpected answer.") }
        return agent
    }

    public static func runs(from data: Data) throws -> [AgentRun] {
        try rows(data).compactMap(AgentRun.init(row:))
    }

    /// The run `start` made.
    public static func startedRun(from data: Data) throws -> UUID {
        guard let id = try JSONValue(data: data)["id"]?.stringValue.flatMap(UUID.init(uuidString:)) else {
            throw SyncFailure.server(200, "Unexpected answer.")
        }
        return id
    }

    public static func steps(from data: Data) throws -> [AgentStep] {
        try rows(data).compactMap(AgentStep.init(row:))
    }

    private static func rows(_ data: Data) throws -> [JSONValue] {
        guard let rows = try JSONValue(data: data).arrayValue else { throw SyncFailure.server(200, "Unexpected answer.") }
        return rows
    }

    private static func select(_ config: CloudConfig, accessToken: String, _ table: String, _ query: String) -> URLRequest {
        var request = URLRequest(url: URL(string: config.url.appendingPathComponent("rest/v1/\(table)").absoluteString + "?" + query)!, timeoutInterval: 30)
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }
}
