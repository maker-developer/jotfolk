import AVFoundation
import Observation
import SwiftData
import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// What was said on a call, as its line in the thread keeps it.
struct CallNote: Codable, Hashable, Sendable {
    struct Line: Codable, Hashable, Sendable, Identifiable {
        var id = UUID()
        var isPerson: Bool
        var text: String
    }
    var seconds: Int
    var lines: [Line]

    /// As an AI is told it, a line each.
    var told: String { Self.told(lines) }
    static func told(_ lines: some Sequence<Line>) -> String { lines.map { ($0.isPerson ? "They: " : "You: ") + $0.text }.joined(separator: "\n") }
}

/// Calling Jot, or any of the person's agents (beta). Two of them take part: the voice, which listens
/// and talks at once, and the agent of always, with its tools and its hands in the app. The voice hands
/// over whatever has to be done or looked up, it's done in the thread where the person can see it, and
/// the voice tells how it went.
///
/// A line with the server lasts about two minutes and a half. Before one ends the next is opened, with
/// what's been said, and the call goes over to it in a silence: to the person it's one call.
@MainActor
@Observable
final class JotCall {
    static let shared = JotCall()

    enum Phase: Equatable { case none, connecting, live, ended(String) }

    private(set) var phase = Phase.none
    /// Whether the server lets one call now, and the seconds left of today.
    private(set) var isAvailable = false
    private(set) var remaining = 0
    /// Who's called.
    private(set) var who = AgentStage.jot
    /// The drop is open, with everything a call needs.
    var isExpanded = false
    /// Where the bubble with their name is in each thread, in the window: the drop comes out of it.
    var bubbles: [UUID: CGRect] = [:]
    var bubble: CGRect? { bubbles[who] }
    /// How wide the bar of each thread is, when that isn't the whole screen (the side panel).
    var rooms: [UUID: CGFloat] = [:]
    var room: CGFloat? { rooms[who] }
    enum Side { case left, right }
    /// Thrown to a side of the screen, the drop stands there, narrow and upright; and how far down, from 0 to 1.
    var side: Side?
    var sideHeight: CGFloat = 0.42
    /// The drop is out, and stands where the bubble was unless it's at a side.
    var isDropOut = false
    var holdsBubble: Bool { isDropOut && side == nil }
    private(set) var isMuted = false
    private(set) var isOnSpeaker = true
    /// How loud each is, from 0 to 1.
    private(set) var voice = 0.0
    private(set) var person = 0.0
    private(set) var isJotTalking = false
    private(set) var isPersonTalking = false
    /// The thread's own is on something the voice handed over.
    private(set) var isWorking = false
    private(set) var lines: [CallNote.Line] = []
    private(set) var began: Date?

    var isOn: Bool { phase == .connecting || phase == .live }
    func isOn(with id: UUID) -> Bool { isOn && who == id }
    var partner: Partner? { window?.partner(who) }
    @ObservationIgnored weak var window: AppModel?

    @ObservationIgnored private var audio: CallAudio?
    @ObservationIgnored private var line: CallLine?
    @ObservationIgnored private var running: Task<Void, Never>?
    /// The next line, on its way in, and when to look for it.
    @ObservationIgnored private var next: CallLine?
    @ObservationIgnored private var crossing: Task<Void, Never>?
    @ObservationIgnored private var changing: Task<Void, Never>?
    @ObservationIgnored private var door = CallLine.Door.one
    /// Which line it's on, from the first: what was handed over on one before is told on this one as news.
    @ObservationIgnored private var crossed = 0
    @ObservationIgnored private var handedOn: [String: Int] = [:]
    @ObservationIgnored private var work: Task<Void, Never>?
    /// What they've asked for while it was on something else, in order: each is done and told in its turn.
    @ObservationIgnored private var toDo: [String] = []
    @ObservationIgnored private var context: ModelContext?
    /// Jot's voice is thrown away from when they talk over it until it answers again.
    @ObservationIgnored private var isHushed = false
    /// What they're saying now, as it's heard.
    @ObservationIgnored private var hearing: UUID?
    @ObservationIgnored private var saying: UUID?
    @ObservationIgnored private var lastEnds: [UUID: (at: Date, lines: [CallNote.Line])] = [:]
    @ObservationIgnored private var interruption: (any NSObjectProtocol)?
    /// What the voice has to be told, waiting for it to have the turn.
    @ObservationIgnored private var outbox: [Word] = []
    @ObservationIgnored private var lastWord: (word: Word, tries: Int)?
    /// The voice is answering, or about to: until when that's believed without hearing from it.
    @ObservationIgnored private var busyUntil: Date?
    @ObservationIgnored private var posting: Task<Void, Never>?
    /// What the app needs a yes for, and whether they've heard it asked.
    @ObservationIgnored private var consent: (permission: AssistantPermissionRequest, isAsked: Bool)?
    /// The words that were just taken as an answer to that.
    @ObservationIgnored private var takenAnswer: (at: Date, isYes: Bool, words: String)?
    /// What they've just said was for another assistant in the room: the voice's answer to it isn't heard.
    @ObservationIgnored private var isForAnother = false
    /// What it's doing and what it answers, as the voice is told it.
    @ObservationIgnored private var news = CallNews()
    @ObservationIgnored private var told = CallAnswer()
    /// When they last finished saying something, and which line of theirs has come whole.
    @ObservationIgnored private var saidAt = Date.distantPast
    @ObservationIgnored private var wholeLine: UUID?
    /// The last line of theirs that was handed over, so the same words aren't seen to twice.
    @ObservationIgnored private var handedLine: UUID?
    /// Where they were in the app when the voice was last told.
    @ObservationIgnored private var place = ""
    /// The voice is in the middle of an answer, and when it began its last one.
    @ObservationIgnored private var isReplying = false
    @ObservationIgnored private var replied = Date.distantPast
    /// Its goodbye, after which it hangs up.
    @ObservationIgnored private var leaving: Task<Void, Never>?
    /// Since when nobody says nor does anything.
    @ObservationIgnored private var quietSince = Date.now
    @ObservationIgnored private var beating: Task<Void, Never>?
    @ObservationIgnored private var clocked = Date.distantPast
    /// When what it has said will have been heard, by how long it is.
    @ObservationIgnored private var heardTill = Date.distantPast

