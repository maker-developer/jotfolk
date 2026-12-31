import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Keeps one of the account's small notes on this device and hands it to the sync.
@MainActor
@Observable
final class NoteKeeper<Note: SyncedNote> {
    private(set) var note = Note()
    @ObservationIgnored private var userID: String?
    @ObservationIgnored private var defaults: UserDefaults?
    /// Called after a change made here (the sync sends it soon).
    @ObservationIgnored var onChange: (() -> Void)?
    /// The change the sync took, to know whether there's been another since.
    @ObservationIgnored private var taken: Date?
    private let key: String
    private var unsentKey: String { key + "Unsent" }

    init(key: String) { self.key = key }

    func use(userID: String?, defaults: UserDefaults?) {
        self.userID = userID
        self.defaults = defaults
        taken = nil
        note = Note(data: defaults?.data(forKey: key)) ?? Note()
    }

    func change(_ make: (inout Note) -> Void) {
        var new = note
        make(&new)
        guard new != note else { return }
        new.changedAt = .now
        keep(new, isUnsent: true)
        onChange?()
    }

    private func keep(_ new: Note, isUnsent: Bool) {
        withAnimation(Theme.Motion.standard) { note = new }
        if let data = new.data { defaults?.set(data, forKey: key) }
        defaults?.set(isUnsent, forKey: unsentKey)
    }

    func pendingRecords(for user: String) -> [SyncRecord] {
        guard user == userID, defaults?.bool(forKey: unsentKey) == true, let record = note.record else { return [] }
        taken = note.changedAt
        return [record]
    }

    func sent(_ records: [SyncRecord], for user: String) {
        guard user == userID, records.contains(where: { $0.id == Note.recordID }), taken == note.changedAt else { return }
        defaults?.set(false, forKey: unsentKey)
    }

    /// As another device left it, put together with what's here.
    func apply(_ records: [SyncRecord], for user: String) {
        guard user == userID, let other = Note(in: records) else { return }
        var both = note.joined(with: other)
        if both == note { return }
        if both == other { return keep(other, isUnsent: false) }
        both.changedAt = .now
        keep(both, isUnsent: true)
        onChange?()
    }
}
