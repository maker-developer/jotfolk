import Foundation

/// What Jot is waiting on: an answer to its question, the person working through a quiz, or a
/// yes before it touches something.
public enum AssistantRequest: Codable, Hashable, Sendable {
    case question(AssistantQuestion)
    case quiz(StudyQuiz)
    case permission(AssistantPermissionRequest)
    /// Changes to a page, each to accept or discard.
    case review(EditReview)

    /// Tools whose call waits for the person by itself (a question, a quiz or a review), as
    /// opposed to tools that wait only when they need permission.
    public static func isInteractiveTool(_ name: String) -> Bool {
        AssistantQuestion.isQuestionTool(name) || name == StudyQuiz.tool || name == EditReview.tool
    }
}

/// Something Jot wants to do that changes what the person already has. The app, not the model,
/// decides when to ask (see `AssistantPermission`), so a model can't talk its way around it.
public struct AssistantPermissionRequest: Codable, Hashable, Sendable {
    public enum Action: String, Codable, Sendable {
        /// Add blocks to a page other than the open one.
        case addToPage
        /// Check off, reopen, rename or move a to-do.
        case updateTask
        /// Move a page (and its subpages) to the Trash.
        case trashPage
        /// Change, remove, insert or move blocks in a page other than the open one.
        case editPage
        /// Put a page on the web for anyone with its link, or take it off.
        case publishPage
        case unpublishPage
        /// Say something on a page in the person's name (`changes["text"]`).
        case addComment
        case changeAgent
        case deleteAgent
        /// Move rows of a database to the Trash.
        case trashRows
        /// In the browser: press and write on a site (`target`).
        case useSite
        /// Something that counts on a site (`place`): what's pressed is `target`, what's written on
        /// the page `changes`.
        case webAct
        /// Write a kept password on `place`, as the user `target`.
        case webSignIn
        /// They write their user and password for `place` in the app's own card.
        case webLogin
        /// They write the code they've been sent for `place`.
        case webCode
        /// The person does a step themselves (`target`), and says when it's done.
        case webHandOver
        /// Open an address that carries words out (`changes["address"]`).
        case openAddress
        /// Look at the phone's own calendar, whose events go to the AI.
        case seeCalendar
        /// Do something by itself (`target`) each time something happens.
        case watch
    }

    /// The tool that waits, so "always allow" covers the same kind of action.
    public var tool: String
    public var action: Action
    /// What it acts on: the page's title or the to-do's text.
    public var target: String
    /// The page it happens in, for a to-do.
    public var place: String
    /// For `addToPage`: how many blocks. For `trashPage`: how many subpages go too. For
    /// `updateTask`: how many to-dos, when it's several at once (`spread_late`).
    public var count: Int
    /// For `updateTask`: what changes, by name (`done`, `text`, `due`, `reminder`, `minutes`,
    /// `repeat`, `alarm`), with the new value in its stored form; an empty value clears it.
    public var changes: [String: String]
    /// For `webAct`: the kind of thing it is when it's one of many (`BrowserRules.repeated`), so one yes
    /// can be for all of them in this request.
    public var kind: String?
    /// They asked for all of it, so the yes that's offered first is for all.
    public var isWide: Bool?
    /// When they're several of the same in one go: the names of the buttons, or of the pages.
    public var list: [String]?
    /// For `webAct`: what the page itself asks, when it's the answer to a dialog of its own.
    public var question: String?
    /// For `webAct`: it's written there and sent.
    public var writes: Bool?

    /// How it's kept once it's settled: what was allowed and where, without what a page said nor what
    /// was written on it.
    public var settled: Self {
        guard [.webAct, .openAddress].contains(action) else { return self }
        var kept = self
        kept.changes = [:]
        kept.question = nil
        kept.list = list.map { Array(repeating: "", count: $0.count) }
        return kept
    }

    public init(tool: String, action: Action, target: String, place: String = "", count: Int = 0, changes: [String: String] = [:]) {
        self.tool = tool
        self.action = action
        self.target = target
        self.place = place
        self.count = count
        self.changes = changes
    }

    /// True when the person may let this kind of action through for the rest of the conversation.
    public var canAlwaysAllow: Bool { ![.trashPage, .trashRows, .publishPage, .unpublishPage, .addComment, .deleteAgent, .webAct, .webSignIn, .webLogin, .webCode, .webHandOver, .openAddress, .seeCalendar, .watch].contains(action) }
    /// True when one yes can be for all of these in this request.
    public var canCoverAll: Bool { (action == .webAct && kind != nil) || [.trashPage, .trashRows].contains(action) }

    /// Something goes with it.
    public var takesAway: Bool { [.trashPage, .trashRows, .deleteAgent].contains(action) }

