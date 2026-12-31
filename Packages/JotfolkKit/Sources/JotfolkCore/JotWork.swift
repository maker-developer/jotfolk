import Foundation

// How Jot carries big jobs: a plan it shows and ticks off, a review whose suggestions the
// person accepts or discards one by one, and a short brief of a long conversation so the
// model keeps the thread without rereading everything.

/// The steps of a big job, as Jot sees them. Jot writes it with `update_plan` and calls it
/// again as it goes; the app shows it as a checklist above the answer.
public struct JotPlan: Codable, Hashable, Sendable {
    public enum Status: String, Codable, Sendable {
        case pending, doing, done, skipped
    }

    public struct Step: Codable, Hashable, Sendable, Identifiable {
        public var id: Int
        public var text: String
        public var status: Status
        /// The page this step writes, once known: the step is done when that page checks complete.
        public var page: UUID?

        public init(id: Int, text: String, status: Status = .pending, page: UUID? = nil) {
            self.id = id
            self.text = text
            self.status = status
            self.page = page
        }
    }

    public var steps: [Step]
    /// The job's project: the page its work lives in. While it is set, every write must land
    /// inside it, and new pages go into it by default.
    public var project: UUID?

    // The job's own state, kept with the plan, so it lasts across answers and goes with the
    // saved conversation (and its sync) instead of starting over each time the person writes.
    // Optional, so plans saved before them still open.

    /// Tool calls made for this job, across all its answers.
    public var spentSteps: Int?
    /// New tokens of this job, across all its answers: what the model wrote and what the tools
    /// brought back, not the instructions and conversation sent again on every call.
    public var spentTokens: Int?
    /// Every token the job read and wrote, context included: only for the safety net on cost.
    public var spentTotal: Int?
    /// How many times the person gave the job more room after its budget ran out.
    public var extensions: Int?
    /// Pages of this job that the app checked complete: written, so not to be written again.
    public var verified: [UUID]?

    public init(steps: [Step], project: UUID? = nil) {
        self.steps = steps
        self.project = project
    }

    // MARK: - The job's budget

    /// The whole job's budget: every answer of it counts against the same one. It grows with
    /// the plan, so a job of many pieces has the room it needs, up to a cap.
    /// Wide enough to end what was asked without stopping to ask for more; these stop only a job
    /// that goes in circles.
    public static let jobSteps = 60
    public static let jobTokens = 400_000
    public static let maxJobSteps = 120
    public static let maxJobTokens = 800_000
    /// The safety net on cost: every token read and written, the context sent each call included.
    public static let jobTotalTokens = 8_000_000
    /// The room the person's next message gives once, after the budget ran out.
    public static let extensionSteps = 40
    public static let extensionTokens = 300_000
    public static let extensionTotalTokens = 3_000_000
    public static let maxExtensions = 1

    /// The steps a plan of so many pieces may use: about three calls a piece (write it, check
    /// it, fix it) and a few to look around first.
    public static func jobSteps(for pieces: Int) -> Int {
        min(maxJobSteps, max(jobSteps, 20 + 6 * pieces))
    }

    public static func jobTokens(for pieces: Int) -> Int {
        min(maxJobTokens, max(jobTokens, 100_000 + 50_000 * pieces))
    }

    public var stepAllowance: Int { Self.jobSteps(for: steps.count) + (extensions ?? 0) * Self.extensionSteps }
    public var tokenAllowance: Int { Self.jobTokens(for: steps.count) + (extensions ?? 0) * Self.extensionTokens }
    public var totalAllowance: Int { Self.jobTotalTokens + (extensions ?? 0) * Self.extensionTotalTokens }
    public var isSpent: Bool {
        (spentSteps ?? 0) >= stepAllowance || (spentTokens ?? 0) >= tokenAllowance || (spentTotal ?? 0) >= totalAllowance
    }

    public mutating func spend(steps: Int = 0, tokens: Int = 0, total: Int = 0) {
        spentSteps = (spentSteps ?? 0) + max(0, steps)
        spentTokens = (spentTokens ?? 0) + max(0, tokens)
        spentTotal = (spentTotal ?? 0) + max(0, total)
    }

