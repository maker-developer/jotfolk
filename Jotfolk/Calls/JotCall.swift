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
}

/// Calling Jot (beta). Two of them take part: the voice, which listens and talks at once, and the Jot of
/// always, with its tools and its hands in the app. The voice hands over whatever has to be done or
/// looked up, it's done in the thread where the person can see it, and the voice tells how it went.
@MainActor
@Observable
final class JotCall {
    static let shared = JotCall()

    enum Phase: Equatable { case none, connecting, live, ended(String) }

    private(set) var phase = Phase.none
    /// Whether the server lets one call now, and the seconds left of today.
    private(set) var isAvailable = false
    private(set) var remaining = 0
    /// The drop is open, with everything a call needs.
    var isExpanded = false
    /// Where the bubble with Jot's name is, in the window: the drop comes out of it.
    var bubble: CGRect?
    /// How wide the bar it's in is, when that isn't the whole screen (the side panel).
    var room: CGFloat?
    /// The drop stands where the bubble was.
    var holdsBubble = false
    private(set) var isMuted = false
    private(set) var isOnSpeaker = true
    /// How loud each is, from 0 to 1.
    private(set) var voice = 0.0
    private(set) var person = 0.0
    private(set) var isJotTalking = false
    private(set) var isPersonTalking = false
    /// The thread's Jot is on something the voice handed over.
    private(set) var isWorking = false
    private(set) var lines: [CallNote.Line] = []
    private(set) var began: Date?
    /// When this call reaches what one may last.
    private(set) var limit: Date?

    var isOn: Bool { phase == .connecting || phase == .live }
    @ObservationIgnored weak var window: AppModel?

    @ObservationIgnored private var audio: CallAudio?
    @ObservationIgnored private var line: CallLine?
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var context: ModelContext?
    /// Jot's voice is thrown away from when they talk over it until it answers again.
    @ObservationIgnored private var isHushed = false
    /// What they're saying now, as it's heard.
    @ObservationIgnored private var hearing: UUID?
    @ObservationIgnored private var saying: UUID?
    @ObservationIgnored private var lastEnd: (at: Date, lines: [CallNote.Line])?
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
    @ObservationIgnored private var takenAnswer: (at: Date, isYes: Bool)?

    // MARK: Whether one can

