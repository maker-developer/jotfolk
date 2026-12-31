import SwiftUI
import SwiftData
import ImageIO
import JotfolkCore
import JotfolkData
import JotfolkDesign

// MARK: - Web pages under an answer

/// The web pages an answer drew on, under "Sources" with the pages it read: the page's title,
/// its site under it, and a tap opens it in the browser.
struct WebSourceLinks: View {
    let sources: [WebSource]
    var animatesIn = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(sources.enumerated()), id: \.element.id) { index, source in
                Button {
                    openURL(source.url)
                } label: {
                    HStack(spacing: Theme.Space.s + 2) {
                        ChatSymbol("globe", size: 18.75, weight: .regular)
                            .foregroundStyle(Theme.graphite)
                            .frame(width: 17)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: source.title)
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.ink2)
                                .lineLimit(1)
                            Text(verbatim: source.site)
                                .font(.jfLabel)
                                .foregroundStyle(Theme.graphite)
                                .lineLimit(1)
                        }
                        Spacer(minLength: Theme.Space.s)
                        ChatSymbol("arrow.up.right", size: 13.75, weight: .medium)
                            .foregroundStyle(Theme.graphite.opacity(0.7))
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.pressableRow)
                .chatArrival(index, isOn: animatesIn)
                .accessibilityLabel(Text(verbatim: "\(source.title), \(source.site)"))
                .accessibilityHint(Text("Opens in the browser"))
                .contextMenu {
                    Button { openURL(source.url) } label: { Label("Open in Browser", glyph: .compass) }
                    ShareLink(item: source.url) { Label("Share", glyph: .upload) }
                }
            }
        }
    }
}

// MARK: - A picture the assistant made

/// A picture the assistant made, in the conversation: the image itself with rounded corners,
/// and one Liquid Glass button on it with what to do with it: add it to a page, make it a
/// page's cover, share it or see it whole. A tap on the picture opens it whole.
///
/// While the picture is being made (`image` is nil), the card waits in its place, at its size,
/// with soft light passing over it. A picture made while watching then comes into focus
/// there; one from earlier simply shows.
struct GeneratedImageCard: View {
    /// Nil while it is being made.
    let image: GeneratedImage?
    /// Width over height asked for, for the card that waits.
    var aspect: Double = 1
    /// Where its button goes: over a chart or a code it would hide part of what they say.
    var menu: MenuPlace = .corner
    /// Its button is over white, whatever the screen's own light.
    var isOnWhite = false
    let onOpen: (UUID) -> Void

    enum MenuPlace { case corner, top, beside }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picture: CGImage?
    @State private var isMissing = false
    @State private var placing: Placement?
    @State private var isViewing = false
    @State private var placedCount = 0
    /// Made while the card was on screen: it comes into focus once, when it arrives.
    @State private var isFresh = false
    @State private var isRevealed = false
    /// True once the reveal has finished, so the waiting light is gone and stops drawing.
    @State private var isRevealDone = false
    /// The shape the waiting card took, kept so it holds still in the moment between the
    /// picture arriving and its being read.
    @State private var waitingAspect: Double?
    /// The last pass of light over the picture as it arrives, 0 to 1.
    @State private var sweep: CGFloat = 0
    @State private var sweepOpacity: Double = 1
    /// When the waiting started, so the light carries on smoothly into the reveal.
    @State private var waitingSince = Date()

    private enum Placement: String, Identifiable {
        case add, cover
        var id: String { rawValue }
    }

    static let radius: CGFloat = 20
    static let maxHeight: CGFloat = 380

    init(image: GeneratedImage?, aspect: Double = 1, menu: MenuPlace = .corner, isOnWhite: Bool = false, onOpen: @escaping (UUID) -> Void) {
        self.image = image
        self.aspect = aspect
        self.menu = menu
        self.isOnWhite = isOnWhite
        self.onOpen = onOpen
    }

