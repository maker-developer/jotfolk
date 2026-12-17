import Foundation
import AVFoundation
import JotfolkCore

/// Turns speech into text with OpenAI's transcription models, using the owner's key from the
/// Keychain: a dictated message, a class recorded in the chat, or an audio or video file.
/// Long audio is cut into pieces of ten minutes, sent three at a time and joined in order, so a
/// one-hour class takes about as long as a few short ones.
nonisolated enum AITranscription {
    static let endpoint = URL(string: "https://api.openai.com/v1/audio/transcriptions")!
    /// Each piece sent: well under the models' length and size limits.
    static let pieceSeconds: Double = 600
    /// The longest audio taken: four hours.
    static let maxSeconds: Double = 4 * 3600

    /// Whether there is a key to transcribe with.
    static var isAvailable: Bool { KeychainStore.openAIKey() != nil }

    /// The model used: the best one the key listed, else OpenAI's current transcriber.
    static var model: String {
        UserDefaults.standard.string(forKey: AssistantModelChoice.transcriptionKey) ?? "gpt-4o-transcribe"
    }

    struct Transcript: Sendable {
        let text: String
        let seconds: Double
    }

    enum Failure: LocalizedError {
        case noKey, empty, tooLong, unreadable, server(String)

        var errorDescription: String? {
            switch self {
            case .noKey: String(localized: "Add your OpenAI key to transcribe with AI.")
            case .empty: String(localized: "No words were heard in the audio.")
            case .tooLong: String(localized: "The audio is longer than four hours.")
            case .unreadable: String(localized: "This file's audio can't be read.")
            case .server(let message): message
            }
        }
    }

    /// Transcribes a recording or any audio or video file. `progress` goes from 0 to 1 as its
    /// pieces come back.
    static func transcribe(_ url: URL, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Transcript {
        guard let key = KeychainStore.openAIKey() else { throw Failure.noKey }
        let asset = AVURLAsset(url: url)
        let seconds: Double
        do {
            seconds = try await asset.load(.duration).seconds
        } catch {
            throw Failure.unreadable
        }
        guard seconds.isFinite, seconds > 0.3 else { throw Failure.empty }
        guard seconds <= maxSeconds else { throw Failure.tooLong }

        let model = model
        let count = max(1, Int((seconds / pieceSeconds).rounded(.up)))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("transcribe-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        progress(0.02)
        var texts = [String](repeating: "", count: count)
        var done = 0
        try await withThrowingTaskGroup(of: (Int, String).self) { group in
            var next = 0
            func addPiece() throws {
                let index = next
                next += 1
                group.addTask {
                    let file = try await piece(index, of: count, from: asset, source: url, seconds: seconds, in: folder)
                    return (index, try await send(file, key: key, model: model))
                }
            }
            // Three at a time: fast, without flooding the connection.
            for _ in 0..<min(3, count) { try addPiece() }
            while let (index, text) = try await group.next() {
                texts[index] = text
                done += 1
                progress(0.05 + 0.95 * Double(done) / Double(count))
                if next < count { try addPiece() }
            }
        }
        let text = texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        guard !text.isEmpty else { throw Failure.empty }
        return Transcript(text: text, seconds: seconds)
    }

    /// One piece as a small M4A. A short recording already made as one is sent as it is.
    private static func piece(_ index: Int, of count: Int, from asset: AVURLAsset, source: URL, seconds: Double, in folder: URL) async throws -> URL {
        let size = (try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? .max
        if count == 1, source.pathExtension.lowercased() == "m4a", size < 20_000_000 { return source }
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw Failure.unreadable
        }
        let start = Double(index) * pieceSeconds
        session.timeRange = CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600),
            duration: CMTime(seconds: min(pieceSeconds, seconds - start), preferredTimescale: 600)
        )
        let output = folder.appendingPathComponent("piece-\(index).m4a")
        do {
            try await session.export(to: output, as: .m4a)
        } catch {
            throw Failure.unreadable
        }
        return output
    }

    /// Sends one file and returns its words.
    private static func send(_ file: URL, key: String, model: String) async throws -> String {
        let audio = try Data(contentsOf: file)
        let boundary = "jotfolk-\(UUID().uuidString)"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        field("model", model)
        field("response_format", "json")
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.m4a\"\r\nContent-Type: audio/mp4\r\n\r\n".utf8))
        body.append(audio)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var request = URLRequest(url: endpoint, timeoutInterval: 300)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await URLSession.shared.upload(for: request, from: body)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = try? JSONValue(data: data)
        guard (200..<300).contains(status) else {
            throw Failure.server("OpenAI: " + (AssistantFailure.message(in: json) ?? "HTTP \(status)"))
        }
        return json?["text"]?.stringValue ?? ""
    }
}
