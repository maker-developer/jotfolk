import Foundation
import Observation
import AVFoundation
import NaturalLanguage

/// Reads one of Jot's answers aloud, in a voice for the answer's language. One at a time:
/// starting another stops the first. The synthesizer reports back on its own thread, so its
/// delegate lives outside the main actor and hops back.
@MainActor
@Observable
final class SpeechReader {
    static let shared = SpeechReader()

    /// The text being read, so its button can show Stop.
    private(set) var current: String?

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private let relay = Relay()
    /// The utterance being spoken, so a late "cancelled" from the previous one is ignored.
    @ObservationIgnored private var speaking: ObjectIdentifier?

    private init() {
        synthesizer.delegate = relay
        relay.onFinish = Self.finishSink(self)
    }

    private nonisolated static func finishSink(_ owner: SpeechReader) -> @Sendable (ObjectIdentifier) -> Void {
        { [weak owner] utterance in
            Task { @MainActor in
                guard let owner, owner.speaking == utterance else { return }
                owner.finished()
            }
        }
    }

    func isReading(_ text: String) -> Bool { current == text }

    /// Reads `text`, or stops if it is the one being read.
    func toggle(_ text: String) {
        if current == text {
            stop()
            return
        }
        stop()
        let spoken = Self.spoken(text)
        guard !spoken.isEmpty else { return }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        let utterance = AVSpeechUtterance(string: spoken)
        utterance.voice = AVSpeechSynthesisVoice(language: Self.language(of: spoken))
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        current = text
        speaking = ObjectIdentifier(utterance)
        synthesizer.speak(utterance)
    }

    func stop() {
        guard current != nil else { return }
        speaking = nil
        synthesizer.stopSpeaking(at: .immediate)
        finished()
    }

    private func finished() {
        current = nil
        speaking = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    /// The answer without Markdown marks, code blocks or table rules, the way a person reads it.
    private static func spoken(_ text: String) -> String {
        var lines: [String] = []
        var inCode = false
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                inCode.toggle()
                continue
            }
            if inCode || trimmed.hasPrefix("|") { continue }
            lines.append(trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "#>-*• ")))
        }
        return BackgroundAnswer.plainText(of: lines.joined(separator: "\n"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The answer's language (a BCP 47 code the voices know), or the device's.
    private static func language(of text: String) -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        if let language = recognizer.dominantLanguage?.rawValue { return language }
        return Locale.current.language.languageCode?.identifier ?? "en"
    }

    /// Hears when the voice finishes or is cancelled.
    private nonisolated final class Relay: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
        var onFinish: (@Sendable (ObjectIdentifier) -> Void)?

        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
            onFinish?(ObjectIdentifier(utterance))
        }

        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
            onFinish?(ObjectIdentifier(utterance))
        }
    }
}
