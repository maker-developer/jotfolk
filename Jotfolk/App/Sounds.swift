import AVFoundation

/// Short interface sounds, all made for Jotfolk (see `scripts/generate_sounds.py`). Quiet,
/// ambient (silent with the ring/silent switch on iPhone, and never stops other apps' music),
/// and one per action even when several things go at once. They can be turned off in Account.
@MainActor
enum Sounds {
    enum Effect: String, CaseIterable {
        /// Deleting a page, block, row or anything else: a soft swoosh.
        case delete
        /// Undoing: the delete swoosh played backwards.
        case undo
        /// Checking off a to-do: a light wooden tick.
        case done
        /// The last task of the day is done: a rising arpeggio.
        case dayDone
        /// Sending a message to Jot: a little whoosh.
        case send
        /// Jot finished answering: two warm notes.
        case reply
        /// Jot made something (a page, a to-do, a table): a round pop.
        case create
        /// A new page, or a template filling one: paper sliding into place.
        case newPage
        /// Dropping a block where it goes: a soft thock.
        case drop
        /// Getting a template: a bright ding.
        case acquire
        /// Jot wakes up and stretches: a tiny "mrrp".
        case wake

        var volume: Float {
            switch self {
            case .delete, .undo: 0.35
            case .done: 0.4
            case .dayDone, .acquire: 0.38
            case .send: 0.22
            case .reply: 0.25
            case .create, .drop: 0.3
            case .newPage: 0.3
            case .wake: 0.28
            }
        }
    }

    /// The setting in Account; on unless the person turned sounds off.
    static let enabledKey = "sounds.enabled"
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    private static var players: [Effect: AVAudioPlayer] = [:]
    private static var lastPlayed: [Effect: Date] = [:]
    private static var isSessionReady = false

    /// Loads the sounds ahead of time so the first one isn't late. Call at launch.
    static func prepare() {
        #if os(iOS)
        if !isSessionReady {
            try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            isSessionReady = true
        }
        #endif
        for effect in Effect.allCases where players[effect] == nil {
            guard let url = Bundle.main.url(forResource: effect.rawValue, withExtension: "caf"),
                  let player = try? AVAudioPlayer(contentsOf: url) else { continue }
            player.volume = effect.volume
            player.prepareToPlay()
            players[effect] = player
        }
    }

    static func play(_ effect: Effect) {
        guard isEnabled else { return }
        // Doing several things at once still sounds once.
        if let last = lastPlayed[effect], Date.now.timeIntervalSince(last) < 0.12 { return }
        lastPlayed[effect] = .now
        prepare()
        guard let player = players[effect] else { return }
        player.currentTime = 0
        player.play()
    }

    /// The soft swoosh for deleting a page, block, row or anything else.
    static func delete() {
        if let last = lastPlayed[.delete], Date.now.timeIntervalSince(last) < 0.4 { return }
        play(.delete)
    }
}
