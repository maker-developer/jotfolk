import Foundation
import SwiftData
import JotfolkCore

// Meetings: a `.meeting` block holds the recording and what was said; the notes made of it are the
// page's own blocks, so its tasks are tasks like any other.

extension Block {
    public var meeting: Meeting {
        get { payloadValue.meeting ?? Meeting() }
        set {
            var value = payloadValue
            value.meeting = newValue
            payloadValue = value
        }
    }
}

extension Page {
    public var meetingBlock: Block? { (blocks ?? []).first { $0.typeRaw == BlockType.meeting.rawValue } }
}

extension PageRepository {
    /// The icon a meeting's page is made with, as `Glyph` names it.
    public static let meetingIcon = "waveform"

    /// The headings its notes go under, in the person's language, and how a day is said.
    public struct MeetingWords {
        public var summary, jobs, decisions, questions, notes: String
        public var day: (DueDay) -> String

        public init(summary: String, jobs: String, decisions: String, questions: String, notes: String, day: @escaping (DueDay) -> String) {
            self.summary = summary
            self.jobs = jobs
            self.decisions = decisions
            self.questions = questions
            self.notes = notes
            self.day = day
        }
    }

    /// A page to record a meeting in, with a line under it to write on meanwhile.
    @discardableResult
    public func makeMeeting(title: String = "", parent: Page? = nil) -> Page {
        let page = createPage(title: title, icon: Self.meetingIcon, parent: parent)
        let block = insertBlock(in: page, after: nil, type: .meeting)
        insertBlock(in: page, after: block)
        return page
    }

    public func setMeeting(_ block: Block, _ meeting: Meeting) {
        guard block.type == .meeting, block.meeting != meeting else { return }
        block.meeting = meeting
        block.plainText = meeting.plainText
        block.updatedAt = .now
        if let page = block.page { refreshPlainText(of: page) }
    }

    public func setRecording(_ block: Block, data: Data, filename: String) {
        let old = block.asset
        let asset = Asset(kind: .audio, filename: filename)
        asset.data = data
        context.insert(asset)
        block.asset = asset
        if let old, (old.blocks ?? []).allSatisfy({ $0.uuid == block.uuid }) { context.delete(old) }
        block.updatedAt = .now
        block.page?.updatedAt = .now
    }

    /// What the person wrote around a meeting.
    public func notes(around block: Block) -> String {
        (block.page?.orderedBlocks ?? []).filter { $0.uuid != block.uuid && $0.type.hasText && !$0.plainText.isEmpty }.map { other in
            switch other.type {
            case .heading1, .heading2, .heading3: "# " + other.plainText
            case .todo: "- [\(other.isChecked ? "x" : " ")] " + other.plainText
            case .bulleted, .numbered, .toggle: "- " + other.plainText
            default: other.plainText
            }
        }
        .joined(separator: "\n")
    }

    /// Writes a meeting's notes under it, before what the person wrote; answers the blocks it made.
    @discardableResult
    public func write(_ minutes: MeetingMinutes, under block: Block, words: MeetingWords) -> [Block] {
        guard let page = block.page else { return [] }
        let after = page.orderedBlocks.drop { $0.uuid != block.uuid }.dropFirst()
        let hasNotes = after.contains { !$0.type.hasText || !$0.plainText.isEmpty }
        var made: [Block] = []
        func put(_ type: BlockType, _ text: String) -> Block {
            let new = insertBlock(in: page, after: made.last ?? block, type: type, text: text, indent: block.indent)
            made.append(new)
            return new
        }
        if !minutes.summary.isEmpty {
            _ = put(.heading2, words.summary)
            _ = put(.paragraph, minutes.summary)
        }
        if !minutes.jobs.isEmpty {
            _ = put(.heading2, words.jobs)
            for job in minutes.jobs {
                // Only one's own go to the calendar: what others took on says its day in words.
                if let who = job.who {
                    _ = put(.todo, "\(who): \(job.text)" + (job.due.map { " (\(words.day($0)))" } ?? ""))
                } else {
                    let new = put(.todo, job.text)
                    if let due = job.due { setDue(new, due) }
                }
            }
        }
        if !minutes.decisions.isEmpty {
            _ = put(.heading2, words.decisions)
            for decision in minutes.decisions { _ = put(.bulleted, decision) }
        }
        for topic in minutes.topics {
            if !topic.title.isEmpty { _ = put(.heading3, topic.title) }
            for point in topic.points { _ = put(.bulleted, point) }
        }
        if !minutes.questions.isEmpty {
            _ = put(.heading3, words.questions)
            for question in minutes.questions { _ = put(.bulleted, question) }
        }
        if hasNotes, !made.isEmpty { _ = put(.heading2, words.notes) }
        var meeting = block.meeting
        // Its own name gives way to what it was about; one the person wrote stays.
        if !minutes.title.isEmpty, page.title.isEmpty || page.title == meeting.ownTitle { rename(page, to: minutes.title) }
        meeting.isWritten = true
        meeting.ownTitle = nil
        setMeeting(block, meeting)
        return made
    }
}