    // MARK: Whether one can

    func look() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-callDemo") { isAvailable = true; remaining = CallLine.daily; return }
        #endif
        guard !isOn, let token = try? await CloudAccount.shared.accessToken(), let standing = await CallLine.standing(token) else { return }
        isAvailable = standing.isAvailable
        remaining = standing.remaining
    }

    // MARK: Calling

    func start(with id: UUID = AgentStage.jot, in app: AppModel, context: ModelContext) {
        if isOn {
            guard who != id else { return }
            // One at a time: the one before is said goodbye to.
            hangUp()
        }
        VoiceSamples.shared.stop()
        MeetingRecorder.shared.giveWay()
        who = id
        window = app
        self.context = context
        lines = []
        voice = 0
        person = 0
        isExpanded = false
        side = nil
        isMuted = false
        isOnSpeaker = true
        isWorking = false
        isHushed = false
        hearing = nil
        saying = nil
        began = nil
        next = nil
        crossed = 0
        handedOn = [:]
        toDo = []
        door = .one
        outbox = []
        lastWord = nil
        busyUntil = nil
        consent = nil
        takenAnswer = nil
        isForAnother = false
        handedLine = nil
        news = CallNews()
        told = CallAnswer()
        saidAt = .distantPast
        wholeLine = nil
        place = ""
        isReplying = false
        replied = .distantPast
        clocked = .distantPast
        withAnimation(Theme.Motion.standard) { phase = .connecting }
        running = Task { await run() }
    }

    func hangUp() { end(nil) }

    func toggleMute() {
        isMuted.toggle()
        audio?.mute(isMuted)
    }

    func toggleSpeaker() {
        isOnSpeaker.toggle()
        audio?.useSpeaker(isOnSpeaker)
    }

    private func run() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-callDemo"), CallLine.pretend == nil { return await demo() }
        #endif
        guard await AVAudioApplication.requestRecordPermission() else { return end(String(localized: "Allow the microphone for Jotfolk in Settings.")) }
        guard remaining > 0 else { return end(Self.words(.limit)) }
        guard phase == .connecting else { return }
        await join(goesOn: false)
    }

    private func token() async -> String? {
        #if DEBUG
        if CallLine.pretend != nil { return "pretend" }
        #endif
        return try? await CloudAccount.shared.accessToken()
    }

    /// Opens a line and stays on it till it ends. The first begins the call; the others take it over
    /// from the one before.
    private func join(goesOn: Bool) async {
        // The server may need a moment to make room, right after another call above all.
        for attempt in 0..<8 {
            guard isOn, !Task.isCancelled else { return }
            guard let token = await token() else { return leave(nil, .unavailable) }
            let new = CallLine(token: token, door: door), known = lines.count
            next = new
            var life = 0
            do {
                for try await said in new.open(opening(goesOn: goesOn)) {
                    guard isOn, new === next || new === line else { return new.close() }
                    if new === line { take(said); continue }
                    switch said["type"]?.stringValue {
                    case "relay.life": life = said["seconds"]?.intValue ?? 0
                    case "relay.time": remaining = said["remaining"]?.intValue ?? remaining
                    case "session.created":
                        if goesOn { await cross(to: new, known: known, life: life) } else {
                            guard answer(on: new) else { return }
                            watch(life)
                        }
                    default: break
                    }
                }
                if new === line { return leave(new, nil) }
                if new !== next { return }
            } catch {
                let why = error as? CallLine.End ?? .lost
                if new === line { return leave(new, why) }
                guard new === next, isOn else { return }
                guard why == .again || (goesOn && why == .lost), attempt < 7 else { return leave(nil, why) }
                door = door.next
                try? await Task.sleep(for: .seconds(goesOn ? 1.5 : 3))
            }
        }
        leave(nil, .unavailable)
    }

    /// The first line is in: the call begins.
    private func answer(on new: CallLine) -> Bool {
        let audio = CallAudio(
            onHeard: { [weak self] sound, level in Task { @MainActor in self?.heard(sound, level) } },
            onSpoken: { [weak self] level, isMore in Task { @MainActor in self?.spoken(level, isMore) } }
        )
        do { try audio.start() } catch {
            end(String(localized: "The microphone is busy: \(error.localizedDescription)"))
            return false
        }
        self.audio = audio
        line = new
        next = nil
        begin()
        return true
    }

    /// Looks for the next line some time before this one ends.
    private func watch(_ life: Int) {
        changing?.cancel()
        lineBegan = .now
        guard life > 0 else { return }
        changing = Task {
            try? await Task.sleep(for: .seconds(max(Double(life) - Self.early, 1)))
            guard !Task.isCancelled else { return }
            lineEnds = .now.addingTimeInterval(Self.early)
            change()
        }
    }

    private static let early = 26.0
    @ObservationIgnored private var lineEnds: Date?
    @ObservationIgnored private var lineBegan = Date.distantPast

    private func change() {
        // With the day's time about to end, this line is the last.
        guard phase == .live, crossing == nil, leaving == nil, remaining > 5 else { return }
        door = door.next
        crossing = Task {
            await join(goesOn: true)
        }
    }

    /// Nobody is talking nor about to.
    private var isQuiet: Bool { !isPersonTalking && !isJotTalking && !isAsking && outbox.isEmpty && busyUntil.map { $0 < .now } ?? true }

    /// The new line is ready: the call goes over to it in the first silence, or when the old one can't
    /// wait any more.
    private func cross(to new: CallLine, known: Int, life: Int) async {
        while isOn, line != nil, !isQuiet, lineEnds.map({ $0.timeIntervalSinceNow > 4 }) ?? false { try? await Task.sleep(for: .milliseconds(120)) }
        guard isOn, new === next else { return }
        let old = line
        line = new
        next = nil
        crossed += 1
        crossing = nil
        lineEnds = nil
        busyUntil = nil
        lastWord = nil
        isHushed = false
        isReplying = false
        hearing = nil
        saying = nil
        clocked = .distantPast
        old?.close()
        // What was said while it was coming in, which it doesn't know.
        let missed = CallNote.told(lines.dropFirst(known))
        if !missed.isEmpty { new.send(["type": "tell", "text": .string("A moment ago, on this same call, this was said too:\n\(missed.suffix(1_500))")]) }
        watch(life)
        post(after: 0.4)
        #if DEBUG
        print("CALL~ line \(crossed + 1) for \(life) s")
        #endif
    }

    /// A line has ended, or couldn't be had.
    private func leave(_ gone: CallLine?, _ why: CallLine.End?) {
        guard isOn else { return }
        if gone == nil {
            crossing = nil
            next = nil
            // The one it's on goes on till its own end, with nowhere to go after.
            if line != nil { return }
            return end(Self.words(why ?? .lost))
        }
        line = nil
        if leaving != nil { return end(nil) }
        // It ended before the next was in, or was cut off: the call waits for it a moment.
        if phase == .live, why == .long || why == .lost, lineBegan.timeIntervalSinceNow < -8 {
            if crossing == nil { change() }
            if crossing != nil { return }
        }
        end(why.map(Self.words))
    }

    /// Who's calling and where from. The last call goes on if it was a moment ago.
    private func opening(goesOn: Bool) -> JSONValue {
        let date = Date.now.formatted(.written.weekday(.wide).day().month(.wide).year().hour().minute())
        var about = ["It's \(date), \(TimeZone.current.identifier). Their device is in \(Locale.current.identifier(.bcp47))."]
        if !AppSense.person.isEmpty { about.append(AppSense.person) }
        let known = Known.shared.inWords(within: 1_200)
        if !known.isEmpty { about.append(known) }
        let partner = partner
        if partner?.isJot == true, !AppSense.jot.isEmpty { about.append(AppSense.jot) }
        about.append(Self.reach)
        if let app = window, let context {
            place = AppSense.describe(app, PageRepository(context: context))
            about.append("In the app they're " + place)
            about.append(clock)
            if partner?.isWorking == true { about.append(goesOn ? "You're at work on something they've asked on this call: \(partner?.asked ?? "")" : "You're already at work on something they asked in writing.") }
            if let agent = partner?.agent {
                if let run = AgentsStore.shared.latest[agent.id], let said = run.summary { about.append("The last thing you did: \(AgentText.clean(said).prefix(500))") }
                if !agent.memory.isEmpty { about.append("What you remember: " + agent.memory.suffix(8).joined(separator: " · ").prefix(800)) }
            }
        }
        let before = goesOn ? lines : lastEnds[who].flatMap { $0.at.timeIntervalSinceNow > -1_800 ? $0.lines : nil } ?? []
        var opening: [String: JSONValue] = [
            "type": "call.start", "voice": .string((partner?.voice ?? .jot(inSpanish: Self.isSpanish)).rawValue), "about": .string(about.joined(separator: "\n")),
            "goes_on": .bool(goesOn), "hops": true, "who": .string(partner?.name ?? Crew.jotName),
            "history": .array(before.suffix(goesOn ? 60 : 30).map { ["role": .string($0.isPerson ? "user" : "assistant"), "text": .string($0.text)] }),
        ]
        if let agent = partner?.agent, !agent.isNew { opening["task"] = .string(String(agent.instructions.prefix(1_400))) }
        return .object(opening)
    }

    private static var isSpanish: Bool { CallVoice.isSpanish }

    /// What the voice can't do, so that it doesn't say it has.
    private static let reach = "You live inside Jotfolk: you can't see nor touch anything outside it, not the lights, the TV, the music, other apps or the phone itself. What they say to Siri, Alexa, Google or somebody else in the room isn't for you: don't answer it. Never say that something is done, sent or changed unless a result you've been given says so."

    private func begin() {
        began = .now
        withAnimation(Theme.Motion.standard) { phase = .live }
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = true
        interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            // A real call came in: this one gives way.
            guard note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor in self?.hangUp() }
        }
        #endif
        beat()
        let isBack = lastEnds[who].map { $0.at.timeIntervalSinceNow > -1_800 } ?? false
        say(.init(text: isBack ? "They've called you back." : "They've just called you\(Self.isSpanish ? ", in Spanish" : ""). Say hello."))
    }

    private func end(_ why: String?) {
        guard isOn else { return }
        running?.cancel()
        crossing?.cancel()
        changing?.cancel()
        posting?.cancel()
        beating?.cancel()
        leaving?.cancel()
        leaving = nil
        crossing = nil
        lineEnds = nil
        line?.close()
        next?.close()
        audio?.stop()
        line = nil
        next = nil
        audio = nil
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        interruption = nil
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        #endif
        let said = lines.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if let began, !said.isEmpty {
            lastEnds[who] = (.now, said)
            // What was still to do is done after hanging up, in its thread.
            if let partner, let context {
                if !toDo.isEmpty { partner.ask(toDo.joined(separator: "\n"), said: "", context: context) }
            }
            toDo = []
            partner?.keep(CallNote(seconds: max(Int(Date.now.timeIntervalSince(began)), 1), lines: said))
        }
        voice = 0
        person = 0
        isJotTalking = false
        isPersonTalking = false
        withAnimation(Theme.Motion.standard) { phase = why.map { .ended($0) } ?? .none }
        isExpanded = false
        if why != nil {
            // To say why, it needs its place.
            side = nil
            Task {
                try? await Task.sleep(for: .seconds(4))
                if case .ended = phase { withAnimation(Theme.Motion.standard) { phase = .none } }
            }
        }
        Task { try? await Task.sleep(for: .seconds(1)); await look() }
    }

    func dismissEnd() { if case .ended = phase { withAnimation(Theme.Motion.standard) { phase = .none } } }

    private static func words(_ end: CallLine.End) -> String {
        switch end {
        case .limit: String(localized: "That's all for today. Tomorrow we talk more.")
        case .long: String(localized: "The call was lost. Call again and we go on.")
        case .busy: String(localized: "The last call is still closing. Try in a moment.")
        case .unavailable, .again: String(localized: "Calls aren't available right now.")
        case .lost: String(localized: "The call was lost. Call again and we go on.")
        }
    }

    // MARK: Time and hanging up

    /// How long they've been talking, as the voice is told it.
    private var clock: String {
        let lasted = Duration.seconds(began.map { max(Int(Date.now.timeIntervalSince($0)), 0) } ?? 0).formatted(.time(pattern: .minuteSecond))
        return "Clock: it's \(Date.now.formatted(date: .omitted, time: .shortened)), \(lasted) (minutes:seconds) into this call, \(max(remaining / 60, 0)) minutes of calls left today."
    }

    /// The voice has no clock of its own, nor sees where they go in the app: it's told without a word, when
    /// they begin to speak and every few seconds, so what it answers is always of now.
    private func tellTime(after seconds: Double) {
        guard phase == .live, let line, clocked.timeIntervalSinceNow < -seconds else { return }
        clocked = .now
        var now = clock
        if let app = window, let context {
            let here = AppSense.describe(app, PageRepository(context: context))
            if here != place {
                place = here
                now += " They've moved in the app: now they're " + here
            }
        }
        line.send(["type": "tell", "text": .string("\(now) (Only if they ask.)")])
    }

    /// Written in its thread during the call: the voice knows of it, and doesn't ask for it to be done twice.
    func wrote(_ words: String, to id: UUID) {
        guard phase == .live, who == id, !words.isEmpty else { return }
        quietSince = .now
        line?.send(["type": "tell", "text": .string("They've just written this in the app's thread, instead of saying it: “\(words.prefix(600))”. It's being seen to there already: don't delegate it, and only speak of it if they do.")])
    }

    /// With nobody there it isn't left open, spending the minutes of the day.
    private static let silence = 45.0

    private func beat() {
        beating?.cancel()
        quietSince = .now
        beating = Task {
            while !Task.isCancelled, phase == .live {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, phase == .live else { return }
                // While it talks or does what they've asked, they're only listening or waiting.
                // The sound can change hands while it talks (headphones, the start of a call), and then nobody
                // says that it's over.
                if isJotTalking, heardTill.timeIntervalSinceNow < -1.5 { spoken(0, false) }
                let isAnswering = isReplying && replied.timeIntervalSinceNow > -45
                if isJotTalking || isAnswering || (isWorking && consent == nil) || !outbox.isEmpty || line == nil { quietSince = .now }
                if !isPersonTalking, !isReplying { tellTime(after: 15) }
                guard leaving == nil, quietSince.timeIntervalSinceNow <= -Self.silence else { continue }
                #if DEBUG
                print("CALL. nobody there")
                #endif
                say(Word(text: "Nobody has said a word for \(Int(Self.silence)) seconds: they aren't there any more. Say goodbye.", ends: true))
                leave(saying: String(localized: "I hung up because I couldn't hear you."), afterNewReply: true)
            }
        }
    }

    /// Hangs up when its goodbye has been heard whole, or in a moment if it doesn't come.
    private func leave(saying why: String? = nil, afterNewReply: Bool) {
        guard phase == .live, leaving == nil else { return }
        let asked = Date.now
        leaving = Task {
            var quiet = 0
            while !Task.isCancelled, phase == .live {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                // They're saying something: maybe they've changed their mind.
                if isPersonTalking, hearing != nil, asked.timeIntervalSinceNow > -30 { quiet = 0; continue }
                let hasSaid = !afterNewReply || replied > asked
                quiet = hasSaid && !isReplying && !isJotTalking ? quiet + 1 : 0
                if quiet >= 7 || asked.timeIntervalSinceNow < -12 { break }
            }
            guard !Task.isCancelled, phase == .live else { return }
            #if DEBUG
            print("CALL. hangs up")
            #endif
            end(why)
        }
    }

    /// They've gone on talking: it stays.
    private func stay() {
        leaving?.cancel()
        leaving = nil
        outbox.removeAll(where: \.ends)
    }

    // MARK: Sound

    private func heard(_ sound: String, _ level: Double) {
        guard phase == .live else { return }
        line?.send(sound: sound)
        person = max(level, person * 0.7)
    }

    private func spoken(_ level: Double, _ isMore: Bool) {
        voice = isMore ? max(level, voice * 0.6) : 0
        if isJotTalking != isMore { isJotTalking = isMore }
    }

    // MARK: What's said

    private func take(_ said: JSONValue) {
        switch said["type"]?.stringValue {
        case "response.output_audio.delta":
            if !isHushed, !isForAnother, let sound = said["delta"]?.stringValue {
                audio?.speak(sound)
                // Base64 of two bytes a sample.
                heardTill = max(heardTill, .now).addingTimeInterval(Double(sound.utf8.count) * 0.75 / 2 / CallAudio.rate)
            }
        case "response.created":
            isHushed = false
            saying = nil
            lastWord = nil
            busyUntil = .now.addingTimeInterval(20)
            isReplying = true
            replied = .now
            // From here on, what they say can be the answer.
            if consent != nil, isAsking {
                consent?.isAsked = true
                isAsking = false
            }
        case "response.done":
            busyUntil = nil
            isReplying = false
            post(after: 0.15)
        case "error": refused(said["error"]?["message"]?.stringValue ?? "")
        case "response.output_audio_transcript.delta": if !isForAnother { write(said["delta"]?.stringValue ?? "", isPerson: false) }
        case "response.output_audio_transcript.done":
            guard !isForAnother else { break }
            write(whole: said["transcript"]?.stringValue, isPerson: false)
            saying = nil
            // Its way of hanging up, when it has understood that's what they want.
            if SpokenAnswer.hangsUp(said["transcript"]?.stringValue ?? "") { leave(afterNewReply: false) }
        case "input_audio_buffer.speech_started":
            isHushed = true
            audio?.hush()
            heardTill = .distantPast
            isPersonTalking = true
            told.cut()
            isForAnother = false
            hearing = nil
            tellTime(after: 3)
        case "input_audio_buffer.speech_stopped":
            isPersonTalking = false
            saidAt = .now
            // It answers them first.
            busyUntil = .now.addingTimeInterval(1.6)
            post(after: 1.7)
        case "conversation.item.input_audio_transcription.delta":
            write(said["delta"]?.stringValue ?? "", isPerson: true)
            if let hearing, let line = lines.last(where: { $0.id == hearing }), SpokenAnswer.isForAnother(line.text) { ignore() }
        case "conversation.item.input_audio_transcription.completed":
            write(whole: said["transcript"]?.stringValue, isPerson: true)
            wholeLine = lines.last(where: \.isPerson)?.id
            hear(said["transcript"]?.stringValue ?? "")
        case "conversation.delegation.created":
            if let id = said["delegation_id"]?.stringValue { handOver(id) }
        case "relay.time": remaining = said["remaining"]?.intValue ?? remaining
        default: break
        }
    }

    private func write(_ piece: String, isPerson: Bool) {
        guard !piece.isEmpty else { return }
        if isPerson { quietSince = .now }
        if let id = isPerson ? hearing : saying, let index = lines.firstIndex(where: { $0.id == id }) {
            lines[index].text += piece
        } else {
            let line = CallNote.Line(isPerson: isPerson, text: piece)
            lines.append(line)
            if isPerson { hearing = line.id } else { saying = line.id }
        }
    }

    private func write(whole text: String?, isPerson: Bool) {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
        if isPerson { quietSince = .now }
        if let id = isPerson ? hearing : saying, let index = lines.firstIndex(where: { $0.id == id }) { lines[index].text = text } else { write(text, isPerson: isPerson) }
    }

    // MARK: Telling the voice
    //
    // It's told facts, when they happen, and nothing about how to say them: each “say it briefly”, “say that
    // it's noted” was said back to them, and made it sound like a machine.

    /// Something the voice has to say: the result of what it handed over, or just something to tell.
    private struct Word {
        var delegation: String?
        var text: String
        /// It's the question of a permission.
        var asks = false
        /// It's the goodbye of a call with nobody there.
        var ends = false
        /// It's only what's being done now: worth nothing once it's over.
        var isNews = false
        /// Something it needs to know, to be asked.
        var isQuestion = false
    }

    /// The word that's being said now asks for a yes.
    @ObservationIgnored private var isAsking = false

    /// It's told when it has the turn. In the middle of its own sentence, or of theirs, it's turned
    /// down, and what was done would never be told.
    private func say(_ word: Word) {
        outbox.removeAll(where: \.isNews)
        outbox.append(word)
        post(after: 0)
    }

    /// What it has to know of what they've just asked, without a word: it has answered them by itself
    /// already, and made to say that it's on it, it says it twice, like a machine. Only when it hasn't
    /// said anything in a moment is it asked to.
    private func note(_ delegation: String?, _ text: String) {
        pass(delegation, text)
        #if DEBUG
        print("CALL. \(text.prefix(200))")
        #endif
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            guard phase == .live, leaving == nil, replied < saidAt, !isPersonTalking, outbox.isEmpty, busyUntil.map({ $0 < .now }) ?? true else { return }
            say(Word(text: "They're waiting for you to answer."))
        }
    }

    /// Something for it to know: what came of what it handed over, if it was on this line, or just told.
    private func pass(_ delegation: String?, _ text: String) {
        if let delegation, handedOn[delegation] == crossed { line?.send(["type": "result", "delegation_id": .string(delegation), "text": .string(text)]) } else {
            line?.send(["type": "tell", "text": .string(text)])
        }
    }

    // MARK: Telling what's being done

    /// How long nobody has said anything, when it may speak.
    private var stillness: Double? {
        guard isQuiet, leaving == nil, consent == nil, crossing == nil, heardTill < .now else { return nil }
        return Date.now.timeIntervalSince(max(heardTill, saidAt, replied))
    }

    /// As it happens and not when it's over: what's on their screen and what they hear are the same moment.
    private func tellNews(_ partner: Partner) {
        guard phase == .live, line != nil, consent == nil, let telling = news.hear(partner.live, at: Date.now.timeIntervalSinceReferenceDate, stillness: stillness) else { return }
        switch telling {
        case .aloud(let doing):
            say(Word(text: "You're doing this right now: “\(doing.prefix(160))”. Tell them.", isNews: true))
        case .quietly(let doing):
            line?.send(["type": "tell", "text": .string("You're doing this right now: “\(doing.prefix(160))”.")])
            #if DEBUG
            print("CALL. now \(doing.prefix(120))")
            #endif
        }
    }

    private func post(after seconds: Double) {
        posting?.cancel()
        posting = Task {
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            while !Task.isCancelled, phase == .live, let word = outbox.first {
                guard line != nil || crossing == nil, !isPersonTalking, busyUntil.map({ $0 < .now }) ?? true else {
                    try? await Task.sleep(for: .milliseconds(200))
                    continue
                }
                outbox.removeFirst()
                send(word)
                lastWord = (word, 0)
                busyUntil = .now.addingTimeInterval(4)
            }
        }
    }

    private func send(_ word: Word) {
        isAsking = word.asks
        isForAnother = false
        if let delegation = word.delegation, handedOn[delegation] == crossed {
            pass(delegation, word.text)
            // The result alone isn't always let to speak after its own words (“An assistant turn needs…”), and
            // asking again took it a second: with an instruction after it, it is.
            line?.send(["type": "tell", "text": word.asks || word.isQuestion ? "Ask them." : "Tell them."])
        } else { pass(nil, word.text) }
        line?.send(["type": "speak"])
        #if DEBUG
        print("CALL> \(word.delegation ?? "-") \(word.asks ? "[asks] " : "")\(word.text.prefix(420))")
        #endif
    }

    /// It wasn't let to speak: said once more, as something to tell now, which is always let.
    private func refused(_ why: String) {
        #if DEBUG
        print("CALL! \(why)")
        #endif
        guard why.localizedCaseInsensitiveContains("assistant turn"), let last = lastWord, last.tries < 2 else { return }
        lastWord = (last.word, last.tries + 1)
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard phase == .live, lastWord != nil, !isPersonTalking else { return }
            send(Word(text: last.word.text, asks: last.word.asks))
        }
    }

    // MARK: A yes out loud

    /// What needs their yes is asked by voice too, for whoever has the phone in a pocket. The card is
    /// there as always; whichever comes first counts.
    private func ask(_ permission: AssistantPermissionRequest, _ delegation: String?, in app: AppModel) {
        consent = (permission, false)
        show(app)
        app.partner(who).openThread()
        // What a page says about itself isn't read to them as if Jot said it.
        let details = [.webAct, .openAddress].contains(permission.action) ? "On \(permission.place.isEmpty ? permission.target : permission.place)." : permission.details.joined(separator: " ")
        let how = switch permission.spoken {
        case .hands: "They have to do it themselves on the screen, in the card that's there. "
        case .done: "They do it themselves on the page, and say “listo” when it's done. "
        case .firm: "It counts: it takes hearing “\(Self.isSpanish ? "confirmo" : "I confirm")”. "
        case .plain: ""
        }
        say(Word(delegation: delegation, text: "To go on you need their yes: “\(permission.title)”. \(details.prefix(300)) \(how)It isn't done until you're told so.", asks: true))
    }

    /// They're talking to another assistant in the room: nothing is said to it, and what the voice had
    /// begun to say isn't heard nor kept.
    private func ignore() {
        guard !isForAnother else { return }
        isForAnother = true
        audio?.hush()
        heardTill = .distantPast
        if let saying, isReplying { lines.removeAll { $0.id == saying } }
        saying = nil
        line?.send(["type": "tell", "text": "What they've just said was for another assistant, not for you, and you haven't done anything about it. Don't answer it nor bring it up."])
        #if DEBUG
        print("CALL= for another")
        #endif
    }

    /// Their own words, whole: the answer to what was asked, when it is one.
    private func hear(_ words: String) {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        if SpokenAnswer.isForAnother(words) { return ignore() }
        if SpokenAnswer.asksToHangUp(words) {
            // Its goodbye may have begun already.
            return leave(afterNewReply: !isReplying && replied.timeIntervalSinceNow < -1.5)
        }
        if leaving != nil, !words.isEmpty, !SpokenAnswer.isGoodbye(words) { stay() }
        guard let app = window, let context, let consent, consent.isAsked, case .permission(let waiting) = app.partner(who).request, waiting == consent.permission else { return }
        guard let answer = waiting.answer(in: words, isWritten: false) else { return }
        self.consent = nil
        takenAnswer = (.now, answer != .no, words)
        // “Sí, y además…”: what comes with it is something else to do, after this.
        if let rest = waiting.rest(of: words) { toDo.append(rest) }
        #if DEBUG
        print("CALL= \(answer) to \(waiting.action.rawValue)")
        #endif
        app.partner(who).reply(Self.reply(answer, words, to: waiting), context: context)
    }

    private static func reply(_ answer: SpokenAnswer, _ words: String, to permission: AssistantPermissionRequest) -> AssistantModel.RequestReply {
        // “No, mejor muévelas a Archivo”: whoever asked has to know what they said.
        guard answer != .no else { return words.split(separator: " ").count > 3 ? .typed(words) : .decline }
        // To all of them only when it's offered, and they've asked for all or say so now.
        return .allow(always: permission.covers(answer))
    }

    // MARK: Work

    /// The voice needs something done or looked up: it's asked in the thread, in the person's own words,
    /// and what comes of it is told.
    private func handOver(_ delegation: String) {
        guard let app = window, let context else { return }
        handedOn[delegation] = crossed
        let partner = app.partner(who)
        var said: String { lines.last(where: \.isPerson)?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        // Their answer to a permission comes this way too: the app has heard it, or it wasn't one. What they
        // say after it, though it's a second later, is something else.
        if consent != nil || takenAnswer.map({ $0.at.timeIntervalSinceNow > -5 && $0.words == said }) ?? false {
            Task {
                for _ in 0..<15 where consent != nil { try? await Task.sleep(for: .milliseconds(100)) }
                if let taken = takenAnswer, taken.at.timeIntervalSinceNow > -8, taken.words == said {
                    let more = toDo.isEmpty ? "" : " The rest of what they've said comes right after."
                    note(delegation, (taken.isYes ? "Their yes was heard, and it's being done." : "Their no was heard: it won't be done.") + more)
                } else if case .permission(let permission) = partner.request, consent?.isAsked == true, [.plain, .firm].contains(permission.spoken), said.split(separator: " ").count > 3, SpokenAnswer.read(said) == nil {
                    // More than a yes or a no: whoever asked reads it, and does what they say.
                    consent = nil
                    handedLine = lines.last(where: \.isPerson)?.id
                    partner.reply(.typed(said), context: context)
                    note(delegation, "It goes on as they've said it now, not as it was asked. Nothing has been done yet.")
                } else if case .permission(let permission) = partner.request, consent?.isAsked != false || said.split(separator: " ").count <= 3 {
                    say(Word(delegation: delegation, text: "It still waits for their answer to “\(permission.title)”: \(permission.spoken == .firm ? "“\(Self.isSpanish ? "confirmo" : "I confirm")” or no" : permission.spoken == .hands ? "their tap on the card" : "a yes or a no").", asks: true))
                } else { work(on: delegation, app, context) }
            }
            return
        }
        work(on: delegation, app, context)
    }

    private func work(on delegation: String, _ app: AppModel, _ context: ModelContext) {
        let partner = app.partner(who)
        Task {
            // Their words can come a moment after the voice has understood them.
            var words = ""
            for _ in 0..<20 {
                words = lines.last(where: \.isPerson)?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !words.isEmpty, !isPersonTalking { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            for _ in 0..<5 where wholeLine != lines.last(where: \.isPerson)?.id { try? await Task.sleep(for: .milliseconds(50)) }
            words = lines.last(where: \.isPerson)?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? words
            guard phase == .live, leaving == nil, !SpokenAnswer.asksToHangUp(words) else { return }
            if words.isEmpty { return say(Word(delegation: delegation, text: "Nothing was heard clearly.")) }
            if SpokenAnswer.isForAnother(words) {
                if handedOn[delegation] == crossed { line?.send(["type": "result", "delegation_id": .string(delegation), "text": "That was for another assistant: nothing was done, and nothing has to be said."]) }
                return
            }
            // The same words again: they've been seen to, or are about to be.
            let id = lines.last(where: \.isPerson)?.id
            if id != nil, id == handedLine {
                let done = isWorking || partner.isWorking ? "" : String(partner.answer.prefix(700))
                return done.isEmpty ? note(delegation, "It's being done already.") : say(Word(delegation: delegation, text: "It's done already. \(done)"))
            }
            handedLine = id
            // “¿Cómo vas?” and “vale, me avisas” to someone already at work aren't something else to do: one is
            // answered from what's being done, the other needs nothing.
            if isWorking, partner.isWorking, consent == nil, let waits = SpokenAnswer.waits(words) {
                if waits == .nods { return note(delegation, "There's nothing else to do for that.") }
                return say(Word(delegation: delegation, text: "It isn't finished: \(news.standing)."))
            }
            // At work on something they've asked here, this comes after, and both are told. It only leaves
            // what it's on when that's what they want.
            if isWorking, partner.isWorking || consent != nil {
                guard let stops = SpokenAnswer.stop(words) else {
                    toDo.append(words)
                    return note(delegation, "It comes right after what's being done now.")
                }
                if stops == .only {
                    partner.stop()
                    work?.cancel()
                    isWorking = false
                    say(Word(delegation: delegation, text: "It's stopped."))
                    return goOn(partner, context)
                }
            }
            follow(words, delegation, partner, context)
        }
    }

    /// The next of what they asked for meanwhile.
    private func goOn(_ partner: Partner, _ context: ModelContext) {
        guard phase == .live, !toDo.isEmpty else { return }
        follow(toDo.removeFirst(), nil, partner, context)
    }

    private func follow(_ words: String, _ delegation: String?, _ partner: Partner, _ context: ModelContext) {
        let app = partner.app
        isWorking = true
        work?.cancel()
        work = Task {
            // What had been said before it: “la primera” is nothing without the question.
            let before = lines.lastIndex { $0.isPerson && $0.text.contains(words) } ?? lines.endIndex
            partner.ask(words, said: CallNote.told(lines[..<before].suffix(8)), context: context)
            news = CallNews()
            told = CallAnswer()
            // The first word goes as the result of what was handed over; the ones after, as something to tell.
            var isTold = delegation == nil
            var asked: AssistantRequest?
            // Until it's done, or it needs the person.
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(120))
                if let question = partner.question {
                    say(Word(delegation: isTold ? nil : delegation, text: "To go on you need to know: \(question.prefix(600)) Delegate what they answer.", isQuestion: true))
                    isWorking = false
                    return
                }
                if let request = partner.request {
                    guard request != asked else { continue }
                    asked = request
                    if case .permission(let permission) = request { ask(permission, isTold ? nil : delegation, in: app) } else {
                        let question = if case .question(let one) = request { one.outLoud } else { String(localized: "I need you for a moment") }
                        say(Word(delegation: isTold ? nil : delegation, text: "To go on you need to know: \(question) Delegate what they answer.", isQuestion: true))
                        isWorking = false
                        return
                    }
                    isTold = true
                    continue
                }
                // Settled, by voice or by hand: the same thing can be asked again later.
                asked = nil
                if !partner.isWorking {
                    consent = nil
                    break
                }
                // What it does is worth seeing.
                if partner.isShowingWork { show(app) }
                // What it answers is told while it's being written, a sentence at a time.
                if outbox.isEmpty, busyUntil.map({ $0 < .now }) ?? true, !isPersonTalking, let saying = partner.saying, let piece = told.next(saying, isOver: false) {
                    say(Word(delegation: isTold ? nil : delegation, text: piece))
                    isTold = true
                } else { tellNews(partner) }
            }
            guard !Task.isCancelled else { return }
            // Something else was asked meanwhile, and that one tells it.
            guard partner.asked == words || isTold else { return }
            isWorking = false
            let answer = partner.answer
            let hadBegun = told.hasBegun, rest = told.next(answer, isOver: true)
            pass(nil, "It's finished.")
            if let rest { say(Word(delegation: isTold ? nil : delegation, text: rest)) } else if !hadBegun { say(Word(delegation: isTold ? nil : delegation, text: "It's done.")) }
            goOn(partner, context)
        }
    }

    /// The drop gets small to let them see the app.
    private func show(_ app: AppModel) { if isExpanded { isExpanded = false } }

    #if DEBUG
    /// A call where something needs a yes, without a call: `-callDemo -callSays "Sí|Te apruebo"`, with
    /// `-jotScript trash`. The answers are what Meta would send.
    private func demoYes(_ answers: [String]) async {
        func voice(_ type: String, _ more: [String: JSONValue] = [:]) { take(.object(more.merging(["type": .string(type)]) { $1 })) }
        func says(_ words: String) async {
            voice("input_audio_buffer.speech_started")
            voice("conversation.item.input_audio_transcription.delta", ["delta": .string(words)])
            voice("input_audio_buffer.speech_stopped")
            voice("conversation.item.input_audio_transcription.completed", ["transcript": .string(words)])
            voice("response.created")
            voice("response.output_audio_transcript.done", ["transcript": "Entendido."])
        }
        await says("Tira la página Ideas")
        voice("conversation.delegation.created", ["delegation_id": "dlg_1"])
        // It's still saying it's on it when the work asks.
        try? await Task.sleep(for: .seconds(6))
        voice("response.done")
        for answer in answers {
            try? await Task.sleep(for: .seconds(1.5))
            voice("response.created")
            voice("response.output_audio_transcript.done", ["transcript": "¿La mando a la papelera?"])
            voice("response.done")
            try? await Task.sleep(for: .seconds(2))
            await says(answer)
            voice("conversation.delegation.created", ["delegation_id": "dlg_2"])
            try? await Task.sleep(for: .seconds(1))
            voice("response.done")
        }
        try? await Task.sleep(for: .seconds(2.5))
        voice("error", ["error": ["message": "An assistant turn needs a user turn or non-thinking context since the previous assistant turn"]])
        try? await Task.sleep(for: .seconds(4))
    }

    /// The screen without a call: `-callDemo`.
    private func demo() async {
        try? await Task.sleep(for: .seconds(3))
        began = .now
        withAnimation(Theme.Motion.standard) { phase = .live }
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-callSays"), index + 1 < arguments.count { return await demoYes(arguments[index + 1].split(separator: "|").map(String.init)) }
        let talk: [(Bool, String)] = [(false, "¡Hola! Dime, ¿en qué te ayudo?"), (true, "Búscame una farmacia que me quede cerca y apúntame ir mañana"), (false, "Voy con ello."), (false, "Listo. Tienes una a tres calles, y te apunté pasar mañana por la mañana.")]
        for (isPerson, text) in talk where phase == .live {
            isPersonTalking = isPerson
            isJotTalking = !isPerson
            for word in text.split(separator: " ") {
                write((lines.last?.isPerson == isPerson && (isPerson ? hearing : saying) != nil ? " " : "") + word, isPerson: isPerson)
                let level = Double.random(in: 0.3...0.95)
                if isPerson { person = level } else { voice = level }
                try? await Task.sleep(for: .milliseconds(190))
            }
            hearing = nil
            saying = nil
            voice = 0
            person = 0
            isPersonTalking = false
            isJotTalking = false
            isWorking = text == "Voy con ello."
            if isWorking, ProcessInfo.processInfo.arguments.contains("-callAway") { window?.tab = .projects }
            if ProcessInfo.processInfo.arguments.contains("-callBig") { isExpanded = true }
            if !isWorking, ProcessInfo.processInfo.arguments.contains("-callSide") { side = .right }
            try? await Task.sleep(for: .seconds(isWorking ? 4 : 1.5))
        }
        if ProcessInfo.processInfo.arguments.contains("-callEnds") { end(Self.words(.long)) }
    }
    #endif
}

private extension AssistantQuestion {
    /// The question with its options, to be asked by voice.
    var outLoud: String {
        let choices = options.isEmpty ? "" : " Options: " + options.joined(separator: "; ") + "."
        return prompt + choices + (fields.isEmpty ? "" : " It needs: " + fields.map(\.label).joined(separator: "; ") + ".")
    }
}
