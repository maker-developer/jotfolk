import Foundation
import Observation
import SwiftUI
import JotfolkCore
import JotfolkDesign

/// The person's own Home on this device: its widgets, kept in the account's settings. The iPhone
/// and the iPad each keep theirs, as their Home Screens do.
@MainActor
@Observable
final class HomeStore {
    private static let key = "account.homeBoard"

    /// Something just done that can be taken back for a moment.
    struct Undoable: Identifiable {
        let id = UUID()
        let words: LocalizedStringKey
        let undo: () -> Void
    }

    var board: HomeBoard {
        didSet { if board != oldValue { save() } }
    }
    private(set) var undoable: Undoable?
    /// Which of the widgets sharing a place is in front, by the place.
    @ObservationIgnored var fronts: [UUID: UUID] = [:]

    func front(of widget: HomeWidget) -> HomeWidget {
        guard widget.under != nil else { return widget }
        let pile = widget.pile
        return pile.first { $0.id == fronts[widget.id] } ?? pile[0]
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var fading: Task<Void, Never>?

    init(defaults: UserDefaults? = nil) {
        let defaults = defaults ?? AccountSpaces.shared.current?.defaults ?? .standard
        self.defaults = defaults
        board = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(HomeBoard.self, from: $0) } ?? .start
        HomePhotos.tidy(keeping: Set(board.widgets.flatMap(\.pile).compactMap(\.photo)))
    }

    private func save() { defaults.set(try? JSONEncoder().encode(board), forKey: Self.key) }

    /// Offers to take something back, for a few seconds.
    func offer(_ words: LocalizedStringKey, undo: @escaping () -> Void) {
        fading?.cancel()
        withAnimation(Theme.Motion.pop) { undoable = Undoable(words: words, undo: undo) }
        fading = Task {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            withAnimation(Theme.Motion.standard) { undoable = nil }
        }
    }

    func takeBack() {
        fading?.cancel()
        let undo = undoable?.undo
        withAnimation(Theme.Motion.lively) {
            undoable = nil
            undo?()
        }
    }

    func add(_ widget: HomeWidget) { board.widgets.insert(widget, at: 0) }

    func remove(_ id: UUID) {
        let before = board
        withAnimation(Theme.Motion.lively) { board.remove(id) }
        offer("Widget removed") { [weak self] in self?.board = before }
    }

    /// Everything in a place, when several share it.
    func start(from ready: HomeBoard.Ready) {
        let before = board
        withAnimation(Theme.Motion.lively) {
            board.widgets = HomeBoard.ready(ready).widgets
        }
        offer("Home changed") { [weak self] in self?.board = before }
    }

    func update(_ widget: HomeWidget) { board.update(widget) }

    /// The sizes a place can take: those everything in it is drawn in.
    static func sizes(_ widget: HomeWidget, columns: Int) -> [HomeWidget.Size] {
        HomeWidget.Size.allCases.filter { size in
            (size != .extraLarge || columns >= 4) && widget.pile.allSatisfy { $0.kind.sizes.contains(size) }
        }
    }

    func resize(_ id: UUID, to size: HomeWidget.Size) {
        guard let index = board.widgets.firstIndex(where: { $0.id == id }), board.widgets[index].size != size,
              board.widgets[index].pile.allSatisfy({ $0.kind.sizes.contains(size) }) else { return }
        var widget = board.widgets[index]
        widget.size = size
        for place in (widget.under ?? []).indices { widget.under?[place].size = size }
        board.widgets[index] = widget
    }

    /// The next size up or down.
    func step(_ id: UUID, by step: Int, columns: Int) {
        guard let widget = board.widgets.first(where: { $0.id == id }) else { return }
        let sizes = Self.sizes(widget, columns: columns)
        guard let at = sizes.firstIndex(of: widget.size), sizes.indices.contains(at + step) else { return }
        resize(id, to: sizes[at + step])
    }
}