    /// More room, when the budget ran out and the person wrote again. False when the job
    /// already had its extension: then it ends.
    public mutating func grantExtension() -> Bool {
        guard isSpent, (extensions ?? 0) < Self.maxExtensions else { return false }
        extensions = (extensions ?? 0) + 1
        return true
    }

    /// The job's spend as words for a refusal or the last word.
    public var spendLine: String {
        "\(spentSteps ?? 0) of \(stepAllowance) steps, \(spentTokens ?? 0) of \(tokenAllowance) new tokens"
    }

    // MARK: - Verified pieces

    public func isVerified(_ page: UUID) -> Bool { verified?.contains(page) ?? false }

    /// Records a page the app checked complete, and marks done the step that writes it: the
    /// step linked to that page, else the first open step that names its title. Returns the
    /// step it marked, if any.
    @discardableResult
    public mutating func markVerified(page: UUID, title: String) -> Step? {
        if !isVerified(page) { verified = (verified ?? []) + [page] }
        let name = Self.fold(title)
        let open: (Step) -> Bool = { $0.status == .pending || $0.status == .doing }
        let index = steps.firstIndex { open($0) && $0.page == page }
            ?? (name.count >= 3 ? steps.firstIndex { open($0) && $0.page == nil && Self.fold($0.text).contains(name) } : nil)
        guard let index else { return nil }
        steps[index].status = .done
        steps[index].page = page
        return steps[index]
    }

    /// A new list from update_plan, carrying the job over: its spend, its verified pages, the
    /// pages its steps were linked to, and its project. Steps whose page is verified stay done,
    /// so the model can't send itself back to a piece that is finished.
    public mutating func carryOver(from old: JotPlan) {
        project = project ?? old.project
        spentSteps = old.spentSteps
        spentTokens = old.spentTokens
        spentTotal = old.spentTotal
        extensions = old.extensions
        verified = old.verified
        for index in steps.indices {
            if steps[index].page == nil,
               let match = old.steps.first(where: { $0.page != nil && Self.fold($0.text) == Self.fold(steps[index].text) }) {
                steps[index].page = match.page
            }
            if let page = steps[index].page, isVerified(page) { steps[index].status = .done }
        }
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
    }

    public static let tool = "update_plan"
    public static let maxSteps = 12

