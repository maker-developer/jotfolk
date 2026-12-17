import Foundation

/// What changed between two versions of a text, line by line: the lines removed and added, in
/// hunks with a few unchanged lines around them, as a code review shows them.
public struct LineDiff: Sendable, Equatable {
    public struct Line: Sendable, Equatable, Identifiable {
        public enum Kind: Sendable, Equatable {
            case same, removed, added
        }

        public var kind: Kind
        public var text: String
        /// The line's number in the old text (same and removed lines).
        public var oldNumber: Int?
        /// The line's number in the new text (same and added lines).
        public var newNumber: Int?

        public var id: String { "\(oldNumber ?? 0)-\(newNumber ?? 0)-\(kind)" }
    }

    /// Changed lines with up to `context` unchanged lines on each side.
    public struct Hunk: Sendable, Equatable, Identifiable {
        public var lines: [Line]
        public var oldStart: Int
        public var newStart: Int

        public var id: String { "\(oldStart)-\(newStart)" }
        /// "@@ -12,7 +12,9 @@", as in a unified diff.
        public var header: String {
            let old = lines.filter { $0.kind != .added }.count
            let new = lines.filter { $0.kind != .removed }.count
            return "@@ -\(oldStart),\(old) +\(newStart),\(new) @@"
        }
    }

    public var hunks: [Hunk]
    public var added: Int
    public var removed: Int

    public var isEmpty: Bool { added == 0 && removed == 0 }

    /// Compares `old` with `new`. Past a size where comparing gets slow, the whole of each
    /// side is reported as removed and added.
    public init(old: String, new: String, context: Int = 3) {
        let oldLines = Self.lines(old)
        let newLines = Self.lines(new)
        var all: [Line] = []
        if oldLines.count * newLines.count > 4_000_000 {
            all = oldLines.enumerated().map { Line(kind: .removed, text: $1, oldNumber: $0 + 1, newNumber: nil) }
                + newLines.enumerated().map { Line(kind: .added, text: $1, oldNumber: nil, newNumber: $0 + 1) }
        } else {
            all = Self.walk(oldLines, newLines)
        }
        added = all.filter { $0.kind == .added }.count
        removed = all.filter { $0.kind == .removed }.count
        hunks = Self.hunks(all, context: context)
    }

    /// A text's lines; a final newline doesn't start one more.
    public static func lines(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        return lines
    }

    /// Every line of both texts in order: removals before the additions that replace them.
    private static func walk(_ old: [String], _ new: [String]) -> [Line] {
        let difference = new.difference(from: old)
        var removedAt = Set<Int>()
        var insertedAt = Set<Int>()
        for change in difference {
            switch change {
            case .remove(let offset, _, _): removedAt.insert(offset)
            case .insert(let offset, _, _): insertedAt.insert(offset)
            }
        }
        var result: [Line] = []
        var i = 0
        var j = 0
        while i < old.count || j < new.count {
            if i < old.count, removedAt.contains(i) {
                result.append(Line(kind: .removed, text: old[i], oldNumber: i + 1, newNumber: nil))
                i += 1
            } else if j < new.count, insertedAt.contains(j) {
                result.append(Line(kind: .added, text: new[j], oldNumber: nil, newNumber: j + 1))
                j += 1
            } else if i < old.count, j < new.count {
                result.append(Line(kind: .same, text: new[j], oldNumber: i + 1, newNumber: j + 1))
                i += 1
                j += 1
            } else if i < old.count {
                result.append(Line(kind: .removed, text: old[i], oldNumber: i + 1, newNumber: nil))
                i += 1
            } else {
                result.append(Line(kind: .added, text: new[j], oldNumber: nil, newNumber: j + 1))
                j += 1
            }
        }
        return result
    }

    private static func hunks(_ lines: [Line], context: Int) -> [Hunk] {
        let changed = lines.indices.filter { lines[$0].kind != .same }
        guard !changed.isEmpty else { return [] }
        // Ranges of lines to show, merged where their context touches.
        var ranges: [ClosedRange<Int>] = []
        for index in changed {
            let range = max(0, index - context)...min(lines.count - 1, index + context)
            if let last = ranges.last, range.lowerBound <= last.upperBound + 1 {
                ranges[ranges.count - 1] = last.lowerBound...max(last.upperBound, range.upperBound)
            } else {
                ranges.append(range)
            }
        }
        return ranges.map { range in
            let slice = Array(lines[range])
            let firstOld = slice.first { $0.oldNumber != nil }?.oldNumber ?? 1
            let firstNew = slice.first { $0.newNumber != nil }?.newNumber ?? 1
            return Hunk(lines: slice, oldStart: firstOld, newStart: firstNew)
        }
    }

    /// The diff as unified text, for the assistant or a copy.
    public func unified(oldName: String, newName: String) -> String {
        var out = ["--- \(oldName)", "+++ \(newName)"]
        for hunk in hunks {
            out.append(hunk.header)
            for line in hunk.lines {
                let mark = switch line.kind {
                case .same: " "
                case .removed: "-"
                case .added: "+"
                }
                out.append(mark + line.text)
            }
        }
        return out.joined(separator: "\n")
    }
}

/// A project's text files at one moment, kept on this device to go back to.
public struct ProjectSnapshot: Codable, Sendable, Equatable, Identifiable {
    public enum Origin: String, Codable, Sendable {
        /// Taken before the assistant wrote in the project.
        case assistant
        /// Kept by the person.
        case manual
        /// Taken before going back to an earlier point, so that can be undone too.
        case restore
    }

    public var id: UUID
    public var date: Date
    /// What came next: the request the assistant was given, or the person's own words.
    public var label: String
    public var origin: Origin
    /// Path → text, for the project's text files.
    public var files: [String: String]

    public init(id: UUID = UUID(), date: Date = .now, label: String, origin: Origin, files: [String: String]) {
        self.id = id
        self.date = date
        self.label = label
        self.origin = origin
        self.files = files
    }

    /// The most kept per project; the oldest go first.
    public static let limit = 40

    /// `snapshot` added to `list` (newest first), unless the files are just as the newest point
    /// has them; trimmed to the limit.
    public static func adding(_ snapshot: ProjectSnapshot, to list: [ProjectSnapshot]) -> [ProjectSnapshot] {
        var sorted = list.sorted { $0.date > $1.date }
        if let newest = sorted.first, newest.files == snapshot.files { return sorted }
        sorted.insert(snapshot, at: 0)
        return Array(sorted.prefix(limit))
    }
}

/// One file that differs between two versions of a project.
public struct ProjectFileChange: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        case added, removed, modified
    }

    public var path: String
    public var kind: Kind
    public var old: String?
    public var new: String?
    public var diff: LineDiff

    public var id: String { path }

    /// The files that differ from `old` to `new`, by path.
    public static func between(_ old: [String: String], _ new: [String: String]) -> [ProjectFileChange] {
        let paths = Set(old.keys).union(new.keys).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return paths.compactMap { path in
            let before = old[path]
            let after = new[path]
            guard before != after else { return nil }
            let kind: Kind = before == nil ? .added : (after == nil ? .removed : .modified)
            return ProjectFileChange(path: path, kind: kind, old: before, new: after, diff: LineDiff(old: before ?? "", new: after ?? ""))
        }
    }
}

extension Array where Element == ProjectFileChange {
    public var linesAdded: Int { reduce(0) { $0 + $1.diff.added } }
    public var linesRemoved: Int { reduce(0) { $0 + $1.diff.removed } }
}
