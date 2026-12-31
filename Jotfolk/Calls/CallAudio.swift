import AVFoundation
import Foundation

/// The sound of a call: the microphone out, in pieces of a tenth of a second, and Jot's voice in, as
/// it comes. The system takes Jot's voice out of what the microphone hears, so it doesn't hear itself
/// and one can talk over it.
nonisolated final class CallAudio: @unchecked Sendable {
    /// What both ends speak: 16-bit words, one channel, 24,000 a second.
    static let rate = 24_000.0

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let voice = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: CallAudio.rate, channels: 1, interleaved: false)!
    private let lock = NSLock()
    private var isMuted = false
    /// Pieces of Jot's voice still to be heard; the count starts over when they're thrown away.
    private var waiting = 0
    private var turn = 0
    private var watch: (any NSObjectProtocol)?

    /// A piece of the microphone in base64, and how loud it was.
    private let onHeard: @Sendable (String, Double) -> Void
    /// How loud Jot is being, and whether there's any of it left to hear.
    private let onSpoken: @Sendable (Double, Bool) -> Void

    init(onHeard: @escaping @Sendable (String, Double) -> Void, onSpoken: @escaping @Sendable (Double, Bool) -> Void) {
        self.onHeard = onHeard
        self.onSpoken = onSpoken
    }

    func start() throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try session.setActive(true)
        #endif
        // Without it (the simulator can lack it) the call still works, with headphones better.
        try? engine.inputNode.setVoiceProcessingEnabled(true)
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: voice)
        listen()
        engine.prepare()
        try engine.start()
        player.play()
        // Headphones come and go in the middle of a call: the engine stops, and it's started again.
        watch = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in self?.again() }
    }

    func stop() {
        if let watch { NotificationCenter.default.removeObserver(watch) }
        watch = nil
        engine.inputNode.removeTap(onBus: 0)
        player.stop()
        engine.stop()
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        #endif
    }

    /// Muted it goes on sending silence: the call would be dropped with nothing at all.
    func mute(_ isOn: Bool) { lock.withLock { isMuted = isOn } }

    func useSpeaker(_ isOn: Bool) {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().overrideOutputAudioPort(isOn ? .speaker : .none)
        #endif
    }

    private func again() {
        engine.inputNode.removeTap(onBus: 0)
        listen()
        engine.prepare()
        try? engine.start()
        player.play()
    }

    // MARK: Hearing

    private func listen() {
        let input = engine.inputNode, format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              let words = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Self.rate, channels: 1, interleaved: true),
              let one = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: format.sampleRate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: one, to: words) else { return }
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate / 10), format: format) { [weak self] buffer, _ in
            self?.heard(buffer, one, converter, words)
        }
    }

    private func heard(_ buffer: AVAudioPCMBuffer, _ one: AVAudioFormat, _ converter: AVAudioConverter, _ words: AVAudioFormat) {
        // The first channel is the voice; the others, when there are, are for taking echoes out.
        guard buffer.frameLength > 0, let from = buffer.floatChannelData?[0], let mono = AVAudioPCMBuffer(pcmFormat: one, frameCapacity: buffer.frameLength),
              let out = AVAudioPCMBuffer(pcmFormat: words, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * Self.rate / one.sampleRate) + 32) else { return }
        mono.frameLength = buffer.frameLength
        mono.floatChannelData![0].update(from: from, count: Int(buffer.frameLength))
        var isGiven = false
        var trouble: NSError?
        converter.convert(to: out, error: &trouble) { _, status in
            status.pointee = isGiven ? .noDataNow : .haveData
            isGiven = true
            return mono
        }
        guard trouble == nil, out.frameLength > 0, let sound = out.int16ChannelData?[0] else { return }
        let bytes = Int(out.frameLength) * 2, isMuted = lock.withLock { self.isMuted }
        let data = isMuted ? Data(count: bytes) : Data(bytes: sound, count: bytes)
        onHeard(data.base64EncodedString(), isMuted ? 0 : Self.loudness(from, Int(buffer.frameLength)))
    }

    // MARK: Speaking

    func speak(_ base64: String) {
        guard let data = Data(base64Encoded: base64), data.count >= 2, let buffer = AVAudioPCMBuffer(pcmFormat: voice, frameCapacity: AVAudioFrameCount(data.count / 2)) else { return }
        buffer.frameLength = AVAudioFrameCount(data.count / 2)
        let sound = buffer.floatChannelData![0]
        data.withUnsafeBytes { raw in
            for (index, word) in raw.bindMemory(to: Int16.self).enumerated() where index < Int(buffer.frameLength) { sound[index] = Float(Int16(littleEndian: word)) / 32_768 }
        }
        let loud = Self.loudness(sound, Int(buffer.frameLength))
        let now = lock.withLock { waiting += 1; return turn }
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            guard let self else { return }
            let left: Int? = lock.withLock {
                guard self.turn == now else { return nil }
                self.waiting -= 1
                return self.waiting
            }
            if let left { onSpoken(left == 0 ? 0 : loud, left > 0) }
        }
        onSpoken(loud, true)
    }

    /// They've started talking: what was left to say isn't said.
    func hush() {
        lock.withLock { turn += 1; waiting = 0 }
        player.stop()
        player.play()
        onSpoken(0, false)
    }

    /// From 0 to 1, as the ear takes it.
    private static func loudness(_ sound: UnsafePointer<Float>, _ count: Int) -> Double {
        guard count > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<count { sum += sound[index] * sound[index] }
        let level = 20 * log10(max(sqrt(Double(sum) / Double(count)), 0.000_01))
        return min(max((level + 50) / 42, 0), 1)
    }
}
