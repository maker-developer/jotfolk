import Foundation
import SwiftData
import JotfolkCore

// The assistant's tools for code projects: it works by path, the way a developer does, and
// reads the project's map instead of every file.

extension AssistantTools {
    nonisolated static let projectDeclarations: [JSONValue] = [
        [
            "name": "project_tree",
            "description": "Shows a code project: every file and folder by path, with its page id and size, and a map of what each file declares (types, functions, with line numbers) and which other files it uses. Read this map instead of opening every file. A project is a page whose subpages are named like files (ContentView.swift, index.html, README.md).",
            "parameters": [
                "type": "object",
                "properties": [
                    "project": ["type": "string", "description": "The project page's id; omit for this job's project or the project of the open page."],
                ],
            ],
        ],
        [
            "name": "read_file",
            "description": "Reads one file of a code project by its path, whole, with its line count and what it declares. For a long file, read part of it with from_line and to_line.",
            "parameters": [
                "type": "object",
                "properties": [
                    "project": ["type": "string", "description": "Project page id; omit for this job's project or the open page's."],
                    "path": ["type": "string", "description": "The file's path in the project, like Views/ContentView.swift."],
                    "from_line": ["type": "integer", "description": "First line to read (1-based)."],
                    "to_line": ["type": "integer", "description": "Last line to read."],
                ],
                "required": ["path"],
            ],
        ],
        [
            "name": "write_file",
            "description": "Writes a file of a code project, whole: creates it (with any folders its path needs) or rewrites it in place. Give the complete file, never a placeholder. A long one (over 150 lines) goes in pieces, in order: the first as usual, each next one with append true, and all but the last with more true. Returns the app's check of the code. A picture file (img/hero.jpg) is made with image or draw instead of content. The person can undo it from its card.",
            "parameters": [
                "type": "object",
                "properties": [
                    "project": ["type": "string", "description": "Project page id; omit for this job's project or the open page's. An empty page works: write_file makes it a project."],
                    "path": ["type": "string", "description": "The file's path, like Sources/Model.swift or README.md."],
                    "content": ["type": "string", "description": "The whole file. Markdown files become formatted blocks; code stays as written."],
                    "append": ["type": "boolean", "description": "Adds content at the end of the file instead of replacing it."],
                    "more": ["type": "boolean", "description": "There are more pieces of this file to come."],
                    "image": imageField,
                    "draw": drawField,
                ],
                "required": ["path"],
            ],
        ],
    ]

    /// The project a call means: the page it names (or the project that page is in), else the
    /// job's project, else the project of the open page.
    func resolveProject(_ args: JSONValue) -> Page? {
        if let reference = args["project"]?.stringValue, !reference.isEmpty {
            guard let page = findPage(reference), page.kind == .document else { return nil }
            return codeRoot(from: page)
        }
        // The job's project is where its writes may land: paths start there.
        if let projectPage { return projectPage }
        if let openPage { return repository.projectRoot(of: openPage) }
        return nil
    }

    private var noProject: Outcome {
        Outcome(response: ["error": "Say which project: pass its page id. To start one, create an empty page for it with create_page, then write_file into it."])
    }

    /// The file a write_file call targets, when it exists already.
    public func existingFile(_ args: JSONValue) -> Page? {
        guard let root = resolveProject(args), let path = args["path"]?.stringValue else { return nil }
        return repository.page(atPath: path, in: root)
    }

    func projectTree(_ args: JSONValue) -> Outcome {
        guard let root = resolveProject(args) else { return noProject }
        let summary = repository.summary(of: root)
        let nodes = repository.projectTree(root).flatMap(\.flattened)
        let lines = Dictionary(summary.index.files.map { ($0.path, $0.lines) }, uniquingKeysWith: { a, _ in a })
        let entries: [JSONValue] = nodes.prefix(300).map { node in
            var entry: [String: JSONValue] = ["path": .string(node.path + (node.isFolder ? "/" : "")), "id": .string(node.page.uuid.uuidString)]
            if let count = lines[node.path] { entry["lines"] = .number(Double(count)) }
            if node.fileType?.kind == .image { entry["kind"] = "image" }
            return .object(entry)
        }
        return Outcome(response: [
            "project_id": .string(root.uuid.uuidString),
            "title": .string(root.title),
            "kind": .string(summary.kind.title),
            "files": .array(entries),
            "map": .string(String(summary.index.outline().prefix(12000))),
            "readme": .bool(repository.existingReadmePath(in: root) != nil),
        ])
    }