    /// The plan from a call: steps as objects (`text`, `status`) or plain strings. Nil when it
    /// has no usable step.
    public init?(args: JSONValue) {
        var steps: [Step] = []
        for value in args["steps"]?.arrayValue ?? [] {
            let text = (value.stringValue ?? value["text"]?.stringValue ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let status = value["status"]?.stringValue.flatMap { Status(rawValue: $0.lowercased()) } ?? .pending
            let page = value["page"]?.stringValue.flatMap { UUID(uuidString: $0.trimmingCharacters(in: .whitespaces)) }
            steps.append(Step(id: steps.count, text: String(text.prefix(140)), status: status, page: page))
            if steps.count == Self.maxSteps { break }
        }
        guard !steps.isEmpty else { return nil }
        self.steps = steps
        project = args["project"]?.stringValue.flatMap { UUID(uuidString: $0.trimmingCharacters(in: .whitespaces)) }
    }

    /// The steps still to do, as one line for a refusal.
    public var pendingList: String {
        steps.filter { $0.status == .pending || $0.status == .doing }.map(\.text).joined(separator: "; ")
    }

    /// The step being done, else the first one still to do.
    public var current: Step? {
        steps.first { $0.status == .doing } ?? steps.first { $0.status == .pending }
    }

    public var isFinished: Bool { current == nil }
    public var doneCount: Int { steps.filter { $0.status == .done || $0.status == .skipped }.count }

    /// What goes back to the model: where it is, to keep it on track.
    public var response: JSONValue {
        guard let current else {
            return ["ok": true, "note": "Every step is done. Check the result against the request, then answer: in the format they asked for, or else in one to three short sentences."]
        }
        let left = steps.filter { $0.status == .pending || $0.status == .doing }.count
        return [
            "ok": true,
            "now": .string(current.text),
            "steps_left": .number(Double(left)),
            "note": "Do this step now with the tools. A piece whose write comes back with check.complete true is done and marked done for you: don't write it again.",
            "job_budget": .string(spendLine),
        ]
    }

    /// The plan as lines for the model's context.
    public var outline: String {
        steps.map { step in
            let mark = switch step.status {
            case .done: "[x]"
            case .skipped: "[-]"
            case .doing: "[>]"
            case .pending: "[ ]"
            }
            return "\(mark) \(step.text)"
        }
        .joined(separator: "\n")
    }

    public static let declaration: JSONValue = [
        "name": .string(tool),
        "description": "Shows the person your plan for a big job (several pages, a long document, a whole project, a full review) as a checklist, and keeps you on track. Call it first with every step pending, then again each time a step is done, with the whole list and each step's status. Not for small requests.",
        "parameters": [
            "type": "object",
            "properties": [
                "steps": [
                    "type": "array",
                    "description": "Every step in order, 2 to 12, each a short action.",
                    "items": [
                        "type": "object",
                        "properties": [
                            "text": ["type": "string"],
                            "status": ["type": "string", "enum": ["pending", "doing", "done", "skipped"]],
                            "page": ["type": "string", "description": "The id of the page this step writes, once it exists."],
                        ],
                        "required": ["text", "status"],
                    ],
                ],
                "project": [
                    "type": "string",
                    "description": "For work that makes several pages (a code project, a course, a report): the id of the one page the work lives in. Create that page first, then call update_plan with its id. From then on every write must land inside it, and new pages go into it by default.",
                ],
            ],
            "required": ["steps"],
        ],
    ]
}

/// What had been said just before a request, for those that mean little by themselves.
public struct JotBefore: Equatable, Sendable {
    /// The last thing they'd said.
    public var words: String
    /// What they'd been asked, when the answer to that ended in a question.
    public var question: String?

    public init(words: String = "", answer: String = "") {
        self.words = words
        let last = answer.split(whereSeparator: \.isNewline).last { !$0.allSatisfy(\.isWhitespace) }.map(String.init) ?? ""
        question = last.contains("?") ? String(last.suffix(300)) : nil
    }

    /// From what has been said on a call, a line each: “They: …” and “You: …”.
    public init(call said: String) {
        let lines = said.split(separator: "\n").map(String.init)
        func last(_ who: String) -> String { lines.last { $0.hasPrefix(who) }.map { String($0.dropFirst(who.count)) } ?? "" }
        self.init(words: last("They: "), answer: last("You: "))
    }
}

/// What the person's own words say about how to work.
public enum JotRequest {
    /// Long enough to be a job of its own, not a word on the one under way.
    public static func isNewJob(_ text: String) -> Bool { text.count > 240 }

    /// They asked to be left out of it until it's done: nothing is asked but what's destructive.
    public static func saysNotToAsk(_ text: String) -> Bool {
        let words = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return ["no me pidas", "no me preguntes", "no preguntes", "sin preguntar", "sin pedirme", "no pares", "no te detengas", "hasta terminar",
                "don't ask", "don\u{2019}t ask", "do not ask", "without asking", "don't stop", "don\u{2019}t stop", "do not stop"].contains { words.contains($0) }
    }

    /// They asked, in so many words, for something to be thrown away: “bórrala”, “quita las páginas
    /// vacías”. It goes to the Trash, where it's kept thirty days, so there's nothing left to ask. In a
    /// long message it can be about anything, or be pasted text: then it's asked.
    public static func asksToThrowAway(_ text: String) -> Bool { asks(text, throwing, thrown) }

    /// The same said in two goes: “elimina” — “¿qué?” — “lo del clima”, “todavía queda una”, or a yes to
    /// “¿la borro?”.
    public static func asksToThrowAway(_ text: String, after before: JotBefore) -> Bool {
        if asksToThrowAway(text) { return true }
        let answer = SpokenAnswer.read(text)
        guard answer != .no else { return false }
        if answer != nil, let question = before.question, asksToThrowAway(question) { return true }
        return asksToThrowAway(before.words) && (before.question != nil || goesOn(text))
    }

