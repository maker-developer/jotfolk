#if os(iOS)
import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign
import UIKit

/// What + offers (iPhone): the screen goes soft and a tile of Liquid Glass for each format comes out
/// of the +, which turns into a ×. Three columns, from what's made most to what's made least: the
/// three of every day, large; what's jotted down; what goes to an office; what's built, and importing,
/// which isn't a format and so has no face. Every name is whole and on one line. It lies over the
/// tab's screen and under the bar, so the bar stays crisp; a tap anywhere else, the × or another tab
/// puts it away.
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

    /// Something to make, or something to bring in.
    private enum Option: Hashable {
        case make(PageFormat), bring

        var title: LocalizedStringResource {
            switch self {
            // Beside its face, the one word says it.
            case .make(.project): "Code"
            case .make(let format): format.title
            case .bring: "Import"
            }
        }
    }

    private static let main: [Option] = [.make(.document), .make(.todo), .make(.meeting)]
    private static let rest: [Option] = [
        .make(.checklist), .make(.reminder), .make(.drawing),
        .make(.paper), .make(.sheet), .make(.deck),
        .make(.database), .make(.project), .bring,
    ]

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
        // With very large letters each is a line of its own, with all the width for its name.
        let isLarge = type.isAccessibilitySize, room = min(width, 460) - 2 * Theme.Space.edge
        let columns = isLarge ? 1 : 3, tall: CGFloat = isLarge ? 64 : 112, low: CGFloat = isLarge ? 64 : 84
        let wide = (room - CGFloat(columns - 1) * Self.gap) / CGFloat(columns)
        let lines = (Self.main.count + columns - 1) / columns, rows = (Self.rest.count + columns - 1) / columns
        let height = CGFloat(lines) * (tall + Self.gap) + CGFloat(rows) * (low + Self.gap) - Self.gap
        let space = isLarge ? wide - 46 - Theme.Space.m - 2 * Theme.Space.l : wide - 2 * Theme.Space.s
        let mainName = nameSize(.callout, .semibold, of: isLarge ? Self.main + Self.rest : Self.main, in: space)
        let restName = isLarge ? mainName : nameSize(.footnote, .medium, of: Self.rest, in: space)
        /// From its place to the +, at the bar's end.
        func way(_ x: CGFloat, _ y: CGFloat) -> CGSize { CGSize(width: room - 22 - x, height: height + 52 - y) }
        func place(_ index: Int, _ tile: CGFloat) -> CGPoint { CGPoint(x: CGFloat(index % columns) * (wide + Self.gap), y: CGFloat(index / columns) * (tile + Self.gap)) }
        return ScrollView {
            GlassEffectContainer(spacing: Self.gap * 0.6) {
                ZStack(alignment: .topLeading) {
                    ForEach(Array(Self.main.enumerated()), id: \.element) { index, option in
                        let at = place(index, tall)
                        tile(option, size: CGSize(width: wide, height: tall), face: 46, font: .system(size: mainName, weight: .semibold), way: way(at.x + wide / 2, at.y + tall / 2), of: height)
                            .offset(x: at.x, y: at.y)
                    }
                    ForEach(Array(Self.rest.enumerated()), id: \.element) { index, option in
                        let at = place(index, low), y = CGFloat(lines) * (tall + Self.gap) + at.y
                        tile(option, size: CGSize(width: wide, height: low), face: 36, font: .system(size: restName, weight: .medium), way: way(at.x + wide / 2, y + low / 2), of: height)
                            .offset(x: at.x, y: y)
                    }
                }
                .frame(width: room, height: height, alignment: .topLeading)
                .padding(.horizontal, Theme.Space.edge)
                .padding(.bottom, Theme.Space.m)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        // It sits at the foot. Large text or a short screen scrolls, from what's made most.
        .defaultScrollAnchor(.bottom, for: .alignment)
        .defaultScrollAnchor(.top, for: .initialOffset)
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

    /// The size at which the longest of these names is whole on its line: the same for all of them, so
    /// none is cut, split in two or smaller than its neighbors, whatever the language or the iPhone.
    private func nameSize(_ style: UIFont.TextStyle, _ weight: UIFont.Weight, of options: [Option], in room: CGFloat) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(min(type, .accessibility2)))
        let size = UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).pointSize, font = UIFont.systemFont(ofSize: size, weight: weight)
        let widest = options.map { (String(localized: $0.title) as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return widest > room ? size * room / widest : size
    }

    /// Its face and its name under it, or beside it with very large letters.
    private func tile(_ option: Option, size: CGSize, face: CGFloat, font: Font, way: CGSize, of height: CGFloat) -> some View {
        let isLine = type.isAccessibilitySize
        let layout = isLine ? AnyLayout(HStackLayout(spacing: Theme.Space.m)) : AnyLayout(VStackLayout(spacing: face > 40 ? 9 : 7))
        return Button { choose(option) } label: {
            layout {
                Group {
                    if case .make(let format) = option {
                        FormatFace(format: format, size: face)
                    } else {
                        Image(systemName: "square.and.arrow.down").font(.system(size: face * 0.62, weight: .medium)).foregroundStyle(Theme.graphite).accessibilityHidden(true)
                    }
                }
                .frame(width: isLine ? 46 : face, height: face)
                Text(option.title).font(font).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, isLine ? Theme.Space.l : Theme.Space.xs)
            .frame(width: size.width, height: size.height, alignment: isLine ? .leading : .center)
            .contentShape(.rect(cornerRadius: Theme.Radius.panel, style: .continuous))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
        .modifier(Leaving(isOut: isOut, travel: way, animation: motion(way.height / (height + 60)), isStill: reduceMotion))
        .accessibilityLabel(Text(option.title))
        .accessibilityHint(hint(option))
    }

    private func hint(_ option: Option) -> Text {
        if case .make(let format) = option { Text(format.detail) } else { Text(verbatim: "") }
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

    private func choose(_ option: Option) {
        switch option {
        case .make(let format):
            chosen = format
            make(format)
        case .bring:
            appModel.isCreating = false
            onImport()
        }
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
