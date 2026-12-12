import AVFoundation

/// Short interface sounds. Quiet, ambient (silent with the ring/silent switch on iPhone, and
/// never stops other apps' music), and one per action even when several things go at once.
@MainActor
enum Sounds {
    private static var deletePlayer: AVAudioPlayer?
    private static var lastDelete = Date.distantPast

    /// Loads the sounds ahead of time so the first one isn't late. Call at launch.
    static func prepare() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        #endif
        guard deletePlayer == nil, let url = Bundle.main.url(forResource: "delete", withExtension: "caf") else { return }
        deletePlayer = try? AVAudioPlayer(contentsOf: url)
        deletePlayer?.volume = 0.35
        deletePlayer?.prepareToPlay()
    }

    /// The soft swoosh for deleting a page, block, row or anything else.
    static func delete() {
        // Deleting several things at once still sounds once.
        guard Date.now.timeIntervalSince(lastDelete) > 0.4 else { return }
        lastDelete = .now
        prepare()
        deletePlayer?.currentTime = 0
        deletePlayer?.play()
    }
}