    /// Still soft: a fresh picture before it comes into focus.
    private var isSoft: Bool { isFresh && !isRevealed }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let image, let picture {
                pictureView(picture, image: image)
                    .transition(isFresh ? .identity : AnyTransition.opacity.combined(with: .scale(scale: 0.97, anchor: .top)).jfMotion())
            } else if isMissing {
                missing
            } else if image == nil || isFresh {
                waiting
                    .transition(.identity)
            } else {
                RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                    .fill(Theme.paper)
                    .frame(height: 220)
            }
        }
        .animation(Theme.Motion.standard, value: picture != nil)
        .onAppear {
            if image == nil {
                isFresh = true
                waitingAspect = aspect
            }
        }
        .task(id: image?.id) { load() }
        .sheet(item: $placing) { placement in
            JotPagePicker(current: nil) { id in place(placement, on: id) }
        }
        .sheet(isPresented: $isViewing) {
            if let picture, let image {
                GeneratedImageViewer(picture: picture, image: image)
            }
        }
        .jfFeedback(.jfSuccess, trigger: placedCount)
        .jfFeedback(.jfSuccess, trigger: isRevealed) { _, revealed in revealed }
    }

    @ViewBuilder
    private func pictureView(_ picture: CGImage, image: GeneratedImage) -> some View {
        if menu == .beside {
            HStack(alignment: .top, spacing: Theme.Space.s) {
                whole(picture, image: image).frame(maxWidth: 210)
                actions(image)
            }
        } else { whole(picture, image: image) }
    }

    private func whole(_ picture: CGImage, image: GeneratedImage) -> some View {
        let ratio = Double(picture.width) / Double(max(picture.height, 1))
        let moves = isSoft && !reduceMotion
        return Image(decorative: picture, scale: 1)
            .resizable()
            .blur(radius: moves ? 24 : 0, opaque: true)
            .saturation(moves ? 0.55 : 1)
            .brightness(moves ? 0.08 : 0)
            .scaleEffect(moves ? 1.035 : 1)
            .modifier(PictureFrame(aspect: ratio))
            .overlay {
                if isFresh && !isRevealDone {
                    // The waiting light melts away as the picture comes into focus, and one
                    // last soft band passes over it.
                    MakingPictureSurface(since: waitingSince)
                        .opacity(isRevealed ? 0 : 1)
                    if !reduceMotion {
                        PictureLightBand(progress: sweep)
                            .opacity(sweepOpacity)
                    }
                }
            }
            .clipShape(.rect(cornerRadius: Self.radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                    .strokeBorder(Theme.line.opacity(0.7))
            }
            .overlay(alignment: menu == .top ? .topTrailing : .bottomTrailing) {
                if menu != .beside {
                    actions(image)
                        .environment(\.colorScheme, isOnWhite ? .light : colorScheme)
                        .padding(Theme.Space.s + 2)
                        .opacity(isSoft ? 0 : 1)
                        .animation(.easeOut(duration: 0.3).delay(isRevealed && !reduceMotion ? 0.85 : 0), value: isRevealed)
                }
            }
            .contentShape(.rect(cornerRadius: Self.radius))
            .onTapGesture { isViewing = true }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(verbatim: image.prompt))
            .accessibilityAddTraits(.isImage)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onAppear(perform: reveal)
    }

    /// The card in the picture's place while it is being made.
    private var waiting: some View {
        MakingPictureSurface(since: waitingSince)
            .modifier(PictureFrame(aspect: waitingAspect ?? aspect))
            .clipShape(.rect(cornerRadius: Self.radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                    .strokeBorder(Theme.line.opacity(0.7))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Making a picture"))
            .accessibilityAddTraits(.updatesFrequently)
    }

    /// Brings a fresh picture into focus: the blur clears, the light passes once and fades.
    /// With Reduce Motion it simply fades in.
    private func reveal() {
        guard isFresh, !isRevealed else { return }
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.4)) { isRevealed = true } completion: { isRevealDone = true }
            return
        }
        withAnimation(.timingCurve(0.22, 0.0, 0.12, 1.0, duration: 1.15)) { isRevealed = true }
        withAnimation(.timingCurve(0.45, 0.0, 0.25, 1.0, duration: 1.2)) { sweep = 1 }
        withAnimation(.easeOut(duration: 0.5).delay(0.75)) { sweepOpacity = 0 } completion: { isRevealDone = true }
    }

    /// The glass button on the picture, with everything it can do.
    private func actions(_ image: GeneratedImage) -> some View {
        Menu {
            Button { placing = .add } label: { Label("Add to a Page…", glyph: .filePlus) }
            Button { placing = .cover } label: { Label("Use as a Page Cover…", glyph: .images) }
            ShareLink(item: GeneratedImageStore.fileURL(image.id)) { Label("Share", glyph: .upload) }
            Button { isViewing = true } label: { Label("View Full Size", glyph: .maximize) }
        } label: {
            GlyphIcon(.moreHorizontal, size: 20, weight: 3.2)
                .foregroundStyle(Theme.ink)
                .frame(width: 38, height: 38)
                .contentShape(.circle)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(Text("Picture Actions"))
    }

    /// A picture made on another device: its file stayed there.
    private var missing: some View {
        HStack(spacing: Theme.Space.s + 2) {
            ChatSymbol("photo", size: 21.25)
                .foregroundStyle(Theme.graphite)
            Text("This picture is on the device that made it.")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
            Spacer(minLength: 0)
        }
        .padding(Theme.Space.l)
        .background(Theme.paper, in: .rect(cornerRadius: Self.radius, style: .continuous))
    }

    private func load() {
        guard picture == nil, let image else { return }
        guard let data = GeneratedImageStore.data(image.id),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            isMissing = true
            return
        }
        picture = decoded
    }

    /// Puts the picture at the end of a page, or across its top, then opens the page.
    private func place(_ placement: Placement, on id: UUID) {
        let repository = PageRepository(context: modelContext)
        guard let image, let page = repository.page(with: id), let data = GeneratedImageStore.data(image.id) else { return }
        switch placement {
        case .add:
            repository.insertImage(in: page, after: page.orderedBlocks.last, data: data, filename: "picture.jpg")
        case .cover:
            repository.setCover(page, imageData: data)
        }
        try? modelContext.save()
        placedCount += 1
        placing = nil
        onOpen(page.uuid)
    }
}

