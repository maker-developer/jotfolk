#if os(iOS)
@preconcurrency import AVFoundation
import SwiftUI
import JotfolkDesign

/// What the camera's screen shows and does: whether it can be used, how near it looks, its light and
/// the photo just taken.
@MainActor @Observable
final class CameraModel {
    enum Stage { case opening, live, refused, away }
    enum Light: CaseIterable {
        case auto, on, off
        var mode: AVCaptureDevice.FlashMode { switch self { case .auto: .auto; case .on: .on; case .off: .off } }
    }

    private(set) var stage = Stage.opening
    private(set) var stops: [CameraEngine.Stop] = []
    private(set) var stop: CameraEngine.Stop?
    /// How near it looks, as it's written: 0.5, 1, 2.3…
    private(set) var nearness = 1.0
    private(set) var isFront = false
    private(set) var isChanging = false
    private(set) var isTaking = false
    /// Where it was touched to focus, on the screen.
    private(set) var touched: CGPoint?
    var light = Light.auto
    /// Taken, and not yet used.
    var photo: UIImage?
    /// The last one didn't come out.
    var failed = false

    @ObservationIgnored private(set) lazy var engine = CameraEngine()
    /// Where what it sees is drawn, which knows how the device is held.
    @ObservationIgnored weak var feed: AVCaptureVideoPreviewLayer?
    @ObservationIgnored private var level: AVCaptureDevice.RotationCoordinator?
    @ObservationIgnored private var levelWatch: NSKeyValueObservation?
    @ObservationIgnored private var watches: [any NSObjectProtocol] = []
    @ObservationIgnored private var pinchedFrom: Double?
    @ObservationIgnored private var forgetting: Task<Void, Never>?
    @ObservationIgnored private var hasRestarted = false

    var canTake: Bool { stage == .live && !isTaking && !isChanging && photo == nil }

    // MARK: Opening

