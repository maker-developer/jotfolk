import Foundation
import Observation
import Speech
import AVFoundation

/// Dictating a message to the assistant. With the owner's OpenAI key the voice is recorded and
/// transcribed with AI when you finish: punctuated, in any language, and long enough for a whole
/// class. Without a key, the device's own recognizer writes the words live as you speak, after
/// what is already in the field, and stops when you tap again or go quiet.
///
/// The audio and the recognizer call back on their own threads, so everything they run is made
/// outside the main actor (the `nonisolated static` builders below) and hops back to it.
@MainActor
@Observable
final class Dictation {
    enum State: Equatable {
        case idle
        case starting
        /// The device's recognizer, writing live.
        case listening
        /// Recording, to transcribe with AI when it ends.
        case recording
        /// The recording is with OpenAI, turning into words.
        case transcribing
    }

    private(set) var state: State = .idle
    /// How loud the voice is right now, 0...1, for the bars in the button.
    private(set) var level: Double = 0
    /// The last moments' loudness, oldest first, for the waveform while recording.
    private(set) var levels: [Double] = []
    /// How long the recording has gone on.
    private(set) var elapsed: TimeInterval = 0
    /// How much of a long recording has come back as words, 0...1.
    private(set) var progress: Double = 0
    /// How many levels the waveform keeps.
    static let levelCount = 56
    /// Why dictation couldn't start, to show once.
    var problem: String?

    var isActive: Bool { state != .idle }

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var feed: Feed?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var prefix = ""
    @ObservationIgnored private var update: ((String) -> Void)?
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var meter: Task<Void, Never>?
    @ObservationIgnored private var transcription: Task<Void, Never>?
    @ObservationIgnored private var onTranscript: ((AITranscription.Transcript) -> Void)?

    /// Whether the voice is recorded for AI transcription rather than heard live.
    var isRecordingKind: Bool { state == .recording || state == .transcribing }

    // MARK: - Recording for AI transcription