/// A picture's place under an answer: as wide as the column allows, never taller than
/// `GeneratedImageCard.maxHeight`, at the given width over height. The same for the waiting
/// card and the picture, so one turns into the other without moving.
private struct PictureFrame: ViewModifier {
    let aspect: Double

    func body(content: Content) -> some View {
        content
            .aspectRatio(aspect, contentMode: .fit)
            .frame(maxWidth: GeneratedImageCard.maxHeight * aspect)
    }
}

/// What a picture's place shows while it is being made: a calm, pale surface with a faint fine
/// grain, a wide soft band of light drifting across it now and then, and a barely-there
/// breathing of brightness. No colour of its own, so it sits quietly in the conversation, in
/// light and dark. With Reduce Motion it holds still.
struct MakingPictureSurface: View {
    /// When the waiting began: the light's place follows from it, so a new surface carries
    /// on where the last one was.
    var since: Date = .now

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    /// One pass of the light, and the rest before the next.
    private static let pass: Double = 2.5
    private static let rest: Double = 0.9
    /// One slow breath of brightness.
    private static let breath: Double = 4.2

    var body: some View {
        ZStack {
            Theme.paper
            // A touch lighter toward the top left, as if lit from there.
            LinearGradient(
                colors: [Color.white.opacity(isDark ? 0.05 : 0.6), Color.white.opacity(0)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            grain
            if !reduceMotion {
                TimelineView(.animation) { timeline in
                    let elapsed = timeline.date.timeIntervalSince(since)
                    Canvas(rendersAsynchronously: false) { context, size in
                        drawLight(in: &context, size: size, elapsed: elapsed)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var isDark: Bool { colorScheme == .dark }

    /// A faint dot screen, drawn once as one path.
    private var grain: some View {
        Canvas { context, size in
            let step: CGFloat = 5
            var dots = Path()
            var y: CGFloat = step / 2
            var row = 0
            while y < size.height {
                var x: CGFloat = row.isMultiple(of: 2) ? step / 2 : step
                while x < size.width {
                    dots.addEllipse(in: CGRect(x: x - 0.5, y: y - 0.5, width: 1, height: 1))
                    x += step
                }
                y += step
                row += 1
            }
            context.fill(dots, with: .color(isDark ? Color.white.opacity(0.05) : Theme.ink.opacity(0.045)))
        }
    }

    private func drawLight(in context: inout GraphicsContext, size: CGSize, elapsed: Double) {
        let rect = CGRect(origin: .zero, size: size)
        // The breath: brightness rising and falling, barely.
        let breath = 0.5 - 0.5 * cos(elapsed / Self.breath * 2 * .pi)
        context.fill(Path(rect), with: .color(.white.opacity((isDark ? 0.025 : 0.18) * breath)))

        // Where the band is in its pass, eased in and out; nothing shows while it rests.
        let cycle = Self.pass + Self.rest
        let t = min(elapsed.truncatingRemainder(dividingBy: cycle) / Self.pass, 1)
        let eased = t * t * (3 - 2 * t)
        let diagonal = hypot(size.width, size.height)
        let band = max(size.width, size.height) * 0.95
        let center = -diagonal / 2 - band / 2 + eased * (diagonal + band)

        var light = context
        light.translateBy(x: size.width / 2, y: size.height / 2)
        light.rotate(by: .degrees(22))
        let strip = CGRect(x: center - band / 2, y: -diagonal, width: band, height: diagonal * 2)
        light.fill(
            Path(strip),
            with: .linearGradient(
                isDark ? Self.darkBand : Self.lightBand,
                startPoint: CGPoint(x: strip.minX, y: 0),
                endPoint: CGPoint(x: strip.maxX, y: 0)
            )
        )
    }

    /// A soft bell of white: a wide glow with a brighter core, so the band reads as silk, not
    /// as a stripe.
    private static func band(peak: Double) -> Gradient {
        let stops = (0...16).map { index -> Gradient.Stop in
            let location = Double(index) / 16
            let offset = location - 0.5
            let glow = exp(-pow(offset / 0.22, 2))
            let core = exp(-pow(offset / 0.08, 2))
            return .init(color: .white.opacity(peak * min(1, 0.6 * glow + 0.4 * core)), location: location)
        }
        return Gradient(stops: stops)
    }

    private static let lightBand = band(peak: 0.9)
    private static let darkBand = band(peak: 0.13)
}

/// The last soft band of light over a picture as it comes into focus, from its top left to
/// its bottom right as `progress` goes from 0 to 1.
private struct PictureLightBand: View, Animatable {
    var progress: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let diagonal = hypot(size.width, size.height)
            let band = max(size.width, size.height) * 0.8
            let center = -diagonal / 2 - band / 2 + progress * (diagonal + band)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.rotate(by: .degrees(22))
            let strip = CGRect(x: center - band / 2, y: -diagonal, width: band, height: diagonal * 2)
            let peak = colorScheme == .dark ? 0.22 : 0.55
            let stops = (0...12).map { index -> Gradient.Stop in
                let location = Double(index) / 12
                return .init(color: .white.opacity(peak * exp(-pow((location - 0.5) / 0.2, 2))), location: location)
            }
            context.fill(
                Path(strip),
                with: .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: strip.minX, y: 0), endPoint: CGPoint(x: strip.maxX, y: 0))
            )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A picture the assistant made, whole, on its own: pinch or double-tap to look closer, share
/// it from the bar.
private struct GeneratedImageViewer: View {
    let picture: CGImage
    let image: GeneratedImage
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        NavigationStack {
            Image(decorative: picture, scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .scaleEffect(zoom * pinch)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(Theme.Space.l)
                .gesture(
                    MagnifyGesture()
                        .updating($pinch) { value, state, _ in state = value.magnification }
                        .onEnded { value in zoom = min(4, max(1, zoom * value.magnification)) }
                )
                .onTapGesture(count: 2) {
                    withAnimation(Theme.Motion.standard) { zoom = zoom > 1 ? 1 : 2 }
                }
                .background(Theme.page)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: GeneratedImageStore.fileURL(image.id)) {
                            ChatSymbol("square.and.arrow.up", size: GlyphStroke.controlSize)
                        }
                        .accessibilityLabel(Text("Share"))
                    }
                }
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
        }
    }
}

#if DEBUG
/// A stand-in picture for screenshots: soft washes of the palette on paper.
struct DebugPicture: View {
    static func jpegData() -> Data? {
        let renderer = ImageRenderer(content: DebugPicture().frame(width: 768, height: 512))
        return renderer.cgImage.flatMap(AssistantWeb.jpeg)
    }

    var body: some View {
        ZStack {
            Color(red: 0.98, green: 0.96, blue: 0.92)
            Circle().fill(Color(red: 0.86, green: 0.36, blue: 0.38).opacity(0.55)).frame(width: 300).blur(radius: 40).offset(x: -60, y: 10)
            Circle().fill(Color(red: 0.36, green: 0.55, blue: 0.86).opacity(0.45)).frame(width: 260).blur(radius: 46).offset(x: 110, y: -40)
            Circle().fill(Color(red: 0.95, green: 0.75, blue: 0.45).opacity(0.4)).frame(width: 220).blur(radius: 50).offset(x: 40, y: 120)
            Image(systemName: "heart")
                .font(.system(size: Theme.Size.hero, weight: .ultraLight))
                .foregroundStyle(Color(red: 0.55, green: 0.18, blue: 0.22).opacity(0.75))
        }
    }
}
#endif
