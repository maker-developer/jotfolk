import Foundation

/// What an answer ends up saying, out of all that's said on the way to it. “Voy a mirar tus notas” is for
/// while it works: at the end it would only be in front of the answer. What's long, or has a shape of its
/// own, is part of the answer whenever it was said.
public struct AnswerWords: Equatable, Sendable {
    /// What stays, whatever comes after.
    public private(set) var kept = ""
    /// The last thing said on the way.
    public private(set) var passing = ""

    public init() {}

    /// What's seen while it works: what stays, and what's being said now or was said last.
    public func live(_ now: String = "") -> String { join(kept, now.isEmpty ? passing : now) }

    /// Said before going on with the work.
    public mutating func goOn(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if Self.isPassing(text) { passing = text } else { keep(text) }
    }

    /// Part of the answer, though more comes after.
    /// - Parameter isCut: it ran out of room in the middle of something, and goes on from there.
    public mutating func keep(_ text: String, isCut: Bool = false) {
        kept = join(kept, text)
        passing = ""
        self.isCut = isCut
    }
    private var isCut = false

    /// All it says once it's done: what stayed and its last words. Without any, the last thing it said.
    public func ended(with last: String = "") -> String {
        let last = last.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !last.isEmpty else { return live() }
        // The whole of it said again at the end counts once.
        if last.contains(kept) { return last }
        return kept.contains(last) ? kept : join(kept, last)
    }

    private func join(_ first: String, _ second: String) -> String {
        let second = second.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !first.isEmpty, !second.isEmpty else { return first + second }
        // A sentence left halfway goes on in its own line.
        let goesOn = isCut && !(first.last.map { ".!?:|".contains($0) } ?? true) && second.first?.isLowercase == true
        return first + (goesOn ? " " : "\n\n") + second
    }

    /// A line or two about what it's doing, and not something the person asked for.
    public static func isPassing(_ text: String) -> Bool {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard text.count <= 280, lines.count <= 2 else { return false }
        return !lines.contains { line in
            ["#", "- ", "* ", "• ", "|", "```", "> "].contains { line.hasPrefix($0) } || line.range(of: "^[0-9]+[.)] ", options: .regularExpression) != nil
        }
    }
}