    func readFile(_ args: JSONValue) -> Outcome {
        guard let root = resolveProject(args) else { return noProject }
        let path = args["path"]?.stringValue ?? ""
        guard let page = repository.page(atPath: path, in: root) else {
            let known = repository.projectFiles(root).prefix(40).map(\.path).joined(separator: ", ")
            return Outcome(response: ["error": .string("“\(path)” isn't in “\(root.title)”. Its files: \(known.isEmpty ? "none yet" : known).")])
        }
        guard repository.liveChildrenCount(page) == 0 else {
            return Outcome(response: ["error": .string("“\(path)” is a folder. Call project_tree to see what's in it.")])
        }
        if repository.fileType(of: page)?.kind == .image {
            return Outcome(response: ["path": .string(path), "id": .string(page.uuid.uuidString), "content": "[a picture]"])
        }
        let text = repository.text(ofFile: page)
        let all = text.components(separatedBy: "\n")
        let from = max(1, args["from_line"]?.intValue ?? 1)
        let to = min(all.count, args["to_line"]?.intValue ?? all.count)
        var content = from <= to ? all[(from - 1)..<to].joined(separator: "\n") : ""
        var response: [String: JSONValue] = [
            "path": .string(path),
            "id": .string(page.uuid.uuidString),
            "lines": .number(Double(ProjectIndex.lineCount(text))),
        ]
        if content.count > 40000 {
            content = String(content.prefix(40000))
            response["truncated"] = .string("The file goes on: read the rest with from_line.")
        }
        if from > 1 || to < all.count { response["range"] = .string("lines \(from)–\(to)") }
        response["content"] = .string(content)
        let language = repository.fileType(of: page)
        let symbols = ProjectIndex.symbols(in: text, language: language?.kind == .markdown ? nil : language?.language, path: path)
        if !symbols.isEmpty {
            response["declares"] = .string(symbols.prefix(30).map { "\($0.signature) (L\($0.line))" }.joined(separator: ", "))
        }
        if !repository.isSingleFile(page), language?.kind == .code || language?.kind == .text {
            response["note"] = "This file is split over several blocks; write_file it whole to make it one."
        }
        return Outcome(response: .object(response))
    }

    func writeFile(_ args: JSONValue) -> Outcome {
        var outcome = writePiece(args)
        // Half a file can have every bracket closed: it isn't done until its last piece.
        if args["more"]?.boolValue == true, case .object(var response) = outcome.response, response["error"] == nil {
            response["check"] = ["complete": false, "verdict": "One piece of more: write the next one with append true."]
            outcome.response = .object(response)
        }
        return outcome
    }

    private func writePiece(_ args: JSONValue) -> Outcome {
        guard let root = resolveProject(args) else { return noProject }
        let path = args["path"]?.stringValue ?? ""
        guard let parts = ProjectPath.components(path), !parts.isEmpty else {
            return Outcome(response: ["error": .string("“\(path)” isn't a path inside the project. Write it like Sources/App.swift.")])
        }
        if args["image"] != nil { return writePicture(args, at: path, parts: parts, in: root) }
        let content = Self.unfenced(args["content"]?.stringValue ?? "")
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || parts.last?.hasPrefix(".") == true else {
            return Outcome(response: ["error": "Give the whole file in content."])
        }
        if let refusal = looseFileRefusal(args, root: root, parts: parts) {
            return Outcome(response: ["error": .string(refusal)])
        }
        // A file that exists is rewritten in place, as one edit with Undo; or gets its next piece.
        if let page = repository.page(atPath: path, in: root), repository.liveChildrenCount(page) == 0 {
            var content = content
            if args["append"]?.boolValue == true {
                let before = repository.text(ofFile: page)
                content = before + (before.isEmpty || before.hasSuffix("\n") ? "" : "\n") + content
            }
            var edited = editing(["page": .string(page.uuid.uuidString)]) { page in
                repository.setText(ofFile: page, content)
                return ["path": .string(path), "lines": .number(Double(ProjectIndex.lineCount(content)))]
            }
            if case .object(var response) = edited.response, response["error"] == nil {
                response["check"] = Self.fileCheck(page, repository: repository).response
                edited.response = .object(response)
            }
            return edited
        }
        do {
            let made = try repository.writeFile(at: path, text: content, in: root)
            let change = AssistantChange(
                kind: .createdPage,
                pageID: made.page.uuid,
                pageTitle: made.page.title,
                detail: "1",
                createdPageIDs: made.created.map(\.uuid)
            )
            return Outcome(response: [
                "created_page_id": .string(made.page.uuid.uuidString),
                "path": .string(path),
                "lines": .number(Double(ProjectIndex.lineCount(content))),
                "check": Self.fileCheck(made.page, repository: repository).response,
            ], change: change, written: Self.worded(made.page.orderedBlocks))
        } catch {
            return Outcome(response: ["error": .string(error.localizedDescription)])
        }
    }

