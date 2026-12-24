import AVFoundation
import Observation
import JotfolkCore

/// How each voice sounds: it says a sentence, asked of the same server as the calls the first time and
/// kept on the device after, so it's paid for once.
@MainActor
@Observable
final class VoiceSamples {
    static let shared = VoiceSamples()

    /// The one that's on its way, and the one that's heard.
    private(set) var loading: CallVoice?
    private(set) var playing: CallVoice?
    /// How loud it is, from 0 to 1.
    private(set) var level = 0.0

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var line: CallLine?

    private static var folder: URL? { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("Voices", isDirectory: true) }
    private static func file(_ voice: CallVoice) -> URL? { folder?.appendingPathComponent(voice.rawValue + ".wav") }
    /// In the voice's own language, whatever the app's.
    private static func sentence(_ voice: CallVoice) -> String {
        voice.accent == .english ? "Hi! This is how I sound when you call me." : "¡Hola! Así sueno cuando me llamas."
    }

    func play(_ voice: CallVoice) {
        stop()
        guard !JotCall.shared.isOn else { return }
        #if DEBUG
        // Without an account there's no voice to ask for: something that moves like one.
        if AgentsStore.isSample { return pretend(voice) }
        #endif
        task = Task {
            if let sound = Self.file(voice).flatMap({ try? Data(contentsOf: $0) }) { return await hear(sound, voice) }
            loading = voice
            let sound = await fetch(voice)
            guard !Task.isCancelled else { return }
            loading = nil
            guard let sound else { return }
            if let folder = Self.folder, let file = Self.file(voice) {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? sound.write(to: file, options: .atomic)
            }
            await hear(sound, voice)
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        line?.close()
        line = nil
        player?.stop()
        player = nil
        loading = nil
        playing = nil
        level = 0
    }

    #if DEBUG
    private func pretend(_ voice: CallVoice) {
        task = Task {
            loading = voice
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            loading = nil
            playing = voice
            for beat in 0..<60 where !Task.isCancelled {
                level = max(0, sin(Double(beat) * 0.55)) * (0.55 + 0.45 * sin(Double(beat) * 0.17))
                try? await Task.sleep(for: .milliseconds(60))
            }
            guard !Task.isCancelled else { return }
            playing = nil
            level = 0
        }
    }
    #endif

    private func hear(_ sound: Data, _ voice: CallVoice) async {
        guard let player = try? AVAudioPlayer(data: sound) else { return }
        MeetingRecorder.shared.giveWay()
        #if os(iOS)
        // It's heard though the phone is on silent: they've asked for it.
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        player.isMeteringEnabled = true
        player.play()
        self.player = player
        playing = voice
        while player.isPlaying, !Task.isCancelled {
            player.updateMeters()
            level = min(max((Double(player.averagePower(forChannel: 0)) + 45) / 38, 0), 1)
            try? await Task.sleep(for: .milliseconds(60))
        }
        #if os(iOS)
        if !JotCall.shared.isOn {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        }
        #endif
        guard !Task.isCancelled else { return }
        self.player = nil
        playing = nil
        level = 0
    }

    private func fetch(_ voice: CallVoice) async -> Data? {
        for attempt in 0..<4 {
            guard !Task.isCancelled, let token = try? await CloudAccount.shared.accessToken() else { return nil }
            let line = CallLine(token: token, door: attempt % 2 == 0 ? .one : .other)
            self.line = line
            var sound = Data()
            do {
                for try await said in line.open(["type": "call.start", "voice": .string(voice.rawValue), "sample": .string(Self.sentence(voice))]) {
                    if said["type"]?.stringValue == "response.output_audio.delta", let piece = said["delta"]?.stringValue.flatMap({ Data(base64Encoded: $0) }) { sound += piece }
                    if said["type"]?.stringValue == "response.done" { break }
                }
            } catch CallLine.End.again {
                try? await Task.sleep(for: .seconds(1.5))
                continue
            } catch {}
            line.close()
            // Half a second or less isn't the sentence.
            return sound.count > Int(CallAudio.rate) ? Self.wave(sound) : nil
        }
        return nil
    }

    /// The bare sound with a WAV's heading, for the system to play.
    private static func wave(_ sound: Data) -> Data {
        var head = Data()
        func text(_ words: String) { head += Data(words.utf8) }
        func number<Number: FixedWidthInteger>(_ value: Number) { withUnsafeBytes(of: value.littleEndian) { head += Data($0) } }
        let rate = UInt32(CallAudio.rate)
        text("RIFF"); number(UInt32(36 + sound.count)); text("WAVEfmt "); number(UInt32(16)); number(UInt16(1)); number(UInt16(1))
        number(rate); number(rate * 2); number(UInt16(2)); number(UInt16(16)); text("data"); number(UInt32(sound.count))
        return head + sound
    }
}