    /// They asked for pages to be put somewhere: “mueve las recetas a Cocina”, “organízame esto”.
    public static func asksToArrange(_ text: String) -> Bool { asks(text, arranging, arranged) }

    /// They asked for their to-dos to be changed, without saying each: “pasa las atrasadas a hoy”.
    public static func asksToPlan(_ text: String) -> Bool {
        asks(text, arranging + planning, arranged.union(planned)) && words(text).contains { word in tasks.contains { word.hasPrefix($0) } }
    }

    /// They asked for pages to be joined or split, or for a word to be another: “junta estas tres”,
    /// “cambia Pepa por Marta en todo”.
    public static func asksToReshape(_ text: String) -> Bool { asks(text, reshaping, reshaped) }

    /// They asked for a page to be as it was: “recupera lo que tenía ayer”, “vuelve a la versión de antes”.
    public static func asksToBringBack(_ text: String) -> Bool { asks(text, restoring, restored) }

    /// They asked for something to be done each time something happens: “cuando se atrase una tarea,
    /// pásala a mañana”, “cada vez que apunte un gasto…”. In a long message it can be pasted text.
    public static func asksToWatch(_ text: String) -> Bool {
        guard !isNewJob(text) else { return false }
        let said = words(text)
        return said.contains { watching.contains($0) } || zip(said, said.dropFirst()).contains { pair in eachTime.contains { $0 == pair } }
    }

    /// A few words that go on with what was just asked: “todavía queda una”, “esa también”.
    public static func goesOn(_ text: String) -> Bool {
        let words = words(text)
        return !words.isEmpty && words.count <= 14 && words.contains { following.contains($0) }
    }

    /// They speak of pictures: the ones made before may be what they mean.
    public static func speaksOfPictures(_ text: String) -> Bool {
        words(text).contains { word in pictures.contains { word.hasPrefix($0) } }
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "\u{2019}", with: "'")
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
    }

    /// One of these verbs, and not to say no to it: “no la borres”, “sin mover nada”.
    private static func asks(_ text: String, _ stems: [String], _ whole: Set<String>) -> Bool {
        guard !isNewJob(text) else { return false }
        let words = words(text)
        return words.indices.contains { index in
            (whole.contains(words[index]) || stems.contains { words[index].hasPrefix($0) }) && words[..<index].suffix(3).allSatisfy { !unwanted.contains($0) }
        }
    }

