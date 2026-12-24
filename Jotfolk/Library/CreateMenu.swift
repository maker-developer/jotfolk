#if os(iOS)
import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign
import UIKit

/// What + offers (iPhone): the screen goes soft and one drop of Liquid Glass for each format
/// comes out of the +, which turns into a ×. Every drop carries the format's own face. The two
/// things that aren't formats, asking the assistant and importing, wait as small round glass at
/// the foot. It lies over the tab's screen and under the bar, so the bar stays crisp; a tap
/// anywhere else, the × or another tab puts it away.
struct CreateMenu: View {
    /// A form to fill in first (a to-do, a reminder, a project), or the importer.
    let onForm: (CreateSheet.Step) -> Void
    let onImport: () -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// In the tree, from the moment + is tapped until the last drop is back in it.
    @State private var isShown = false
    /// Out of the + and in place, still round drops with only their faces.
    @State private var isOut = false
    /// Opened, each with its name.
    @State private var isWide = false
    @State private var chosen: PageFormat?

    /// From the top down: what's made most is nearest the thumb.
    static let formats: [PageFormat] = [.reminder, .todo, .project, .drawing, .database, .deck, .sheet, .paper, .meeting, .checklist, .document]

    private static let height: CGFloat = 48
    private static let gap: CGFloat = 10

    var body: some View {
        ZStack {
            if isShown {
                ZStack(alignment: .bottomTrailing) {
                    backdrop
                    drops
                }
                .accessibilityElement(children: .contain)
                .accessibilityAction(.escape) { appModel.isCreating = false }
            }
        }
        .onChange(of: appModel.isCreating, initial: true) { _, isOpen in
            if isOpen { open() } else { close() }
        }
        .jfFeedback(.jfSelect, trigger: chosen) { _, new in new != nil }
    }

    // MARK: - Coming and going

