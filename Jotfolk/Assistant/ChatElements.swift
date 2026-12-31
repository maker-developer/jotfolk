import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The things the assistant reads and makes, as they appear in the chat: each with the mark of
// what it is (a page's own icon, a file's symbol in its language's color, a project's folder, a
// database's table, a task's circle), so a conversation reads like a list of real things and not
// only of words. Nothing is painted behind a mark, so none is ever blurred by a wash.

/// What a thing in the chat is, ready to draw.
enum ElementMark: Equatable {
    /// An outline Apple symbol in a color.
    case symbol(String, Color)
    /// The page's own icon, as the person chose it (a Glyphfolk icon or an emoji).
    case page(String)

    /// The mark of a page: its own icon when the person chose one; otherwise what it is.
    @MainActor
    static func of(_ page: Page, repository: PageRepository) -> ElementMark {
        let isDefault = page.icon == nil || page.icon == Glyph.fileText.rawValue || page.icon?.isEmpty == true
        if isDefault, let type = repository.fileType(of: page) {
            return .symbol(type.symbol, type.color)
        }
        if page.kind == .database, isDefault || page.icon == Glyph.table.rawValue {
            return .symbol("tablecells", Theme.ink2)
        }
        if isDefault, repository.isProjectRoot(page) {
            return .symbol("folder", Theme.ink2)
        }
        if !isDefault, let icon = page.icon {
            return .page(icon)
        }
        return .symbol("doc.text", Theme.ink2)
    }

    /// The mark of what a change touched, also when the page is gone (a sample, or deleted).
    @MainActor
    static func of(_ change: AssistantChange, context: ModelContext) -> ElementMark {
        switch change.kind {
        case .addedTask, .updatedTask, .plannedTasks:
            return .symbol("checkmark.circle", InkPaint.sage.rim)
        default:
            break
        }
        let repository = PageRepository(context: context)
        if let page = repository.page(with: change.pageID) {
            return of(page, repository: repository)
        }
        if change.kind == .editedDatabase || change.database != nil {
            return .symbol("tablecells", Theme.ink2)
        }
        if let type = FileType(fileName: change.pageTitle) {
            return .symbol(type.symbol, type.color)
        }
        return .symbol("doc.text", Theme.ink2)
    }
}

extension AssistantChange.Kind {
    /// The small sign of what happened, on the corner of the thing's mark.
    var badgeSymbol: String {
        switch self {
        case .createdPage, .addedBlocks, .addedTask: "plus"
        case .updatedTask, .editedPage, .editedDatabase: "pencil"
        case .renamedPage: "character.cursor.ibeam"
        case .movedPage: "arrow.turn.down.right"
        case .trashedPage: "trash"
        case .arrangedPages: "checkmark"
        case .plannedTasks: "calendar"
        case .editedSheet: "pencil"
        }
    }

    /// What happened, in a word or two, said before the details.
    var actionTitle: String {
        switch self {
        case .createdPage: String(localized: "change.created", defaultValue: "Created")
        case .addedBlocks: String(localized: "change.added", defaultValue: "Added to")
        case .addedTask: String(localized: "change.newTask", defaultValue: "New task")
        case .updatedTask: String(localized: "change.taskChanged", defaultValue: "Task changed")
        case .trashedPage: String(localized: "change.trashed", defaultValue: "Moved to the Trash")
        case .renamedPage: String(localized: "change.renamed", defaultValue: "Renamed")
        case .movedPage: String(localized: "change.moved", defaultValue: "Moved")
        case .editedPage: String(localized: "change.edited", defaultValue: "Edited")
        case .editedDatabase, .editedSheet: String(localized: "change.updated", defaultValue: "Updated")
        case .arrangedPages: String(localized: "change.arranged", defaultValue: "Arranged")
        case .plannedTasks: String(localized: "change.planned", defaultValue: "Rescheduled")
        }
    }
}

/// A thing's mark, bare on the paper, with an optional sign of what happened on its corner: a
/// small ink circle cut out of whatever it sits on. Just made, the mark settles in with a little
/// spring and the sign pops on after it, drawn stroke by stroke.
struct ElementIcon: View {
    let mark: ElementMark
    var badge: String?
    var size: CGFloat = 24
    /// What the icon sits on, so the sign's ring looks cut out of it.
    var ground: Color = Theme.page
    var isFaded = false
    @State private var shown: Bool
    @State private var badgeShown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(mark: ElementMark, badge: String? = nil, size: CGFloat = 24, ground: Color = Theme.page,
         isFaded: Bool = false, isFresh: Bool = false) {
        self.mark = mark
        self.badge = badge
        self.size = size
        self.ground = ground
        self.isFaded = isFaded
        _shown = State(initialValue: !isFresh)
        _badgeShown = State(initialValue: !isFresh)
    }

    var body: some View {
        markView
            .frame(width: size + 6, height: size + 6)
            .saturation(isFaded ? 0 : 1)
            .opacity(isFaded ? 0.55 : 1)
            .overlay(alignment: .bottomTrailing) {
                if let badge {
                    badgeView(badge)
                        .offset(x: 4, y: 3)
                }
            }
            .scaleEffect(shown ? 1 : 0.6)
            .opacity(shown ? 1 : 0)
            .animation(Theme.Motion.standard, value: isFaded)
            .onAppear {
                guard !shown else { return }
                if reduceMotion {
                    shown = true
                    badgeShown = true
                } else {
                    withAnimation(Theme.Motion.lively) { shown = true }
                    withAnimation(Theme.Motion.lively.delay(0.22)) { badgeShown = true }
                }
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var markView: some View {
        switch mark {
        case .symbol(let name, let color):
            ChatSymbol(name, size: (size * 0.86) * 1.25, weight: .regular)
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(isFaded ? Theme.graphite : color)
        case .page(let icon):
            PageIconView(icon, size: size)
                .foregroundStyle(isFaded ? Theme.graphite : Theme.ink2)
        }
    }

    private func badgeView(_ symbol: String) -> some View {
        let diameter = max(14, size * 0.62)
        return ChatSymbol(symbol, size: (diameter * 0.5) * 1.25, weight: .bold)
            .foregroundStyle(Theme.page)
            .symbolEffect(.drawOn, isActive: !badgeShown)
            .frame(width: diameter, height: diameter)
            .background(isFaded ? Theme.graphite : Theme.ink, in: .circle)
            .padding(2)
            .background(ground, in: .circle)
            .scaleEffect(badgeShown ? 1 : 0.4)
            .opacity(badgeShown ? 1 : 0)
    }
}
