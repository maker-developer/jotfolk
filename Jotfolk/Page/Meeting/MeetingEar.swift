import AVFoundation
import Speech

/// Turns what's said into words on the device itself: nothing is sent anywhere, it costs nothing and
/// it has no end. It's fed while a meeting is recorded, or given a recording whole. What comes
/// before it's ready (the first time, the system downloads the language) waits, so nothing is missed.
nonisolated final class MeetingEar: @unchecked Sendable {
    struct Heard: Sendable {
        var at: Double
        var to: Double
        var text: String
        /// It won't change any more.
        var isFinal: Bool
    }

    /// `noLanguage`: it can't be heard in here. `noDownload`: the system can't bring it now.
    enum Trouble: Error { case noLanguage, noDownload }

    /// What the device hears in: `SpeechTranscriber`, made for long talks, or the dictation's where it isn't.
    private enum Module {
        case long(SpeechTranscriber)
        case dictation(DictationTranscriber)

        var module: any SpeechModule {
            switch self {
            case .long(let module): module
            case .dictation(let module): module
            }
        }
    }

    private let stream: AsyncStream<AnalyzerInput>
    private let feed: AsyncStream<AnalyzerInput>.Continuation
    private let lock = NSLock()
    private var format: AVAudioFormat?
    private var converter: AVAudioConverter?
    /// What came before there was a format to put it in.
    private var early: [AVAudioPCMBuffer] = []
    private var isOver = false

    init() {
        (stream, feed) = AsyncStream.makeStream(of: AnalyzerInput.self)
    }

    /// The languages it can hear, by their identifiers.
    static func languages() async -> [Locale] {
        let long = SpeechTranscriber.isAvailable ? await SpeechTranscriber.supportedLocales : []
        return long.isEmpty ? await DictationTranscriber.supportedLocales : long
    }

    static func language(like locale: Locale) async -> Locale? {
        if SpeechTranscriber.isAvailable, let found = await SpeechTranscriber.supportedLocale(equivalentTo: locale) { return found }
        return await DictationTranscriber.supportedLocale(equivalentTo: locale)
    }

    private static func module(_ language: Locale) async throws -> Module {
        if SpeechTranscriber.isAvailable, let found = await SpeechTranscriber.supportedLocale(equivalentTo: language) {
            return .long(SpeechTranscriber(locale: found, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [.audioTimeRange]))
        }
        guard let found = await DictationTranscriber.supportedLocale(equivalentTo: language) else { throw Trouble.noLanguage }
        return .dictation(DictationTranscriber(locale: found, contentHints: [.farField], transcriptionOptions: [.punctuation], reportingOptions: [.volatileResults], attributeOptions: [.audioTimeRange]))
    }

    private static func ready(_ language: Locale, onDownload: @Sendable (Progress) -> Void) async throws -> Module {
        let module = try await module(language)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module.module]) {
            onDownload(request.progress)
            try await install(request)
        }
        return module
    }

    /// The system can wait for a download with no end (no connection, no room): a minute with
    /// nothing coming is enough.
    private static func install(_ request: AssetInstallationRequest) async throws {
        let (ends, pen) = AsyncStream.makeStream(of: Result<Void, any Error>?.self)
        let coming = Task {
            do {
                try await request.downloadAndInstall()
                pen.yield(.success(()))
            } catch { pen.yield(.failure(error)) }
        }
        let watch = Task {
            var last = -1.0, still = 0
            while still < 60, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                let now = request.progress.fractionCompleted
                still = now == last ? still + 1 : 0
                last = now
            }
            pen.yield(nil)
        }
        defer {
            watch.cancel()
            coming.cancel()
        }
        for await end in ends {
            guard let end else { throw Trouble.noDownload }
            return try end.get()
        }
        throw CancellationError()
    }

    /// Hears what it's fed until `finish`, and returns when the last of it has been told.
    func listen(in language: Locale, onDownload: @escaping @Sendable (Progress) -> Void, onHeard: @escaping @Sendable (Heard) -> Void) async throws {
        let module = try await Self.ready(language, onDownload: onDownload)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module.module]) else { throw Trouble.noLanguage }
        let analyzer = SpeechAnalyzer(modules: [module.module])
        settle(on: format)
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await Self.tell(module, onHeard) }
            group.addTask { [stream] in
                let last = try await analyzer.analyzeSequence(stream)
                if let last { try await analyzer.finalizeAndFinish(through: last) } else { await analyzer.cancelAndFinishNow() }
            }
            try await group.waitForAll()
        }
    }

    /// Hears a recording that's already made.
    static func read(_ file: URL, in language: Locale, onDownload: @escaping @Sendable (Progress) -> Void, onHeard: @escaping @Sendable (Heard) -> Void) async throws {
        let module = try await ready(language, onDownload: onDownload)
        let audio = try AVAudioFile(forReading: file)
        let analyzer = SpeechAnalyzer(modules: [module.module])
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await tell(module, onHeard) }
            group.addTask {
                let last = try await analyzer.analyzeSequence(from: audio)
                if let last { try await analyzer.finalizeAndFinish(through: last) } else { await analyzer.cancelAndFinishNow() }
            }
            try await group.waitForAll()
        }
    }

    /// How long nobody has to speak for what follows to be apart, in seconds.
    private static let silence = 1.2

    private static func tell(_ module: Module, _ onHeard: @Sendable (Heard) -> Void) async throws {
        func heard(_ text: AttributedString, _ range: CMTimeRange, _ isFinal: Bool) {
            let from = range.start.seconds.isFinite ? range.start.seconds : 0, to = range.end.seconds.isFinite ? range.end.seconds : from
            var pieces = [Heard(at: from, to: to, text: "", isFinal: isFinal)]
            // A silence in the middle of it is, more often than not, somebody else's turn.
            for run in text.runs {
                if isFinal, let time = run.audioTimeRange, time.start.seconds.isFinite, time.end.seconds.isFinite {
                    if !pieces[pieces.count - 1].text.isEmpty, time.start.seconds - pieces[pieces.count - 1].to >= silence {
                        pieces.append(Heard(at: time.start.seconds, to: time.end.seconds, text: "", isFinal: true))
                    }
                    pieces[pieces.count - 1].to = time.end.seconds
                }
                pieces[pieces.count - 1].text += String(text[run.range].characters)
            }
            for piece in pieces { onHeard(piece) }
        }
        switch module {
        case .long(let module): for try await result in module.results { heard(result.text, result.range, result.isFinal) }
        case .dictation(let module): for try await result in module.results { heard(result.text, result.range, result.isFinal) }
        }
    }

    // MARK: Feeding it

    private func settle(on format: AVAudioFormat) {
        lock.withLock {
            self.format = format
            for buffer in early { give(buffer) }
            early = []
            if isOver { feed.finish() }
        }
    }

    /// From the microphone's own thread, in order.
    func hear(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            guard !isOver else { return }
            if format == nil { early.append(buffer) } else { give(buffer) }
        }
    }

    private func give(_ buffer: AVAudioPCMBuffer) {
        guard let format else { return }
        if buffer.format == format { feed.yield(AnalyzerInput(buffer: buffer)); return }
        if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: format) }
        guard let converter, let out = converter.converted(buffer) else { return }
        feed.yield(AnalyzerInput(buffer: out))
    }

    func finish() {
        lock.withLock {
            isOver = true
            if format != nil { feed.finish() }
        }
    }

    func cancel() {
        lock.withLock {
            isOver = true
            early = []
            feed.finish()
        }
    }
}

nonisolated extension AVAudioConverter {
    /// A piece of sound in the format this gives, keeping what the next piece needs.
    func converted(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let room = AVAudioFrameCount(Double(buffer.frameLength) * outputFormat.sampleRate / inputFormat.sampleRate) + 64
        guard buffer.frameLength > 0, let out = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: room) else { return nil }
        var isGiven = false
        var trouble: NSError?
        convert(to: out, error: &trouble) { _, status in
            status.pointee = isGiven ? .noDataNow : .haveData
            defer { isGiven = true }
            return isGiven ? nil : buffer
        }
        return trouble == nil && out.frameLength > 0 ? out : nil
    }
}