    private static let pictures = ["imagen", "foto", "dibuj", "ilustra", "portada", "image", "photo", "pictur", "drawing", "drawn", "illustrat", "cover"]
    private static let restoring = ["recuper", "restaur", "restabl", "revier", "revert", "deshac", "deshaz", "devuelv", "version", "restor", "undo", "roll", "recover"]
    private static let restored: Set<String> = ["vuelve", "vuelva", "volver", "regresa", "regresar", "antes", "ayer", "before", "yesterday", "back"]
    private static let throwing = ["borra", "borre", "borro", "elimin", "bota", "botes", "tirala", "tiralo", "deshazte", "deshacerte", "descarta", "delete", "deleting", "trash", "discard", "throw"]
    private static let thrown: Set<String> = ["papelera", "quita", "quitala", "quitalo", "quitalas", "quitalos", "quitame", "quites", "quito", "quitar", "tira", "tiro", "tirar", "vacia", "vacio", "vaciar", "remove", "erase", "rid"]
    private static let arranging = ["muev", "mover", "organi", "reorgani", "coloca", "clasifi", "agrupa", "acomod", "move", "moving", "arrange", "sort", "tidy"]
    private static let arranged: Set<String> = ["ordena", "ordename", "ordenala", "ordenalo", "ordenalas", "ordenalos", "ordenar", "ordenes", "pasa", "pasala", "pasalo", "pasalas", "pasalos", "pasame", "pasar", "pases", "pon", "ponla", "ponlo", "ponlas", "ponlos", "poner", "mete", "metela", "metelo", "metelas", "metelos", "meter", "put", "group"]
    private static let watching: Set<String> = ["cuando", "siempre", "vigila", "vigile", "vigilar", "pendiente", "atento", "atenta", "whenever", "when", "watch", "always"]
    private static let eachTime = [("cada", "vez"), ("cada", "que"), ("en", "cuanto"), ("a", "medida"), ("every", "time"), ("each", "time"), ("as", "soon"), ("keep", "an"), ("si", "se"), ("if", "a")]
    private static let planning = ["marca", "complet", "cambia", "cambie", "aplaz", "pospon", "reprogram", "reparte", "repart", "adelant", "termina", "tacha", "mark", "check", "finish", "reschedul", "postpon", "spread", "change"]
    private static let planned: Set<String> = ["da", "dalas", "quita", "quitale", "quitales", "set"]
    private static let reshaping = ["junta", "junte", "fusion", "combin", "unific", "divid", "separ", "trocea", "cambi", "reemplaz", "remplaz", "sustitu", "corrig", "corrij", "renombr", "merg", "join", "split", "replac", "chang", "swap", "renam", "substitut", "correct"]
    private static let reshaped: Set<String> = ["une", "unelas", "unelos", "unir", "unas", "partela", "partelo", "partir"]
    private static let tasks = ["tarea", "pendiente", "recordatorio", "atrasad", "vencid", "task", "todo", "to-do", "reminder", "overdue"]
    private static let unwanted: Set<String> = ["no", "sin", "nunca", "ni", "don't", "dont", "not", "never", "without"]
    private static let following: Set<String> = ["queda", "quedan", "quedo", "quedaron", "falta", "faltan", "falto", "tambien", "otra", "otro", "otras", "otros", "demas", "esa", "ese", "esas", "esos", "esta", "este", "estas", "estos", "todas", "todos",
                                                 "left", "also", "too", "that", "those", "these", "this", "other", "others", "rest", "all"]

    /// Whether they named this to-do in what they asked: every word of it is in their message.
    /// Long messages don't count, since they can carry pasted text.
    public static func names(_ task: String, in request: String) -> Bool {
        func words(_ text: String) -> Set<String> {
            Set(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .split { !$0.isLetter && !$0.isNumber }.map(String.init))
        }
        let wanted = words(task).filter { $0.count > 2 || $0.allSatisfy(\.isNumber) }
        return !wanted.isEmpty && !isNewJob(request) && wanted.isSubset(of: words(request))
    }
}

/// The brakes on one answer, counted by the app, not by the model: how many tool calls it
/// made and how many new tokens it used, and the calls it already made, so it can't repeat one or
/// keep appending to the same page instead of fixing what it wrote.
///
/// Tokens are counted as new work: what the model writes, plus what the tools bring back. The
/// instructions, tools and conversation are sent again with every call; counting them each time
/// spent the budget in a handful of calls, whatever the job. They count only towards a safety net.
public struct JotBudget: Sendable {
    public static let maxSteps = 40
    public static let maxTokens = 250_000
    /// The safety net on cost: everything one answer reads and writes, context included.
    public static let maxTotalTokens = 4_000_000

    public private(set) var steps = 0
    /// New tokens: written by the model or brought back by the tools.
    public private(set) var tokens = 0
    /// Every token read and written, the context sent each call included.
    public private(set) var totalTokens = 0
    private var lastInput: Int?
    private var seen: Set<String> = []
    /// How many times each thing was looked at since something last changed.
    private var looks: [String: Int] = [:]
    private var appended: Set<String> = []
    /// Set while the answer works on a job with a plan: the job's own budget, counted across its
    /// answers (its safety net included), decides when it ends. The repeat checks still apply.
    public var isJob = false

    public init() {}

    public var isSpent: Bool {
        !isJob && (steps >= Self.maxSteps || tokens >= Self.maxTokens || totalTokens >= Self.maxTotalTokens)
    }

    public mutating func add(tokens count: Int) { tokens += max(0, count) }

    /// Counts one call's usage and returns its new tokens.
    @discardableResult
    public mutating func add(_ usage: TokenUsage) -> Int {
        let new = Self.newTokens(usage, after: lastInput)
        lastInput = usage.input
        tokens += new
        totalTokens += max(0, usage.whole)
        return new
    }

