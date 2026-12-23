import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// Jotfolk's motion beyond the four basic curves (`Theme.Motion`): ink, arrivals one after
// another, and the same haptics everywhere. Everything here turns into a plain fade (or
// nothing) with Reduce Motion on.

extension Theme.Motion {
    /// A pen drawing a stroke: a quick start that slows into the end of the line.
    public static let ink = Animation.timingCurve(0.32, 0.0, 0.18, 1.0, duration: 0.62)
    /// Something arriving with a small spring: a pill, a badge, a menu.
    public static let pop = Animation.spring(duration: 0.36, bounce: 0.24)
    /// The time between items that arrive one after another.
    public static let stagger: Double = 0.035
    /// Items past this place in a group don't animate in (a long list shouldn't make you wait).
    public static let staggerLimit = 12
}

// MARK: - Ink

/// A Glyphfolk icon drawn the way a pen draws it, stroke by stroke, in the order its lines
/// were drawn. For empty states, confirmations and things that just arrived.
public struct InkGlyph: View {
    private let glyph: Glyph
    private let size: CGFloat
    private let weight: CGFloat
    private let delay: Double
    private let trigger: Int
    @State private var progress: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - delay: Seconds before the pen starts.
    ///   - trigger: Change it to draw the icon again.
    public init(_ glyph: Glyph, size: CGFloat = 32, weight: CGFloat = GlyphStroke.weight, delay: Double = 0.1, trigger: Int = 0) {
        self.glyph = glyph
        self.size = size
        self.weight = weight
        self.delay = delay
        self.trigger = trigger
    }

    public var body: some View {
        GlyphShape(glyph)
            .trim(from: 0, to: progress)
            .stroke(style: StrokeStyle(lineWidth: weight * size / 24, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
            .onAppear(perform: draw)
            .onChange(of: trigger) {
                progress = 0
                draw()
            }
    }

    private func draw() {
        if reduceMotion {
            progress = 1
        } else {
            withAnimation(Theme.Motion.ink.delay(delay)) { progress = 1 }
        }
    }
}

// MARK: - Arrivals

extension View {
    /// Arrives with a short rise and a fade, `index` places after the first item of its group,
    /// so a screen's parts come in one after another. Once per appearance.
    ///
    /// - Parameter blur: Off for views that host text editors, which a blur can't reach.
    public func jfArrival(_ index: Int = 0, rise: CGFloat = 10, blur: Bool = true) -> some View {
        modifier(Arrival(index: index, rise: rise, blur: blur))
    }
}

private struct Arrival: ViewModifier {
    let index: Int
    let rise: CGFloat
    let blur: Bool
    @State private var isIn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Items far down a list (scrolled to later) are simply there.
    private var animates: Bool { index <= Theme.Motion.staggerLimit }

    func body(content: Content) -> some View {
        let shown = isIn || !animates
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : rise)
            .blur(radius: shown || reduceMotion || !blur ? 0 : 3)
            .onAppear {
                guard !isIn else { return }
                // Already there, whatever its place becomes later.
                guard animates else {
                    isIn = true
                    return
                }
                let step = Double(max(index, 0)) * Theme.Motion.stagger
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Theme.Motion.standard.delay(step)) { isIn = true }
            }
    }
}

/// Whether the person turned on Reduce Motion. Read when a transition is built, so a change
/// in Settings applies to the next one.
@MainActor
public var jfPrefersReducedMotion: Bool {
    #if canImport(UIKit)
    UIAccessibility.isReduceMotionEnabled
    #elseif canImport(AppKit)
    NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    #else
    false
    #endif
}

extension AnyTransition {
    /// This transition, or a plain fade with Reduce Motion on: nothing slides, grows or
    /// shrinks for someone who asked for less movement.
    @MainActor
    public func jfMotion() -> AnyTransition {
        jfPrefersReducedMotion ? .opacity : self
    }

    /// A block arriving in the editor: it unfolds from its top edge and fades in; leaving, it
    /// simply fades, while the blocks below close the gap.
    @MainActor
    public static var jfBlock: AnyTransition {
        AnyTransition.asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.98, anchor: .topLeading)).combined(with: .offset(y: -4)),
            removal: .opacity.combined(with: .scale(scale: 0.97, anchor: .topLeading))
        ).jfMotion()
    }

    /// A floating panel (a menu over the keyboard) that grows from its bottom edge.
    @MainActor
    public static var jfRise: AnyTransition {
        AnyTransition.asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .bottom)).combined(with: .offset(y: 10)),
            removal: .opacity.combined(with: .scale(scale: 0.97, anchor: .bottom))
        ).jfMotion()
    }
}

// MARK: - Haptics

extension SensoryFeedback {
    /// Choosing among options: a mark on, a tab, a menu row.
    public static var jfSelect: SensoryFeedback { .selection }
    /// Something done: a task checked off, a sync that went through.
    public static var jfDone: SensoryFeedback { .impact(flexibility: .soft, intensity: 0.75) }
    /// Something made or finished that matters: a page imported, a change applied, a copy.
    public static var jfSuccess: SensoryFeedback { .success }
    /// A message leaving: a light tap, like a key.
    public static var jfSend: SensoryFeedback { .impact(weight: .light) }
    /// An answer arriving: softer, like something set down beside you.
    public static var jfReceive: SensoryFeedback { .impact(flexibility: .soft, intensity: 0.7) }
    /// Something the person has to fix before going on.
    public static var jfError: SensoryFeedback { .error }
}

/// Whether the app vibrates: Account › Settings › Sounds and Vibration (on unless turned off).
/// Read at the moment of each haptic, so the switch takes effect at once.
public enum Haptics {
    public static let enabledKey = "haptics.enabled"
    public static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }
}

extension View {
    /// `sensoryFeedback`, quiet when vibration is off in Settings. Use it in place of
    /// `sensoryFeedback` everywhere in the app.
    public func jfFeedback<T: Equatable>(_ feedback: SensoryFeedback, trigger: T) -> some View {
        sensoryFeedback(trigger: trigger) { _, _ in Haptics.isEnabled ? feedback : nil }
    }

    /// Plays `feedback` when `condition` holds for the old and new value.
    public func jfFeedback<T: Equatable>(_ feedback: SensoryFeedback, trigger: T,
                                         condition: @escaping (T, T) -> Bool) -> some View {
        sensoryFeedback(trigger: trigger) { old, new in Haptics.isEnabled && condition(old, new) ? feedback : nil }
    }

    /// Plays the feedback the closure picks for the old and new value, if any.
    public func jfFeedback<T: Equatable>(trigger: T, _ feedback: @escaping (T, T) -> SensoryFeedback?) -> some View {
        sensoryFeedback(trigger: trigger) { old, new in Haptics.isEnabled ? feedback(old, new) : nil }
    }
}
