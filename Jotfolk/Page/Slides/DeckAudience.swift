#if os(iOS)
import JotfolkCore
import JotfolkDesign
import SwiftUI
import UIKit

/// The other screen: a projector or a television, by cable or AirPlay. While nothing's being shown
/// it goes on mirroring this one, since no window of ours is on it.
@Observable
final class DeckAudience {
    static let shared = DeckAudience()
    private(set) var isThere = false
    @ObservationIgnored private var scene: UIWindowScene?
    @ObservationIgnored private var window: UIWindow?
    @ObservationIgnored private weak var show: DeckShow?
    /// Shows the presenter's view without another screen, to look at it.
    static var pretends = false

    fileprivate func connect(_ scene: UIWindowScene) {
        self.scene = scene
        if let show { begin(show) }
    }

    fileprivate func disconnect(_ scene: UIWindowScene) {
        guard self.scene === scene else { return }
        window = nil
        self.scene = nil
        isThere = false
    }

    func begin(_ show: DeckShow) {
        self.show = show
        guard let scene else { return }
        let window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: AudienceView(show: show))
        host.view.backgroundColor = .black
        window.rootViewController = host
        window.isHidden = false
        self.window = window
        isThere = true
    }

    func end() {
        show = nil
        window?.isHidden = true
        window = nil
        isThere = false
    }
}

/// What the system makes when another screen is connected (Info.plist, `UISceneConfigurations`).
@objc(DeckAudienceScene)
final class DeckAudienceScene: UIResponder, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) { if let scene = scene as? UIWindowScene { DeckAudience.shared.connect(scene) } }
    func sceneDidDisconnect(_ scene: UIScene) { if let scene = scene as? UIWindowScene { DeckAudience.shared.disconnect(scene) } }
}

/// The slides and nothing else.
struct AudienceView: View {
    let show: DeckShow

    var body: some View {
        ZStack {
            Color.black
            ShowStage(show: show).opacity(show.isBlack || show.isOver ? 0 : 1).animation(.easeInOut(duration: 0.3), value: show.isBlack || show.isOver)
        }
        .ignoresSafeArea()
    }
}

/// For whoever presents: the slide that's up, the one that comes, what to say and the time.
struct PresenterView: View {
    let show: DeckShow
    let onAll: () -> Void
    @AppStorage("deck.notesSize") private var size = 22.0

    var body: some View {
        GeometryReader { room in
            if room.size.width > room.size.height {
                HStack(alignment: .top, spacing: Theme.Space.l) {
                    VStack(spacing: Theme.Space.m) {
                        now
                        keys
                    }
                    .frame(width: room.size.width * 0.56)
                    VStack(alignment: .leading, spacing: Theme.Space.m) {
                        HStack(alignment: .top) { next(width: room.size.width * 0.17); Spacer(minLength: 0); time }
                        notes
                    }
                }
                .padding(Theme.Space.l)
            } else {
                VStack(spacing: Theme.Space.m) {
                    now
                    HStack(alignment: .top) { next(width: room.size.width * 0.34); Spacer(minLength: 0); time }
                    notes
                    keys
                }
                .padding(Theme.Space.l)
            }
        }
        .background(Color(white: 0.05).ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var now: some View {
        ZStack {
            ShowStage(show: show).opacity(show.isBlack ? 0.25 : 1)
            if show.isOver { Color.black; Text("The End").font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.55)) }
            if show.isBlack { Text("The screen is black").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white) }
            ShowTouches(show: show, onTop: {}) { point, size in if point.x < size.width * 0.2 { show.back() } else { show.next() } }
        }
        .aspectRatio(show.setup.shape.width / show.setup.shape.height, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 10, style: .continuous))
    }

    private func next(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: "\(show.place + 1)/\(show.count)").font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.white.opacity(0.6))
            if show.step < show.steps {
                // The same slide has more to say before the next one comes.
                ShowSlide(shot: show.current, step: show.step + 1, zoom: width / show.setup.shape.width, scale: 2).clipShape(.rect(cornerRadius: 6, style: .continuous))
            } else if show.place < show.count - 1 {
                SlideThumb(shot: show.shot(show.place + 1), width: width).clipShape(.rect(cornerRadius: 6, style: .continuous))
            } else {
                Text("The End").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.5)).frame(width: width, height: width * show.setup.shape.height / show.setup.shape.width).background(Color(white: 0.12), in: .rect(cornerRadius: 6, style: .continuous))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(show.place < show.count - 1 ? Text("Next slide: \(show.shot(show.place + 1).slide.name)") : Text("The End"))
    }

    private var time: some View {
        TimelineView(.periodic(from: show.began, by: 1)) { moment in
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: ShowClock.say(moment.date.timeIntervalSince(show.began))).font(.system(size: 34, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                Text(moment.date, format: .dateTime.hour().minute()).font(.system(size: 15, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.55))
            }
            .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private var notes: some View {
        ShowNotes(show: show, size: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(white: 0.1), in: .rect(cornerRadius: 14, style: .continuous))
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 0) {
                    letter(14) { size = max(15, size - 3) }.accessibilityLabel(Text("Smaller"))
                    letter(21) { size = min(46, size + 3) }.accessibilityLabel(Text("Bigger"))
                }
                .background(Color(white: 0.17), in: .capsule)
                .padding(Theme.Space.s)
            }
    }

    private func letter(_ size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(verbatim: "A").font(.system(size: size, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).frame(width: 40, height: 36).contentShape(.rect) }.buttonStyle(.pressable)
    }

    private var keys: some View {
        HStack(spacing: Theme.Space.s) {
            ShowButton(.close, "End Show") { show.leave() }
            ShowButton(symbol: "eye.slash", "Black Screen", isOn: show.isBlack) { show.isBlack.toggle() }
            ShowButton(.grid, "All Slides", action: onAll)
            ShowButton(.pencil, "Draw", isOn: show.isDrawing) { show.isDrawing.toggle(); if !show.isDrawing { show.strokes[show.place] = nil } }
            Spacer(minLength: 0)
            ShowButton(.chevronLeft, "Previous") { show.back() }
            Button { show.next() } label: { GlyphIcon(.chevronRight, size: 22, weight: 2).foregroundStyle(.white).frame(width: 84, height: 48).background(Theme.accent, in: .capsule).contentShape(.capsule) }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text("Next"))
        }
    }
}
#endif