    private func open() {
        chosen = nil
        isShown = true
        // The next pass, so the drops are first laid in the + and then leave it.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(16))
            guard appModel.isCreating else { return }
            isOut = true
            isWide = true
        }
    }

    private func close() {
        guard isShown else { return }
        isWide = false
        isOut = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(460))
            if !appModel.isCreating { isShown = false }
        }
    }

    /// The drop nearest the + leaves first and comes back last.
    private func motion(_ place: Int) -> Animation {
        if reduceMotion { return .easeOut(duration: 0.2) }
        return isOut
            ? .spring(duration: 0.4, bounce: 0.22).delay(Double(place) * 0.036)
            : .spring(duration: 0.3, bounce: 0).delay(0.1 + Double(Self.formats.count - place) * 0.008)
    }

    /// Opening, once its drop is nearly there; closing comes before it leaves.
    private func widening(_ place: Int) -> Animation {
        if reduceMotion { return .easeOut(duration: 0.2) }
        return isWide
            ? .spring(duration: 0.36, bounce: 0.18).delay(0.27 + Double(place) * 0.036)
            : .spring(duration: 0.16, bounce: 0)
    }

    // MARK: - Parts

    private var backdrop: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            Theme.page.opacity(0.45)
        }
        .ignoresSafeArea()
        .opacity(isOut ? 1 : 0)
        .animation(.easeOut(duration: isOut ? 0.28 : 0.3), value: isOut)
        .contentShape(.rect)
        .onTapGesture { appModel.isCreating = false }
        // The × in the bar is what closes it for VoiceOver.
        .accessibilityHidden(true)
    }

    private var drops: some View {
        ScrollView {
            GlassEffectContainer(spacing: Self.gap * 0.8) {
                VStack(alignment: .trailing, spacing: Self.gap) {
                    ForEach(Array(Self.formats.enumerated()), id: \.element) { index, format in
                        drop(format, place: Self.formats.count - index)
                    }
                    HStack(spacing: Self.gap) {
                        round("Import", symbol: "square.and.arrow.down", place: 1) {
                            appModel.isCreating = false
                            onImport()
                        }
                        round("Ask the Assistant", glyph: .bulb, place: 0) { ask() }
                    }
                }
                .padding(.horizontal, Theme.Space.l)
                .padding(.bottom, Theme.Space.m)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        // Large text or a short screen scrolls; otherwise it simply sits at the foot.
        .defaultScrollAnchor(.bottom)
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .frame(maxHeight: .infinity, alignment: .bottom)
        // The empty part of the list too.
        .contentShape(.rect)
        .onTapGesture { appModel.isCreating = false }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .allowsHitTesting(isOut)
    }

    private func drop(_ format: PageFormat, place: Int) -> some View {
        Button {
            chosen = format
            make(format)
        } label: {
            HStack(spacing: 0) {
                FormatFace(format: format, size: 32, painted: isStillOrOut ? 1 : 0)
                    .scaleEffect(isStillOrOut ? 1 : 0.4)
                    .rotationEffect(.degrees(isStillOrOut ? 0 : -30))
                    .opacity(isOut ? 1 : 0)
                    .animation(motion(place), value: isOut)
                    .padding(.leading, Theme.Space.s)
                Text(format.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.leading, 10)
                    .padding(.trailing, Theme.Space.l + 2)
                    .opacity(isWide ? 1 : 0)
                    .frame(width: isWide || reduceMotion ? nil : Theme.Space.s, alignment: .leading)
                    .clipped()
            }
            .frame(minHeight: Self.height)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .animation(widening(place), value: isWide)
        // Opening keeps its own time, apart from the flight's.
        .geometryGroup()
        .modifier(Leaving(isOut: isOut, travel: CGSize(width: -12, height: CGFloat(place) * (Self.height + Self.gap) + 60), animation: motion(place), isStill: reduceMotion))
        .accessibilityHint(Text(format.detail))
    }

    private func round(_ title: LocalizedStringKey, symbol: String? = nil, glyph: Glyph? = nil, place: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let glyph {
                    GlyphIcon(glyph, size: 22, weight: GlyphStroke.control)
                } else if let symbol {
                    Image(systemName: symbol).font(.system(size: 18, weight: .regular))
                }
            }
            .foregroundStyle(Theme.ink)
            .opacity(isWide ? 1 : 0)
            .animation(widening(place), value: isWide)
            .frame(width: Self.height, height: Self.height)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .modifier(Leaving(isOut: isOut, travel: CGSize(width: CGFloat(place) * (Self.height + Self.gap) - 12, height: 60), animation: motion(place), isStill: reduceMotion))
        .accessibilityLabel(Text(title))
    }

    private var isStillOrOut: Bool { isOut || reduceMotion }

    /// Behind the + until it's let out.
    private struct Leaving: ViewModifier {
        let isOut: Bool
        let travel: CGSize
        let animation: Animation
        let isStill: Bool

        func body(content: Content) -> some View {
            content
                .offset(isOut || isStill ? .zero : travel)
                .opacity(isOut ? 1 : 0)
                .animation(animation, value: isOut)
        }
    }

    // MARK: - Making

    private func ask() {
        appModel.isCreating = false
        appModel.openJot()
        appModel.composerFocusRequest += 1
    }

    private func make(_ format: PageFormat) {
        let repository = PageRepository(context: modelContext)
        let page: Page
        switch format {
        case .todo: return form(.todo(withReminder: false))
        case .reminder: return form(.todo(withReminder: true))
        case .project: return form(.project)
        case .document:
            appModel.isCreating = false
            // A page doesn't open over the assistant's chat: it goes to Home.
            if appModel.tab == .jot { appModel.tab = .home }
            appModel.newPageRequest += 1
            return
        case .checklist:
            page = repository.createPage(icon: Glyph.listTodo.rawValue)
            repository.appendBlock(to: page, type: .todo)
        case .drawing:
            page = repository.createPage(icon: Glyph.penNib.rawValue)
            repository.insertCanvas(in: page, after: nil)
        case .paper: page = repository.makePaper()
        case .deck: page = repository.makeDeck()
        case .meeting: page = repository.makeMeeting()
        case .sheet:
            page = repository.createPage(icon: Glyph.spreadsheet.rawValue)
            repository.insertSheet(in: page, after: nil, sheetName: String(localized: "Sheet 1"))
        case .database:
            page = repository.createDatabase(parent: nil, names: .localized)
        }
        try? modelContext.save()
        appModel.isCreating = false
        if appModel.tab == .jot { appModel.tab = .home }
        Sounds.play(.create)
        appModel.open(page)
    }

    private func form(_ step: CreateSheet.Step) {
        appModel.isCreating = false
        onForm(step)
    }
}

// MARK: - The bar's +

/// The + of the bar, turned by `step` of `steps` on its way to being a ×. The bar only takes
/// plain images, so each moment of the turn is one, drawn once.
enum PlusTabIcon {
    static let steps = 10
    private static var cache: [Int: Image] = [:]

    static func image(step: Int, size: CGFloat, weight: CGFloat) -> Image {
        if let image = cache[step] { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let progress = CGFloat(step) / CGFloat(steps)
        let eased = 1 - pow(1 - progress, 3)
        let drawn = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { context in
            context.cgContext.translateBy(x: size / 2, y: size / 2)
            context.cgContext.rotate(by: eased * .pi / 4)
            let arm = size * 7 / 24
            let path = UIBezierPath()
            path.move(to: CGPoint(x: -arm, y: 0))
            path.addLine(to: CGPoint(x: arm, y: 0))
            path.move(to: CGPoint(x: 0, y: -arm))
            path.addLine(to: CGPoint(x: 0, y: arm))
            path.lineWidth = weight * size / 24
            path.lineCapStyle = .round
            UIColor.black.setStroke()
            path.stroke()
        }
        let image = Image(uiImage: drawn.withRenderingMode(.alwaysTemplate))
        cache[step] = image
        return image
    }
}
#endif
