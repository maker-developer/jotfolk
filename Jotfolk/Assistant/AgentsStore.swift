import Foundation
import Observation
import UserNotifications
import JotfolkCore
import JotfolkDesign
import JotfolkData
import SwiftData

/// The person's agents, as the server keeps them, and what the app asks of them: make and
/// change one, start a run, stop it, answer its question, undo what it did. The work itself
/// happens on the server (see supabase/functions/agents).
@MainActor
@Observable
final class AgentsStore {
    static let shared = AgentsStore()

    private(set) var agents: [Agent] = []
    /// Each agent's latest run.
    private(set) var latest: [UUID: AgentRun] = [:]
    private(set) var isLoaded = false
    /// The runs whose agent is led over the app, by the run.
    @ObservationIgnored private var leading: [UUID: (agent: UUID, task: Task<Void, Never>)] = [:]
    /// Where the agents are seen over the app; set when a window opens.
    @ObservationIgnored weak var stage: AgentStage?
    /// What a run wants to do in the app and has to be allowed first, by the run.
    private(set) var asked: [UUID: (step: AgentStep, request: AssistantPermissionRequest)] = [:]
    /// Runs waiting for the person, as opposed to those waiting a moment for the app.
    @ObservationIgnored private var asking: Set<UUID> = []
    @ObservationIgnored private var resumed: Set<UUID> = []
    /// What was said to an agent while it worked, waiting for it to finish, by the agent.
    private(set) var queued: [UUID: String] = [:]
    /// What goes with those words: the files, and what had been said if it was on a call.
    private var queuedFiles: [UUID: [JotDocument]] = [:]
    func filesQueued(for agent: UUID) -> [JotDocument] { queuedFiles[agent] ?? [] }
    @ObservationIgnored private var queuedCall: [UUID: String] = [:]
    /// The question a run is waiting on, as its step says it.
    private(set) var questions: [UUID: AgentStep] = [:]
    /// Being told something, which takes a moment to reach the server.
    private(set) var telling: Set<UUID> = []
    /// The last thing each was told on this device.
    @ObservationIgnored private(set) var lastAsked: [UUID: String] = [:]
    /// Calls with each, the newest first.
    private(set) var calls: [UUID: [AgentCall]] = [:]
    /// Jot's voice on a call, when the person has picked it.
    private(set) var jotVoice: CallVoice?
    /// What each is on right now, while it's followed from here.
    private(set) var doing: [UUID: String] = [:]
    /// What the person has said in each run, and what had been said before it.
    @ObservationIgnored private var theirs: [UUID: [(words: String, before: JotBefore)]] = [:]
    /// The last run of an agent before the one it went to by itself.
    @ObservationIgnored private var lastBefore: [UUID: AgentRun] = [:]
    /// How many times the server has said something about a run, as it happens.
    private(set) var beats: [UUID: Int] = [:]
    /// Whether the server gives what came later: asked for until it says no.
    @ObservationIgnored private var givesQuiet = true
    /// Everybody's last run has been read once.
    @ObservationIgnored private var hasRuns = false
    @ObservationIgnored private var givesPlaces = true

    /// Sample agents, for screenshots without an account.
    #if DEBUG
    static let isSample = ProcessInfo.processInfo.arguments.contains("-screenshots") && !PretendAgents.isOn
    #else
    static let isSample = false
    #endif

    /// To the server and back.
    private static func wire(_ make: (CloudConfig, String) -> URLRequest) async throws -> Data {
        #if DEBUG
        if PretendAgents.isOn { return try await PretendAgents.shared.answer(make(.jotfolk, "pretend")) }
        #endif
        return try await SharingClient.send(make)
    }

    private static var isIn: Bool {
        #if DEBUG
        if PretendAgents.isOn { return true }
        #endif
        return CloudAccount.shared.isSignedIn
    }

    func refresh() async {
        if Self.isSample {
            loadSample()
            return
        }
        guard Self.isIn else {
            for agent in agents { quit(agent.id) }
            asked = [:]
            agents = []
            latest = [:]
            return
        }
        // Offline, or the server doesn't have agents yet: the list stays as it was.
        if let agents = try? AgentsAPI.agents(from: await Self.wire({ AgentsAPI.agents($0, accessToken: $1) })) {
            // One deleted on another device isn't at work here any more.
            for gone in Set(self.agents.map(\.id)).subtracting(agents.map(\.id)) { quit(gone) }
            self.agents = agents
            isLoaded = true
            Task { await readJotVoice() }
            // Who they are doesn't wait for how their work goes. Many the first time, so that everybody's
            // last is among them; then only the newest, over what's known.
            let limit = hasRuns ? 25 : 100
            if let runs = try? await readRuns({ AgentsAPI.runs($0, accessToken: $1, limit: limit, withQuiet: $2) }) {
                var latest: [UUID: AgentRun] = [:]
                for run in runs where !run.quiet && latest[run.agent] == nil { latest[run.agent] = run }
                for agent in agents where latest[agent.id] == nil {
                    if let known = self.latest[agent.id], !Crew.shared.isForgotten(agent.id, known.createdAt) { latest[agent.id] = known }
                }
                self.latest = latest
                hasRuns = true
                ThreadsRead.shared.begin(latest.values.filter(\.status.isOver).map { ($0.agent, $0.id.uuidString) })
                resume()
                await AgentNotices.tell(about: runs, agents: agents)
            }
        }
    }

    /// Runs, without what this server doesn't give.
    private func readRuns(_ make: @escaping @Sendable (CloudConfig, String, Bool) -> URLRequest) async throws -> [AgentRun] {
        let full = givesQuiet
        do {
            return seen(try AgentsAPI.runs(from: await Self.wire { make($0, $1, full) }))
        } catch SyncFailure.server(let status, _) where full && (400..<500).contains(status) {
            let runs = try AgentsAPI.runs(from: await Self.wire { make($0, $1, false) })
            givesQuiet = false
            return seen(runs)
        }
    }

    /// Waiting for the app to do something is part of its work, not a question to the person.
    /// What's from before a thread was emptied isn't in it.
    private func seen(_ runs: [AgentRun]) -> [AgentRun] {
        runs.filter { !$0.status.isOver || !Crew.shared.isForgotten($0.agent, $0.createdAt) }.map { run in
            guard run.status == .waiting, leading[run.id] != nil, !asking.contains(run.id) else { return run }
            var run = run
            run.isWithApp = true
            run.status = .running
            return run
        }
    }

    @discardableResult
    func save(_ agent: Agent, isNew: Bool) async throws -> Agent {
        if Self.isSample {
            if let index = agents.firstIndex(where: { $0.id == agent.id }) { agents[index] = agent } else { agents.append(agent) }
            return agent
        }
        let saved = try AgentsAPI.agent(from: await send { AgentsAPI.save($0, accessToken: $1, agent, isNew: isNew) })
        if let index = agents.firstIndex(where: { $0.id == saved.id }) {
            agents[index] = saved
        } else {
            agents.append(saved)
        }
        return saved
    }

    /// A new agent, named and dressed by the person and with no task yet: the first thing they
    /// say to it is what it's for.
    @discardableResult
    func make(name: String, look: CursorLook, voice: CallVoice? = nil) async throws -> Agent {
        var saved = try await save(Agent(name: name, icon: look.mark, instructions: Agent.newTask), isNew: true)
        // It's there already: without its voice it has the one it was born with.
        if let voice, (try? await setVoice(voice, of: saved.id)) != nil { saved.voice = voice }
        // Agents tell the person when they bring something: ask now, while they're here.
        _ = await ReminderScheduler.shared.ensureAuthorization()
        return saved
    }