    /// What one call adds: all it wrote, and how much its input grew since the call before (the
    /// tool results and the model's last turn). A first call's input is the instructions and
    /// the conversation, not new work.
    public static func newTokens(_ usage: TokenUsage, after previousInput: Int?) -> Int {
        max(0, usage.output) + max(0, usage.input - (previousInput ?? usage.input))
    }

    /// Tools that don't change anything and plan bookkeeping don't count as steps.
    public static let freeTools: Set<String> = ["update_plan"]
    /// Tools that add new content to a page: twice to the same page in one answer means it is
    /// adding a corrected copy instead of editing.
    public static let appendingTools: Set<String> = ["add_blocks", "insert_blocks"]

    /// Tools that only look: what they say can have changed, and checking is doing it again.
    static func onlyLooks(_ name: String) -> Bool {
        ["project_tree", "work_out", "recall", "their_calendar"].contains(name) || ["read_", "list_", "search_", "find_", "look_"].contains { name.hasPrefix($0) }
    }
    /// What a hand does over again: go back to a place, press the same button twice.
    static let handTools: Set<String> = ["open_place", "press_button", "use_browser", "sign_in"]

    /// The work is about to be checked: everything can be looked at afresh.
    public mutating func lookAgain() { looks = [:] }

    /// Counts a call, or says why it is refused. `target` is the page it writes to, if any.
    public mutating func admit(_ name: String, args: JSONValue, target: String?) -> String? {
        if Self.freeTools.contains(name) { return nil }
        guard !isSpent else {
            return "This answer's budget is used up (\(steps) steps, \(tokens) new tokens). Make no more calls: say in two or three sentences what is done and what is left, so the person can say “continue”."
        }
        let key = name + "|" + Self.canonical(args)
        if Self.onlyLooks(name) {
            // Twice with nothing changed in between is enough: a third would be going round in circles.
            guard looks[key, default: 0] < 2 else {
                return "You have looked at exactly this twice and nothing has changed since: it says the same. Go on with what you know."
            }
            looks[key, default: 0] += 1
            // Having read the page again, what's added next isn't a blind second copy.
            if name == "read_page" { appended = [] }
            steps += 1
            return nil
        }
        looks = [:]
        if Self.handTools.contains(name) {
            steps += 1
            return nil
        }
        if seen.contains(key) {
            return "You already made exactly this call in this answer; its result is above. Don't repeat it: read the page to check, and fix it with edit_block or write_page."
        }
        if Self.appendingTools.contains(name), let target {
            if appended.contains(name + "|" + target) {
                return "You already added to this page in this answer. To correct or finish it, read_page and then use edit_block, or write_page to rewrite it whole: don't add another copy."
            }
            appended.insert(name + "|" + target)
        }
        seen.insert(key)
        steps += 1
        return nil
    }

    /// The arguments with their keys in a fixed order, so the same call reads the same.
    public static func canonical(_ value: JSONValue) -> String {
        switch value {
        case .object(let object):
            return "{" + object.keys.sorted().map { "\($0):" + canonical(object[$0]!) }.joined(separator: ",") + "}"
        case .array(let array):
            return "[" + array.map(canonical).joined(separator: ",") + "]"
        case .string(let text):
            return "\"" + text + "\""
        default:
            return "\(value)"
        }
    }
}

/// Changes Jot proposes for a page, for the person to accept or discard one by one. Only the
/// accepted ones are made, as one edit with Undo.
public struct EditReview: Codable, Hashable, Sendable {
    public struct Suggestion: Codable, Hashable, Sendable, Identifiable {
        public var id: Int
        public var blockID: UUID
        /// The block's words now.
        public var before: String
        /// Its words after; nil removes the block.
        public var after: String?
        /// Why, in a few words ("Typo", "Unclear", "Wrong date").
        public var reason: String

        public init(id: Int, blockID: UUID, before: String, after: String?, reason: String) {
            self.id = id
            self.blockID = blockID
            self.before = before
            self.after = after
            self.reason = reason
        }
    }