    /// Starts recording. When it ends, `done` gets the words.
    func record(done: @escaping (AITranscription.Transcript) -> Void) async {
        guard state == .idle else { return }
        state = .starting
        problem = nil
        MeetingRecorder.shared.giveWay()
        guard await AVAudioApplication.requestRecordPermission() else {
            fail(String(localized: "Allow the microphone for Jotfolk in Settings."))
            return
        }
        guard state == .starting else { return }
        #if os(iOS)
        do {
            // Plain recording: the spoken-audio mode is for playback and the record category refuses it.
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .default, options: [])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            fail(String(localized: "The microphone is busy: \(error.localizedDescription)"))
            return
        }
        #endif
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("dictation-\(UUID().uuidString).m4a")
        // Speech at 16 kHz in mono: what transcription models hear at, a quarter of a megabyte a minute.
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 32_000,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]
        // If the small speech format isn't taken, the microphone's own rate.
        let fallback: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1]
        var made: AVAudioRecorder?
        for candidate in [settings, fallback] {
            if let recorder = try? AVAudioRecorder(url: url, settings: candidate) {
                recorder.isMeteringEnabled = true
                if recorder.prepareToRecord(), recorder.record(forDuration: AITranscription.maxSeconds) {
                    made = recorder
                    break
                }
                recorder.stop()
                try? FileManager.default.removeItem(at: url)
            }
        }
        guard let recorder = made else {
            #if os(iOS)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            #endif
            fail(String(localized: "The recording couldn't start. Try again."))
            return
        }
        self.recorder = recorder
        onTranscript = done
        levels = Array(repeating: 0, count: Self.levelCount)
        elapsed = 0
        progress = 0
        state = .recording
        meter = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(60))
                self?.measure()
            }
        }
    }

    private func measure() {
        guard state == .recording, let recorder else { return }
        recorder.updateMeters()
        let decibels = Double(recorder.averagePower(forChannel: 0))
        let loud = min(max((decibels + 50) / 40, 0), 1)
        level = max(loud, level * 0.8)
        levels.append(loud)
        if levels.count > Self.levelCount { levels.removeFirst(levels.count - Self.levelCount) }
        elapsed = recorder.currentTime
    }

    /// Ends the recording and turns it into words.
    func finishRecording() {
        guard state == .recording, let recorder else { return }
        let url = recorder.url
        stopRecorder()
        guard elapsed >= 0.5 else {
            try? FileManager.default.removeItem(at: url)
            state = .idle
            return
        }
        state = .transcribing
        progress = 0
        let done = onTranscript
        transcription = Task { [weak self] in
            do {
                let transcript = try await AITranscription.transcribe(url) { share in
                    Task { @MainActor in self?.progress = share }
                }
                try? FileManager.default.removeItem(at: url)
                guard let self, self.state == .transcribing else { return }
                self.state = .idle
                done?(transcript)
            } catch {
                try? FileManager.default.removeItem(at: url)
                guard let self, self.state == .transcribing else { return }
                self.fail((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
        }
    }

    /// Throws the recording away.
    func cancelRecording() {
        if state == .recording, let url = recorder?.url {
            stopRecorder()
            recorder = nil
            try? FileManager.default.removeItem(at: url)
        }
        transcription?.cancel()
        transcription = nil
        onTranscript = nil
        level = 0
        state = .idle
    }

    private func stopRecorder() {
        meter?.cancel()
        meter = nil
        recorder?.stop()
        recorder = nil
        level = 0
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    #if DEBUG
    /// A recording on screen without a microphone, for screenshots: `-recording [transcribing]`.
    func debugShowRecording(transcribing: Bool) {
        levels = (0..<Self.levelCount).map { index in
            let t = Double(index)
            return max(0, min(1, 0.35 + 0.35 * sin(t * 0.55) + 0.25 * sin(t * 1.7 + 1) - (index % 11 == 0 ? 0.5 : 0)))
        }
        elapsed = 83
        progress = transcribing ? 0.4 : 0
        state = transcribing ? .transcribing : .recording
    }
    #endif

    // MARK: - Live, on the device

    /// Starts listening. `update` gets the whole field each time more words are heard.
    func start(after text: String, update: @escaping (String) -> Void) async {
        guard state == .idle else { return }
        state = .starting
        problem = nil
        MeetingRecorder.shared.giveWay()
        guard await Self.authorize() else {
            fail(String(localized: "Allow the microphone and speech recognition for Jotfolk in Settings."))
            return
        }
        guard state == .starting else { return }
        guard let recognizer = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(), recognizer.isAvailable else {
            fail(String(localized: "Dictation isn't available right now."))
            return
        }
        #if os(iOS)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            fail(String(localized: "Dictation isn't available right now."))
            return
        }
        #endif

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        let feed = Feed(request: request, onLevel: Self.levelSink(self))
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else {
            fail(String(localized: "Dictation isn't available right now."))
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tap(feed))
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            fail(String(localized: "Dictation isn't available right now."))
            return
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        prefix = trimmed.isEmpty ? "" : trimmed + " "
        self.update = update
        self.engine = engine
        self.feed = feed
        task = recognizer.recognitionTask(with: request, resultHandler: Self.handler(Self.textSink(self)))
        state = .listening
    }

    /// Stops listening; the words heard so far stay in the field. A recording for AI goes on:
    /// it only ends when the person finishes or discards it.
    func stop() {
        guard state != .idle, !isRecordingKind else { return }
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        feed?.request.endAudio()
        task?.finish()
        engine = nil
        feed = nil
        task = nil
        update = nil
        level = 0
        state = .idle
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    private func fail(_ message: String) {
        problem = message
        level = 0
        state = .idle
    }

    private func heard(_ text: String?, isFinal: Bool) {
        if let text, !text.isEmpty { update?(prefix + text) }
        if isFinal { stop() }
    }

    // MARK: - Off the main actor

    /// The request and a way to report the level, handed to the audio thread.
    private nonisolated final class Feed: @unchecked Sendable {
        let request: SFSpeechAudioBufferRecognitionRequest
        let onLevel: @Sendable (Double) -> Void

        init(request: SFSpeechAudioBufferRecognitionRequest, onLevel: @escaping @Sendable (Double) -> Void) {
            self.request = request
            self.onLevel = onLevel
        }
    }

    private nonisolated static func authorize() async -> Bool {
        let speech = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    private nonisolated static func tap(_ feed: Feed) -> AVAudioNodeTapBlock {
        { buffer, _ in
            feed.request.append(buffer)
            feed.onLevel(loudness(of: buffer))
        }
    }

    private nonisolated static func handler(
        _ sink: @escaping @Sendable (String?, Bool) -> Void
    ) -> (SFSpeechRecognitionResult?, (any Error)?) -> Void {
        { result, error in
            sink(result?.bestTranscription.formattedString, result?.isFinal ?? (error != nil))
        }
    }

    private nonisolated static func levelSink(_ owner: Dictation) -> @Sendable (Double) -> Void {
        { [weak owner] level in
            Task { @MainActor [weak owner] in
                guard let owner, owner.state == .listening else { return }
                // Rises at once, falls gently.
                owner.level = max(level, owner.level * 0.82)
            }
        }
    }

    private nonisolated static func textSink(_ owner: Dictation) -> @Sendable (String?, Bool) -> Void {
        { [weak owner] text, isFinal in
            Task { @MainActor [weak owner] in owner?.heard(text, isFinal: isFinal) }
        }
    }

    /// The buffer's loudness, 0...1, from its root mean square in decibels.
    private nonisolated static func loudness(of buffer: AVAudioPCMBuffer) -> Double {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let count = Int(buffer.frameLength)
        var sum: Float = 0
        for index in 0..<count { sum += samples[index] * samples[index] }
        let rms = sqrt(sum / Float(count))
        let decibels = 20 * log10(max(rms, 0.000_01))
        return Double(min(max((decibels + 50) / 40, 0), 1))
    }
}
