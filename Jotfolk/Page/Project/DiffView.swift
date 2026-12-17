import SwiftUI
import JotfolkCore
import JotfolkDesign

// What changed in a project, file by file and line by line: the review of the assistant's
// changes and the history of restore points both show it this way.

/// The tints of the lines: sage for what came in, rose for what went, both soft enough to read
/// the code through.
enum DiffInk {
    static let added = Color.dynamic(light: 0x3F7D4E, dark: 0x8FCB98)
    static let removed = Color.dynamic(light: 0xB0412E, dark: 0xF0927F)
    static let addedWash = Color.dynamic(light: 0xE4F1E1, dark: 0x1F3324)
    static let removedWash = Color.dynamic(light: 0xF8E3E0, dark: 0x3D2421)
}

/// "+12 −3", in their colors.
struct DiffCounts: View {
    let added: Int
    let removed: Int
    var font: Font = .system(.footnote, design: .monospaced)

    var body: some View {
        HStack(spacing: 6) {
            if added > 0 || removed == 0 {
                Text(verbatim: "+\(added)").foregroundStyle(DiffInk.added)
            }
            if removed > 0 {
                Text(verbatim: "−\(removed)").foregroundStyle(DiffInk.removed)
            }
        }
        .font(font)
        .monospacedDigit()
        .contentTransition(.numericText())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(added) lines added, \(removed) removed"))
    }
}

/// A file's changes, hunk by hunk: each line with its old and new numbers, what came in on a
/// sage wash, what went on a rose one, and the unchanged lines around them in gray.
struct DiffView: View {
    let diff: LineDiff
    /// The most lines drawn; a huge change ends with how many more there are.
    var limit = 600

    var body: some View {
        let digits = max(2, String(max(diff.hunks.last?.lines.last?.oldNumber ?? 0, diff.hunks.last?.lines.last?.newNumber ?? 0)).count)
        let width = CGFloat(digits) * 7.5 + 4
        VStack(alignment: .leading, spacing: 0) {
            ForEach(clipped, id: \.offset) { part in
                if part.offset > 0 || part.hunk.oldStart > 1 {
                    HunkSeparator(line: part.hunk.newStart)
                }
                ForEach(part.lines) { line in
                    DiffLineRow(line: line, numberWidth: width)
                }
            }
            let total = diff.hunks.reduce(0) { $0 + $1.lines.count }
            if total > limit {
                Text("\(total - limit) more lines")
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                    .padding(.vertical, Theme.Space.s)
                    .padding(.leading, width * 2 + 22)
            }
        }
        #if os(macOS)
        .textSelection(.enabled)
        #endif
    }

    /// The hunks, cut off once `limit` lines are drawn.
    private var clipped: [(offset: Int, hunk: LineDiff.Hunk, lines: [LineDiff.Line])] {
        var left = limit
        var parts: [(offset: Int, hunk: LineDiff.Hunk, lines: [LineDiff.Line])] = []
        for (offset, hunk) in diff.hunks.enumerated() where left > 0 {
            let lines = Array(hunk.lines.prefix(left))
            left -= lines.count
            parts.append((offset, hunk, lines))
        }
        return parts
    }
}

/// "⋯ line 42": where the next hunk starts, after the lines that didn't change.
private struct HunkSeparator: View {
    let line: Int

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            Image(systemName: "ellipsis")
                .font(.system(size: 11, weight: .medium))
            Text("Line \(line)")
            Rectangle()
                .fill(Theme.line.opacity(0.7))
                .frame(height: 0.5)
        }
        .font(.system(.caption2, design: .monospaced))
        .foregroundStyle(Theme.graphite.opacity(0.8))
        .padding(.vertical, 7)
        .padding(.leading, 4)
        .accessibilityElement(children: .combine)
    }
}

