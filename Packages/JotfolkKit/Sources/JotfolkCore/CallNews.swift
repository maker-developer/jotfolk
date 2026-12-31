import Foundation

/// What's being done while they're on a call, and when the voice tells it: as it happens, and not all
/// together when it's over, when they've already seen it on the screen. Whatever is new it knows at
/// once, without a word, to answer from; out loud it says one thing now and then, each only once, and
/// less often the longer it takes.
public struct CallNews: Equatable, Sendable {
    public enum Telling: Equatable, Sendable { case aloud(String), quietly(String) }

    /// What it has been on, from the first; the last is what it's on now.
    public private(set) var trail: [String] = []
    private var told: Set<String> = []
    /// The last one said out loud, and how many have been.
    private var last = ""
    private var count = 0
    private var known = ""
    private var knownAt = -Double.infinity

    public init() {}

    /// - Parameters:
    ///   - doing: what it's on, in a few words; `nil` between one thing and the next.
    ///   - now: any clock that only goes forward, in seconds.
    ///   - stillness: how long nobody has said anything; `nil` while someone does, or is about to.
    public mutating func hear(_ doing: String?, at now: Double, stillness: Double?) -> Telling? {
        guard let doing = doing?.trimmingCharacters(in: CharacterSet(charactersIn: " .…\n")), !doing.isEmpty else { return nil }
        if trail.last != doing {
            trail.append(doing)
            if trail.count > 12 { trail.removeFirst() }
        }
        if let stillness, stillness >= pause(before: doing), told.insert(doing).inserted {
            (last, known, knownAt) = (doing, doing, now)
            count += 1
            return .aloud(doing)
        }
        guard known != doing, now - knownAt >= 1.5 else { return nil }
        (known, knownAt) = (doing, now)
        return .quietly(doing)
    }

    /// How long it's quiet before saying another: longer each time, and more when it's the same kind of
    /// thing as the last (“Pulsando…”, “Pulsando…”).
    private func pause(before doing: String) -> Double {
        // One, two, four, seven… seconds: at the start it goes along with what they see, and a long job isn't a commentary.
        let long = min(1 + Double(count * (count + 1)) / 2, 14)
        return Self.verb(doing) == Self.verb(last) ? long * 1.6 : long
    }
    private static func verb(_ text: String) -> Substring? { text.split(separator: " ").first }

    /// Where it stands, for whoever asks.
    public var standing: String {
        guard let now = trail.last else { return "just starting" }
        let before = trail.dropLast().suffix(5)
        return "right now, “\(now)”" + (before.isEmpty ? "" : "; before that, " + before.map { "“\($0)”" }.joined(separator: ", "))
    }
}
