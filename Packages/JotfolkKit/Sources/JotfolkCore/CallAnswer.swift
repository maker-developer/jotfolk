import Foundation

/// The answer of whoever is on the phone, told while it's still being written: a sentence as soon as
/// it's whole, then whatever has come meanwhile, each only once. What's long stays in the app.
public struct CallAnswer: Equatable, Sendable {
    private var told: [String] = []
    /// They talked over it: what was left of it isn't said.
    public private(set) var isCut = false
    public var hasBegun: Bool { !told.isEmpty }

    /// As much as one listens to in a row.
    static let most = 420

    public init() {}

    /// - Parameter isOver: it's all there; before that its last sentence may still be growing.
    public mutating func next(_ text: String, isOver: Bool) -> String? {
        guard !isCut, told.joined().count < Self.most else { return nil }
        var all = Self.sentences(text)
        if !isOver { all = all.dropLast() }
        var new: [String] = [], room = Self.most - told.joined().count
        for sentence in all where !told.contains(sentence) && !new.contains(sentence) {
            guard room > 0 else { break }
            new.append(sentence)
            room -= sentence.count
        }
        guard !new.isEmpty else { return nil }
        told += new
        return new.joined(separator: " ")
    }

    public mutating func cut() { isCut = hasBegun }

    static func sentences(_ text: String) -> [String] {
        var found: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            line.enumerateSubstrings(in: line.startIndex..., options: .bySentences) { sentence, _, _, _ in
                if let sentence = sentence?.trimmingCharacters(in: .whitespaces), sentence.contains(where: \.isLetter) || sentence.contains(where: \.isNumber) { found.append(sentence) }
            }
        }
        return found
    }
}
