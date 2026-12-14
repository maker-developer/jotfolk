import Foundation
import Observation
import Speech
import AVFoundation

/// Dictating a message to Jot: the microphone's sound turns into words as you speak, added
/// after what is already in the field. It stops when you tap again or when you go quiet.
///
/// The audio and the recognizer call back on their own threads, so everything they run is made
/// outside the main actor (the `nonisolated static` builders below) and hops back to it.
@MainActor
@Observable
final class Dictation {
    enum State: Equatable {
        case idle
        case starting
        case listening
    }

    private(set) var state: State = .idle
    /// How loud the voice is right now, 0...1, for the bars in the button.
    private(set) var level: Double = 0
    /// Why dictation couldn't start, to show once.
    var problem: String?

    var isActive: Bool { state != .idle }

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var feed: Feed?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var prefix = ""
    @ObservationIgnored private var update: ((String) -> Void)?

    /// Starts listening. `update` gets the whole field each time more words are heard.
    func start(after text: String, update: @escaping (String) -> Void) async {
        guard state == .idle else { return }
        state = .starting
        problem = nil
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

    /// Stops listening; the words heard so far stay in the field.
    func stop() {
        guard state != .idle else { return }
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
            Task { @MainActor in
                guard let owner, owner.state == .listening else { return }
                // Rises at once, falls gently.
                owner.level = max(level, owner.level * 0.82)
            }
        }
    }

    private nonisolated static func textSink(_ owner: Dictation) -> @Sendable (String?, Bool) -> Void {
        { [weak owner] text, isFinal in
            Task { @MainActor in owner?.heard(text, isFinal: isFinal) }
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