    /// Follows a run step by step and takes the agent's cursor to where each one happens.
    /// - Parameters:
    ///   - isResumed: it was going when the app opened: it's shown without taking the person anywhere.
    ///   - isBeside: another put it to work, and it's seen in that one's thread.
    func lead(_ agent: Agent, run: UUID, on stage: AgentStage, isResumed: Bool = false, isBeside: Bool = false) {
        guard leading[run] == nil else { return }
        self.stage = stage
        asking.remove(run)
        let task = Task {
            defer {
                leading[run] = nil
                doing[agent.id] = nil
                AgentHands.shared.rest(agent.id, isOver: latest[agent.id].map { $0.id == run && $0.status.isOver } ?? true)
            }
            var last = 0, made = false, misses = 0
            /// The call the app has to carry out, while it's the last thing said.
            var call: AgentStep?
            var carried: Set<Int> = []
            if isResumed {
                // What it did before isn't acted out again.
                let past = (try? await steps(of: run, after: 0)) ?? []
                last = past.last?.id ?? 0
                call = past.last { $0.isForApp || $0.kind == .question }.flatMap { $0.isForApp && $0.id == past.last?.id ? $0 : nil }
                if call == nil, latest[agent.id]?.status == .waiting {
                    if let question = past.last, question.kind == .question { questions[run] = question; asking.insert(run) }
                    return
                }
            }
            @MainActor func say(_ line: String, _ mood: CursorMood? = nil) {
                if !line.isEmpty, doing[agent.id] != line { doing[agent.id] = line }
                stage.say(agent.id, line, mood)
            }
            if isBeside { stage.beginBeside(agent.id) } else { stage.begin(agent.id, name: agent.name, look: agent.look, line: String(localized: "Thinking"), follows: !isResumed) }
            @MainActor func read() async {
                for step in (try? await steps(of: run, after: last)) ?? [] {
                    last = max(last, step.id)
                    if step.isForApp { call = step; made = made || AgentText.writes(step.tool); continue }
                    if step.kind == .question { call = nil; questions[run] = step }
                    let isWriting = AgentText.writes(step.tool)
                    if step.kind == .tool, isWriting, !step.failed { made = true }
                    if step.kind == .tool, step.tool == "create_page", !step.failed, let page = step.place?.page { AgentHands.shared.own(page, in: run) }
                    if step.kind == .tool || step.kind == .going, let words = AgentText.line(step) { say(words, isWriting ? .writing : .reading) }
                    guard let place = step.place else { continue }
                    if step.kind == .going { await stage.will(agent.id, [place], isWriting ? .moving : .reading, line: nil, waits: false, makes: AgentText.makes(step.tool)) } else { stage.did(agent.id, [place], written: [], page: nil, isWriting ? .writing : .reading) }
                }
            }
            while !Task.isCancelled {
                await read()
                guard !Task.isCancelled else { return }
                guard let now = await refreshRun(run) else {
                    // No word of it for a while: it isn't shown as working when nobody knows.
                    misses += 1
                    if misses >= 8 { stage.forget(agent.id); return }
                    try? await Task.sleep(for: .seconds(min(Double(misses), 4)))
                    continue
                }
                misses = 0
                guard !Task.isCancelled else { return }
                if now.status == .waiting || now.isWithApp {
                    // It may have asked between one look and the other.
                    await read()
                    if let step = call, !carried.contains(step.id), now.device == AppSense.device {
                        carried.insert(step.id)
                        say(AgentText.line(step) ?? "", AgentText.writes(step.tool) ? .writing : .reading)
                        switch await AgentHands.shared.perform(step, of: agent, run: run, granted: false, stage: stage) {
                        case .answer(let response):
                            guard !Task.isCancelled else { return }
                            // It waits on this: a bad moment of the network isn't the end of it.
                            for pause in [1.0, 3, 6] {
                                do { try await self.answer(run, AgentApp.answer(response)); break } catch { try? await Task.sleep(for: .seconds(pause)) }
                            }
                            call = nil
                            continue
                        case .asks(let request):
                            asked[run] = (step, request)
                        }
                    } else if call != nil {
                        // Answered already, or for another device to do.
                        try? await Task.sleep(for: .seconds(1))
                        misses += 1
                        if misses > 40 { stage.forget(agent.id); return }
                        continue
                    }
                    asking.insert(run)
                    await refreshRun(run)
                    stage.end(agent.id, .asking, String(localized: "I need you for a moment"), stays: false)
                    return
                }
                if now.status.isOver {
                    let words = OneLine.of(BackgroundAnswer.plainText(of: now.summary ?? (now.error.map { AgentText.trouble($0) } ?? "")))
                    if now.status != .failed, queued[agent.id] != nil { try? await sendQueued(agent); return }
                    if now.quiet { stage.forget(agent.id); return }
                    if now.status == .stopped { stage.halt(agent.id) } else { stage.end(agent.id, now.status == .done ? .done : .failed, String(words.prefix(140)), stays: made) }
                    return
                }
                await rest(run, 1.6)
            }
        }
        leading[run] = (agent.id, task)
    }

    /// Keeps words for when it finishes; more of them join the ones already waiting.
    func queue(_ words: String, attaching files: [JotDocument] = [], call: String? = nil, for agent: UUID) {
        queued[agent] = queued[agent].map { $0.isEmpty ? words : words.isEmpty ? $0 : $0 + "\n" + words } ?? words
        queuedFiles[agent, default: []] += files
        if let call { queuedCall[agent] = call }
        keepQueue()
    }

    /// Takes them back, to change or forget.
    func unqueue(_ agent: UUID) -> (words: String, files: [JotDocument], call: String?)? {
        guard let words = queued.removeValue(forKey: agent) else { return nil }
        defer { keepQueue() }
        return (words, queuedFiles.removeValue(forKey: agent) ?? [], queuedCall.removeValue(forKey: agent))
    }

    /// The words are kept on the device too: closing the app doesn't lose them.
    private static var queueKey: String { "agents.queue." + (CloudAccount.shared.session?.userID ?? "") }
    private func keepQueue() {
        let words = Dictionary(uniqueKeysWithValues: queued.filter { !$0.value.isEmpty }.map { ($0.key.uuidString, $0.value) })
        if words.isEmpty { UserDefaults.standard.removeObject(forKey: Self.queueKey) } else { UserDefaults.standard.set(words, forKey: Self.queueKey) }
    }
    /// Brings back what was waiting when the app closed.
    func recallQueue(of agent: UUID) {
        guard queued[agent] == nil, !telling.contains(agent), let words = (UserDefaults.standard.dictionary(forKey: Self.queueKey) as? [String: String])?[agent.uuidString] else { return }
        queued[agent] = words
    }

    /// Its turn: what was waiting starts its next run. If it can't, it goes on waiting.
    func sendQueued(_ agent: Agent) async throws {
        guard let next = unqueue(agent.id) else { return }
        telling.insert(agent.id)
        defer { telling.remove(agent.id) }
        do {
            let run = try await start(agent, request: next.words, attaching: next.files, call: next.call)
            if let stage { lead(agent, run: run, on: stage) }
        } catch {
            // Before whatever was said meanwhile.
            let later = unqueue(agent.id)
            queue(next.words, attaching: next.files, call: next.call, for: agent.id)
            if let later { queue(later.words, attaching: later.files, call: later.call, for: agent.id) }
            throw error
        }
    }

    // MARK: Talking with it

    /// At something, or about to be: what it does in the app is part of it, and what it waits from the
    /// person isn't.
    func isBusy(_ agent: UUID) -> Bool {
        if telling.contains(agent) { return true }
        guard let run = latest[agent] else { return false }
        // What they said meanwhile goes next.
        if run.status.isOver { return run.status != .failed && queued[agent] != nil }
        return !asksPerson(run)
    }

    /// What it waits for from the person.
    func request(of agent: UUID) -> AssistantRequest? {
        guard !telling.contains(agent), let run = latest[agent], !run.status.isOver else { return nil }
        if let asked = asked[run.id] { return .permission(asked.request) }
        guard run.status == .waiting, asksPerson(run), let step = questions[run.id] else { return nil }
        return AgentAsk.request(step)
    }

    /// A question it has asked in plain words, answered in the field or out loud.
    func question(of agent: UUID) -> String? {
        guard !telling.contains(agent), let run = latest[agent], run.status == .waiting, asked[run.id] == nil, asksPerson(run), let step = questions[run.id], AgentAsk.request(step) == nil else { return nil }
        return step.detail
    }

    /// Words for it, wherever it is: an answer if it had asked, a new job if it was free; at work, they
    /// wait their turn and it goes on with what it's on, unless they ask it to leave it.
    func tell(_ agent: Agent, _ words: String, said: String? = nil, on stage: AgentStage) {
        self.stage = stage
        lastAsked[agent.id] = words
        trouble[agent.id] = nil
        telling.insert(agent.id)
        Task {
            defer { telling.remove(agent.id) }
            do {
                if let run = latest[agent.id], !run.status.isOver {
                    if asksPerson(run) {
                        if asked[run.id] != nil { return try await reply(words, isWritten: said == nil, to: run.id, of: agent, on: stage) }
                        heed(words, in: run, after: JotBefore(words: run.request, answer: questions[run.id]?.detail ?? ""))
                        try await answer(run.id, words)
                        return lead(agent, run: run.id, on: stage)
                    }
                    let stops = SpokenAnswer.stop(words)
                    if stops != .only { queue(words, call: said, for: agent.id) }
                    // Whoever follows it sends them when it ends.
                    lead(agent, run: run.id, on: stage)
                    if stops != nil { try await stop(run.id) }
                    return
                }
                let run = try await start(agent, request: words, call: said)
                lead(agent, run: run, on: stage)
            } catch { trouble[agent.id] = Self.message(error) }
        }
    }

