#if os(iOS)
import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign
import UIKit

/// What + offers (iPhone): the screen goes soft and a tile of Liquid Glass for each format comes out
/// of the +, which turns into a ×. The three made most are large and on top, the rest in a grid under
/// them, all with the format's own face; the two things that aren't formats, importing and asking,
/// are a line at the foot. It lies over the tab's screen and under the bar, so the bar stays crisp; a
/// tap anywhere else, the × or another tab puts it away.
struct CreateMenu: View {
    /// A form to fill in first (a to-do, a reminder, a project), or the importer.
    let onForm: (CreateSheet.Step) -> Void
    let onImport: () -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// In the tree, from the moment + is tapped until the last drop is back in it.
    @State private var isShown = false
    /// Out of the + and in place.
    @State private var isOut = false
    @State private var chosen: PageFormat?
    @State private var width: CGFloat = 370
    @Environment(\.dynamicTypeSize) private var type

    static let main: [PageFormat] = [.document, .todo, .meeting]
    static let rest: [PageFormat] = [.checklist, .reminder, .project, .database, .paper, .sheet, .deck, .drawing]

    private static let gap: CGFloat = 10
    private static let foot: CGFloat = 46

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
        }
    }

    private func close() {
        guard isShown else { return }
        isOut = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(460))
            if !appModel.isCreating { isShown = false }
        }
    }

    /// The one nearest the + leaves first and comes back last.
    private func motion(_ far: CGFloat) -> Animation {
        if reduceMotion { return Theme.Motion.quick }
        return isOut ? Theme.Motion.lively.delay(far * 0.15) : Theme.Motion.standard.delay((1 - far) * 0.07)
    }

    // MARK: - Parts

    private var backdrop: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            Theme.page.opacity(0.45)
        }
        .ignoresSafeArea()
        .opacity(isOut ? 1 : 0)
        .animation(Theme.Motion.standard, value: isOut)
        .contentShape(.rect)
        .onTapGesture { appModel.isCreating = false }
        // The × in the bar is what closes it for VoiceOver.
        .accessibilityHidden(true)
    }

    private var drops: some View {
        // Large letters go two by two, with room for the names.
        let isLarge = type.isAccessibilitySize, room = min(width, 460) - 2 * Theme.Space.edge
        let main = isLarge ? 1 : 3, rest = isLarge ? 2 : 4
        let tall: CGFloat = isLarge ? 64 : 112, low: CGFloat = isLarge ? 98 : 92
        let lines = (Self.main.count + main - 1) / main, rows = (Self.rest.count + rest - 1) / rest
        let height = CGFloat(lines) * (tall + Self.gap) + CGFloat(rows) * (low + Self.gap) + Self.foot
        func wide(_ columns: Int) -> CGFloat { (room - CGFloat(columns - 1) * Self.gap) / CGFloat(columns) }
        /// From its place to the +, at the bar's end.
        func way(_ x: CGFloat, _ y: CGFloat) -> CGSize { CGSize(width: room - 22 - x, height: height + 52 - y) }
        return ScrollView {
            GlassEffectContainer(spacing: Self.gap * 0.6) {
                ZStack(alignment: .topLeading) {
                    ForEach(Array(Self.main.enumerated()), id: \.element) { index, format in
                        let size = CGSize(width: wide(main), height: tall), x = CGFloat(index % main) * (size.width + Self.gap), y = CGFloat(index / main) * (tall + Self.gap)
                        tile(format, size: size, face: 46, way: way(x + size.width / 2, y + tall / 2), of: height).offset(x: x, y: y)
                    }
                    ForEach(Array(Self.rest.enumerated()), id: \.element) { index, format in
                        let size = CGSize(width: wide(rest), height: low), x = CGFloat(index % rest) * (size.width + Self.gap), y = CGFloat(lines) * (tall + Self.gap) + CGFloat(index / rest) * (low + Self.gap)
                        tile(format, size: size, face: 36, way: way(x + size.width / 2, y + low / 2), of: height).offset(x: x, y: y)
                    }
                    let half = wide(2), y = height - Self.foot
                    line("Import", way: way(half / 2, y), of: height) { Image(systemName: "square.and.arrow.down").font(.system(size: Theme.Size.control, weight: .medium)) } action: {
                        appModel.isCreating = false
                        onImport()
                    }
                    .frame(width: half).offset(y: y)
                    line("Ask", way: way(half * 1.5, y), of: height) { GlyphIcon(.bulb, size: 19, weight: GlyphStroke.control) } action: { ask() }
                        .frame(width: half).offset(x: half + Self.gap, y: y)
                }
                .frame(width: room, height: height, alignment: .topLeading)
                .padding(.horizontal, Theme.Space.edge)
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
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .allowsHitTesting(isOut)
    }

    /// A format: its face and its name under it.
    private func tile(_ format: PageFormat, size: CGSize, face: CGFloat, way: CGSize, of height: CGFloat) -> some View {
        let isMain = face > 40, isLine = size.width > 240
        let layout = isLine ? AnyLayout(HStackLayout(spacing: Theme.Space.m)) : AnyLayout(VStackLayout(spacing: isMain ? 9 : 6))
        return Button {
            chosen = format
            make(format)
        } label: {
            layout {
                FormatFace(format: format, size: face)
                Text(format.title)
                    .font(isMain ? .callout.weight(.semibold) : .caption.weight(.medium))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(isMain ? 1 : 2)
                    .minimumScaleFactor(0.75)
                    // The faces stay on one line, whether the names take one or two.
                    .frame(maxWidth: isLine ? nil : .infinity, minHeight: isMain || type.isAccessibilitySize ? nil : 30, alignment: .top)
            }
            .padding(.horizontal, 5)
            .padding(.top, isMain ? 0 : 4)
            .frame(width: size.width, height: size.height)
            .contentShape(.rect(cornerRadius: Theme.Radius.panel, style: .continuous))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
        .modifier(Leaving(isOut: isOut, travel: way, animation: motion(way.height / (height + 60)), isStill: reduceMotion))
        .accessibilityLabel(Text(format.title))
        .accessibilityHint(Text(format.detail))
    }

    private func line(_ title: LocalizedStringKey, way: CGSize, of height: CGFloat, @ViewBuilder sign: () -> some View, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.s) {
                sign()
                Text(title).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, Theme.Space.m)
            .frame(maxWidth: .infinity, minHeight: Self.foot, maxHeight: Self.foot)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .modifier(Leaving(isOut: isOut, travel: way, animation: motion(way.height / (height + 60)), isStill: reduceMotion))
    }

    /// Behind the +, no larger than it, until it's let out.
    private struct Leaving: ViewModifier {
        let isOut: Bool
        let travel: CGSize
        let animation: Animation
        let isStill: Bool

        func body(content: Content) -> some View {
            content
                .scaleEffect(isOut || isStill ? 1 : 0.3)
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
            // A page doesn't open over the assistant's chat: it goes to Projects.
            if appModel.tab == .jot { appModel.tab = .projects }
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
        if appModel.tab == .jot { appModel.tab = .projects }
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
