import Foundation
import JotfolkCore

/// The line a call goes through: Jotfolk's own server, which holds the key and counts the time. A line
/// lasts about two minutes, so a long call goes from one to the next (`JotCall`).
nonisolated final class CallLine: NSObject, Sendable {
    struct Standing: Sendable { var isAvailable: Bool; var remaining: Int }

    /// `again`: nobody took it, which is often only the server making room.
    enum End: Error, Sendable { case limit, long, busy, unavailable, again, lost }

    /// The two doors to the same server: each has a life of its own, so while a line ends in one the
    /// next begins in the other.
    enum Door: String, Sendable {
        case one = "calls", other = "calls-b"
        var next: Door { self == .one ? .other : .one }
    }

    /// Whether one can call now, and the seconds left of today.
    static func standing(_ token: String, _ config: CloudConfig = .jotfolk) async -> Standing? {
        // Read from the account and not asked of the server that carries calls: just asking would wake it,
        // and a line lasts what's left of its two minutes and a half.
        func rows(_ path: String) async -> [JSONValue]? {
            guard let url = URL(string: config.url.appendingPathComponent("rest/v1").absoluteString + "/" + path) else { return nil }
            var request = URLRequest(url: url, timeoutInterval: 15)
            request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            guard let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return (try? JSONValue(data: data))?.arrayValue
        }
        guard let switches = await rows("server_switches?key=eq.jot_calls&select=enabled"), let spent = await rows("jot_calls?day=eq.\(today)&select=seconds") else { return nil }
        return Standing(isAvailable: switches.first?["enabled"]?.boolValue == true, remaining: max(daily - spent.reduce(0) { $0 + ($1["seconds"]?.intValue ?? 0) }, 0))
    }

    /// The seconds a day of an account, with Jot and all its agents, and its day, as
    /// public.call_day_seconds() and call_today() have them.
    static let daily = 3_600
    private static var today: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let day = calendar.dateComponents([.year, .month, .day], from: .now)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }

    #if DEBUG
    static var pretend: String? {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "-callHost").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
    }
    #endif

    private let task: URLSessionWebSocketTask

    init(token: String, door: Door = .one, config: CloudConfig = .jotfolk) {
        var parts = URLComponents(url: config.url.appendingPathComponent("functions/v1/" + door.rawValue), resolvingAgainstBaseURL: false)!
        parts.scheme = "wss"
        #if DEBUG
        // A pretend server on the Mac: `-callHost 127.0.0.1:8899`.
        if let host = Self.pretend?.split(separator: ":"), host.count == 2 {
            parts.scheme = "ws"
            parts.host = String(host[0])
            parts.port = Int(host[1])
        }
        #endif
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
        case 502, 503, 504: return .again
        case 401, 403, 500, 404: return .unavailable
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