    /// How a yes to it can be given in words, out loud or written where they type.
    public enum Spoken: Sendable { case plain, firm, done, hands }
    public var spoken: Spoken {
        switch action {
        // Something has to be written that isn't said out loud, or anyone near would hear it.
        case .webLogin, .webCode: .hands
        case .webHandOver: .done
        // It can't be undone, others will see it, or it counts on a site.
        case .deleteAgent, .publishPage, .addComment, .webAct: .firm
        default: .plain
        }
    }

    /// Whether these words of theirs answer it, and how. Written in front of its card a plain yes is
    /// enough; said on a call, what can't be taken back takes a firm one.
    public func answer(in words: String, isWritten: Bool) -> SpokenAnswer? {
        let echo = takesAway ? SpokenAnswer.throwing : [], words = SpokenAnswer.parts(words, echo: echo).answer
        return switch spoken {
        case .hands: SpokenAnswer.read(words) == .no ? .no : nil
        case .done: SpokenAnswer.saysDone(words) ? .yes : SpokenAnswer.read(words) == .no ? .no : nil
        case .firm: SpokenAnswer.read(words, isFirm: !isWritten)
        case .plain: SpokenAnswer.read(words, echo: echo)
        }
    }

    /// Whether a yes said in words is for all of these: they said so, or had asked for all of it.
    public func covers(_ answer: SpokenAnswer) -> Bool { answer == .all && (canCoverAll || canAlwaysAllow) || answer == .yes && canCoverAll && isWide == true }

    /// What goes with their answer and is something else to do.
    public func rest(of words: String) -> String? { SpokenAnswer.parts(words, echo: takesAway ? SpokenAnswer.throwing : []).rest }
}

/// When Jot must ask first. Reading, asking and creating new things don't ask (everything Jot
/// creates has a card with Undo); changing or removing what the person already has does.
public enum AssistantPermission {
    public enum Effect: Sendable, Equatable {
        case read
        case ask
        case create
        /// Names pages, puts them in order or changes how they look: what they say stays, and
        /// its card undoes it.
        case arrange
        /// Adds to a page that already exists.
        case add
        /// Changes the blocks of a page (each answer's edits of a page have one Undo).
        case edit
        case change
        case remove
    }

    public static func effect(ofTool name: String) -> Effect {
        switch name {
        case "search_notes", "read_page", "list_tasks", "project_tree", "read_file", "check_web", "search_web", "read_link", "list_library", "list_trash", "read_sheet", "look_back", JotDocument.tool: .read
        case AssistantQuestion.choiceTool, AssistantQuestion.formTool, StudyQuiz.tool, EditReview.tool, JotPlan.tool: .ask
        case "create_page", "create_task", "create_database", "create_image", "save_link", "make_spreadsheet", "make_document", "make_presentation": .create
        // Not `move_page` nor `place_page`: another folder can be one that others see.
        case "rename_page", "make_folder", "set_look", "set_favorite", "duplicate_page", "restore_page": .arrange
        case "add_rows", "update_rows", "add_property", "set_view", "rename_property": .edit
        case "add_blocks": .add
        case "place_image", "edit_block", "insert_blocks", "delete_blocks", "move_blocks", "replace_text", "write_page", "write_file", "write_cells", "add_chart", "set_paper", "edit_slides", "make_board", "merge_pages", "split_page", "replace_everywhere": .edit
        case "trash_page", "delete_rows": .remove
        // `update_task`, `spread_late` and whatever this version doesn't know.
        default: .change
        }
    }

    /// Whether a call must wait for the person's yes. Adding to the page that is open is what
    /// the person is looking at, so it goes ahead; adding anywhere else asks.
    public static func needsPermission(tool name: String, targetsOpenPage: Bool, alwaysAllowed: Set<String>) -> Bool {
        switch effect(ofTool: name) {
        case .read, .ask, .create, .arrange: return false
        case .add, .edit: return !targetsOpenPage && !alwaysAllowed.contains(name)
        case .change: return !alwaysAllowed.contains(name)
        // Let through only for what's left of what they're asking, or when it's what they asked for.
        case .remove: return !alwaysAllowed.contains(name)
        }
    }

    /// The tool's result when the person says no.
    public static func declined(reply: String? = nil) -> JSONValue {
        var object: [String: JSONValue] = [
            "declined": true,
            "note": "The person didn't allow this. Nothing was changed. Don't try it again; say so in one short line.",
        ]
        if let reply, !reply.isEmpty {
            object["reply"] = .string(reply)
            object["note"] = "The person didn't say yes: they answered with the reply. Nothing was changed. Do what the reply says. If this is still needed after that, call it again and the app will ask them."
        }
        return .object(object)
    }
}
