import AVFoundation
import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftData
import SwiftUI

/// Records a meeting and sees it through: written down as it's said, kept in its page, and its notes
/// made by Jot. One at a time; it goes on with the phone locked or anywhere else in the app.
@MainActor
@Observable
final class MeetingRecorder {
    static let shared = MeetingRecorder()

    enum Phase { case off, starting, recording, paused, finishing }
    /// What's being done with a meeting that's already recorded.
    enum Work: Equatable {
        /// The language is on its way, 0 to 1.
        case fetching(Double)
        /// How much of it is written down, 0 to 1.
        case hearing(Double)
        case writing
    }

    /// Whoever forgets to stop it doesn't fill the phone; and longer files wouldn't be kept in the cloud.
    private static let longest = 3.0 * 3600

    private(set) var phase = Phase.off
    private(set) var blockID: UUID?
    private(set) var pageID: UUID?
    private(set) var elapsed = 0.0
    private(set) var levels: [Double] = []
    private(set) var lines: [Meeting.Line] = []
    /// What's being heard now, before it's sure.
    private(set) var hearing = ""
    /// The language coming from Apple, the first time.
    private(set) var download: Double?
    /// This device can't write it down as it goes: it's heard from the file at the end.
    private(set) var isDeaf = false
    private(set) var work: [UUID: Work] = [:]
    private(set) var problems: [UUID: String] = [:]

    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private var tape: MeetingTape?
    @ObservationIgnored private var ear: MeetingEar?
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var beating: Task<Void, Never>?
    @ObservationIgnored private var coming: Progress?
    @ObservationIgnored private var all: [Double] = []
    @ObservationIgnored private var began = Date.now
    @ObservationIgnored private var language = Locale.current
    /// Something else took the microphone (a phone call): it goes on by itself when it can.
    @ObservationIgnored private var isInterrupted = false
    @ObservationIgnored private var watches: [any NSObjectProtocol] = []

    var isOn: Bool { phase != .off }
    func isRecording(_ block: Block) -> Bool { isOn && blockID == block.uuid }

    // MARK: Language

    private static let languageKey = "meeting.language"

    /// The language meetings are heard in: the last one chosen, or the device's.
    static var chosen: Locale {
        get { UserDefaults.standard.string(forKey: languageKey).map(Locale.init(identifier:)) ?? .current }
        set { UserDefaults.standard.set(newValue.identifier, forKey: languageKey) }
    }

    // MARK: Recording

