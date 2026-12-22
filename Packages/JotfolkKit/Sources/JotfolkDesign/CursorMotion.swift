import SwiftUI

/// How an agent's cursor gets from one place to another. Nothing here is a recorded gesture: it's
/// a soft body pulled towards where it has to be, asked again at every frame, so it follows a
/// page that scrolls. It stretches because it's fast, leans because it turns and settles because
/// it stops.
@MainActor
public final class CursorMotion {
    /// Where its tip has to be now, in the window; `nil` leaves it where it is.
    public var aim: () -> CGPoint? = { nil }
    /// What it looks at while it stands still; without it, its mood decides.
    public var lookAt: () -> CGPoint? = { nil }

    /// How it stands at an instant.
    public struct Pose: Equatable {
        public var point = CGPoint.zero
        /// Which way it's stretched, and how much: 0 is its own shape.
        public var heading = Angle.zero
        public var stretch: CGFloat = 0
        public var lean = Angle.zero
        /// From -1 to 1 each way, when it has something to look at.
        public var gaze: CGPoint?
        public var isMoving = false
        /// It has somewhere to be. One with no place, or whose place has gone, isn't drawn.
        public var isSeen = false
        /// How far down it presses, from 0 to 1.
        public var press: CGFloat = 0
        /// The ring its touch leaves, from 0 to 1 as it spreads; `nil` when there's none.
        public var ring: CGFloat?
        /// Nothing about it is changing: it needn't be drawn at every frame.
        public var isResting = false

        public init(point: CGPoint = .zero, isSeen: Bool = false) {
            self.point = point
            self.isSeen = isSeen
        }
    }

    public private(set) var pose = Pose()
    /// Points left to go.
    public private(set) var distance: CGFloat = 0
    /// Faster when work piles up.
    public var haste: CGFloat = 1

    private var velocity = CGVector.zero
    private var stretchSpeed: CGFloat = 0
    private var gaze = CGPoint.zero
    private var last: Date?
    private var goal: CGPoint?
    private var hasStarted = false
    /// How long its place has been out of sight.
    private var lost: CGFloat = 0
    private var touched: Date?
    private var shownGaze = CGPoint.zero
    private var side: CGFloat = 1

    public init() {}

    /// Appears at a point, without travelling to it.
    public func place(at point: CGPoint) {
        pose = Pose(point: point, isSeen: true)
        lost = 0
        velocity = .zero
        stretchSpeed = 0
        goal = point
        distance = 0
        last = nil
        hasStarted = true
    }

    /// Presses what's under its tip, as a finger does.
    public func touch() { touched = .now }

    /// How long a touch takes to go down.
    public static let down: TimeInterval = 0.09

    public func step(to now: Date) -> Pose {
        var pose = move(to: now)
        if let touched {
            let age = now.timeIntervalSince(touched)
            pose.press = age < Self.down ? max(0, age / Self.down) : max(0, 1 - (age - Self.down) / 0.24)
            pose.ring = (Self.down...0.62).contains(age) ? (age - Self.down) / 0.53 : nil
            if age > 0.7 { self.touched = nil }
        }
        let before = shownGaze
        shownGaze = pose.gaze ?? .zero
        pose.isResting = touched == nil && distance < 0.6 && hypot(velocity.dx, velocity.dy) < 4 && abs(pose.stretch) < 0.004 && abs(stretchSpeed) < 0.05
            && abs(pose.lean.degrees) < 0.2 && hypot(shownGaze.x - before.x, shownGaze.y - before.y) < 0.004
        return pose
    }

    private func move(to now: Date) -> Pose {
        let passed = min(max(now.timeIntervalSince(last ?? now), 0), 1.0 / 20)
        last = now
        guard let target = aim() else {
            // Between one screen and the next it waits where it was; past that, there's no place.
            lost += passed
            velocity = .zero
            distance = 0
            if lost > 1.4 { hasStarted = false }
            pose.isSeen = hasStarted
            settle(passed)
            return pose
        }
        lost = 0
        guard hasStarted else {
            place(at: target)
            last = now
            return pose
        }
        // A new place, and not the same one carried along by a scroll: it sets off on a curve,
        // to one side and then the other, as a wrist does.
        if let goal, hypot(target.x - goal.x, target.y - goal.y) > 60 {
            let dx = target.x - pose.point.x, dy = target.y - pose.point.y, far = hypot(dx, dy)
            if far > 80 {
                let push = min(far, 520) * 1.5 * side
                velocity.dx += -dy / far * push
                velocity.dy += dx / far * push
                side = -side
            }
        }
        goal = target
        // Small steps, so a slow frame doesn't throw it off.
        var left = passed
        while left > 0.0001 {
            let dt = min(left, 1.0 / 240)
            left -= dt
            let dx = target.x - pose.point.x, dy = target.y - pose.point.y
            let pull = 72 * haste * haste, drag = 14.6 * haste
            velocity.dx += (dx * pull - velocity.dx * drag) * dt
            velocity.dy += (dy * pull - velocity.dy * drag) * dt
            pose.point.x += velocity.dx * dt
            pose.point.y += velocity.dy * dt
        }
        distance = hypot(target.x - pose.point.x, target.y - pose.point.y)
        settle(passed)
        return pose
    }

    /// The body catches up with what the movement asks of it.
    private func settle(_ passed: CGFloat) {
        let speed = hypot(velocity.dx, velocity.dy)
        pose.isMoving = speed > 24
        let wanted = min(speed / 2600, 0.42)
        var left = passed
        while left > 0.0001 {
            let dt = min(left, 1.0 / 240)
            left -= dt
            stretchSpeed += ((wanted - pose.stretch) * 420 - stretchSpeed * 17) * dt
            pose.stretch += stretchSpeed * dt
        }
        if speed > 40 { pose.heading = .radians(atan2(velocity.dy, velocity.dx)) }
        let lean = max(-16, min(16, velocity.dx * 0.011))
        pose.lean = .degrees(pose.lean.degrees + (lean - pose.lean.degrees) * min(1, passed * 14))
        // Its eyes go ahead of it, and then rest on what it's doing.
        var look: CGPoint?
        if speed > 90 {
            look = CGPoint(x: velocity.dx / speed, y: velocity.dy / speed)
        } else if let at = lookAt() {
            let dx = at.x - pose.point.x - 22, dy = at.y - pose.point.y - 22, far = max(hypot(dx, dy), 1)
            let pull = min(far / 60, 1)
            look = CGPoint(x: dx / far * pull, y: dy / far * pull)
        }
        if let look {
            gaze.x += (look.x - gaze.x) * min(1, passed * 16)
            gaze.y += (look.y - gaze.y) * min(1, passed * 16)
            pose.gaze = gaze
        } else {
            pose.gaze = nil
        }
    }
}

extension View {
    /// Stands as a pose says, its tip on the pose's point.
    public func posed(_ pose: CursorMotion.Pose, size: CGFloat, tip: CGPoint) -> some View {
        // Longer the way it goes, thinner across: the same amount of gum.
        let long = 1 + pose.stretch, thin = 1 / sqrt(max(long, 0.4))
        return scaleEffect(1 - 0.2 * pose.press, anchor: UnitPoint(x: tip.x / 100, y: tip.y / 100))
            .rotationEffect(-pose.heading)
            .scaleEffect(x: long, y: thin)
            .rotationEffect(pose.heading)
            .rotationEffect(pose.lean, anchor: UnitPoint(x: tip.x / 100, y: tip.y / 100))
            .position(x: pose.point.x + size * (0.5 - tip.x / 100), y: pose.point.y + size * (0.5 - tip.y / 100))
    }
}
