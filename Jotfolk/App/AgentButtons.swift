import SwiftUI
import UIKit
import JotfolkCore
import JotfolkDesign

// The app's buttons as an agent knows them: each says its name, where it is and what pressing it
// does, so an agent uses any of them as the person would. iOS tells an app what's on its own
// screen only while a screen reader is on, so they introduce themselves. The account and the
// settings have none here: agents don't go there.

/// A button in sight, by the name the person reads on it.
struct AgentCommand {
    let name: LocalizedStringResource
    let press: @MainActor () -> Void

    init(_ name: LocalizedStringResource, press: @escaping @MainActor () -> Void) {
        self.name = name
        self.press = press
    }
}

@MainActor
final class ButtonMap {
    private struct Spot {
        weak var view: UIView?
        var commands: [AgentCommand]
    }

    private var spots: [ObjectIdentifier: Spot] = [:]

    func set(_ commands: [AgentCommand], on view: UIView) { spots[ObjectIdentifier(view)] = Spot(view: view, commands: commands) }
    func remove(_ view: UIView) { spots[ObjectIdentifier(view)] = nil }

    /// The ones that can be pressed now, from top to bottom: on screen, and not under a sheet.
    func inSight() -> [(name: String, frame: CGRect, press: @MainActor () -> Void)] {
        spots = spots.filter { $0.value.view != nil }
        var seen: Set<String> = []
        return spots.values.compactMap { spot -> (CGRect, [AgentCommand])? in
            guard let view = spot.view, let window = view.window, Self.isOnTop(view) else { return nil }
            let frame = view.convert(view.bounds, to: nil)
            return window.bounds.contains(CGPoint(x: frame.midX, y: frame.midY)) ? (frame, spot.commands) : nil
        }
        .sorted { ($0.0.minY, $0.0.minX) < ($1.0.minY, $1.0.minX) }
        .flatMap { frame, commands in commands.map { (String(localized: $0.name), frame, $0.press) } }
        .filter { seen.insert($0.0).inserted }
    }

    /// Whether what's presented over the rest is where the view is.
    private static func isOnTop(_ view: UIView) -> Bool {
        guard var top = view.window?.rootViewController else { return false }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        return top.presentingViewController == nil || view.isDescendant(of: top.view)
    }
}

private struct ButtonAnchor: UIViewRepresentable {
    let commands: [AgentCommand]
    let map: ButtonMap

    final class Holder: UIView { weak var map: ButtonMap? }

    func makeUIView(context: Context) -> Holder {
        let view = Holder()
        view.isUserInteractionEnabled = false
        view.map = map
        return view
    }

    func updateUIView(_ view: Holder, context: Context) { map.set(commands, on: view) }
    static func dismantleUIView(_ view: Holder, coordinator: ()) { view.map?.remove(view) }
}

private struct AgentButtonsModifier: ViewModifier {
    let commands: [AgentCommand]
    @Environment(AppModel.self) private var appModel: AppModel?

    func body(content: Content) -> some View {
        content.background { if let appModel, !commands.isEmpty { ButtonAnchor(commands: commands, map: appModel.stage.buttons).allowsHitTesting(false).accessibilityHidden(true) } }
    }
}

extension View {
    /// Lets the agents press this button, by the name on it.
    func agentButton(_ name: LocalizedStringResource, isOn: Bool = true, press: @escaping @MainActor () -> Void) -> some View {
        modifier(AgentButtonsModifier(commands: isOn ? [AgentCommand(name, press: press)] : []))
    }

    /// Several that are in one place, as a menu's are.
    func agentButtons(_ commands: [AgentCommand]) -> some View { modifier(AgentButtonsModifier(commands: commands)) }
}

// MARK: - Over everything

/// The cursors in a window of their own, over sheets and covers too, that takes no touches.
struct StageWindow: UIViewRepresentable {
    let stage: AgentStage
    let isOn: Bool

    final class Holder: UIView {
        var overlay: UIWindow?
        var stage: AgentStage?
        var isOn = false { didSet { if isOn != oldValue { show() } } }
        private var hiding: Task<Void, Never>?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { overlay?.isHidden = true; overlay = nil } else { show() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            fit()
        }

        /// A point short of the screen, so the bar above stays the app's to color.
        private func fit() {
            guard let size = window?.bounds.size else { return }
            overlay?.frame = CGRect(x: 0, y: 0, width: size.width, height: size.height - 1)
        }

        private func show() {
            hiding?.cancel()
            guard isOn else {
                hiding = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(0.8))
                    if !Task.isCancelled { self?.overlay?.isHidden = true }
                }
                return
            }
            if overlay == nil, let scene = window?.windowScene, let stage {
                let new = UIWindow(windowScene: scene)
                new.windowLevel = .normal + 1
                new.isUserInteractionEnabled = false
                new.backgroundColor = .clear
                let host = UIHostingController(rootView: AgentStageLayer(stage: stage))
                host.view.backgroundColor = .clear
                host.safeAreaRegions = []
                new.rootViewController = host
                overlay = new
            }
            fit()
            overlay?.isHidden = false
        }
    }

    func makeUIView(context: Context) -> Holder {
        let view = Holder()
        view.isUserInteractionEnabled = false
        view.stage = stage
        return view
    }

    func updateUIView(_ view: Holder, context: Context) { view.isOn = isOn }
}