    public var pageID: UUID
    public var pageTitle: String
    /// Jot's overall view, in one or two sentences.
    public var summary: String
    public var suggestions: [Suggestion]

    public init(pageID: UUID, pageTitle: String, summary: String, suggestions: [Suggestion]) {
        self.pageID = pageID
        self.pageTitle = pageTitle
        self.summary = summary
        self.suggestions = suggestions
    }

    public static let tool = "suggest_edits"
    public static let maxSuggestions = 30

    /// What goes back to the model once the person decided.
    public func response(accepted: Set<Int>, reply: String? = nil) -> JSONValue {
        let taken = suggestions.filter { accepted.contains($0.id) }
        let left = suggestions.filter { !accepted.contains($0.id) }
        var object: [String: JSONValue] = [
            "accepted": .number(Double(taken.count)),
            "discarded": .array(left.map { .string($0.reason.isEmpty ? $0.before : "\($0.reason): \($0.before)") }),
        ]
        if let reply, !reply.isEmpty {
            object["reply"] = .string(reply)
            object["note"] = "The person wrote this instead of deciding: nothing was changed. Follow what they wrote."
        } else if taken.isEmpty {
            object["note"] = "The person discarded every suggestion. Nothing was changed; don't make them anyway. Say so in one short line."
        } else {
            object["note"] = "Only the accepted suggestions were made. Don't make the discarded ones. Say in one short line what changed."
        }
        return .object(object)
    }

    public static let declaration: JSONValue = [
        "name": .string(tool),
        "description": "Proposes changes to a page for the person to accept or discard one by one; only accepted ones are made. Use it when they ask to review, proofread, correct or improve a whole page or section (\"revisa\", \"corrige\", \"mejora\"). For a specific change they ask for, edit directly instead. Read the page first. Defaults to the open page.",
        "parameters": [
            "type": "object",
            "properties": [
                "page": ["type": "string", "description": "Page id; omit for the open page."],
                "summary": ["type": "string", "description": "Your overall view of the page in one or two sentences."],
                "suggestions": [
                    "type": "array",
                    "description": "One per block, in page order, at most 30: real improvements only (mistakes, unclear or wrong statements, gaps, repetition), not matters of taste.",
                    "items": [
                        "type": "object",
                        "properties": [
                            "block": ["type": "string", "description": "The block's id in brackets."],
                            "text": ["type": "string", "description": "The block's whole new words. Omit with remove."],
                            "remove": ["type": "boolean", "description": "True to remove the block."],
                            "reason": ["type": "string", "description": "Why, in 2 to 6 words, in the person's language."],
                        ],
                        "required": ["block", "reason"],
                    ],
                ],
            ],
            "required": ["suggestions"],
        ],
    ]
}

/// Keeping a long conversation short for the model: older turns become a brief (the goal,
/// what was decided and done, what is left), and only recent turns are sent whole.
public enum ConversationBrief {
    /// When the history is past this many characters, its older part is folded into the brief.
    public static let foldAt = 48_000
    /// The recent turns kept whole: at least this many of the person's messages.
    public static let keepMessages = 4

    /// Characters in the history, roughly what the model reads.
    public static func size(of history: [JSONValue]) -> Int {
        history.reduce(0) { $0 + ((try? $1.data().count) ?? 0) }
    }

    /// Where to cut: the index of the first turn kept, always a message the person typed (not
    /// a tool's result), so every call stays with its result. Nil when there is nothing to fold.
    public static func cut(_ history: [JSONValue], keeping: Int = keepMessages) -> Int? {
        var starts: [Int] = []
        for (index, turn) in history.enumerated() where turn["role"]?.stringValue == "user" {
            let parts = turn["parts"]?.arrayValue ?? []
            let typed = !parts.isEmpty && parts.allSatisfy { $0["functionResponse"] == nil }
            if typed { starts.append(index) }
        }
        guard starts.count > keeping else { return nil }
        let index = starts[starts.count - keeping]
        return index > 0 ? index : nil
    }

    /// The most a thread carries when it can't be folded: every message sends it whole again, so
    /// what was read long ago is read again when it's needed instead.
    public static let heaviest = 60_000

