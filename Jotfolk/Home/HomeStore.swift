import Foundation
import Observation
import JotfolkCore

/// The person's own Home on this device: its widgets, kept in the account's settings. The iPhone
/// and the iPad each keep theirs, as their Home Screens do.
@MainActor
@Observable
final class HomeStore {
    private static let key = "account.homeBoard"

    var board: HomeBoard {
        didSet { if board != oldValue { save() } }
    }
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults? = nil) {
        let defaults = defaults ?? AccountSpaces.shared.current?.defaults ?? .standard
        self.defaults = defaults
        board = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(HomeBoard.self, from: $0) } ?? .start
    }

    private func save() { defaults.set(try? JSONEncoder().encode(board), forKey: Self.key) }

    func add(_ widget: HomeWidget) { board.widgets.insert(widget, at: 0) }
    func remove(_ id: UUID) { board.widgets.removeAll { $0.id == id } }

    func update(_ widget: HomeWidget) {
        guard let index = board.widgets.firstIndex(where: { $0.id == widget.id }), board.widgets[index] != widget else { return }
        board.widgets[index] = widget
    }

    func resize(_ id: UUID, to size: HomeWidget.Size) {
        guard let index = board.widgets.firstIndex(where: { $0.id == id }), board.widgets[index].size != size else { return }
        board.widgets[index].size = size
    }
}
