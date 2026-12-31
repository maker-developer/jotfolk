import JotfolkDesign
import SwiftUI
import UIKit

// How the map is moved: the system's own scrolling, with nothing in it, tells where one is looking
// from; the map is drawn under it.

@MainActor
@Observable
final class MapCamera {
    /// Points on the screen for each of the map's.
    fileprivate(set) var scale: CGFloat = 1
    fileprivate(set) var offset = CGPoint.zero
    @ObservationIgnored fileprivate(set) weak var scroll: UIScrollView?
    @ObservationIgnored fileprivate(set) var size = CGSize.zero
    @ObservationIgnored fileprivate(set) var insets = UIEdgeInsets.zero
    /// What a card covers at the bottom.
    @ObservationIgnored var covered: CGFloat = 0
    @ObservationIgnored private var flight: Task<Void, Never>?
    /// Nothing chosen nor on its way: it can be fitted again by itself.
    @ObservationIgnored var isResting = true

    static let most: CGFloat = 2.2

    func screen(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * scale - offset.x, y: point.y * scale - offset.y) }
    func map(_ point: CGPoint) -> CGPoint { CGPoint(x: (point.x + offset.x) / scale, y: (point.y + offset.y) / scale) }

    /// What isn't under the bars nor the card.
    var room: CGRect {
        guard let scroll else { return .zero }
        let all = CGRect(origin: .zero, size: scroll.bounds.size).inset(by: insets)
        return CGRect(x: all.minX, y: all.minY, width: all.width, height: max(all.height - covered, 80))
    }

    /// The scale at which all of it is seen.
    var whole: CGFloat {
        guard size.width > 0, size.height > 0, let scroll else { return 1 }
        let all = CGRect(origin: .zero, size: scroll.bounds.size).inset(by: insets)
        return min(max(all.width - 24, 50) / size.width, max(all.height - 24, 50) / size.height, 1.15)
    }

    func read() {
        guard let scroll else { return }
        if scale != scroll.zoomScale { scale = scroll.zoomScale }
        if offset != scroll.contentOffset { offset = scroll.contentOffset }
    }

    /// Short things stay in the middle; long ones can be brought away from the edges.
    fileprivate func settle() {
        guard let scroll else { return }
        let bounds = scroll.bounds.size, wide = size.width * scroll.zoomScale, tall = size.height * scroll.zoomScale
        let across = max((bounds.width - insets.left - insets.right - wide) / 2, 44), down = max((bounds.height - insets.top - insets.bottom - tall) / 2, 36)
        let new = UIEdgeInsets(top: insets.top + down, left: insets.left + across, bottom: insets.bottom + down + covered, right: insets.right + across)
        if scroll.contentInset != new { scroll.contentInset = new }
    }

    /// Goes to see a part of the map, passing over what's between.
    func fly(to rect: CGRect, atMost most: CGFloat = 1.15, isAnimated: Bool = true) {
        guard let scroll, rect.width >= 0, scroll.bounds.width > 0 else { return }
        flight?.cancel()
        let room = room
        let target = min(max(min(room.width / max(rect.width, 1), room.height / max(rect.height, 1), most), scroll.minimumZoomScale), scroll.maximumZoomScale)
        let from = (scale: scroll.zoomScale, middle: map(CGPoint(x: room.midX, y: room.midY))), to = CGPoint(x: rect.midX, y: rect.midY)
        func put(_ part: CGFloat) {
            // Even to the eye: each step grows by as much as the last.
            let scale = from.scale * pow(target / from.scale, part)
            // The middle goes along as what's seen shrinks or grows, not by the clock.
            let way = abs(target - from.scale) < 0.001 ? part : (1 / from.scale - 1 / scale) / (1 / from.scale - 1 / target)
            let middle = CGPoint(x: from.middle.x + (to.x - from.middle.x) * way, y: from.middle.y + (to.y - from.middle.y) * way)
            scroll.zoomScale = scale
            settle()
            scroll.contentOffset = CGPoint(x: middle.x * scale - room.midX, y: middle.y * scale - room.midY)
            read()
        }
        guard isAnimated, !UIAccessibility.isReduceMotionEnabled else { return put(1) }
        scroll.setContentOffset(scroll.contentOffset, animated: false)
        flight = Task { @MainActor in
            let began = CACurrentMediaTime(), length = 0.55
            while !Task.isCancelled, !scroll.isTracking {
                let time = min((CACurrentMediaTime() - began) / length, 1)
                put(1 - pow(1 - time, 4))
                guard time < 1 else { break }
                try? await Task.sleep(for: .milliseconds(7))
            }
        }
    }

    func flyWhole(isAnimated: Bool = true) { fly(to: CGRect(origin: .zero, size: size), atMost: whole, isAnimated: isAnimated) }

    /// Moves along a little, while something is carried by the edge.
    func nudge(_ step: CGVector) {
        guard let scroll else { return }
        let inset = scroll.contentInset
        let x = min(max(scroll.contentOffset.x + step.dx, -inset.left), max(scroll.contentSize.width + inset.right - scroll.bounds.width, -inset.left))
        let y = min(max(scroll.contentOffset.y + step.dy, -inset.top), max(scroll.contentSize.height + inset.bottom - scroll.bounds.height, -inset.top))
        scroll.contentOffset = CGPoint(x: x, y: y)
    }

    /// Where something on the map is on the whole screen.
    func global(_ rect: CGRect) -> CGRect { scroll.map { view in view.convert(rect.offsetBy(dx: view.contentOffset.x, dy: view.contentOffset.y), to: nil) } ?? rect }
}