    func open() async {
        #if DEBUG && targetEnvironment(simulator)
        if let pretended = PretendCamera.stage { return pretend(pretended) }
        #endif
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined: guard await AVCaptureDevice.requestAccess(for: .video) else { return stage = .refused }
        default: return stage = .refused
        }
        guard !Task.isCancelled else { return }
        listen()
        await start()
    }

    /// From the usual lens of the side it's on.
    func start() async {
        stops = await engine.stops(isFront ? .front : .back)
        guard let usual = stops.first(where: { $0.shown == 1 }) else { return stage = .away }
        await use(usual, nearness: 1)
    }

    func close() {
        watches.forEach(NotificationCenter.default.removeObserver)
        watches = []
        levelWatch = nil
        level = nil
        engine.stop()
    }

    private func use(_ new: CameraEngine.Stop, nearness shown: Double) async {
        guard let lens = new.lens else { return }
        isChanging = true
        defer { isChanging = false }
        do {
            try await engine.use(lens, factor: factor(shown, new))
            stop = new
            nearness = shown
            follow(lens)
            stage = .live
        } catch { stage = .away }
    }

    /// Keeps what's seen, and what's taken, upright however the device is held.
    private func follow(_ lens: AVCaptureDevice) {
        guard let feed, level?.device?.uniqueID != lens.uniqueID || level?.previewLayer !== feed else { return turn() }
        let level = AVCaptureDevice.RotationCoordinator(device: lens, previewLayer: feed)
        self.level = level
        turn()
        levelWatch = level.observe(\.videoRotationAngleForHorizonLevelPreview, options: .new) { [weak self] _, _ in Task { @MainActor in self?.turn() } }
    }

    private func turn() {
        guard let level, let connection = feed?.connection else { return }
        let angle = level.videoRotationAngleForHorizonLevelPreview
        if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
    }

    // MARK: Trouble

    private func listen() {
        guard watches.isEmpty else { return }
        let center = NotificationCenter.default, session = engine.session
        watches = [
            center.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: .main) { [weak self] note in
                let reason = (note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int).flatMap(AVCaptureSession.InterruptionReason.init)
                // Leaving the app stops it, and coming back starts it again.
                if reason != .videoDeviceNotAvailableInBackground { MainActor.assumeIsolated { self?.stage = .away } }
            },
            center.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if self?.stage == .away { self?.stage = .live } }
            },
            center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.broke() }
            },
            center.addObserver(forName: AVCaptureDevice.subjectAreaDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.engine.focusByItself() }
            },
        ]
    }

    /// Once, it starts again by itself; from then on it's said.
    private func broke() {
        guard !hasRestarted else { return stage = .away }
        hasRestarted = true
        Task { do { try await engine.restart(); stage = .live } catch { stage = .away } }
    }

    // MARK: Looking

    func flip() {
        guard !isChanging else { return }
        isFront.toggle()
        #if DEBUG && targetEnvironment(simulator)
        if PretendCamera.stage != nil { return }
        #endif
        Task { await start() }
    }

    func choose(_ new: CameraEngine.Stop) {
        guard !isChanging else { return }
        if new.lens == stop?.lens {
            engine.zoom(new.factor, smoothly: true)
            (stop, nearness) = (new, new.shown)
        } else { Task { await use(new, nearness: new.shown) } }
    }

    /// The stop a nearness belongs to: the nearest lens that reaches it.
    private func home(of shown: Double) -> CameraEngine.Stop? { stops.last { $0.shown <= shown + 0.01 } ?? stops.first }
    private func factor(_ shown: Double, _ stop: CameraEngine.Stop) -> CGFloat { stop.factor * shown / stop.shown }

    /// Two fingers bring it nearer with the lens there is; let go, the one that suits it best comes.
    func pinch(_ scale: CGFloat) {
        guard let stop, let first = stops.first, let last = stops.last, !isChanging else { return }
        let start = pinchedFrom ?? nearness
        pinchedFrom = start
        nearness = min(max(start * scale, first.shown), max(last.shown * 3, 5))
        engine.zoom(factor(nearness, stop), smoothly: false)
    }

    func letGo() {
        pinchedFrom = nil
        guard let new = home(of: nearness), let stop, !isChanging else { return }
        if new.lens == stop.lens { self.stop = new } else { Task { await use(new, nearness: nearness) } }
    }

    func focus(at point: CGPoint) {
        guard stage == .live else { return }
        touched = point
        if let feed { engine.focus(at: feed.captureDevicePointConverted(fromLayerPoint: point)) }
        forgetting?.cancel()
        forgetting = Task { try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { touched = nil } }
    }

    // MARK: Taking

    func take() {
        guard canTake else { return }
        isTaking = true
        let angle = level?.videoRotationAngleForHorizonLevelCapture
        Task {
            defer { isTaking = false }
            #if DEBUG && targetEnvironment(simulator)
            if PretendCamera.stage != nil { try? await Task.sleep(for: .milliseconds(300)); return photo = PretendCamera.scene }
            #endif
            do { photo = try await engine.take(flash: light.mode, angle: angle) } catch {
                failed = true
                try? await engine.restart()
            }
        }
    }
}

#if DEBUG && targetEnvironment(simulator)
/// The simulator has no camera: `-pretendCamera` looks at a drawn board, `-pretendCamera refused` and
/// `away` show it without permission and in use by another app.
@MainActor
enum PretendCamera {
    static let stage: CameraModel.Stage? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let at = arguments.firstIndex(of: "-pretendCamera") else { return nil }
        return switch at + 1 < arguments.count ? arguments[at + 1] : "" { case "refused": .refused; case "away": .away; default: .live }
    }()

    static let scene: UIImage = {
        let size = CGSize(width: 1_500, height: 2_000)
        return UIGraphicsImageRenderer(size: size).image { drawing in
            UIColor(white: 0.32, alpha: 1).setFill()
            drawing.fill(CGRect(origin: .zero, size: size))
            let board = CGRect(x: 130, y: 260, width: 1_240, height: 1_300)
            UIColor(white: 0.95, alpha: 1).setFill()
            UIBezierPath(rect: board).fill()
            for (line, words) in ["Plan de enero", "1. Llamar al local", "2. Cerrar el menú", "3. Probar la carta", "4. Abrir el día 20"].enumerated() {
                (words as NSString).draw(at: CGPoint(x: 230, y: 380 + CGFloat(line) * 210), withAttributes: [.font: UIFont.systemFont(ofSize: line == 0 ? 130 : 96, weight: line == 0 ? .bold : .regular), .foregroundColor: UIColor(white: 0.12, alpha: 1)])
            }
        }
    }()
}

extension CameraModel {
    private func pretend(_ stage: Stage) {
        stops = [0.5, 1, 2, 4].map { CameraEngine.Stop(shown: $0) }
        stop = stops[1]
        self.stage = stage
    }
}
#endif
#endif