    func start(_ block: Block, in context: ModelContext) async {
        guard phase == .off, let page = block.page else { return }
        problems[block.uuid] = nil
        guard !JotCall.shared.isOn else { return fail(block.uuid, String(localized: "Hang up first: the call is using the microphone.")) }
        MeetingPlayer.shared.stop()
        phase = .starting
        blockID = block.uuid
        pageID = page.uuid
        self.context = context
        guard await AVAudioApplication.requestRecordPermission() else {
            return fail(block.uuid, String(localized: "Allow the microphone for Jotfolk in Settings."))
        }
        guard phase == .starting else { return }
        reset()
        let ear = MeetingEar()
        do {
            let url = try Self.place(block.uuid, "m4a")
            let tape = try MeetingTape(url: url) { ear.hear($0) } onLevel: { level in
                Task { @MainActor [weak self] in self?.sounded(level) }
            }
            self.tape = tape
            try tape.start()
        } catch {
            tape?.stop()
            Self.clear(block.uuid)
            return fail(block.uuid, (error as? CocoaError)?.code == .featureUnsupported
                ? String(localized: "No microphone was found.")
                : String(localized: "The microphone is busy: \(error.localizedDescription)"))
        }
        self.ear = ear
        language = await MeetingEar.language(like: Self.chosen) ?? Self.chosen
        listening = listen(ear)
        withAnimation(Theme.Motion.standard) { phase = .recording }
        if page.title.isEmpty {
            let title = String(localized: "Meeting, \(began.formatted(.dateTime.day().month(.abbreviated).hour().minute()))")
            quietly {
                PageRepository(context: context).rename(page, to: title)
                var meeting = block.meeting
                meeting.ownTitle = title
                PageRepository(context: context).setMeeting(block, meeting)
            }
        }
        mind()
        beating = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                self?.beat()
            }
        }
    }

    private func reset() {
        elapsed = 0
        levels = []
        all = []
        lines = []
        hearing = ""
        download = nil
        coming = nil
        isDeaf = false
        isInterrupted = false
        began = .now
    }

    private func fail(_ id: UUID, _ words: String) {
        withAnimation(Theme.Motion.standard) {
            problems[id] = words
            phase = .off
        }
        tape = nil
        blockID = nil
        pageID = nil
    }

    /// Told in order, as it's heard.
    private func listen(_ ear: MeetingEar) -> Task<Void, Never> {
        let (heard, pen) = AsyncStream.makeStream(of: MeetingEar.Heard.self)
        let language = language
        return Task {
            let reading = Task { for await piece in heard { take(piece) } }
            do {
                try await ear.listen(in: language) { progress in
                    Task { @MainActor [weak self] in self?.coming = progress }
                } onHeard: { pen.yield($0) }
            } catch {
                isDeaf = true
            }
            pen.finish()
            await reading.value
            coming = nil
            download = nil
            listening = nil
        }
    }

    private func take(_ piece: MeetingEar.Heard) {
        download = nil
        guard piece.isFinal else {
            hearing = piece.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return
        }
        hearing = ""
        Meeting.add(.init(at: piece.at, to: piece.to, text: piece.text), to: &lines)
        jot()
    }

    private func sounded(_ level: Double) {
        guard phase == .recording else { return }
        all.append(level)
        levels.append(level)
        if levels.count > 160 { levels.removeFirst(levels.count - 160) }
    }

    private func beat() {
        if let tape { elapsed = tape.seconds }
        if let coming, !coming.isFinished { download = coming.fractionCompleted }
        // Its block was taken away: there's nowhere to keep it.
        if phase == .recording || phase == .paused, block == nil { return drop() }
        if phase == .recording, elapsed >= Self.longest { finish() }
    }

    private var block: Block? { blockID.flatMap { id in context.flatMap { Self.find(id, in: $0) } } }

    private static func find(_ id: UUID, in context: ModelContext) -> Block? {
        var descriptor = FetchDescriptor<Block>(predicate: #Predicate { $0.uuid == id })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first.flatMap { $0.isDeleted || $0.page == nil ? nil : $0 }
    }

    func pause() {
        guard phase == .recording else { return }
        tape?.pause()
        withAnimation(Theme.Motion.standard) { phase = .paused }
    }

    func resume() {
        guard phase == .paused, let id = blockID else { return }
        guard !JotCall.shared.isOn else { return }
        do {
            try tape?.start()
            isInterrupted = false
            problems[id] = nil
            withAnimation(Theme.Motion.standard) { phase = .recording }
        } catch {
            problems[id] = String(localized: "The microphone is busy: \(error.localizedDescription)")
        }
    }

    /// A call, a dictation or a voice needs the sound: the meeting waits.
    func giveWay() {
        MeetingPlayer.shared.stop()
        pause()
    }

    private func mind() {
        #if os(iOS)
        let center = NotificationCenter.default
        watches = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                let kind = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if kind == .began, self.phase == .recording {
                        self.pause()
                        self.isInterrupted = true
                    } else if kind == .ended, self.isInterrupted { self.resume() }
                }
            },
            center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if self?.isInterrupted == true { self?.resume() } }
            },
        ]
        #endif
    }

    // MARK: Ending

    func finish() {
        guard phase == .recording || phase == .paused, let id = blockID, let context, let tape else { return }
        let stay = Stay()
        withAnimation(Theme.Motion.standard) { phase = .finishing }
        tape.stop()
        ear?.finish()
        elapsed = tape.seconds
        Task {
            // The last words come in a moment. If the language is still on its way, or it couldn't
            // hear, it's heard again from the file.
            for _ in 0..<80 where listening != nil { try? await Task.sleep(for: .milliseconds(100)) }
            let isWhole = listening == nil && !isDeaf
            guard let block = Self.find(id, in: context) else { drop(); return stay.end() }
            keep(block, in: context, from: tape.url)
            close()
            if !block.meeting.isNew {
                if isWhole { await write(block, in: context) } else { await hear(block, in: context) }
            }
            stay.end()
        }
    }

    private func keep(_ block: Block, in context: ModelContext, from url: URL) {
        // A second, touched by mistake, leaves it as it was.
        guard elapsed >= 1.5 || !lines.isEmpty else { return }
        let repository = PageRepository(context: context)
        var meeting = block.meeting
        meeting.began = began
        meeting.seconds = elapsed
        meeting.lines = lines
        meeting.wave = Meeting.wave(of: all)
        meeting.language = language.identifier
        quietly {
            if let data = try? Data(contentsOf: url), !data.isEmpty { repository.setRecording(block, data: data, filename: Self.filename(meeting)) }
            repository.setMeeting(block, meeting)
        }
        try? context.save()
    }

    private static func filename(_ meeting: Meeting) -> String {
        String(localized: "Meeting") + " " + DueDay(meeting.began ?? .now).string + ".m4a"
    }

    private func close() {
        let id = blockID
        for watch in watches { NotificationCenter.default.removeObserver(watch) }
        watches = []
        beating?.cancel()
        ear?.cancel()
        listening?.cancel()
        listening = nil
        ear = nil
        tape = nil
        if let id { Self.clear(id) }
        withAnimation(Theme.Motion.standard) {
            phase = .off
            blockID = nil
            pageID = nil
        }
        reset()
    }

    /// The account is closing: what there is goes to its page now, as it is.
    func leave() {
        MeetingPlayer.shared.stop()
        guard isOn, let context, let tape else { return }
        tape.stop()
        elapsed = tape.seconds
        if let block { keep(block, in: context, from: tape.url) }
        close()
    }

    /// Lets go of it: nothing is kept.
    private func drop() {
        tape?.stop()
        close()
    }

    /// What the app does by itself isn't what the person takes back with undo.
    private func quietly(_ change: () -> Void) {
        let undo = context?.undoManager
        undo?.disableUndoRegistration()
        change()
        context?.processPendingChanges()
        undo?.enableUndoRegistration()
    }

    // MARK: A recording that's made

    /// Brings one made elsewhere into a meeting, and sees it through like any other.
    func bring(_ file: URL, into block: Block, in context: ModelContext) async {
        let id = block.uuid
        guard work[id] == nil else { return }
        problems[id] = nil
        self.context = context
        work[id] = .hearing(0)
        let isOpen = file.startAccessingSecurityScopedResource()
        defer { if isOpen { file.stopAccessingSecurityScopedResource() } }
        do {
            let url = try Self.place(id, "m4a")
            let made = (try? FileManager.default.attributesOfItem(atPath: file.path)[.creationDate] as? Date) ?? .now
            let (seconds, levels) = try await MeetingTape.copy(file, to: url)
            let data = try Data(contentsOf: url)
            Self.clear(id)
            guard seconds > 1, let block = Self.find(id, in: context) else { work[id] = nil; return }
            var meeting = block.meeting
            meeting.began = made
            meeting.seconds = seconds
            meeting.wave = Meeting.wave(of: levels)
            quietly {
                PageRepository(context: context).setRecording(block, data: data, filename: Self.filename(meeting))
                PageRepository(context: context).setMeeting(block, meeting)
                if let page = block.page, page.title.isEmpty {
                    let title = file.deletingPathExtension().lastPathComponent
                    PageRepository(context: context).rename(page, to: title)
                    meeting.ownTitle = title
                    PageRepository(context: context).setMeeting(block, meeting)
                }
            }
            try? context.save()
            work[id] = nil
            await hear(block, in: context)
        } catch {
            Self.clear(id)
            work[id] = nil
            problems[id] = String(localized: "That file couldn't be read as audio.")
        }
    }

    /// Writes down what a recording says, and then its notes.
    func hear(_ block: Block, in context: ModelContext) async {
        let id = block.uuid
        guard work[id] == nil, let data = block.asset?.data, !data.isEmpty else { return }
        self.context = context
        problems[id] = nil
        withAnimation(Theme.Motion.standard) { work[id] = .hearing(0) }
        let long = max(block.meeting.seconds, 1)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(id.uuidString)-heard.m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        var found: [Meeting.Line] = []
        do {
            try data.write(to: url)
            let language = await MeetingEar.language(like: Self.chosen) ?? Self.chosen
            let (heard, pen) = AsyncStream.makeStream(of: MeetingEar.Heard.self)
            let hearing = Task {
                defer { pen.finish() }
                try await MeetingEar.read(url, in: language) { progress in
                    Task { @MainActor in
                        while !progress.isFinished, progress.fractionCompleted < 1, [.hearing(0), .fetching(0)].contains(self.work[id]) || self.isFetching(id) {
                            self.work[id] = .fetching(progress.fractionCompleted)
                            try? await Task.sleep(for: .milliseconds(400))
                        }
                        if self.isFetching(id) { self.work[id] = .hearing(0) }
                    }
                } onHeard: { pen.yield($0) }
            }
            for await piece in heard where piece.isFinal {
                Meeting.add(.init(at: piece.at, to: piece.to, text: piece.text), to: &found)
                work[id] = .hearing(min(piece.to / long, 1))
            }
            try await hearing.value
            guard let block = Self.find(id, in: context) else { work[id] = nil; return }
            var meeting = block.meeting
            meeting.lines = found
            meeting.language = language.identifier
            quietly { PageRepository(context: context).setMeeting(block, meeting) }
            try? context.save()
            work[id] = nil
            await write(block, in: context)
        } catch {
            withAnimation(Theme.Motion.standard) {
                work[id] = nil
                problems[id] = switch error as? MeetingEar.Trouble {
                case .noLanguage: String(localized: "This device doesn't write down that language yet. The recording is kept.")
                case .noDownload: String(localized: "The language couldn't be downloaded. The recording is kept: try again with a connection.")
                case nil: String(localized: "It couldn't be written down. The recording is kept: try again.")
                }
            }
        }
    }

    private func isFetching(_ id: UUID) -> Bool { if case .fetching? = work[id] { true } else { false } }

    // MARK: Its notes

    /// Asks Jot for the notes, and writes them in the page.
    func write(_ block: Block, in context: ModelContext) async {
        let id = block.uuid, meeting = block.meeting
        guard work[id] == nil, !meeting.isWritten else { return }
        guard meeting.plainText.split(whereSeparator: \.isWhitespace).count >= 8 else {
            problems[id] = String(localized: "Too little was said to make notes of it.")
            return
        }
        problems[id] = nil
        withAnimation(Theme.Motion.standard) { work[id] = .writing }
        let stay = Stay()
        defer { stay.end() }
        let repository = PageRepository(context: context)
        let person = AccountSpaces.shared.current?.personName ?? ""
        let request = MeetingMinutes.request(meeting, notes: repository.notes(around: block), person: person, today: .today())
        do {
            var minutes: MeetingMinutes?
            // Once more, if what came can't be read.
            for _ in 0..<2 where minutes == nil { minutes = MeetingMinutes.read(try await answer(request)) }
            guard let block = Self.find(id, in: context) else { work[id] = nil; return }
            guard let minutes else { throw CocoaError(.coderReadCorrupt) }
            withAnimation(Theme.Motion.standard) {
                repository.write(minutes, under: block, words: Self.words)
                work[id] = nil
            }
            try? context.save()
        } catch {
            withAnimation(Theme.Motion.standard) {
                work[id] = nil
                problems[id] = error is CocoaError ? String(localized: "The notes came out wrong. Try again.") : error.localizedDescription
            }
        }
    }

    private func answer(_ request: (system: String, message: String)) async throws -> String {
        #if DEBUG
        if MeetingDemo.isOn { try await Task.sleep(for: .seconds(2)); return MeetingDemo.answer }
        #endif
        let contents: [JSONValue] = [["role": "user", "parts": [["text": .string(request.message)]]]]
        var text = ""
        for try await part in JotClient.live(includeThoughts: true).stream(system: request.system, contents: contents, tools: .array([]), maxTokens: 12_000) where part["thought"]?.boolValue != true {
            text += part["text"]?.stringValue ?? ""
        }
        return text
    }

    private static var words: PageRepository.MeetingWords {
        .init(summary: String(localized: "Summary"), jobs: String(localized: "Tasks"), decisions: String(localized: "Decisions"),
              questions: String(localized: "Left Open"), notes: String(localized: "My Notes")) { day in
            day.date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        }
    }

    // MARK: What a crash leaves

    /// Where a meeting is while it's recorded, apart from its page, so writing in it doesn't send it
    /// anywhere every few seconds.
    private static func place(_ id: UUID, _ ending: String) throws -> URL {
        let folder = try folder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(id.uuidString).appendingPathExtension(ending)
    }

    private static func folder() throws -> URL {
        guard let folder = AccountSpaces.shared.current?.historyFolder.deletingLastPathComponent() else { throw CocoaError(.fileNoSuchFile) }
        return folder.appendingPathComponent("Meetings", isDirectory: true)
    }

    private static func clear(_ id: UUID) {
        for ending in ["m4a", "json"] { if let url = try? place(id, ending) { try? FileManager.default.removeItem(at: url) } }
    }

    /// The words so far, on the side.
    private func jot() {
        guard isOn, let id = blockID, let url = try? Self.place(id, "json") else { return }
        let meeting = Meeting(began: began, seconds: elapsed, lines: lines, wave: Meeting.wave(of: all), language: language.identifier)
        if let data = try? JSONEncoder().encode(meeting) { try? data.write(to: url, options: .atomic) }
    }

    /// The app was closed in the middle of one: what was said goes to its page, and the recording if
    /// it can still be heard.
    func recover(in context: ModelContext) {
        guard phase == .off, let folder = try? Self.folder(), let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        self.context = context
        for id in Set(files.compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) }) {
            defer { Self.clear(id) }
            guard let block = Self.find(id, in: context), block.asset == nil, let url = try? Self.place(id, "json"),
                  let data = try? Data(contentsOf: url), var meeting = try? JSONDecoder().decode(Meeting.self, from: data) else { continue }
            meeting.ownTitle = block.meeting.ownTitle
            quietly {
                if let url = try? Self.place(id, "m4a"), let audio = try? AVAudioFile(forReading: url), audio.length > 0, let sound = try? Data(contentsOf: url) {
                    meeting.seconds = Double(audio.length) / audio.processingFormat.sampleRate
                    PageRepository(context: context).setRecording(block, data: sound, filename: Self.filename(meeting))
                }
                PageRepository(context: context).setMeeting(block, meeting)
            }
            try? context.save()
        }
    }

    // MARK: Trying it

    #if DEBUG
    /// Screenshots: one being recorded, with nobody at the microphone.
    func pretend(_ block: Block, in context: ModelContext) {
        reset()
        blockID = block.uuid
        pageID = block.page?.uuid
        self.context = context
        phase = .recording
        elapsed = 754
        lines = Array(MeetingDemo.lines.prefix(4))
        hearing = "Entonces lo dejamos para la próxima"
        beating = Task {
            var beat = 0
            while !Task.isCancelled {
                sounded(0.12 + 0.7 * abs(sin(Double(beat) * 0.31) * sin(Double(beat) * 0.083 + 1)))
                if beat % 10 == 0, phase == .recording { elapsed += 1 }
                beat += 1
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }
    #endif
}

/// A little longer for the app, when it's left just as a meeting ends.
@MainActor
private final class Stay {
    #if os(iOS)
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask { [weak self] in MainActor.assumeIsolated { self?.end() } }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
    #else
    func end() {}
    #endif
}

/// Plays a meeting back. One at a time, whichever screen it's played from.
@MainActor
@Observable
final class MeetingPlayer {
    static let shared = MeetingPlayer()
    static let speeds: [Float] = [1, 1.25, 1.5, 2]

    private(set) var blockID: UUID?
    private(set) var isPlaying = false
    private(set) var time = 0.0
    var speed: Float = 1 { didSet { player?.rate = speed } }

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var beating: Task<Void, Never>?

    func time(of block: Block) -> Double { blockID == block.uuid ? time : 0 }
    func isPlaying(_ block: Block) -> Bool { isPlaying && blockID == block.uuid }

    func toggle(_ block: Block) {
        if isPlaying(block) { pause() } else { play(block, at: nil) }
    }

    func play(_ block: Block, at moment: Double?) {
        guard !JotCall.shared.isOn, load(block), let player else { return }
        if let moment { player.currentTime = min(max(moment, 0), max(player.duration - 0.1, 0)) }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        player.rate = speed
        player.play()
        time = player.currentTime
        isPlaying = true
        beating?.cancel()
        beating = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, let player = self.player, !Task.isCancelled else { return }
                if player.isPlaying { self.time = player.currentTime } else { return self.ended() }
            }
        }
    }

    /// Moves to a moment, playing or not.
    func seek(_ block: Block, to moment: Double) {
        guard load(block), let player else { return }
        player.currentTime = min(max(moment, 0), max(player.duration - 0.1, 0))
        time = player.currentTime
    }

    private func load(_ block: Block) -> Bool {
        if blockID == block.uuid, player != nil { return true }
        guard !MeetingRecorder.shared.isOn || MeetingRecorder.shared.phase == .paused, let data = block.asset?.data, let player = try? AVAudioPlayer(data: data) else { return false }
        stop()
        player.enableRate = true
        player.prepareToPlay()
        self.player = player
        blockID = block.uuid
        time = 0
        return true
    }

    func pause() {
        beating?.cancel()
        player?.pause()
        isPlaying = false
        quiet()
    }

    private func ended() {
        beating?.cancel()
        isPlaying = false
        // At the end it's ready to be heard again; stopped by something else, it stays where it was.
        if let player, player.currentTime == 0 || player.currentTime >= player.duration - 0.2 { time = 0 }
        quiet()
    }

    func stop() {
        guard player != nil else { return }
        let wasPlaying = isPlaying
        beating?.cancel()
        player?.stop()
        player = nil
        blockID = nil
        isPlaying = false
        time = 0
        if wasPlaying { quiet() }
    }

    private func quiet() {
        #if os(iOS)
        guard !MeetingRecorder.shared.isOn else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        #endif
    }
}