/// The hands on the map.
struct MapSurface: UIViewRepresentable {
    enum Phase { case began, moved, ended, cancelled }

    let camera: MapCamera
    let size: CGSize
    let insets: EdgeInsets
    let covered: CGFloat
    let onTap: (CGPoint) -> Void
    /// Twice where there's nothing.
    let onDoubleTap: (CGPoint) -> Void
    let onHold: (Phase, CGPoint) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Surface {
        let scroll = Surface()
        scroll.delegate = context.coordinator
        scroll.backgroundColor = .clear
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        // The system animates it at once, with nothing said on the way: the map would jump.
        scroll.bouncesZoom = false
        scroll.decelerationRate = .normal
        scroll.isAccessibilityElement = false
        scroll.accessibilityElementsHidden = true
        scroll.addSubview(context.coordinator.content)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped))
        let twice = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tappedTwice))
        twice.numberOfTapsRequired = 2
        let hold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.held))
        hold.minimumPressDuration = 0.32
        for gesture in [tap, twice, hold] { scroll.addGestureRecognizer(gesture) }
        camera.scroll = scroll
        scroll.onLayout = { [weak coordinator = context.coordinator] in coordinator?.fit() }
        return scroll
    }

    func updateUIView(_ scroll: Surface, context: Context) {
        context.coordinator.parent = self
        context.coordinator.fit()
    }

    final class Surface: UIScrollView {
        var onLayout: () -> Void = {}
        private var last = CGSize.zero

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != last else { return }
            last = bounds.size
            onLayout()
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: MapSurface
        let content = UIView()
        private var fitted: (size: CGSize, bounds: CGSize, insets: EdgeInsets, covered: CGFloat)?
        /// The scale it was left at the last time it was shown whole.
        private var whole: CGFloat = 0

        init(_ parent: MapSurface) { self.parent = parent }

        /// The map or the screen are another size: what was seen whole still is.
        func fit() {
            let camera = parent.camera
            guard let scroll = camera.scroll, scroll.bounds.width > 0, parent.size.width > 0 else { return }
            let now = (size: parent.size, bounds: scroll.bounds.size, insets: parent.insets, covered: parent.covered)
            if let fitted, fitted == now { return }
            let isFirst = fitted == nil, wasWhole = isFirst || abs(scroll.zoomScale - whole) < 0.01, isSame = fitted?.size == now.size && fitted?.bounds == now.bounds
            fitted = now
            camera.insets = UIEdgeInsets(top: now.insets.top, left: now.insets.leading, bottom: now.insets.bottom, right: now.insets.trailing)
            camera.covered = now.covered
            if camera.size != now.size {
                let scale = scroll.zoomScale
                camera.size = now.size
                scroll.zoomScale = 1
                content.frame = CGRect(origin: .zero, size: now.size)
                scroll.contentSize = now.size
                scroll.minimumZoomScale = min(camera.whole * 0.8, 1)
                scroll.maximumZoomScale = MapCamera.most
                scroll.zoomScale = scale
            }
            scroll.minimumZoomScale = min(camera.whole * 0.8, 1)
            camera.settle()
            // Not while drawing: what's drawn listens to it.
            Task { @MainActor in
                if wasWhole, !isSame || (scroll.zoomScale == whole && !scroll.isTracking && camera.isResting) {
                    camera.flyWhole(isAnimated: false)
                    whole = scroll.zoomScale
                }
                camera.read()
            }
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }
        func scrollViewDidScroll(_ scrollView: UIScrollView) { parent.camera.read() }
        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            parent.camera.settle()
            parent.camera.read()
        }

        private func point(_ gesture: UIGestureRecognizer) -> CGPoint {
            guard let scroll = gesture.view as? UIScrollView else { return .zero }
            let point = gesture.location(in: scroll)
            return CGPoint(x: point.x - scroll.contentOffset.x, y: point.y - scroll.contentOffset.y)
        }

        @objc func tapped(_ gesture: UITapGestureRecognizer) { parent.onTap(point(gesture)) }
        @objc func tappedTwice(_ gesture: UITapGestureRecognizer) { parent.onDoubleTap(point(gesture)) }
        @objc func held(_ gesture: UILongPressGestureRecognizer) {
            switch gesture.state {
            case .began: parent.onHold(.began, point(gesture))
            case .changed: parent.onHold(.moved, point(gesture))
            case .ended: parent.onHold(.ended, point(gesture))
            case .cancelled, .failed: parent.onHold(.cancelled, point(gesture))
            default: break
            }
        }
    }
}
