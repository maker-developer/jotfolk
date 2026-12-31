#if os(iOS)
import AVFoundation
import AVKit
import SwiftUI
import JotfolkDesign

/// Jotfolk's own camera, wherever a photo is taken: for an agent, a page, a board or a slide. The
/// photo is looked at before it's used, or taken again.
struct CameraPicker: View {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var camera = CameraModel()
    @Namespace private var space

    static var isAvailable: Bool {
        #if DEBUG && targetEnvironment(simulator)
        if PretendCamera.stage != nil { return true }
        #endif
        return UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    /// The round buttons beside the shutter, and the shutter.
    private static let round: CGFloat = 52, shutter: CGFloat = 80

    var body: some View {
        GeometryReader { room in
            let isUpright = room.size.height >= room.size.width
            let line = isUpright ? AnyLayout(VStackLayout(spacing: Theme.Space.l)) : AnyLayout(HStackLayout(spacing: Theme.Space.l))
            line {
                light(isUpright)
                sight(isUpright)
                controls(isUpright)
            }
            .padding(isUpright ? .horizontal : .vertical, isUpright ? 0 : Theme.Space.s)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(.black)
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .animation(Theme.Motion.quick, value: camera.stage)
        .animation(Theme.Motion.quick, value: camera.photo)
        // The buttons on the phone's side take it too.
        .onCameraCaptureEvent(isEnabled: camera.canTake) { event in if event.phase == .ended { camera.take() } }
        .alert("The photo didn't come out", isPresented: $camera.failed) {
            Button("Try Again") { camera.take() }
            Button("Not Now", role: .cancel) {}
        }
        .task { await camera.open() }
        .onDisappear { camera.close() }
    }

    // MARK: What it sees

    private func sight(_ isUpright: Bool) -> some View {
        ZStack {
            Color.white.opacity(camera.photo == nil ? 0.06 : 0)
            // Always there, seen or not: the session draws in it, and it's what knows how to hold it upright.
            feed
                .blur(radius: camera.isChanging && camera.stage == .live ? 14 : 0, opaque: true)
                .opacity(camera.stage != .live || camera.photo != nil ? 0 : camera.isTaking ? 0.4 : 1)
                .animation(Theme.Motion.follow, value: camera.isTaking)
                .animation(Theme.Motion.quick, value: camera.isChanging)
                .accessibilityHidden(camera.stage != .live || camera.photo != nil)
            switch camera.stage {
            case .refused:
                note("Jotfolk can't use the camera", "Allow it in Settings to take photos here.", "Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            case .away:
                note("The camera isn't available now", "Another app may be using it.", "Try Again") { Task { await camera.start() } }
            case .opening, .live: EmptyView()
            }
            if let photo = camera.photo {
                Image(uiImage: photo).resizable().scaledToFit()
                    .clipShape(.rect(cornerRadius: Theme.Radius.panel, style: .continuous))
                    .accessibilityLabel(Text("Photo"))
                    .transition(.opacity)
            }
        }
        .aspectRatio(isUpright ? 3 / 4 : 4 / 3, contentMode: .fit)
        .overlay(alignment: .bottom) { if camera.stage == .live, camera.photo == nil, camera.stops.count > 1 { stops.padding(.bottom, Theme.Space.m).transition(.opacity) } }
        .clipShape(.rect(cornerRadius: Theme.Radius.panel, style: .continuous))
    }

    private var feed: some View {
        CameraFeed(camera: camera)
            .overlay {
                #if DEBUG && targetEnvironment(simulator)
                if PretendCamera.stage != nil { Image(uiImage: PretendCamera.scene).resizable().scaledToFill().scaleEffect(camera.nearness).allowsHitTesting(false) }
                #endif
            }
            .contentShape(.rect)
            .onTapGesture { camera.focus(at: $0) }
            .gesture(MagnifyGesture().onChanged { camera.pinch($0.magnification) }.onEnded { _ in camera.letGo() })
            .overlay {
                if let touched = camera.touched {
                    // White with a dark edge, to be seen on a white board too.
                    Circle().strokeBorder(.black.opacity(0.35), lineWidth: 3.5).overlay { Circle().inset(by: 1).strokeBorder(.white, lineWidth: 1.5) }
                        .frame(width: 76, height: 76)
                        .transition(.scale(scale: 1.35).combined(with: .opacity))
                        .id("\(touched.x),\(touched.y)")
                        .position(touched)
                        .allowsHitTesting(false)
                }
            }
            .animation(Theme.Motion.quick, value: camera.touched)
            .accessibilityElement()
            .accessibilityLabel(Text("Camera"))
    }

    /// How near: each lens, and where two fingers left it.
    private var stops: some View {
        HStack(spacing: 0) {
            ForEach(camera.stops) { stop in
                let isOn = stop == camera.stop, shown = isOn ? camera.nearness : stop.shown
                let words = shown.formatted(.number.precision(.fractionLength(0...1)))
                Button { camera.choose(stop) } label: {
                    Text(verbatim: isOn ? words + "×" : words)
                        .font(.system(size: Theme.Size.label, weight: isOn ? .semibold : .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(isOn ? 1 : 0.8))
                        .frame(width: 48, height: Theme.Control.regular)
                        .background { if isOn { Capsule().fill(.white.opacity(0.22)).matchedGeometryEffect(id: "stop", in: space) } }
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text("Zoom \(words)"))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(Theme.Space.xs)
        .glassEffect(.regular.tint(.black.opacity(0.45)), in: .capsule)
        .animation(Theme.Motion.quick, value: camera.stop)
    }

    private func note(_ title: LocalizedStringKey, _ words: LocalizedStringKey, _ action: LocalizedStringKey, act: @escaping () -> Void) -> some View {
        VStack(spacing: Theme.Space.s) {
            GlyphIcon(.camera, size: Theme.Icon.empty).padding(.bottom, Theme.Space.s)
            Text(title).font(.jfHeading3)
            Text(words).font(.jfSecondary).foregroundStyle(.white.opacity(0.7))
            Button(action, action: act).buttonStyle(.glassProminent).tint(Theme.accent).controlSize(.large).padding(.top, Theme.Space.l)
        }
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.8)
        .padding(Theme.Space.xl)
    }

    // MARK: Buttons

    /// The flash: an outline when it decides, full when it's on, crossed out when it's not.
    private func light(_ isUpright: Bool) -> some View {
        let name: LocalizedStringKey = switch camera.light { case .auto: "Automatic Flash"; case .on: "With Flash"; case .off: "No Flash" }
        let isThere = camera.stage == .live && camera.photo == nil
        return Button {
            let all = CameraModel.Light.allCases
            camera.light = all[(all.firstIndex(of: camera.light)! + 1) % all.count]
        } label: {
            HStack(spacing: Theme.Space.s) {
                GlyphIcon(.bolt, size: Theme.Icon.m, weight: GlyphStroke.bar)
                    .background { if camera.light == .on { GlyphShape(.bolt).fill() } }
                    .overlay { if camera.light == .off { Capsule().frame(width: 1.5, height: Theme.Icon.l).rotationEffect(.degrees(-45)) } }
                if isUpright { Text(name).font(.jfSecondary.weight(.medium)).contentTransition(.opacity) }
            }
            .padding(.horizontal, isUpright ? Theme.Space.l : 0)
            .frame(minWidth: Theme.Control.touch, minHeight: Theme.Control.touch)
            .contentShape(.capsule)
        }
        .buttonStyle(.pressable)
        .glassEffect(.regular.interactive(), in: .capsule)
        .animation(Theme.Motion.quick, value: camera.light)
        .opacity(isThere ? 1 : 0)
        .disabled(!isThere)
        .accessibilityHidden(!isThere)
        .accessibilityLabel(Text(name))
    }

    /// Close, take and turn around; then, with a photo, take it again or use it.
    private func controls(_ isUpright: Bool) -> some View {
        let line = isUpright ? AnyLayout(HStackLayout(spacing: Theme.Space.m)) : AnyLayout(VStackLayout(spacing: Theme.Space.m))
        return ZStack {
            if let photo = camera.photo {
                line {
                    answer("Retake") { camera.photo = nil }.buttonStyle(.glass)
                    answer("Use Photo") { onImage(photo); dismiss() }.buttonStyle(.glassProminent).tint(Theme.accent)
                }
                .controlSize(.large)
                .buttonBorderShape(.capsule)
                .frame(maxWidth: isUpright ? 480 : 168)
                .transition(.opacity)
            } else if camera.stage == .refused || camera.stage == .away {
                close
            } else {
                // Upright, close is on the left; on its side, below: under the same finger.
                line {
                    if isUpright { close } else { turn }
                    Spacer(minLength: 0)
                    shutter
                    Spacer(minLength: 0)
                    if isUpright { turn } else { close }
                }
                .frame(maxWidth: isUpright ? 360 : nil, maxHeight: isUpright ? nil : 360)
                .transition(.opacity)
            }
        }
        .padding(isUpright ? .horizontal : .vertical, Theme.Space.xl)
        .frame(width: isUpright ? nil : 168, height: isUpright ? 112 : nil)
    }

    private var close: some View { round(.close, "Close") { dismiss() } }

    private var turn: some View {
        let isThere = camera.stage == .live
        return round(.sync, "Switch Camera") { camera.flip() }.opacity(isThere ? 1 : 0).disabled(!isThere).accessibilityHidden(!isThere)
    }

    private var shutter: some View {
        Button { camera.take() } label: {
            Circle().fill(.white).padding(Theme.Space.s)
                .frame(width: Self.shutter, height: Self.shutter)
                .contentShape(.circle)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.92, dim: 0.9))
        .glassEffect(.regular.tint(.white.opacity(0.2)).interactive(), in: .circle)
        .opacity(camera.stage == .live ? 1 : 0.4)
        .disabled(!camera.canTake)
        .accessibilityLabel(Text("Take Photo"))
    }

    private func round(_ glyph: Glyph, _ name: LocalizedStringKey, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            GlyphIcon(glyph, size: Theme.Icon.l, weight: GlyphStroke.bar)
                .frame(width: Self.round, height: Self.round)
                .contentShape(.circle)
        }
        .buttonStyle(.pressable)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(Text(name))
    }

    private func answer(_ words: LocalizedStringKey, act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(words).font(.jfBody.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity).frame(minHeight: Theme.Control.compact) }
    }
}

/// What the lens sees, as it comes.
private struct CameraFeed: UIViewRepresentable {
    let camera: CameraModel

    final class Screen: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var feed: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> Screen {
        let screen = Screen()
        screen.feed.videoGravity = .resizeAspectFill
        screen.feed.session = camera.engine.session
        camera.feed = screen.feed
        return screen
    }

    func updateUIView(_ screen: Screen, context: Context) {}
}
#endif
