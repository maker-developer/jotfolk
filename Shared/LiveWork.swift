#if os(iOS)
import ActivityKit
import AppIntents
import Foundation

/// A call, or a meeting being recorded, as the Dynamic Island and the Lock Screen show it while the
/// person is somewhere else.
nonisolated struct LiveWork: ActivityAttributes {
    enum Kind: String, Codable, Sendable { case call, meeting }

    struct ContentState: Codable, Hashable, Sendable {
        /// `rest` is a call that's muted, or a meeting that's paused.
        enum Phase: String, Codable, Sendable { case starting, on, rest, ending }
        var phase: Phase
        /// Who's called, or what the meeting is called.
        var name: String
        /// When it would have begun with no pauses, for its clock.
        var began: Date
        /// How long it had been going when it was paused.
        var elapsed: TimeInterval
        /// Past the hour its clock needs more room.
        var isLong: Bool
    }

    var kind: Kind
    /// The face of whoever is called.
    var mark: String
    /// Where a tap goes.
    var link: URL?
}

/// What its buttons do in the app, which is where they run.
@MainActor
enum LiveHands {
    static var rest: ((LiveWork.Kind) -> Void)?
    static var end: ((LiveWork.Kind) -> Void)?
}

/// Mutes a call or pauses a meeting, and back. It's about recording, or the system wouldn't let the
/// microphone open again from outside the app.
struct LiveRestIntent: LiveActivityIntent, AudioRecordingIntent {
    static let title: LocalizedStringResource = "Mute or Pause"
    static let isDiscoverable = false
    @Parameter(title: "Kind") var kind: String

    init() {}
    init(_ kind: LiveWork.Kind) { self.kind = kind.rawValue }

    @MainActor func perform() async throws -> some IntentResult {
        LiveWork.Kind(rawValue: kind).map { LiveHands.rest?($0) }
        return .result()
    }
}

/// Hangs up, or finishes the meeting.
struct LiveEndIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Hang Up or Finish"
    static let isDiscoverable = false
    @Parameter(title: "Kind") var kind: String

    init() {}
    init(_ kind: LiveWork.Kind) { self.kind = kind.rawValue }

    @MainActor func perform() async throws -> some IntentResult {
        LiveWork.Kind(rawValue: kind).map { LiveHands.end?($0) }
        return .result()
    }
}
#endif