private struct DiffLineRow: View {
    let line: LineDiff.Line
    let numberWidth: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            number(line.oldNumber)
            number(line.newNumber)
            Text(verbatim: sign)
                .foregroundStyle(tint)
                .frame(width: 14, alignment: .center)
            // The indentation is drawn as space, not as characters: a long line that wraps goes
            // on under its own code, not back at the margin, and narrow screens keep room.
            Text(verbatim: code.isEmpty ? " " : code)
                .foregroundStyle(line.kind == .same ? Theme.ink2 : Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, CGFloat(min(indent, 40)) * Self.indentStep)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 12, design: .monospaced))
        .padding(.vertical, 1.5)
        .padding(.trailing, Theme.Space.s)
        .background(wash)
        .overlay(alignment: .leading) {
            if line.kind != .same {
                Rectangle().fill(tint.opacity(0.7)).frame(width: 2)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(accessibilityKind) \(line.text)"))
    }

    /// The width of one space of indentation: a little narrower than a character on a phone.
    #if os(macOS)
    private static let indentStep: CGFloat = 7.2
    #else
    private static let indentStep: CGFloat = 4.5
    #endif

    /// Leading spaces, a tab counting four.
    private var indent: Int {
        var count = 0
        for character in line.text {
            if character == " " { count += 1 } else if character == "\t" { count += 4 } else { break }
        }
        return count
    }

    private var code: String {
        String(line.text.drop { $0 == " " || $0 == "\t" })
    }

    private func number(_ value: Int?) -> some View {
        Text(verbatim: value.map(String.init) ?? "")
            .foregroundStyle(Theme.graphite.opacity(0.65))
            .frame(width: numberWidth, alignment: .trailing)
            .padding(.trailing, 4)
    }

    private var sign: String {
        switch line.kind {
        case .added: "+"
        case .removed: "−"
        case .same: ""
        }
    }

    private var tint: Color {
        switch line.kind {
        case .added: DiffInk.added
        case .removed: DiffInk.removed
        case .same: Theme.graphite
        }
    }

    private var wash: Color {
        switch line.kind {
        case .added: DiffInk.addedWash
        case .removed: DiffInk.removedWash
        case .same: .clear
        }
    }

    private var accessibilityKind: String {
        switch line.kind {
        case .added: String(localized: "Added:")
        case .removed: String(localized: "Removed:")
        case .same: ""
        }
    }
}

/// One changed file: its icon, its path, whether it's new or gone, its counts; tapping it opens
/// its lines below. `onUndo` puts that one file back.
struct FileChangeSection: View {
    let change: ProjectFileChange
    var isOpen: Bool
    var onToggle: () -> Void
    var onUndo: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s) {
                Button(action: onToggle) {
                    HStack(spacing: Theme.Space.s) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.graphite)
                            .rotationEffect(.degrees(isOpen ? 90 : 0))
                        FileSymbol(type: FileType(projectFileName: (change.path as NSString).lastPathComponent), size: 14)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: (change.path as NSString).lastPathComponent)
                                .font(.jfSecondary.weight(.medium))
                                .foregroundStyle(change.kind == .removed ? Theme.graphite : Theme.ink)
                                .strikethrough(change.kind == .removed, color: Theme.graphite)
                                .lineLimit(1)
                            if let folder = folder {
                                Text(verbatim: folder)
                                    .font(.jfLabel)
                                    .foregroundStyle(Theme.graphite)
                                    .lineLimit(1)
                            }
                        }
                        if let tag {
                            Text(tag)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(change.kind == .added ? DiffInk.added : DiffInk.removed)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background((change.kind == .added ? DiffInk.addedWash : DiffInk.removedWash), in: .capsule)
                        }
                        Spacer(minLength: Theme.Space.s)
                        DiffCounts(added: change.diff.added, removed: change.diff.removed)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityHint(Text(isOpen ? "Hides its lines" : "Shows its lines"))
                if let onUndo {
                    Button(action: onUndo) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(Theme.ink2)
                            .frame(width: 32, height: 32)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text("Undo this file"))
                }
            }
            .padding(.vertical, Theme.Space.s)

            if isOpen {
                DiffView(diff: change.diff)
                    .padding(.vertical, Theme.Space.xs)
                    .background(Theme.paper, in: .rect(cornerRadius: 12, style: .continuous))
                    .clipShape(.rect(cornerRadius: 12, style: .continuous))
                    .padding(.bottom, Theme.Space.s)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: -6)),
                        removal: .opacity
                    ))
            }
        }
        .animation(reduceMotion ? nil : Theme.Motion.standard, value: isOpen)
    }

    private var folder: String? {
        let folder = (change.path as NSString).deletingLastPathComponent
        return folder.isEmpty ? nil : folder
    }

    private var tag: LocalizedStringKey? {
        switch change.kind {
        case .added: "file.tag.new"
        case .removed: "file.tag.deleted"
        case .modified: nil
        }
    }
}
