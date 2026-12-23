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
    /// Out of the way, as a small face at the edge, so the app can be used and seen.
    var isSmall = false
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

    /// How much of this call, or of today, is left, from 1 to 0.
    func left(at moment: Date) -> Double {
        guard let began, let limit, limit > began else { return 1 }
        return min(max(limit.timeIntervalSince(moment) / limit.timeIntervalSince(began), 0), 1)
    }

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
        isSmall = false
        isMuted = false
        isOnSpeaker = true
        isWorking = false
        isHushed = false
        hearing = nil
        saying = nil
        began = nil
        limit = nil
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
        line?.send(["type": "tell", "text": .string(isBack ? "They've just called you back. Greet them in three or four words and go on from where you were." : "They've just called you. Greet them in one short, warm sentence, by their name if you know it, in \(Self.isSpanish ? "Spanish" : "their language"), and listen.")])
        line?.send(["type": "speak"])
    }

    private func end(_ why: String?) {
        guard isOn else { return }
        running?.cancel()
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
        if why != nil {
            isSmall = false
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
        case .limit: String(localized: "That's all the calling time for today. Tomorrow there's more.")
        case .long: String(localized: "Calls last about two minutes for now. Call again and we go on.")
        case .busy: String(localized: "Another call is still open, or today's time is over. Try in a moment.")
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
        case "response.output_audio_transcript.delta": write(said["delta"]?.stringValue ?? "", isPerson: false)
        case "response.output_audio_transcript.done":
            write(whole: said["transcript"]?.stringValue, isPerson: false)
            saying = nil
        case "input_audio_buffer.speech_started":
            isHushed = true
            audio?.hush()
            isPersonTalking = true
            hearing = nil
        case "input_audio_buffer.speech_stopped": isPersonTalking = false
        case "conversation.item.input_audio_transcription.delta": write(said["delta"]?.stringValue ?? "", isPerson: true)
        case "conversation.item.input_audio_transcription.completed": write(whole: said["transcript"]?.stringValue, isPerson: true)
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

    // MARK: Work

    /// The voice needs something done or looked up: it's asked of Jot in its thread, in the person's
    /// own words, and what comes of it is told.
    private func handOver(_ delegation: String) {
        guard let app = window, let context else { return }
        let assistant = app.assistant
        // A yes on a card is theirs to tap: said out loud it could be misheard.
        if case .permission(let permission) = assistant.openRequest {
            show(app)
            return tell(delegation, "The app still needs their tap on the card on the screen: “\(permission.title)”. Nothing else can go on before that. Tell them.")
        }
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
            guard !words.isEmpty else { return tell(delegation, "Nothing was understood. Ask them to say it again.") }
            assistant.ask(words, onCall: true, openPageID: app.visiblePageID, context: context)
            var isTold = false
            // Until it's done, or it needs the person.
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                if let request = assistant.openRequest {
                    guard !isTold else { continue }
                    isTold = true
                    if case .permission(let permission) = request {
                        show(app)
                        report(delegation, "Before going on, the app needs their yes, which only they can give by tapping the card on the screen: “\(permission.title)”. Tell them that in a sentence.", isFirst: true)
                    } else {
                        let question = if case .question(let asked) = request { asked.outLoud } else { String(localized: "I need you for a moment") }
                        report(delegation, "To go on, this has to be known: \(question) Ask them; when they answer, delegate their answer.", isFirst: true)
                        isWorking = false
                        return
                    }
                    continue
                }
                if !assistant.isThinking, assistant.queued.isEmpty { break }
                // What it does is worth seeing.
                if assistant.isShowingWork { show(app) }
            }
            guard !Task.isCancelled else { return }
            // Something else was asked meanwhile, and that one tells it.
            guard assistant.messages.last(where: { $0.role == .person })?.text == words || isTold else { return }
            isWorking = false
            let answer = assistant.messages.last { $0.role == .jot && $0.call == nil }.map { BackgroundAnswer.plainText(of: $0.text) } ?? ""
            report(delegation, answer.isEmpty ? "It's done." : String(answer.prefix(2_600)), isFirst: !isTold)
        }
    }

    /// The first word on a piece of work goes as its result; what comes later, as something to say.
    private func report(_ delegation: String, _ text: String, isFirst: Bool) {
        guard phase == .live else { return }
        if isFirst { tell(delegation, text) } else {
            line?.send(["type": "tell", "text": .string("The work they were waiting for has ended. Tell them how it went, briefly: \(text)")])
            line?.send(["type": "speak"])
        }
    }

    private func tell(_ delegation: String, _ text: String) {
        line?.send(["type": "result", "delegation_id": .string(delegation), "text": .string(text)])
        line?.send(["type": "speak"])
    }

    /// The call steps aside to let them see the app.
    private func show(_ app: AppModel) {
        guard !isSmall else { return }
        withAnimation(Theme.Motion.lively) { isSmall = true }
    }

    #if DEBUG
    /// The screen without a call: `-callDemo`.
    private func demo() async {
        try? await Task.sleep(for: .seconds(1.2))
        began = .now
        limit = .now.addingTimeInterval(140)
        withAnimation(Theme.Motion.standard) { phase = .live }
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
            if isWorking, ProcessInfo.processInfo.arguments.contains("-callSmall") { withAnimation(Theme.Motion.lively) { isSmall = true } }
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
