import Foundation
import SwiftData
import JotfolkCore

// Restore points of code projects: a project's text files as they are, kept to compare with
// and to go back to. Pictures aren't kept, and going back leaves them alone.

extension PageRepository {
    /// The project's text files now, path → text: what a restore point keeps.
    public func projectSnapshotFiles(_ root: Page) -> [String: String] {
        var files: [String: String] = [:]
        for node in projectFiles(root) {
            guard case .file(let type) = node.role, type.kind != .image else { continue }
            files[node.path] = text(ofFile: node.page)
        }
        return files
    }

    /// Puts one file back as it was: its old text, or, for a file that wasn't there, the trash.
    /// True when something changed.
    @discardableResult
    public func restoreFile(_ path: String, to text: String?, in root: Page) -> Bool {
        let page = page(atPath: path, in: root)
        guard let text else {
            guard let page else { return false }
            trash(page)
            return true
        }
        if let page {
            guard self.text(ofFile: page) != text else { return false }
            setText(ofFile: page, text)
            return true
        }
        return (try? writeFile(at: path, text: text, in: root)) != nil
    }

    /// Puts the project's text files back as `files` has them: changed files rewritten, missing
    /// ones made again, and text files that weren't there moved to the trash. Answers how many
    /// files changed.
    @discardableResult
    public func restore(_ files: [String: String], in root: Page) -> Int {
        let current = projectSnapshotFiles(root)
        var changed = 0
        for path in Set(current.keys).union(files.keys) where current[path] != files[path] {
            if restoreFile(path, to: files[path], in: root) { changed += 1 }
        }
        if changed > 0 { root.updatedAt = .now }
        return changed
    }

    /// The web page a preview or a check opens: the file at `path`, else index.html, else the
    /// first page of HTML in the project.
    public func webEntry(of root: Page, path: String? = nil) -> String? {
        let files = projectFiles(root).compactMap { node -> String? in
            guard case .file = node.role else { return nil }
            return node.path
        }
        if let path, !path.isEmpty {
            if files.contains(path) { return path }
            if let folded = files.first(where: { $0.compare(path, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) { return folded }
        }
        let html = files.filter { $0.lowercased().hasSuffix(".html") || $0.lowercased().hasSuffix(".htm") }
        return html.first { ($0 as NSString).lastPathComponent.lowercased() == "index.html" && !$0.contains("/") }
            ?? html.first { ($0 as NSString).lastPathComponent.lowercased() == "index.html" }
            ?? html.first
            ?? (path.flatMap { files.contains($0) ? $0 : nil })
    }

    /// Everything a web page of the project can load, path → bytes: text files as UTF-8 and
    /// pictures as they are.
    public func projectWebFiles(_ root: Page) -> [String: Data] {
        var files: [String: Data] = [:]
        for node in projectFiles(root) {
            guard case .file(let type) = node.role else { continue }
            if type.kind == .image {
                if let data = imageData(ofFile: node.page) { files[node.path] = data }
            } else {
                files[node.path] = Data(text(ofFile: node.page).utf8)
            }
        }
        return files
    }

    /// The path of a page inside its project ("Views/ContentView.swift"), or nil.
    public func projectPath(of page: Page, in root: Page) -> String? {
        projectFiles(root).first { $0.page.uuid == page.uuid }?.path
    }

    /// True when the project has a page of HTML to show.
    public func hasWebPage(_ root: Page) -> Bool {
        projectFiles(root).contains { node in
            let name = node.name.lowercased()
            return name.hasSuffix(".html") || name.hasSuffix(".htm")
        }
    }
}

extension AssistantTools {
    /// Runs a project's web page in the browser engine on the device. The app answers it, not
    /// `run`: it needs a web view.
    public static let checkWebTool = "check_web"

    nonisolated static let checkWebDeclaration: JSONValue = [
        "name": "check_web",
        "description": "Opens a web page of a code project in a real browser engine on this device, runs its JavaScript for a moment and answers what happened: errors and console messages with their file and line, the page's title, how many elements it has and the start of its visible text. Call it after writing HTML, CSS or JavaScript, and fix what it reports before saying the page works. A .js file given as the path runs inside an empty page.",
        "parameters": [
            "type": "object",
            "properties": [
                "project": ["type": "string", "description": "Project page id; omit for this job's project or the open page's."],
                "path": ["type": "string", "description": "The page to open, like index.html or games/snake.html; omit for index.html."],
            ],
        ],
    ]

    /// The project a writing call changes, if it writes inside one: what gets a restore point
    /// before the call runs.
    public func projectRootForWrite(_ name: String, _ args: JSONValue) -> Page? {
        guard Self.writingTools.contains(name) else { return nil }
        if name == "write_file" { return resolveProject(args) }
        guard let page = target(of: name, args) else { return nil }
        return repository.projectRoot(of: page)
    }

    /// The project and page a check_web call means.
    public func webTarget(_ args: JSONValue) -> (root: Page, path: String)? {
        guard let root = resolveProject(args) else { return nil }
        let asked = args["path"]?.stringValue
        if let asked, asked.lowercased().hasSuffix(".js"), repository.page(atPath: asked, in: root) != nil {
            return (root, asked)
        }
        guard let path = repository.webEntry(of: root, path: asked) else { return nil }
        return (root, path)
    }
}