    func look() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-callDemo") { isAvailable = true; remaining = 600; return }
        #endif
        guard !isOn, let token = try? await CloudAccount.shared.accessToken(), let standing = await CallLine.standing(token) else { return }
        isAvailable = standing.isAvailable
        remaining = standing.remaining
    }

    // MARK: Calling

    func start(in app: AppModel, context: ModelContext) {
        guard !isOn else { return }
        window = app
        self.context = context
        lines = []
        voice = 0
        person = 0
        isExpanded = false
        isMuted = false
        isOnSpeaker = true
        isWorking = false
        isHushed = false
        hearing = nil
        saying = nil
        began = nil
        limit = nil
        outbox = []
        lastWord = nil
        busyUntil = nil
        consent = nil
        takenAnswer = nil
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
        if ProcessInfo.processInfo.arguments.contains("-callDemo") { return await demo() }
        #endif
        guard await AVAudioApplication.requestRecordPermission() else { return end(String(localized: "Allow the microphone for Jotfolk in Settings.")) }
        guard remaining > 0 else { return end(Self.words(.limit)) }
        guard let token = try? await CloudAccount.shared.accessToken() else { return end(Self.words(.unavailable)) }
        guard phase == .connecting else { return }
        let audio = CallAudio(
            onHeard: { [weak self] sound, level in Task { @MainActor in self?.heard(sound, level) } },
            onSpoken: { [weak self] level, isMore in Task { @MainActor in self?.spoken(level, isMore) } }
        )
        // The server may need a moment to make room, right after another call above all.
        for attempt in 0..<8 {
            guard phase == .connecting else { return }
            let line = CallLine(token: token)
            self.line = line
            do { try await talk(on: line, audio) } catch CallLine.End.again where phase == .connecting && attempt < 7 {
                try? await Task.sleep(for: .seconds(3))
                continue
            } catch {
                guard isOn else { return }
                return end(Self.words(error as? CallLine.End ?? .lost))
            }
            return
        }
    }

    private func talk(on line: CallLine, _ audio: CallAudio) async throws {
        for try await said in line.open(opening) {
            guard phase == .connecting || phase == .live else { return }
            if said["type"]?.stringValue == "session.created" {
                do { try audio.start() } catch { return end(String(localized: "The microphone is busy: \(error.localizedDescription)")) }
                self.audio = audio
                begin()
            } else { take(said) }
        }
        end(nil)
    }

    /// Who's calling and where from. The last call goes on if it was a moment ago.
    private var opening: JSONValue {
        let date = Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute())
        var about = ["It's \(date), \(TimeZone.current.identifier). Their device is in \(Locale.current.identifier(.bcp47))."]
        if let name = CloudAccount.shared.session?.displayName, !name.isEmpty { about.append("The person is \(name).") }
        if let app = window, let context {
            about.append("In the app they're " + AppSense.describe(app, PageRepository(context: context)))
            about.append("They have \(max(remaining / 60, 0)) minutes of calls left today, counting this one.")
            if app.assistant.isThinking { about.append("You're already at work on something they asked in writing.") }
        }
        let before = lastEnd.flatMap { $0.at.timeIntervalSinceNow > -1_800 ? $0.lines : nil } ?? []
        return ["type": "call.start", "voice": .string(Self.isSpanish ? "skylark" : "jade"), "about": .string(about.joined(separator: "\n")), "goes_on": .bool(false),
                "history": .array(before.suffix(30).map { ["role": .string($0.isPerson ? "user" : "assistant"), "text": .string($0.text)] })]
    }

    private static var isSpanish: Bool { Locale.current.language.languageCode?.identifier == "es" }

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
        let isBack = lastEnd.map { $0.at.timeIntervalSinceNow > -1_800 } ?? false
        say(.init(text: isBack ? "They've just called you back. Greet them in three or four words and go on from where you were." : "They've just called you. Greet them in one short, warm sentence, by their name if you know it, in \(Self.isSpanish ? "Spanish" : "their language"), and listen."))
    }

    private func end(_ why: String?) {
        guard isOn else { return }
        running?.cancel()
        posting?.cancel()
        line?.close()
        audio?.stop()
        line = nil
        audio = nil
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        interruption = nil
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        #endif
        let said = lines.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if let began, !said.isEmpty {
            lastEnd = (.now, said)
            window?.assistant.keepCall(CallNote(seconds: max(Int(Date.now.timeIntervalSince(began)), 1), lines: said))
        }
        voice = 0
        person = 0
        isJotTalking = false
        isPersonTalking = false
        withAnimation(Theme.Motion.standard) { phase = why.map { .ended($0) } ?? .none }
        isExpanded = false
        if why != nil {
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
        case .long: String(localized: "Calls are short for now. Call again and we go on.")
        case .busy: String(localized: "The last call is still closing. Try in a moment.")
        case .unavailable, .again: String(localized: "Calls aren't available right now.")
        case .lost: String(localized: "The call was lost. Call again and we go on.")
        }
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
            if !isHushed, let sound = said["delta"]?.stringValue { audio?.speak(sound) }
        case "response.created":
            isHushed = false
            saying = nil
            lastWord = nil
            busyUntil = .now.addingTimeInterval(20)
            // From here on, what they say can be the answer.
            if consent != nil, isAsking {
                consent?.isAsked = true
                isAsking = false
            }
        case "response.done":
            busyUntil = nil
            post(after: 0.15)
        case "error": refused(said["error"]?["message"]?.stringValue ?? "")
        case "response.output_audio_transcript.delta": write(said["delta"]?.stringValue ?? "", isPerson: false)
        case "response.output_audio_transcript.done":
            write(whole: said["transcript"]?.stringValue, isPerson: false)
            saying = nil
        case "input_audio_buffer.speech_started":
            isHushed = true
            audio?.hush()
            isPersonTalking = true
            hearing = nil
        case "input_audio_buffer.speech_stopped":
            isPersonTalking = false
            // It answers them first.
            busyUntil = .now.addingTimeInterval(2.5)
            post(after: 2.6)
        case "conversation.item.input_audio_transcription.delta": write(said["delta"]?.stringValue ?? "", isPerson: true)
        case "conversation.item.input_audio_transcription.completed": 
            write(whole: said["transcript"]?.stringValue, isPerson: true)
            hear(said["transcript"]?.stringValue ?? "")
        case "conversation.delegation.created":
            if let id = said["delegation_id"]?.stringValue { handOver(id) }
        case "relay.time": remaining = said["remaining"]?.intValue ?? remaining
        case "relay.life": limit = said["seconds"]?.intValue.map { Date.now.addingTimeInterval(Double($0)) }
        default: break
        }
    }

    private func write(_ piece: String, isPerson: Bool) {
        guard !piece.isEmpty else { return }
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
        if let id = isPerson ? hearing : saying, let index = lines.firstIndex(where: { $0.id == id }) { lines[index].text = text } else { write(text, isPerson: isPerson) }
    }

    // MARK: Telling the voice

    /// Something the voice has to say: the result of what it handed over, or just something to tell.
    private struct Word {
        var delegation: String?
        var text: String
        /// It's the question of a permission.
        var asks = false
    }

    /// The word that's being said now asks for a yes.
    @ObservationIgnored private var isAsking = false

    /// It's told when it has the turn. In the middle of its own sentence, or of theirs, it's turned
    /// down, and what was done would never be told.
    private func say(_ word: Word) {
        outbox.append(word)
        post(after: 0)
    }

    private func post(after seconds: Double) {
        posting?.cancel()
        posting = Task {
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            while !Task.isCancelled, phase == .live, let word = outbox.first {
                guard !isPersonTalking, busyUntil.map({ $0 < .now }) ?? true else {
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
        if let delegation = word.delegation { line?.send(["type": "result", "delegation_id": .string(delegation), "text": .string(word.text)]) } else {
            line?.send(["type": "tell", "text": .string(word.text)])
        }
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
            send(Word(text: last.word.asks ? last.word.text : "Tell them this now, briefly: \(last.word.text)", asks: last.word.asks))
        }
    }

    // MARK: A yes out loud

    /// What needs their yes is asked by voice too, for whoever has the phone in a pocket. The card is
    /// there as always; whichever comes first counts.
    private func ask(_ permission: AssistantPermissionRequest, _ delegation: String?, in app: AppModel) {
        consent = (permission, false)
        show(app)
        app.openJot()
        // What a page says about itself isn't read to them as if Jot said it.
        let details = [.webAct, .openAddress].contains(permission.action) ? "On \(permission.place.isEmpty ? permission.target : permission.place)." : permission.details.joined(separator: " ")
        let about = app.assistant.messages.last { $0.role == .jot && $0.call == nil }.map { BackgroundAnswer.plainText(of: $0.text) } ?? ""
        var words = "Before going on, the app needs their yes for this: “\(permission.title)”. \(details.prefix(300))"
        if !about.isEmpty { words += " What you were doing: \(about.suffix(300))." }
        let how = switch permission.spoken {
        case .hands: " This one can't be said out loud: they have to do it on the screen, in the card that's there. Tell them so in one short sentence."
        case .done: " It's a step they do themselves on the page. Ask them to do it and to say “listo” when it's done, in one short sentence."
        case .firm: " It counts, so ask it exactly and briefly, with what will happen, and tell them to say “\(Self.isSpanish ? "confirmo" : "I confirm")” out loud, or no. They can also tap the card on the screen."
        case .plain: " Ask them out loud in one short question that says what will be done. A yes or a no is enough, or a tap on the card."
        }
        words += how + " The app itself hears their answer: never say that it's accepted or done until the result comes."
        say(Word(delegation: delegation, text: words, asks: true))
    }

    /// Their own words, whole: the answer to what was asked, when it is one.
    private func hear(_ words: String) {
        guard let app = window, let context, let consent, consent.isAsked, case .permission(let waiting) = app.assistant.openRequest, waiting == consent.permission else { return }
        let answer: SpokenAnswer? = switch waiting.spoken {
        case .hands: SpokenAnswer.read(words) == .no ? .no : nil
        case .done: SpokenAnswer.saysDone(words) ? .yes : SpokenAnswer.read(words) == .no ? .no : nil
        case .firm: SpokenAnswer.read(words, isFirm: true)
        case .plain: SpokenAnswer.read(words, echo: waiting.takesAway ? SpokenAnswer.throwing : [])
        }
        guard let answer else { return }
        self.consent = nil
        takenAnswer = (.now, answer != .no)
        #if DEBUG
        print("CALL= \(answer) to \(waiting.action.rawValue)")
        #endif
        // To all of them only when it's offered, and they've asked for all or say so now.
        let isForAll = waiting.canCoverAll && (waiting.isWide == true || answer == .all)
        app.assistant.respond(answer == .no ? .decline : .allow(always: isForAll), openPageID: app.visiblePageID, context: context)
    }

    // MARK: Work

    /// The voice needs something done or looked up: it's asked of Jot in its thread, in the person's
    /// own words, and what comes of it is told.
    private func handOver(_ delegation: String) {
        guard let app = window, let context else { return }
        let assistant = app.assistant
        // Their answer to a permission comes this way too: the app has heard it, or it wasn't one.
        if consent != nil || takenAnswer.map({ $0.at.timeIntervalSinceNow > -5 }) ?? false {
            Task {
                for _ in 0..<15 where consent != nil { try? await Task.sleep(for: .milliseconds(100)) }
                if let taken = takenAnswer, taken.at.timeIntervalSinceNow > -8 {
                    say(Word(delegation: delegation, text: taken.isYes ? "The app has heard their yes and it's being done now. Say in two or three words that you're on it." : "The app has heard their no: it won't be done. Say so in a few words."))
                } else if case .permission(let permission) = assistant.openRequest {
                    say(Word(delegation: delegation, text: "That wasn't a clear answer, and nothing else can go on before it. The app still waits for “\(permission.title)”: ask them again for \(permission.spoken == .firm ? "“\(Self.isSpanish ? "confirmo" : "I confirm")” or no" : permission.spoken == .hands ? "their tap on the card" : "a yes or a no").", asks: true))
                } else { work(on: delegation, app, context) }
            }
            return
        }
        work(on: delegation, app, context)
    }

    private func work(on delegation: String, _ app: AppModel, _ context: ModelContext) {
        let assistant = app.assistant
        isWorking = true
        work = Task {
            // Their words can come a moment after the voice has understood them.
            var words = ""
            for _ in 0..<20 {
                words = lines.last(where: \.isPerson)?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !words.isEmpty, !isPersonTalking { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            try? await Task.sleep(for: .milliseconds(250))
            words = lines.last(where: \.isPerson)?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? words
            guard !words.isEmpty else {
                isWorking = false
                return say(Word(delegation: delegation, text: "Nothing was understood. Ask them to say it again."))
            }
            assistant.ask(words, onCall: true, openPageID: app.visiblePageID, context: context)
            // The first word goes as the result of what was handed over; the ones after, as something to tell.
            var isTold = false
            var asked: AssistantRequest?
            // Until it's done, or it needs the person.
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                if let request = assistant.openRequest {
                    guard request != asked else { continue }
                    asked = request
                    if case .permission(let permission) = request { ask(permission, isTold ? nil : delegation, in: app) } else {
                        let question = if case .question(let one) = request { one.outLoud } else { String(localized: "I need you for a moment") }
                        say(Word(delegation: isTold ? nil : delegation, text: "To go on, this has to be known: \(question) Ask them; when they answer, delegate their answer."))
                        isWorking = false
                        return
                    }
                    isTold = true
                    continue
                }
                // Settled, by voice or by hand: the same thing can be asked again later.
                asked = nil
                if !assistant.isThinking {
                    consent = nil
                    if assistant.queued.isEmpty { break }
                }
                // What it does is worth seeing.
                if assistant.isShowingWork { show(app) }
            }
            guard !Task.isCancelled else { return }
            // Something else was asked meanwhile, and that one tells it.
            guard assistant.messages.last(where: { $0.role == .person })?.text == words || isTold else { return }
            isWorking = false
            let answer = assistant.messages.last { $0.role == .jot && $0.call == nil }.map { BackgroundAnswer.plainText(of: $0.text) } ?? ""
            let told = answer.isEmpty ? "It's done." : String(answer.prefix(2_600))
            say(isTold ? Word(text: "What they were waiting for has ended. Tell them now how it went, briefly: \(told)") : Word(delegation: delegation, text: told))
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
        limit = .now.addingTimeInterval(140)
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
            try? await Task.sleep(for: .seconds(isWorking ? 4 : 1.5))
        }
        if ProcessInfo.processInfo.arguments.contains("-callEnds") { end(Self.words(.long)) }
    }
    #endif
}

private extension AssistantPermissionRequest {
    /// How a yes to it can be given on a call.
    enum Spoken { case plain, firm, done, hands }
    var spoken: Spoken {
        switch action {
        // Something has to be written that isn't said out loud, or anyone near would hear it.
        case .webLogin, .webCode: .hands
        case .webHandOver: .done
        // It can't be undone, others will see it, or it counts on a site.
        case .deleteAgent, .publishPage, .addComment, .webAct, .openAddress: .firm
        default: .plain
        }
    }
}

private extension AssistantQuestion {
    /// The question with its options, to be asked by voice.
    var outLoud: String {
        let choices = options.isEmpty ? "" : " Options: " + options.joined(separator: "; ") + "."
        return prompt + choices + (fields.isEmpty ? "" : " It needs: " + fields.map(\.label).joined(separator: "; ") + ".")
    }
}