    /// A history that's still too long loses the long results of its older turns, the oldest
    /// first: what a page said then can be read again. Every call keeps its result.
    public static func lighten(_ history: [JSONValue], to limit: Int = heaviest, sparing: Int = 6) -> [JSONValue] {
        var history = history, size = size(of: history)
        for index in history.indices.dropLast(sparing) {
            guard size > limit else { break }
            guard case .object(var turn) = history[index], let parts = turn["parts"]?.arrayValue else { continue }
            let before = (try? history[index].data().count) ?? 0
            turn["parts"] = .array(parts.map { part in
                guard case .object(var object) = part, case .object(var result)? = object["functionResponse"],
                      let response = result["response"], ((try? response.data().count) ?? 0) > 600 else { return part }
                result["response"] = ["trimmed": "This result is no longer kept. Read it again if you need it."]
                object["functionResponse"] = .object(result)
                return .object(object)
            })
            history[index] = .object(turn)
            size += ((try? history[index].data().count) ?? 0) - before
        }
        return history
    }

    /// What of a browser's answer is the page's own.
    private static let pageKeys: Set<String> = ["page_says", "title", "address", "page_alert", "tabs"]

    /// What the browser showed long ago is of no use, and it can be the person's own (a bank, a
    /// mailbox): only the last views stay, and none once the answer is over.
    public static func forgetViews(_ history: [JSONValue], of tools: Set<String>, keeping: Int) -> [JSONValue] {
        var history = history, left = keeping
        for index in history.indices.reversed() {
            guard case .object(var turn) = history[index], let parts = turn["parts"]?.arrayValue else { continue }
            var isChanged = false
            let kept = parts.reversed().map { part -> JSONValue in
                guard case .object(var object) = part, case .object(var result)? = object["functionResponse"], let name = result["name"]?.stringValue, tools.contains(name),
                      case .object(var response)? = result["response"], !Self.pageKeys.isDisjoint(with: response.keys) else { return part }
                let isView = response["page_says"] != nil
                if left > 0 {
                    if isView { left -= 1 }
                    return part
                }
                if isView { response["seen"] = "What the page said isn't kept. Read it again if you need it." }
                // Its title, its address or an alert can carry a code or a name as well as its words.
                for key in Self.pageKeys { response[key] = nil }
                result["response"] = .object(response)
                object["functionResponse"] = .object(result)
                isChanged = true
                return .object(object)
            }
            guard isChanged else { continue }
            turn["parts"] = .array(kept.reversed())
            history[index] = .object(turn)
        }
        return history
    }

    /// The older turns as plain text for the model that writes the brief.
    public static func transcript(_ turns: [JSONValue], limit: Int = 60_000) -> String {
        var lines: [String] = []
        for turn in turns {
            let who = turn["role"]?.stringValue == "user" ? "Person" : "Jot"
            for part in turn["parts"]?.arrayValue ?? [] {
                if let text = part["text"]?.stringValue, !text.isEmpty, part["thought"]?.boolValue != true {
                    lines.append("\(who): \(text)")
                } else if part["photo"] != nil {
                    lines.append("\(who): (a photo)")
                } else if let call = part["functionCall"] {
                    let args = (try? (call["args"] ?? [:]).data()).flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    lines.append("Jot used \(call["name"]?.stringValue ?? "a tool") \(args.prefix(400))")
                } else if let result = part["functionResponse"] {
                    let response = (try? (result["response"] ?? [:]).data()).flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    lines.append("Result: \(response.prefix(300))")
                }
            }
        }
        let text = lines.joined(separator: "\n")
        return text.count > limit ? String(text.suffix(limit)) : text
    }

    public static let instructions = """
    You keep the memory of a long thread between a person and Jot, the agent of a notes and study \
    app. Write a brief that lets Jot carry on without the old messages, in the person's \
    language, with these headings and short bullet points under each: Goal, Decided, Done \
    (pages and to-dos made or changed, by title), Pending, Preferences (how the person likes \
    things). Merge the earlier brief, if any, with what happened since. Keep names, numbers, \
    dates and titles exact. No more than 250 words. Write only the brief.
    """
}
