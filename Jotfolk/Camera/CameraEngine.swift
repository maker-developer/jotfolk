#if os(iOS)
@preconcurrency import AVFoundation
import UIKit

/// The camera itself: its session, its lens and its photos, on a queue of their own, since starting
/// it or changing lenses takes a moment. Each lens is used on its own and never through the one that
/// joins them: with three, iOS 27's own camera screen opens and then gives no photo.
nonisolated final class CameraEngine: @unchecked Sendable {
    enum Trouble: Error { case noLens, noPhoto }

    /// A stop of the zoom: a lens, how much it's brought nearer, and how that's written.
    struct Stop: Identifiable, Equatable, Sendable {
        var lens: AVCaptureDevice?
        var factor: CGFloat = 1
        var shown: Double
        var id: Double { shown }
    }

    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "com.jotfolk.camera", qos: .userInitiated)
    // Only touched on the queue.
    private var input: AVCaptureDeviceInput?
    private var shots: [Int64: Shot] = [:]

    private func onQueue<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { answer in queue.async { answer.resume(with: Result { try work() }) } }
    }

    // MARK: Lenses

    /// The lenses on a side, from the widest to the nearest. The usual one also goes to 2×.
    func stops(_ side: AVCaptureDevice.Position) async -> [Stop] {
        (try? await onQueue { Self.stops(side) }) ?? []
    }

    private static func stops(_ side: AVCaptureDevice.Position) -> [Stop] {
        // Some front cameras only go by another name.
        let names: [AVCaptureDevice.DeviceType] = side == .back ? [.builtInWideAngleCamera] : [.builtInWideAngleCamera, .builtInUltraWideCamera, .builtInTrueDepthCamera]
        guard let usual = names.lazy.compactMap({ AVCaptureDevice.default($0, for: .video, position: side) }).first else { return [] }
        guard side == .back else { return [Stop(lens: usual, shown: 1)] }
        var stops = [Stop(lens: usual, shown: 1), Stop(lens: usual, factor: 2, shown: 2)]
        if let wider = AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: side) { stops.insert(Stop(lens: wider, shown: 0.5), at: 0) }
        if let nearer = AVCaptureDevice.default(.builtInTelephotoCamera, for: .video, position: side) {
            let shown = nearness(of: nearer, to: usual)
            stops.removeAll { $0.shown >= shown }
            stops.append(Stop(lens: nearer, shown: shown))
        }
        return stops
    }

    /// How much nearer a lens is than the usual one, from how much each of them sees: 2, 2.5, 3, 4, 5.
    private static func nearness(of lens: AVCaptureDevice, to usual: AVCaptureDevice) -> Double {
        let wide = Double(usual.activeFormat.videoFieldOfView), near = Double(lens.activeFormat.videoFieldOfView)
        guard wide > near, near > 0 else { return 2 }
        return max(((tan(wide * .pi / 360) / tan(near * .pi / 360)) * 2).rounded() / 2, 2)
    }

    /// Starts with a lens, or changes to it.
    func use(_ lens: AVCaptureDevice, factor: CGFloat) async throws {
        try await onQueue { [self] in
            try put(lens)
            set(factor, smoothly: false)
            if !session.isRunning { session.startRunning() }
            guard session.isRunning else { throw Trouble.noLens }
        }
    }

    private func put(_ lens: AVCaptureDevice) throws {
        guard input?.device.uniqueID != lens.uniqueID else { return }
        let new = try AVCaptureDeviceInput(device: lens)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.outputs.isEmpty {
            // It hears nothing, and a call or a recording that's on keeps its sound as it was.
            session.automaticallyConfiguresApplicationAudioSession = false
            guard session.canAddOutput(output) else { throw Trouble.noLens }
            session.addOutput(output)
        }
        let old = input
        if let old { session.removeInput(old) }
        guard session.canAddInput(new) else {
            if let old, session.canAddInput(old) { session.addInput(old) }
            throw Trouble.noLens
        }
        session.addInput(new)
        input = new
        if session.canSetSessionPreset(.photo) { session.sessionPreset = .photo }
        // Beside another app on the iPad.
        if session.isMultitaskingCameraAccessSupported { session.isMultitaskingCameraAccessEnabled = true }
        settle(lens)
    }

    func stop() { queue.async { [self] in if session.isRunning { session.stopRunning() } } }

    /// After a trouble of the system's, from the start.
    func restart() async throws {
        try await onQueue { [self] in
            if session.isRunning { session.stopRunning() }
            session.startRunning()
            guard session.isRunning else { throw Trouble.noLens }
        }
    }

    // MARK: Zoom and focus

    func zoom(_ factor: CGFloat, smoothly: Bool) { queue.async { [self] in set(factor, smoothly: smoothly) } }

    private func set(_ factor: CGFloat, smoothly: Bool) {
        guard let lens = input?.device, (try? lens.lockForConfiguration()) != nil else { return }
        defer { lens.unlockForConfiguration() }
        let factor = min(max(factor, lens.minAvailableVideoZoomFactor), lens.maxAvailableVideoZoomFactor)
        if smoothly { lens.ramp(toVideoZoomFactor: factor, withRate: 14) } else { lens.videoZoomFactor = factor }
    }

    /// Focuses and measures the light where it was touched, until what's in front changes.
    func focus(at point: CGPoint) {
        queue.async { [self] in
            guard let lens = input?.device, (try? lens.lockForConfiguration()) != nil else { return }
            defer { lens.unlockForConfiguration() }
            if lens.isFocusPointOfInterestSupported, lens.isFocusModeSupported(.autoFocus) { lens.focusPointOfInterest = point; lens.focusMode = .autoFocus }
            if lens.isExposurePointOfInterestSupported, lens.isExposureModeSupported(.autoExpose) { lens.exposurePointOfInterest = point; lens.exposureMode = .autoExpose }
            lens.isSubjectAreaChangeMonitoringEnabled = true
        }
    }

    func focusByItself() { queue.async { [self] in if let lens = input?.device { settle(lens) } } }

    private func settle(_ lens: AVCaptureDevice) {
        guard (try? lens.lockForConfiguration()) != nil else { return }
        defer { lens.unlockForConfiguration() }
        let middle = CGPoint(x: 0.5, y: 0.5)
        if lens.isFocusPointOfInterestSupported { lens.focusPointOfInterest = middle }
        if lens.isFocusModeSupported(.continuousAutoFocus) { lens.focusMode = .continuousAutoFocus }
        if lens.isExposurePointOfInterestSupported { lens.exposurePointOfInterest = middle }
        if lens.isExposureModeSupported(.continuousAutoExposure) { lens.exposureMode = .continuousAutoExposure }
        lens.isSubjectAreaChangeMonitoringEnabled = false
    }

    // MARK: Photos

    /// Takes one, upright for how the device is held. A photo that never comes is a failure too.
    func take(flash: AVCaptureDevice.FlashMode, angle: CGFloat?) async throws -> UIImage {
        let data: Data = try await withCheckedThrowingContinuation { answer in
            queue.async { [self] in
                guard session.isRunning, let connection = output.connection(with: .video), connection.isEnabled, connection.isActive else { return answer.resume(throwing: Trouble.noPhoto) }
                if let angle, connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
                let settings = AVCapturePhotoSettings(), id = settings.uniqueID
                if output.supportedFlashModes.contains(flash) { settings.flashMode = flash }
                let shot = Shot { answer.resume(with: $0) }
                shots[id] = shot
                output.capturePhoto(with: settings, delegate: shot)
                queue.asyncAfter(deadline: .now() + 8) { [self] in
                    shots[id] = nil
                    shot.end(.failure(Trouble.noPhoto))
                }
            }
        }
        guard let picture = await Self.picture(data) else { throw Trouble.noPhoto }
        return picture
    }

    /// Longest side of a photo, in pixels: enough to read a page of small print.
    private static let side = 3_000

    private static func picture(_ data: Data) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary) else { return nil }
            return UIImage(cgImage: image)
        }.value
    }
}

/// A photo on its way.
nonisolated private final class Shot: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var answer: ((Result<Data, any Error>) -> Void)?
    private var data: Data?

    init(_ answer: @escaping (Result<Data, any Error>) -> Void) { self.answer = answer }

    /// Answers once, whoever says it first.
    func end(_ result: Result<Data, any Error>) {
        lock.lock()
        let answer = answer
        self.answer = nil
        lock.unlock()
        answer?(result)
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: (any Error)?) {
        if error == nil { data = photo.fileDataRepresentation() }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: (any Error)?) {
        end(data.map(Result.success) ?? .failure(error ?? CameraEngine.Trouble.noPhoto))
    }
}
#endif
