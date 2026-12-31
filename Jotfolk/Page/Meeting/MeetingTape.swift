import AVFoundation

/// The microphone while a meeting is recorded: a small file of the voice, the same sound handed to
/// whoever writes it down, and how loud it is. Stopped and started again (a pause, headphones that
/// come and go), it goes on in the same file, with no gap.
nonisolated final class MeetingTape: @unchecked Sendable {
    /// An hour is some 14 MB.
    private static let rate = 16_000.0
    private static var settings: [String: Any] {
        [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 32_000]
    }
    private static let voice = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false)!

    let url: URL
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var file: AVAudioFile?
    private var frames: AVAudioFramePosition = 0
    private var isRunning = false
    private var watch: (any NSObjectProtocol)?
    private let onSound: @Sendable (AVAudioPCMBuffer) -> Void
    /// How loud it is, 0 to 1, some ten times a second.
    private let onLevel: @Sendable (Double) -> Void

    init(url: URL, onSound: @escaping @Sendable (AVAudioPCMBuffer) -> Void, onLevel: @escaping @Sendable (Double) -> Void) throws {
        self.url = url
        self.onSound = onSound
        self.onLevel = onLevel
        file = try AVAudioFile(forWriting: url, settings: Self.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
    }

    /// How much is recorded, in seconds.
    var seconds: Double { lock.withLock { Double(frames) / Self.rate } }

    func start() throws {
        #if os(iOS)
        // The device's own microphone hears a room better than a headset's.
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .default, options: [])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        #endif
        try listen()
        isRunning = true
        if watch == nil {
            watch = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
                guard let self, isRunning else { return }
                try? listen()
            }
        }
    }

    func pause() {
        guard isRunning else { return }
        isRunning = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        #endif
    }

    /// Ends the file, whole and ready to be heard.
    func stop() {
        pause()
        if let watch { NotificationCenter.default.removeObserver(watch) }
        watch = nil
        lock.withLock {
            file?.close()
            file = nil
        }
    }

    private func listen() throws {
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0, let converter = AVAudioConverter(from: format, to: Self.voice) else {
            throw CocoaError(.featureUnsupported)
        }
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate / 10), format: format) { [weak self] buffer, _ in
            guard let self, let sound = converter.converted(buffer) else { return }
            lock.withLock {
                guard let file = self.file, (try? file.write(from: sound)) != nil else { return }
                self.frames += AVAudioFramePosition(sound.frameLength)
                // In the order it was written, so its times are the file's.
                self.onSound(sound)
            }
            onLevel(Self.loudness(sound))
        }
        engine.prepare()
        try engine.start()
    }

    /// From 0 to 1, as the ear takes it.
    private static func loudness(_ buffer: AVAudioPCMBuffer) -> Double {
        guard let sound = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) { sum += sound[index] * sound[index] }
        let level = 20 * log10(max(sqrt(Double(sum) / Double(buffer.frameLength)), 0.000_01))
        return min(max((level + 52) / 42, 0), 1)
    }

    /// A recording made elsewhere, as small as one of ours; answers how long it is and its levels.
    @concurrent
    static func copy(_ source: URL, to url: URL) async throws -> (seconds: Double, levels: [Double]) {
        let audio = try AVAudioFile(forReading: source)
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard let converter = AVAudioConverter(from: audio.processingFormat, to: voice) else { throw CocoaError(.fileReadCorruptFile) }
        let piece = AVAudioFrameCount(audio.processingFormat.sampleRate / 4)
        var levels: [Double] = [], frames: AVAudioFramePosition = 0
        while audio.framePosition < audio.length {
            try Task.checkCancellation()
            guard let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: piece) else { break }
            try audio.read(into: buffer, frameCount: piece)
            guard buffer.frameLength > 0 else { break }
            guard let sound = converter.converted(buffer) else { continue }
            try file.write(from: sound)
            frames += AVAudioFramePosition(sound.frameLength)
            levels.append(loudness(sound))
        }
        file.close()
        return (Double(frames) / rate, levels)
    }
}
