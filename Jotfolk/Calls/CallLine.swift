import Foundation
import JotfolkCore

/// The line a call goes through: Jotfolk's own server, which holds the key and counts the time.
nonisolated final class CallLine: NSObject, Sendable {
    struct Standing: Sendable { var isAvailable: Bool; var remaining: Int }

    enum End: Error, Sendable { case limit, long, busy, unavailable, lost }

    private static func address(_ config: CloudConfig) -> URL { config.url.appendingPathComponent("functions/v1/calls") }

    /// Whether one can call now, and the seconds left of today.
    static func standing(_ token: String, _ config: CloudConfig = .jotfolk) async -> Standing? {
        var request = URLRequest(url: address(config), timeoutInterval: 15)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200, let said = try? JSONValue(data: data) else { return nil }
        return Standing(isAvailable: said["available"]?.boolValue == true, remaining: said["remaining"]?.intValue ?? 0)
    }

    private let task: URLSessionWebSocketTask

    init(token: String, config: CloudConfig = .jotfolk) {
        var parts = URLComponents(url: Self.address(config), resolvingAgainstBaseURL: false)!
        parts.scheme = "wss"
        var request = URLRequest(url: parts.url!, timeoutInterval: 20)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        task = URLSession.shared.webSocketTask(with: request)
        task.maximumMessageSize = 4_000_000
        super.init()
    }

    /// What's said on the other end, until it ends.
    func open(_ opening: JSONValue) -> AsyncThrowingStream<JSONValue, any Error> {
        AsyncThrowingStream { continuation in
            task.resume()
            let reading = Task { [task] in
                do {
                    try await task.send(.string(String(decoding: try opening.data(), as: UTF8.self)))
                    while !Task.isCancelled {
                        guard case .string(let words) = try await task.receive(), let said = try? JSONValue(data: Data(words.utf8)) else { continue }
                        continuation.yield(said["message"] ?? said)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: Self.why(task))
                }
            }
            continuation.onTermination = { _ in reading.cancel() }
        }
    }

    private static func why(_ task: URLSessionWebSocketTask) -> End {
        switch (task.response as? HTTPURLResponse)?.statusCode {
        case 429: return .busy
        case 401, 403, 500, 502, 503, 504, 404: return .unavailable
        default: break
        }
        switch task.closeCode.rawValue {
        case 4001: return .limit
        case 4004: return .long
        case 4002, 4003: return .unavailable
        default: return .lost
        }
    }

    /// The microphone: "a" and the sound, which the server doesn't have to take apart.
    func send(sound: String) { task.send(.string("a" + sound)) { _ in } }

    func send(_ message: JSONValue) {
        guard let data = try? message.data() else { return }
        task.send(.string(String(decoding: data, as: UTF8.self))) { _ in }
    }

    func close() { task.cancel(with: .normalClosure, reason: nil) }
}