    /// A picture as a file of the project, new or in the place of the one there was.
    private func writePicture(_ args: JSONValue, at path: String, parts: [String], in root: Page) -> Outcome {
        trying {
            guard let data = picture(args["image"]) else { throw ToolFailure("There's no such picture on this device. Say in draw what it should show.") }
            guard FileType(fileName: parts.last ?? "")?.kind == .image, !path.lowercased().hasSuffix(".svg") else { throw ToolFailure("A picture's path ends in .jpg or .png.") }
            if let refusal = looseFileRefusal(args, root: root, parts: parts) { throw ToolFailure(refusal) }
            let size = Self.size(of: data), about: [String: JSONValue] = ["path": .string(path), "size": .string("\(Int(size.width))×\(Int(size.height))")]
            if let page = repository.page(atPath: path, in: root), repository.liveChildrenCount(page) == 0 {
                return editing(["page": .string(page.uuid.uuidString)]) { page in
                    for block in page.orderedBlocks { repository.deleteBlock(block) }
                    repository.insertImage(in: page, after: nil, data: data, filename: page.title)
                    return about
                }
            }
            let made = try repository.writeImage(at: path, data: data, in: root)
            return Outcome(response: .object(about.merging(["created_page_id": .string(made.page.uuid.uuidString)]) { $1 }), change: AssistantChange(
                kind: .createdPage, pageID: made.page.uuid, pageTitle: made.page.title, detail: "1", createdPageIDs: made.created.map(\.uuid)
            ))
        }
    }

    /// The project a page names: the topmost folder of code above it, but never a page that
    /// also holds other things (a database, notes): a code folder inside a study week is its
    /// own project, not the week.
    func codeRoot(from page: Page) -> Page {
        guard repository.projectRoot(of: page) != nil else { return page }
        var current = (FileType(fileName: page.title) != nil ? page.parent : page) ?? page
        var steps = 0
        while let parent = current.parent, steps < 32, parent.kind == .document,
              repository.projectRoot(of: parent) != nil, otherThings(in: parent).isEmpty {
            current = parent
            steps += 1
        }
        return current
    }

    /// What a page holds besides code: databases, and pages that are neither files nor folders
    /// of files (an empty page counts: it may be meant for notes, or be the folder to use).
    func otherThings(in page: Page) -> [Page] {
        (page.children ?? []).filter { child in
            child.trashedAt == nil
                && (child.kind == .database || (FileType(fileName: child.title) == nil && repository.projectRoot(of: child) == nil))
        }
    }

    /// Why a new file can't go loose at the top of the job's page: when that page holds other
    /// pages (a summary, a database) and no file of its own, the code goes in its own folder.
    /// Names the folder to use: the one already holding the code, else the empty page the job
    /// made for it.
    func looseFileRefusal(_ args: JSONValue, root: Page, parts: [String]) -> String? {
        let named = !(args["project"]?.stringValue ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        guard !named, parts.count == 1, let job = projectPage, root.uuid == job.uuid,
              repository.page(atPath: parts[0], in: root) == nil else { return nil }
        let children = (root.children ?? []).filter { $0.trashedAt == nil }
        // Files already at its top: it's a code project, and this one joins them. Nothing but
        // code in it: the same.
        guard !children.contains(where: { $0.kind == .document && FileType(fileName: $0.title) != nil }),
              !otherThings(in: root).isEmpty else { return nil }
        let codeFolders = children.filter { $0.kind == .document && FileType(fileName: $0.title) == nil && repository.projectRoot(of: $0) != nil }
        let emptyPages = children.filter { $0.kind == .document && FileType(fileName: $0.title) == nil && isBlank($0) }
        let folder = codeFolders.first ?? emptyPages.first { ownPages.contains($0.uuid) } ?? emptyPages.first
        if let folder {
            let name = folder.title.isEmpty ? "Untitled" : folder.title
            return "“\(root.title)” holds other pages, so files don't go loose at its top. The code goes in “\(name)”: write the path inside it, like “\(name)/\(parts[0])”, or pass \(folder.uuid.uuidString) as project."
        }
        return "“\(root.title)” holds other pages, so files don't go loose at its top. Create a page for the code inside it with create_page (no blocks), then write the paths inside it, like “Name/\(parts[0])”."
    }

    /// The app's check of a file: code is checked as code; Markdown and text only need words.
    static func fileCheck(_ page: Page, repository: PageRepository) -> CodeCheck {
        let type = repository.fileType(of: page)
        let text = repository.text(ofFile: page)
        if type?.kind == .code, let language = type?.language {
            return CodeCheck.check(text, language: language)
        }
        let lines = ProjectIndex.lineCount(text)
        return CodeCheck(lines: lines, problems: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? ["The file is empty."] : [])
    }

    /// One line for the context, when the open page is part of a code project.
    func projectContextLine() -> String? {
        guard let page = openPage, let root = repository.projectRoot(of: page) else { return nil }
        return "The open page is part of the code project “\(root.title)” (\(root.uuid.uuidString)): use project_tree, read_file and write_file to work on it."
    }
}

extension PageRepository {
    func liveChildrenCount(_ page: Page) -> Int {
        (page.children ?? []).filter { $0.trashedAt == nil && $0.kind == .document }.count
    }
}