    /// Why the last thing it was told didn't get to it.
    private(set) var trouble: [UUID: String] = [:]

    /// The person's answer to what it waits for, from its thread, from over a web page or on a call.
    func respond(_ reply: AssistantModel.RequestReply, by agent: Agent, on stage: AgentStage) async throws {
        guard let run = latest[agent.id], let request = request(of: agent.id) else { return }
        telling.insert(agent.id)
        defer { telling.remove(agent.id) }
        if case .permission = request {
            #if os(iOS)
            JotBrowser.shared.signsOnPage = false
            #endif
            switch reply {
            case .allow(let always): try await self.reply(true, always: always, to: run.id, of: agent, on: stage)
            case .typed(let text): try await self.reply(text, isWritten: true, to: run.id, of: agent, on: stage)
            default: try await self.reply(false, to: run.id, of: agent, on: stage)
            }
            return
        }
        let words = switch (request, reply) {
        case (_, .answer(.selected(let picked))): picked.joined(separator: "; ")
        case (_, .answer(.typed(let text))), (_, .typed(let text)): text
        case (_, .answer(.values(let values))): values.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "; ")
        case (.quiz(let quiz), .quizFinished(let result)): AgentAsk.results(result, of: quiz)
        default: String(localized: "(Skipped)")
        }
        heed(words, in: run, after: JotBefore(words: run.request, answer: questions[run.id]?.detail ?? ""))
        try await answer(run.id, words)
        lead(agent, run: run.id, on: stage)
    }

    // MARK: Its voice and its calls

    func setVoice(_ voice: CallVoice, of agent: UUID) async throws {
        if !Self.isSample { _ = try await send { AgentsAPI.setVoice($0, accessToken: $1, agent: agent, voice: voice) } }
        if let index = agents.firstIndex(where: { $0.id == agent }) { agents[index].voice = voice }
    }

    func setLimit(_ tokens: Int?, of agent: UUID) async throws {
        if !Self.isSample { _ = try await send { AgentsAPI.setLimit($0, accessToken: $1, agent: agent, tokens: tokens) } }
        if let index = agents.firstIndex(where: { $0.id == agent }) { agents[index].dailyTokens = tokens }
    }

    func setJotVoice(_ voice: CallVoice) async throws {
        let before = jotVoice
        jotVoice = voice
        guard !Self.isSample, let user = CloudAccount.shared.session?.userID else { return }
        do { _ = try await send { AgentsAPI.setJotVoice($0, accessToken: $1, userID: user, voice: voice) } } catch {
            jotVoice = before
            throw error
        }
    }

    private func readJotVoice() async {
        guard let user = CloudAccount.shared.session?.userID, let data = try? await Self.wire({ AgentsAPI.jotVoice($0, accessToken: $1, userID: user) }), let voice = try? AgentsAPI.jotVoice(from: data) else { return }
        jotVoice = voice
    }

    /// A call that has ended: a line in its thread, on every device, that it remembers later.
    func keep(_ note: CallNote, with agent: UUID) {
        let call = AgentCall(agent: agent, seconds: note.seconds, lines: note.lines.map { .init(isPerson: $0.isPerson, text: $0.text) })
        calls[agent, default: []].insert(call, at: 0)
        guard !Self.isSample else { return }
        Task {
            for pause in [0.0, 3, 10] {
                if pause > 0 { try? await Task.sleep(for: .seconds(pause)) }
                if (try? await Self.wire { AgentsAPI.keep($0, accessToken: $1, call) }) != nil { return }
            }
        }
    }

    func readCalls(of agent: UUID) async {
        guard !Self.isSample, let read = try? AgentsAPI.calls(from: await Self.wire { AgentsAPI.calls($0, accessToken: $1, agent: agent) }) else { return }
        // One that has just ended may not be there yet.
        let known = Set(read.map(\.id)), new = (calls[agent] ?? []).filter { !known.contains($0.id) && ($0.createdAt ?? .distantPast).timeIntervalSinceNow > -60 }
        let all = (new + read).filter { !Crew.shared.isForgotten(agent, $0.createdAt) }
        if calls[agent] != all { calls[agent] = all }
    }

    /// What they've answered in words to something it wanted to do: a yes is a yes, however it's said,
    /// and what came with it goes next.
    private func reply(_ words: String, isWritten: Bool, to run: UUID, of agent: Agent, on stage: AgentStage) async throws {
        guard let request = asked[run]?.request else { return }
        guard let answer = request.answer(in: words, isWritten: isWritten), answer != .no else { return try await reply(false, words: words, to: run, of: agent, on: stage) }
        if let rest = request.rest(of: words) { queue(rest, for: agent.id) }
        try await reply(true, always: request.covers(answer), to: run, of: agent, on: stage)
    }

    /// What the person said to something an agent wanted to do in the app.
    func reply(_ allowed: Bool, always: Bool = false, words: String? = nil, to run: UUID, of agent: Agent, on stage: AgentStage) async throws {
        guard let (step, request) = asked[run] else { return }
        asked[run] = nil
        var response = AssistantPermission.declined(reply: words)
        if allowed {
            if always, request.canAlwaysAllow { AgentHands.shared.allow(request.tool, in: run) } else if always, request.canCoverAll {
                // For all that has to go in this request.
                for tool in AssistantTools.throwingTools { AgentHands.shared.allow(tool, in: run) }
            }
            AgentHands.shared.granted(request, always: always, step, of: agent)
            stage.begin(agent.id, name: agent.name, look: agent.look, line: AgentText.line(step) ?? "")
            if case .answer(let done) = await AgentHands.shared.perform(step, of: agent, run: run, granted: true, stage: stage) { response = done }
        }
        try await answer(run, AgentApp.answer(response))
        lead(agent, run: run, on: stage)
    }

    /// Runs that were going when the app opened: seen again, and what they ask of the app, done.
    private func resume() {
        guard let stage, !Self.isSample else { return }
        for agent in agents {
            guard let run = latest[agent.id], run.device == AppSense.device, !run.status.isOver, leading[run.id] == nil, asked[run.id] == nil, !resumed.contains(run.id) else { continue }
            resumed.insert(run.id)
            lead(agent, run: run.id, on: stage, isResumed: true)
        }
    }

    /// Whether something has to go by what they've said in a run, in one go or in two.
    func wantsGone(in run: UUID) -> Bool { theirs[run]?.contains { JotRequest.asksToThrowAway($0.words, after: $0.before) } ?? false }

    private func heed(_ words: String, in run: AgentRun, after before: JotBefore) { theirs[run.id, default: []].append((words, before)) }

    /// How a run ends, whoever follows it, or as it is when the time's up. Nothing if it isn't there any
    /// more; without word from the server it goes on asking, less and less often.
    func end(of run: UUID, by agent: UUID, within seconds: Double = .infinity, heard: (AgentRun) -> Void = { _ in }) async -> AgentRun? {
        let start = Date.now
        var misses = 0, last: AgentRun?
        while !Task.isCancelled, Date.now.timeIntervalSince(start) < seconds {
            let isLed = leading[run] != nil
            if let now = isLed ? latest[agent].flatMap({ $0.id == run ? $0 : nil }) : await refreshRun(run) {
                misses = 0
                if last?.status != now.status { heard(now) }
                last = now
                if now.status.isOver { return now }
            } else if !isLed {
                if let runs = try? await readRuns({ AgentsAPI.run($0, accessToken: $1, id: run, withQuiet: $2) }), runs.isEmpty { return nil }
                misses += 1
            }
            await rest(run, isLed ? 0.6 : min(3 * Double(misses + 1), 60))
        }
        return last
    }

    /// Where the person is, sent with their words, and the files there are to read.
    private func located(_ words: String, _ agent: UUID, _ files: [JotDocument], _ call: String?, _ news: WatchNews?) -> String {
        guard let app = stage?.app, let context = AccountSpaces.shared.current?.container.mainContext else { return words }
        AgentHands.shared.keep(files, for: agent)
        let new = files.map(AgentFile.init), before = AgentHands.shared.files(of: agent).filter { old in !new.contains { $0.id == old.id } }
        return AgentApp.request(words, device: AppSense.device, place: place(for: agent, app, context, words), news: news, files: new, before: before, call: call)
    }

    /// Who they are and where, and then what's known of them, as much as fits.
    private func place(for agent: UUID, _ app: AppModel, _ context: ModelContext, _ words: String) -> String {
        var here = String((AppSense.person + cleared(agent) + AppSense.describe(app, PageRepository(context: context))).prefix(1_200))
        if let pictures = JotPictures.lately(for: words, most: 3) { here += " " + pictures }
        let known = Known.shared.inWords(within: max(0, min(700, 1_950 - here.count)))
        return known.isEmpty ? here : here + " " + known
    }

    /// The server still reminds it of what was said before its thread was emptied.
    private func cleared(_ agent: UUID) -> String {
        guard let date = Crew.shared.clearedAt(agent) else { return "" }
        return "They emptied this thread: what was said up to \(SyncDates.string(date)) is gone for them. Don't go by it nor bring it up. "
    }

    func heard(_ run: UUID) { beats[run, default: 0] += 1 }

    /// One this app isn't following stopped to ask, or ended: the list of agents shows it at once.
    /// Those it follows it reads itself, and they wait for the app at every step.
    func changed(_ run: UUID, to status: AgentRun.Status) {
        guard leading[run] == nil else { return }
        // A whole look when it ended: whether it was quiet and what's been told go with it.
        if status.isOver { Task { await refresh() } } else if status == .waiting { Task { await refreshRun(run) } }
    }

    /// It waits for the person, not for the app to carry something out.
    func asksPerson(_ run: AgentRun) -> Bool {
        run.status == .waiting && !run.isWithApp && (run.device == nil || asking.contains(run.id) || asked[run.id] != nil)
    }

    /// The same, asking the server for its last step when nothing here has followed it.
    func reallyAsks(_ run: AgentRun) async -> Bool {
        guard run.status == .waiting, !asksPerson(run) else { return asksPerson(run) }
        guard leading[run.id] == nil, let last = try? await steps(of: run.id, after: 0).last, last.kind == .question else { return false }
        asking.insert(run.id)
        return true
    }

    /// Signed out: nothing of this account's agents stays for the next one.
    func forget() {
        for agent in agents { quit(agent.id) }
        hasRuns = false
        agents = []
        latest = [:]
        asked = [:]
        queued = [:]
        queuedFiles = [:]
        queuedCall = [:]
        questions = [:]
        telling = []
        lastAsked = [:]
        theirs = [:]
        lastBefore = [:]
        doing = [:]
        calls = [:]
        trouble = [:]
        jotVoice = nil
        asking = []
        resumed = []
        isLoaded = false
    }

    /// Until something is heard of a run, or a while when nothing is.
    private func rest(_ run: UUID, _ seconds: Double) async {
        let before = beats[run, default: 0]
        for _ in 0..<Int(seconds / 0.06) where beats[run, default: 0] == before && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(60)) }
    }

    /// Takes an agent off the app, wherever its cursor is: it was deleted, or its account left.
    private func quit(_ agent: UUID) {
        for (run, work) in leading where work.agent == agent {
            work.task.cancel()
            leading[run] = nil
        }
        stage?.forget(agent)
    }

    /// Stops what an agent is on, whichever run it is.
    func stopWork(of agent: UUID) async {
        if let run = latest[agent], run.status.isActive || run.status == .waiting { try? await stop(run.id) }
    }

    func delete(_ agent: Agent) async throws {
        if !Self.isSample { _ = try await send { AgentsAPI.delete($0, accessToken: $1, agent: agent.id) } }
        quit(agent.id)
        agents.removeAll { $0.id == agent.id }
        latest[agent.id] = nil
        Watches.shared.kept.change { $0.eraseAll(of: agent.id) }
    }

    /// It has used all it may in a day.
    struct Spent: Error {}

    /// Something it was told to see to has happened: it goes by itself. With the app leaving, it goes
    /// with what it has on the server.
    func goByItself(_ agent: Agent, _ words: String, _ news: WatchNews, isAway: Bool) async throws {
        telling.insert(agent.id)
        defer { telling.remove(agent.id) }
        if let most = agent.dailyTokens, let today = await spent(by: agent.id)?[.today()], today >= most { throw Spent() }
        let run = try await start(agent, request: words, news: news, isAway: isAway)
        // Nobody is taken to where it works: they're at something else.
        if !isAway, let stage { lead(agent, run: run, on: stage, isResumed: true) }
    }

    /// Starts a run; answers its id.
    @discardableResult
    func start(_ agent: Agent, request: String = "", attaching files: [JotDocument] = [], call: String? = nil, news: WatchNews? = nil, isAway: Bool = false, fromChat: Bool = false) async throws -> UUID {
        // The photos it has to look at are given it from the account: they have to be there.
        try await ChatFiles.shared.ready(files.filter(\.isSeen).compactMap { file in file.file.map { (file.id, $0) } })
        let located = if isAway, let news { AgentApp.request(request, news: news) } else { located(request, agent.id, files, call, news) }
        let last = latest[agent.id]
        let id = try AgentsAPI.startedRun(from: await send { AgentsAPI.start($0, accessToken: $1, agent: agent.id, request: located, fromChat: fromChat) })
        if news != nil { lastBefore[agent.id] = last }
        if !fromChat {
            let isFresh = (last?.finishedAt?.timeIntervalSinceNow ?? -.infinity) > -1_800
            theirs = [id: [(news?.said ?? request, news != nil ? JotBefore() : call.map(JotBefore.init(call:)) ?? (isFresh ? JotBefore(words: last?.request ?? "", answer: last?.summary ?? "") : JotBefore()))]].merging(theirs.filter { leading[$0.key] != nil }) { new, _ in new }
        }
        await refreshRun(id)
        return id
    }

    /// Empties its thread on every device: up to the last thing in it, by the server's clock.
    func clearThread(of agent: UUID) async {
        await readCalls(of: agent)
        let runs = (try? await readRuns { AgentsAPI.runs($0, accessToken: $1, agent: agent, withQuiet: $2) }) ?? []
        let dates = runs.compactMap(\.createdAt) + (calls[agent] ?? []).compactMap(\.createdAt) + [latest[agent]?.createdAt].compactMap { $0 }
        guard let last = dates.max() else { return }
        Crew.shared.clear(agent, upTo: last)
        _ = unqueue(agent)
        latest[agent] = nil
        lastAsked[agent] = nil
        trouble[agent] = nil
        calls[agent] = []
    }

    /// There's something said between them.
    func hasThread(with agent: UUID) -> Bool { latest[agent] != nil || calls[agent]?.isEmpty == false }

    /// What it has read and written each day of the last week, quiet runs too.
    func spent(by agent: UUID) async -> [DueDay: Int]? {
        if Self.isSample { return Self.sampleSpent }
        let since = DueDay.today().adding(days: -6).date()
        guard let runs = try? await Self.wire({ AgentsAPI.spent($0, accessToken: $1, agent: agent, since: since) }), let all = try? AgentsAPI.spent(from: runs) else { return nil }
        return all.reduce(into: [:]) { $0[DueDay($1.date), default: 0] += $1.tokens }
    }

    func stop(_ run: UUID) async throws {
        _ = try await send { AgentsAPI.stop($0, accessToken: $1, run: run) }
        await refreshRun(run)
    }

    func answer(_ run: UUID, _ text: String) async throws {
        _ = try await send { AgentsAPI.answer($0, accessToken: $1, run: run, text: text) }
        await refreshRun(run)
    }

    func undo(_ run: UUID) async throws {
        AgentHands.shared.undo(run)
        _ = try await send { AgentsAPI.undo($0, accessToken: $1, run: run) }
        await refreshRun(run)
    }

    /// The newest first, and whether there are older ones.
    func runs(of agent: Agent, limit: Int = 30) async throws -> (runs: [AgentRun], hasOlder: Bool) {
        if Self.isSample {
            let all = (latest[agent.id].map { [$0] } ?? []) + Self.sampleConversation(agent)
            return (Array(all.prefix(limit)), all.count > limit)
        }
        // A run that found nothing new isn't a message in the chat.
        let id = agent.id
        let read = try await readRuns { AgentsAPI.runs($0, accessToken: $1, agent: id, limit: limit, withQuiet: $2) }
        return (read.filter { !$0.quiet }, read.count >= limit)
    }

    /// The one that's going, as it is now, without asking again for what's followed from here; nothing when
    /// it isn't the agent's last any more.
    func now(_ run: AgentRun) async -> AgentRun? {
        if let newest = latest[run.agent], newest.id != run.id, (newest.createdAt ?? .now) > (run.createdAt ?? .distantPast) { return nil }
        if leading[run.id] != nil, let known = latest[run.agent], known.id == run.id { return known }
        return await refreshRun(run.id)
    }

    /// Whether an agent's last run is another, or stands otherwise: asked without reading its thread again.
    func hasNews(of agent: UUID, since last: AgentRun?) async -> Bool {
        if Self.isSample { return false }
        guard let newest = try? await readRuns({ AgentsAPI.runs($0, accessToken: $1, agent: agent, limit: 1, withQuiet: $2) }).first else { return false }
        return !newest.quiet && (newest.id != last?.id || newest.status != last?.status)
    }

    /// What's been said with any of them where some words are.
    func search(_ words: String, around room: Int = 60) async -> [SaidResult] {
        guard let key = SaidMatch.key(words) else { return [] }
        if Self.isSample { return SaidSearch.agents(words, runs: agents.flatMap { [latest[$0.id]].compactMap { $0 } + Self.sampleConversation($0) }, calls: [], around: room) }
        async let said = readRuns { config, token, _ in AgentsAPI.search(config, accessToken: token, word: key) }
        async let spoken = AgentsAPI.calls(from: Self.wire { AgentsAPI.recentCalls($0, accessToken: $1) })
        let known = Set(agents.map(\.id))
        let runs = ((try? await said) ?? []).filter { known.contains($0.agent) }
        let calls = ((try? await spoken) ?? []).filter { known.contains($0.agent) && !Crew.shared.isForgotten($0.agent, $0.createdAt) }
        return SaidSearch.agents(words, runs: runs, calls: calls, around: room)
    }

    /// It said something while they were elsewhere.
    func isUnread(_ agent: UUID) -> Bool {
        guard let run = latest[agent], run.status.isOver, run.status != .stopped else { return false }
        return ThreadsRead.shared.isUnread(agent, run.id.uuidString)
    }

    /// A run as it is now, kept as its agent's latest when it is.
    @discardableResult
    func refreshRun(_ id: UUID) async -> AgentRun? {
        if Self.isSample { return latest.values.first { $0.id == id } }
        guard let run = try? await readRuns({ AgentsAPI.run($0, accessToken: $1, id: id, withQuiet: $2) }).first else { return nil }
        if let current = latest[run.agent], current.id != run.id, (current.createdAt ?? .distantPast) > (run.createdAt ?? .distantPast) {
            return run
        }
        let finished = latest[run.agent]?.status.isOver == false && run.status.isOver
        // It went by itself and there was nothing to do: the last thing said is the one before.
        latest[run.agent] = run.quiet && run.status.isOver && run.news != nil ? lastBefore[run.agent] : run
        if run.status.isOver { asked[run.id] = nil; questions[run.id] = nil }
        // A run that just ended may have renamed the agent, set its schedule or left a card.
        if finished { await refresh() }
        return run
    }

    func steps(of run: UUID, after: Int) async throws -> [AgentStep] {
        if Self.isSample { return after == 0 ? (run == Self.quizRunID ? Self.sampleQuizSteps : Self.sampleSteps) : [] }
        let full = givesPlaces
        do {
            return try AgentsAPI.steps(from: await Self.wire { AgentsAPI.steps($0, accessToken: $1, run: run, after: after, withPlace: full) })
        } catch SyncFailure.server(let status, _) where full && (400..<500).contains(status) {
            let steps = try AgentsAPI.steps(from: await Self.wire { AgentsAPI.steps($0, accessToken: $1, run: run, after: after, withPlace: false) })
            givesPlaces = false
            return steps
        }
    }

    func agent(named reference: String) -> Agent? {
        let wanted = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = UUID(uuidString: wanted) { return agents.first { $0.id == id } }
        return agents.first { $0.name.compare(wanted, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            ?? agents.first { $0.name.range(of: wanted, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    private func send(_ make: (CloudConfig, String) -> URLRequest) async throws -> Data {
        guard !Self.isSample else { throw AgentsFailure(message: String(localized: "Sign in to use agents.")) }
        guard Self.isIn else { throw AgentsFailure(message: String(localized: "Sign in to use agents.")) }
        do {
            return try await Self.wire(make)
        } catch {
            throw AgentsFailure(message: Self.message(error))
        }
    }

    // MARK: Messages

    static func message(_ error: Error) -> String {
        if let failure = error as? AgentsFailure { return failure.message }
        guard let failure = error as? SyncFailure else { return error.localizedDescription }
        if case .server(let status, let text) = failure {
            if let known = serverMessages[text] { return known }
            // No agents on the server yet (the tables or functions aren't there).
            if status == 404 || text.contains("Could not find the function") || text.contains("does not exist") {
                return String(localized: "Agents aren't ready on the server yet.")
            }
        }
        return failure.message
    }

    private static let serverMessages: [String: String] = [
        "Give the agent a name.": String(localized: "Give the agent a name."),
        "Say what the agent does, in up to 8000 characters.": String(localized: "Say what the agent does, in up to 8000 characters."),
        "A schedule is every hour, every day or on some days of the week.": String(localized: "A schedule is every hour, every day or on some days of the week."),
        "Give the time as HH:MM.": String(localized: "Give the time as HH:MM."),
        "Give the days of the week as numbers, 1 for Monday to 7 for Sunday.": String(localized: "Pick at least one day of the week."),
        "Sign in to make agents.": String(localized: "Sign in to use agents."),
        "Stop the run before undoing it.": String(localized: "Stop the run before undoing it."),
        "The agent can only work in a project you can edit.": String(localized: "The agent can only work in a project you can edit."),
        "There's no such agent.": String(localized: "That agent no longer exists."),
        "There's no such run.": String(localized: "That run no longer exists."),
        "This agent is already working. Wait for it to finish, or stop it.": String(localized: "This agent is already working. Wait for it to finish, or stop it."),
        "This run isn't waiting for an answer.": String(localized: "This run isn't waiting for an answer."),
        "Three of your agents are working already. Try again when one finishes.": String(localized: "Three of your agents are working already. Try again when one finishes."),
        "This agent has reached its limit for today. Raise it in its details, or wait until tomorrow.": String(localized: "This agent has reached its limit for today. Raise it in its details, or wait until tomorrow."),
        "Write an answer.": String(localized: "Write an answer."),
        "You have 30 agents, the most there can be. Remove one to make another.": String(localized: "You have 30 agents, the most there can be. Remove one to make another."),
    ]

    // MARK: Sample

    private static let sampleSpent: [DueDay: Int] = Dictionary(uniqueKeysWithValues: [64_900, 48_200, 0, 91_400, 37_800, 122_600, 58_300].enumerated().map { (DueDay.today().adding(days: -$0.offset), $0.element) })

    private func loadSample() {
        guard agents.isEmpty else { return }
        // `-nobody`: every agent deleted, Jot too.
        if ProcessInfo.processInfo.arguments.contains("-nobody") {
            if !isLoaded { Crew.shared.removeJot() }
            isLoaded = true
            return
        }
        var writer = Agent(name: "Escritor del libro", icon: "book", instructions: "Escribe el libro capítulo a capítulo en el proyecto Libro.",
                           schedule: AgentSchedule(every: .day, at: "07:00"), nextRunAt: .now.addingTimeInterval(3600 * 9))
        // `-agentLook drop/pearl`: what it looks like, instead of one by chance.
        if let at = ProcessInfo.processInfo.arguments.firstIndex(of: "-agentLook"), at + 1 < ProcessInfo.processInfo.arguments.count { writer.icon = "cursor/" + ProcessInfo.processInfo.arguments[at + 1] }
        // `-atLimit`: it has used up its day.
        if ProcessInfo.processInfo.arguments.contains("-atLimit") { writer.dailyTokens = 60_000 }
        let news = Agent(name: "Resumen de noticias", icon: "globe", instructions: "Cada mañana, un resumen de las noticias de tecnología.",
                         schedule: AgentSchedule(every: .week, at: "08:30", days: [1, 3, 5]))
        let tasks = Agent(name: "Revisor de tareas", icon: "list-todo", instructions: "Revisa mis tareas abiertas y propón un plan para la semana.", canWrite: false)
        agents = [writer, news, tasks]
        let run = """
        {"id":"\(UUID().uuidString)","agent_id":"\(writer.id.uuidString)","trigger":"manual","request":"","status":"running","steps":6,
         "input_tokens":48000,"output_tokens":5200,"summary":null,"error":null,"created_at":"\(SyncDates.string(.now.addingTimeInterval(-95)))"}
        """
        let done = """
        {"id":"\(UUID().uuidString)","agent_id":"\(news.id.uuidString)","trigger":"schedule","request":"","status":"done","steps":9,
         "input_tokens":61000,"output_tokens":3900,"summary":"Creé «Noticias del 20 de diciembre» con 8 titulares y sus fuentes.","error":null,
         "created_at":"\(SyncDates.string(.now.addingTimeInterval(-7200)))","finished_at":"\(SyncDates.string(.now.addingTimeInterval(-7000)))"}
        """
        // With -agentQuiz the task reviewer waits on a quiz it set, to see the quiz card.
        let waiting = """
        {"id":"\(Self.quizRunID.uuidString)","agent_id":"\(tasks.id.uuidString)","trigger":"chat","request":"Hazme un test de conocimiento","status":"waiting","steps":2,
         "input_tokens":9000,"output_tokens":900,"summary":null,"error":null,"created_at":"\(SyncDates.string(.now.addingTimeInterval(-40)))"}
        """
        var pairs = [(writer, run), (news, done)]
        if ProcessInfo.processInfo.arguments.contains("-agentQuiz") { pairs.append((tasks, waiting)) }
        for (agent, text) in pairs {
            if let value = try? JSONValue(data: Data(text.utf8)), let parsed = AgentRun(row: value) { latest[agent.id] = parsed }
        }
        isLoaded = true
    }

    /// Earlier turns for the sample agent, newest first like the server's.
    private static let conversation = makeConversation()
    private static func sampleConversation(_ agent: Agent) -> [AgentRun] {
        agent.name == "Escritor del libro" ? conversation.map { var run = $0; run.agent = agent.id; return run } : []
    }

    private static func makeConversation() -> [AgentRun] {
        func run(_ trigger: String, _ request: String, _ summary: String, ago: Double) -> AgentRun? {
            let row: JSONValue = [
                "id": .string(UUID().uuidString), "agent_id": .string(UUID().uuidString), "trigger": .string(trigger),
                "request": .string(request), "status": "done", "steps": 7, "input_tokens": 40000, "output_tokens": 4000,
                "summary": .string(summary), "created_at": .string(SyncDates.string(.now.addingTimeInterval(-ago))),
                "finished_at": .string(SyncDates.string(.now.addingTimeInterval(-ago + 140))),
            ]
            return AgentRun(row: row)
        }
        // `-oldThread`: a long one, to scroll.
        let old = ProcessInfo.processInfo.arguments.contains("-oldThread") ? (1...12).map { run("manual", "Repasa el capítulo \($0) y dime qué cambiarías.", "Repasé el capítulo \($0). Acortaría la entrada y dejaría el diálogo del final como está.", ago: 86_400 * Double($0 + 1)) } : []
        return ([
            run("manual", "Ahora el capítulo 5, que empiece con la tormenta.", "Escribí **«Capítulo 5: La tormenta»** en el proyecto Libro: 4.200 palabras, abre con el faro a oscuras y termina con la llegada del barco.", ago: 600),
            run("schedule", "", "Revisé el capítulo 4 y corregí el ritmo del final. Lo siguiente es el capítulo 5.", ago: 86_400),
        ] + old).compactMap { $0 }
    }

    private static let quizRunID = UUID()

    private static var sampleQuizSteps: [AgentStep] {
        let quiz = #"{"title":"Cultura general","questions":[{"type":"multiple_choice","question":"¿Cuál es el planeta más grande del sistema solar?","options":["Saturno","Júpiter","Neptuno"],"answer":"Júpiter","explanation":"Júpiter tiene más masa que todos los demás planetas juntos."},{"type":"true_false","question":"Un hexágono tiene seis lados.","answer":"true"},{"type":"short_answer","question":"¿Quién escribió Don Quijote?","answer":"Miguel de Cervantes"}]}"#
        let row: JSONValue = [["id": 1, "kind": "thinking", "detail": "Le preparo un test corto de cultura general."],
                              ["id": 2, "kind": "question", "tool": "start_quiz", "subject": "Cultura general", "detail": .string(quiz)]]
        return (try? AgentsAPI.steps(from: row.data())) ?? []
    }

    private static var sampleSteps: [AgentStep] {
        let rows = """
        [{"id":1,"kind":"thinking","detail":"Primero leo el proyecto Libro para ver dónde se quedó la historia."},
         {"id":2,"kind":"tool","tool":"search_pages","subject":"Libro","detail":"3"},
         {"id":3,"kind":"tool","tool":"read_page","subject":"Capítulo 4"},
         {"id":4,"kind":"tool","tool":"web_search","subject":"vida en un faro en el siglo XIX"},
         {"id":5,"kind":"thinking","detail":"El capítulo 5 debe abrir con la tormenta que anuncié al final del 4."},
         {"id":6,"kind":"tool","tool":"create_page","subject":"Capítulo 5: La tormenta","detail":"42"}]
        """
        return (try? AgentsAPI.steps(from: Data(rows.utf8))) ?? []
    }
}

struct AgentsFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

// MARK: - Chat tools

/// What Jot can do with agents from the chat: make one, list them, start one.
enum AgentChatTools {
    static let create = "create_agent"
    static let list = "list_agents"
    static let run = "run_agent"
    static let names: Set<String> = [create, list, run]

    static let declarations: [JSONValue] = [
        [
            "name": .string(create),
            "description": "Makes an agent: a helper that works on its own on the server, on a schedule or when asked, with the person's notes, the web and code. It can write long work in parts (a whole book, a course, a report), keep notes between runs and ask the person questions. Write its instructions as a full, specific brief in the person's language: the goal, what to read, what to produce and where, the style, and what done looks like. Before making it, agree on the brief with the person unless they already gave it clearly.",
            "parameters": [
                "type": "object",
                "properties": [
                    "name": ["type": "string", "description": "A short name, like “Resumen de noticias”."],
                    "instructions": ["type": "string", "description": "The full brief, in the person's language."],
                    "shape": ["type": "string", "enum": .array(CursorShape.allCases.map { .string($0.rawValue) }), "description": "What its cursor looks like."],
                    "color": ["type": "string", "enum": .array(CursorColor.forAgents.map { .string($0.rawValue) }), "description": "Its color. Pick one none of their agents has."],
                    "every": ["type": "string", "enum": ["never", "hour", "day", "week"], "description": "When it works by itself: never (only when asked), every hour, every day, or on some days of the week."],
                    "at": ["type": "string", "description": "For day or week: the time, HH:MM, in the person's time zone."],
                    "days": ["type": "array", "items": ["type": "integer"], "description": "For week: days 1 (Monday) to 7 (Sunday)."],
                    "project": ["type": "string", "description": "Optional page id: the agent writes only inside that project. Omit to let it write anywhere."],
                    "can_write": ["type": "boolean", "description": "False for an agent that only reads and reports. True by default."],
                    "web": ["type": "boolean", "description": "Whether it may search the web. True by default."],
                    "run_now": ["type": "boolean", "description": "Start its first run right away."],
                ],
                "required": ["name", "instructions"],
            ],
        ],
        [
            "name": .string(list),
            "description": "The person's agents: their ids, names, what each is for, schedules and how their last run went.",
            "parameters": ["type": "object", "properties": ["agent": ["type": "string", "description": "Only this one, by its id or name, with its whole brief and all that it said last."]]],
        ],
        [
            "name": .string(run),
            "description": "Puts one of the person's agents to work now, at its usual task or at what you ask of it. It remembers its own thread with the person, but doesn't see this one: give it what it needs. Its answer comes to this thread by itself when it ends, and you'll have it with their next message; with wait you get it now, to go on with it.",
            "parameters": [
                "type": "object",
                "properties": [
                    "agent": ["type": "string", "description": "The agent's id or name."],
                    "request": ["type": "string", "description": "What to do this time, whole and clear, in the person's language. Without it, its usual task."],
                    "wait": ["type": "boolean", "description": "Only when the rest of this request needs what it brings."],
                ],
                "required": ["agent"],
            ],
        ],
    ]

    /// How long its answer is waited for, when the work goes on with it.
    static let patience = 180.0

    /// An agent's answer, for whoever put it to work.
    static func told(_ run: AgentRun?, of agent: Agent) -> JSONValue {
        guard let run else { return ["error": .string("Nothing is known of “\(agent.name)”: it couldn't be followed.")] }
        switch run.status {
        case .done: return ["agent": .string(agent.name), "answer": .string(String(AgentText.clean(run.summary ?? "").prefix(6_000))), "note": "Its answer isn't in this thread: tell the person what matters of it."]
        case .failed, .stopped: return ["agent": .string(agent.name), "error": .string(run.status == .stopped ? "It was stopped." : AgentText.trouble(run.error))]
        case .waiting where !run.isWithApp: return ["agent": .string(agent.name), "note": "It has asked the person something and waits for their answer in its own thread: tell them so in a line. What it brings will come to this thread."]
        case .queued, .running, .waiting: return ["agent": .string(agent.name), "note": "It's still at it: tell the person so in a line. What it brings will come to this thread by itself."]
        }
    }

    @MainActor
    static func perform(_ name: String, _ args: JSONValue, on stage: AgentStage?) async -> JSONValue {
        let store = AgentsStore.shared
        do {
            switch name {
            case create:
                let every = args["every"]?.stringValue ?? "never"
                var schedule: AgentSchedule?
                if let kind = AgentSchedule.Every(rawValue: every) {
                    schedule = AgentSchedule(
                        every: kind,
                        at: kind == .hour ? nil : AgentSchedule.time(args["at"]?.stringValue) ?? "08:00",
                        days: kind == .week ? (args["days"]?.arrayValue?.compactMap(\.intValue) ?? [1]) : nil,
                        timeZone: TimeZone.current.identifier
                    )
                }
                let agent = Agent(
                    name: args["name"]?.stringValue ?? "",
                    icon: CursorLook(CursorShape(rawValue: args["shape"]?.stringValue ?? "") ?? .drop, CursorColor(rawValue: args["color"]?.stringValue ?? "") ?? .blue).mark,
                    instructions: args["instructions"]?.stringValue ?? "",
                    schedule: schedule,
                    canWrite: args["can_write"]?.boolValue ?? true,
                    writeRoot: args["project"]?.stringValue.flatMap(UUID.init(uuidString:)),
                    web: args["web"]?.boolValue ?? true
                )
                let saved = try await store.save(agent, isNew: true)
                var answer: [String: JSONValue] = ["ok": true, "id": .string(saved.id.uuidString), "name": .string(saved.name)]
                if let next = saved.nextRunAt { answer["next_run"] = .string(next.formatted(date: .abbreviated, time: .shortened)) }
                if args["run_now"]?.boolValue == true {
                    let run = try await store.start(saved, fromChat: true)
                    if let stage { store.lead(saved, run: run, on: stage, isBeside: true) }
                    answer["run"] = .string(run.uuidString)
                }
                answer["note"] = "The person has it in front, a tap away: say in a line that it's ready and what it will do, and when."
                return .object(answer)
            case list:
                await store.refresh()
                let one = args["agent"]?.stringValue.flatMap { $0.isEmpty ? nil : store.agent(named: $0) }
                return .object(["agents": .array((one.map { [$0] } ?? store.agents).map { agent in
                    var row: [String: JSONValue] = [
                        "id": .string(agent.id.uuidString), "name": .string(agent.name),
                        "instructions": .string(agent.isNew ? "(None yet: what it's first told is what it's for.)" : String(agent.instructions.prefix(one == nil ? 220 : 8_000))),
                        "schedule": .string(AgentText.schedule(agent.schedule)),
                    ]
                    if let run = store.latest[agent.id] {
                        row["last_run"] = .string(run.status.rawValue)
                        if let summary = run.summary { row["last_summary"] = .string(String(AgentText.clean(summary).prefix(one == nil ? 300 : 6_000))) }
                        if let error = run.error { row["last_error"] = .string(error) }
                    }
                    return .object(row)
                })])
            case run:
                if store.agents.isEmpty { await store.refresh() }
                guard let agent = store.agent(named: args["agent"]?.stringValue ?? "") else {
                    return ["error": "There's no agent by that name. Call list_agents to see them."]
                }
                let run = try await store.start(agent, request: args["request"]?.stringValue ?? "", fromChat: true)
                if let stage { store.lead(agent, run: run, on: stage, isBeside: true) }
                return ["ok": true, "id": .string(agent.id.uuidString), "run": .string(run.uuidString), "note": .string("“\(agent.name)” is at it. What it brings will come to this thread by itself: say in a line that it's on its way, without making it up.")]
            default:
                return ["error": "Unknown tool."]
            }
        } catch {
            return ["error": .string(AgentsStore.message(error))]
        }
    }
}

/// Words about agents, shared by the screens and the chat.
enum AgentText {
    /// Without the marks a web search leaves in its words: OpenAI's (private-use characters around
    /// "cite" and ids) and Meta's (\u{3010}591\u{2020}L5-L6\u{3011}).
    static func clean(_ text: String) -> String {
        var out = text.replacingOccurrences(of: "\u{E200}[^\u{E201}]*\u{E201}", with: "", options: .regularExpression)
        out = out.replacingOccurrences(of: "[\u{E200}-\u{E2FF}]", with: "", options: .regularExpression)
        out = out.replacingOccurrences(of: "[ \t]*\u{3010}[^\u{3010}\u{3011}\n]*\u{2020}[^\u{3010}\u{3011}\n]*\u{3011}", with: "", options: .regularExpression)
        return out.replacingOccurrences(of: " {2,}", with: " ", options: .regularExpression)
    }

    /// Why a run couldn't end, for the person: what a model's maker says is for whoever fixes it.
    static func trouble(_ error: String?) -> String {
        guard let error, !error.isEmpty else { return String(localized: "Couldn't finish") }
        guard ["OpenAI:", "Meta:", "Claude:"].contains(where: error.hasPrefix) else { return error }
        let words = error.lowercased()
        if ["credit", "billing", "quota"].contains(where: words.contains) { return String(localized: "This model has run out of credit. Pick another in Settings › Agents.") }
        return String(localized: "The model couldn't do this. Try again, or pick another in Settings › Agents.")
    }

    static func schedule(_ schedule: AgentSchedule?) -> String {
        guard let schedule else { return String(localized: "Only when you ask") }
        switch schedule.every {
        case .hour:
            return String(localized: "Every hour")
        case .day:
            return String(localized: "Every day at \(schedule.at ?? "08:00")")
        case .week:
            let symbols = Calendar.current.shortWeekdaySymbols
            // 1 is Monday; the calendar's symbols start on Sunday.
            let days = (schedule.days ?? []).sorted().map { symbols[$0 % 7] }.joined(separator: ", ")
            return String(localized: "\(days) at \(schedule.at ?? "08:00")")
        }
    }

    static func status(_ run: AgentRun) -> String {
        switch run.status {
        case .queued: String(localized: "Starting…")
        case .running: String(localized: "Working…")
        case .waiting: String(localized: "Waiting for your answer")
        case .done: run.summary.map { String($0.prefix(140)) } ?? String(localized: "Done")
        case .failed: String(localized: "Couldn't finish")
        case .stopped: String(localized: "Stopped")
        }
    }

    /// Whether a tool changes something.
    static func writes(_ tool: String?) -> Bool {
        ["append_to_page", "replace_page_content", "write_document", "write_presentation", "add_task", "complete_task", "make_smart_folder", "set_reminder", "save_link"].contains(tool ?? "")
            || AssistantTools.writingTools.contains(tool ?? "")
    }

    /// Whether a tool makes something new, as the + does.
    static func makes(_ tool: String?) -> Bool {
        ["create_page", "add_task", "create_task", "make_folder", "make_spreadsheet", "create_database", "make_smart_folder", "save_link", "make_document", "make_presentation", "make_board", "write_document", "write_presentation"].contains(tool ?? "")
    }

    /// What it's doing, short, for its cursor.
    static func line(_ step: AgentStep) -> String? {
        guard step.tool != nil else { return nil }
        return doing(step).trimmingCharacters(in: CharacterSet(charactersIn: "…"))
    }

    /// What it's doing, said as it happens, for the live line.
    static func doing(_ step: AgentStep) -> String {
        let subject = step.subject ?? ""
        switch step.tool ?? "" {
        case "search_pages": return String(localized: "Searching your notes for “\(subject)”…")
        case "recent_pages": return String(localized: "Looking at your recent pages…")
        case "read_page": return String(localized: "Reading “\(subject)”…")
        case "open_tasks": return String(localized: "Checking your to-dos…")
        case "create_page": return String(localized: "Writing “\(subject)”…")
        case "append_to_page": return String(localized: "Adding to “\(subject)”…")
        case "replace_page_content": return String(localized: "Rewriting “\(subject)”…")
        case "rename_page": return String(localized: "Renaming a page…")
        case "add_task": return String(localized: "Adding a to-do…")
        case "complete_task": return String(localized: "Checking off a to-do…")
        case "remember", "forget", Known.tool: return String(localized: "Taking a note…")
        case "web_search": return subject.isEmpty ? String(localized: "Searching the web…") : String(localized: "Searching the web for “\(subject)”…")
        case "code": return String(localized: "Running code…")
        case "project_tree": return String(localized: "Looking over your pages…")
        case "read_link": return String(localized: "Reading a web page…")
        case "list_agents": return String(localized: "Looking over your agents…")
        case "create_image": return String(localized: "Painting a picture…")
        case "create_agent": return String(localized: "Making a new agent…")
        case "message_agent": return String(localized: "Handing work to another agent…")
        case "check_agent": return String(localized: "Checking on another agent…")
        case "update_task": return String(localized: "Changing a to-do…")
        case "move_page": return String(localized: "Moving a page…")
        case "trash_page": return String(localized: "Moving a page to the trash…")
        case "update_myself": return String(localized: "Getting ready for the job…")
        case "set_my_schedule": return String(localized: "Setting when it works…")
        case "create_task": return String(localized: "Adding a to-do…")
        case "make_folder", "make_smart_folder", "make_spreadsheet", "create_database", "make_presentation", "write_presentation": return String(localized: "Making “\(subject)”…")
        case "make_document", "write_document": return String(localized: "Writing “\(subject)”…")
        case "make_board": return String(localized: "Drawing on a board…")
        case "set_paper": return String(localized: "Setting the paper of a document…")
        case "edit_slides": return String(localized: "Changing slides…")
        case "set_look", "set_favorite", "place_page", "duplicate_page", "restore_page", "remove_smart_folder", "list_library", "list_trash": return String(localized: "Putting your pages in order…")
        case "read_sheet", "write_cells", "add_chart", "add_rows", "update_rows", "add_property", "rename_property", "set_view", "delete_rows": return String(localized: "Working on a table…")
        case "spread_late": return String(localized: "Finding room for what's overdue…")
        case "open_place": return String(localized: "Taking you there…")
        case "look_at_screen": return String(localized: "Looking at your screen…")
        case "find_places": return String(localized: "Looking on the map…")
        case "where_they_are": return String(localized: "Seeing where you are…")
        case "read_blocks": return String(localized: "Reading a page…")
        case "edit_block", "insert_blocks", "delete_blocks", "move_blocks", "replace_text": return String(localized: "Changing a page…")
        case "set_reminder": return String(localized: "Changing a to-do…")
        case "read_document": return String(localized: "Reading a document…")
        case "read_project", "read_file": return String(localized: "Reading the project…")
        case "write_file": return String(localized: "Writing “\(subject)”…")
        case "check_web": return String(localized: "Trying the page…")
        case "place_image": return String(localized: "Putting the picture in its place…")
        case "save_link": return String(localized: "Saving a web page…")
        case "use_browser", "sign_in": return String(localized: "On the web…")
        case "show_results": return String(localized: "Putting together what it found…")
        case "work_together": return String(localized: "Sharing out the work…")
        case "update_agent", "stop_agent", "delete_agent": return String(localized: "Seeing to an agent…")
        case "press_button": return String(localized: "Pressing “\(step.args?["button"]?.stringValue ?? subject)”…")
        case "publish_page": return String(localized: "Publishing a page…")
        case "read_comments", "add_comment": return String(localized: "Looking at the comments…")
        case let name: return JotCraft.doing(name, step.args ?? [:], nil).map { $0 + "…" } ?? String(localized: "Working…")
        }
    }

    /// The same thing done several times in a row, said once.
    static func several(_ step: AgentStep, _ count: Int) -> String {
        switch step.tool ?? "" {
        case "read_page": String(localized: "Read \(count) pages")
        case "search_pages": String(localized: "Searched your notes \(count) times")
        case "web_search": String(localized: "Searched the web \(count) times")
        case "read_link": String(localized: "Read \(count) web pages")
        default: String(localized: "Looked over your pages")
        }
    }

    static func tool(_ step: AgentStep) -> String {
        let subject = step.subject ?? ""
        switch step.tool ?? "" {
        case "search_pages": return String(localized: "Searched your notes for “\(subject)”")
        case "recent_pages": return String(localized: "Looked at your recent pages")
        case "read_page": return String(localized: "Read “\(subject)”")
        case "open_tasks": return String(localized: "Checked your to-dos")
        case "create_page": return String(localized: "Created “\(subject)”")
        case "append_to_page": return String(localized: "Added to “\(subject)”")
        case "replace_page_content": return String(localized: "Rewrote “\(subject)”")
        case "rename_page": return String(localized: "Renamed a page to “\(subject)”")
        case "add_task": return String(localized: "Added the to-do “\(subject)”")
        case "complete_task": return String(localized: "Checked off “\(subject)”")
        case Known.tool: return String(localized: "Noted something about you")
        case "remember": return String(localized: "Remembered: \(subject)")
        case "forget": return String(localized: "Forgot: \(subject)")
        case "web_search": return subject.isEmpty ? String(localized: "Searched the web") : String(localized: "Searched the web for “\(subject)”")
        case "code": return String(localized: "Ran code")
        case "project_tree": return subject.isEmpty ? String(localized: "Looked over your pages") : String(localized: "Looked over “\(subject)”")
        case "read_link": return String(localized: "Read the page “\(subject)”")
        case "list_agents": return String(localized: "Looked over your agents")
        case "create_image": return String(localized: "Made a picture")
        case "create_agent": return String(localized: "Made the agent “\(subject)”")
        case "message_agent": return String(localized: "Asked “\(subject)” to work on it")
        case "check_agent": return String(localized: "Checked on “\(subject)”")
        case "update_task": return subject.isEmpty ? String(localized: "Changed a to-do") : String(localized: "Changed the to-do “\(subject)”")
        case "move_page":
            let into = step.detail ?? ""
            return into.isEmpty ? String(localized: "Moved “\(subject)” to the top") : String(localized: "Moved “\(subject)” into “\(into)”")
        case "trash_page": return String(localized: "Moved “\(subject)” to the trash")
        case "update_myself": return String(localized: "Became “\(subject)”")
        case "set_my_schedule": return subject == "never" ? String(localized: "Works only when you ask") : String(localized: "Set itself to work on its own")
        case "create_task": return String(localized: "Added the to-do “\(subject)”")
        case "make_folder", "make_smart_folder", "make_spreadsheet", "create_database", "make_document", "make_presentation", "write_document", "write_presentation": return String(localized: "Created “\(subject)”")
        case "make_board": return subject.isEmpty ? String(localized: "Drew on a board") : String(localized: "Drew “\(subject)”")
        case "set_paper": return String(localized: "Set the paper of a document")
        case "edit_slides": return String(localized: "Changed a presentation")
        case "list_library", "list_trash": return String(localized: "Looked over your pages")
        case "set_look": return String(localized: "Gave a page a new look")
        case "set_favorite", "place_page", "duplicate_page", "restore_page", "remove_smart_folder": return String(localized: "Put your pages in order")
        case "read_sheet": return String(localized: "Read a spreadsheet")
        case "write_cells", "add_chart": return String(localized: "Worked on a spreadsheet")
        case "add_rows", "update_rows", "add_property", "rename_property", "set_view", "delete_rows": return String(localized: "Worked on a database")
        case "spread_late": return String(localized: "Gave what was overdue a new day")
        case "open_place": return String(localized: "Took you there")
        case "look_at_screen": return String(localized: "Looked at your screen")
        case "find_places": return String(localized: "Looked on the map for “\(step.args?["what"]?.stringValue ?? subject)”")
        case "where_they_are": return String(localized: "Saw where you are")
        case "read_blocks": return String(localized: "Read a page")
        case "edit_block", "insert_blocks", "delete_blocks", "move_blocks", "replace_text": return String(localized: "Changed a page")
        case "set_reminder": return String(localized: "Changed a to-do")
        case "read_document": return String(localized: "Read a document")
        case "read_project", "read_file": return String(localized: "Read the project")
        case "write_file": return String(localized: "Wrote “\(subject)”")
        case "check_web": return String(localized: "Tried the page")
        case "place_image": return String(localized: "Put the picture in its place")
        case "save_link": return String(localized: "Saved a web page")
        case "use_browser":
            switch step.args?["action"]?.stringValue {
            case "open": return String(localized: "Opened \(BrowserAddress.site(BrowserAddress.url(step.args?["address"]?.stringValue ?? "")))")
            case "search": return String(localized: "Searched the web for “\(step.args?["text"]?.stringValue ?? "")”")
            default: return String(localized: "Used the page")
            }
        case "sign_in": return String(localized: "Signed in")
        case "show_results": return String(localized: "Showed what it found")
        case "work_together": return String(localized: "Shared out the work")
        case "update_agent", "stop_agent", "delete_agent": return String(localized: "Saw to an agent")
        case "press_button": return String(localized: "Pressed “\(step.args?["button"]?.stringValue ?? subject)”")
        case "publish_page": return String(localized: "Published a page")
        case "read_comments": return String(localized: "Read the comments")
        case "add_comment": return String(localized: "Left a comment")
        case let name: return JotCraft.done(name, step.args ?? [:]) ?? String(localized: "Worked on it")
        }
    }
}
