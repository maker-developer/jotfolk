import SwiftUI
import UniformTypeIdentifiers
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// A new code project: its name, what it starts from (a SwiftUI app, a web page, a Python script
/// or nothing), and, as it's chosen, the files it will have, in a tree that changes as the name
/// is typed — ContentView.swift, index.html… Or an existing project, from a ZIP.
struct NewProjectForm: View {
    /// The new project's top page, made and saved.
    let onCreate: (Page) -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var name = ""
    @State private var template: ProjectTemplate = .swiftUIApp
    @State private var isImporting = false
    @State private var problem: String?
    @FocusState private var isNaming: Bool

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                nameField
                    .padding(.top, Theme.Space.m)
                    .jfArrival(0, rise: 6)

                heading("Starts from")
                    .padding(.top, Theme.Space.xl)
                    .jfArrival(1)
                VStack(spacing: 0) {
                    ForEach(Array(ProjectTemplate.allCases.enumerated()), id: \.element) { index, option in
                        templateRow(option)
                            .jfArrival(index + 2)
                    }
                }

                heading("Files")
                    .padding(.top, Theme.Space.xl)
                    .jfArrival(6)
                TemplatePreview(files: template.files(named: name))
                    .jfArrival(7)

                Button { isImporting = true } label: {
                    HStack(spacing: Theme.Space.m) {
                        Image(systemName: "doc.zipper")
                            .font(.system(size: 19))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 28, height: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Import a ZIP…")
                                .font(.jfBody)
                                .foregroundStyle(Theme.ink)
                            Text("A project you already have, or one exported from Jotfolk")
                                .font(.footnote)
                                .foregroundStyle(Theme.graphite)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Theme.Space.m)
                    .frame(minHeight: 54)
                    .contentShape(.rect(cornerRadius: 14))
                }
                .buttonStyle(.pressable)
                .padding(.top, Theme.Space.l)
                .jfArrival(8)
            }
            .padding(.horizontal, Theme.Space.s)
            .padding(.bottom, Theme.Space.xl)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.page)
        .navigationTitle(Text("New Project"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(role: .confirm, action: create)
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.zip]) { result in
            if case .success(let url) = result { importArchive(url) }
        }
        .alert("Couldn't Import the Project", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
        .jfFeedback(.selection, trigger: template)
    }

    // MARK: - Parts

    private var nameField: some View {
        TextField(text: $name, prompt: Text(verbatim: template.suggestedName)) {
            Text("Name")
        }
        .font(.title2.weight(.semibold))
        .foregroundStyle(Theme.ink)
        .textFieldStyle(.plain)
        .focused($isNaming)
        .submitLabel(.done)
        .onSubmit(create)
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, Theme.Space.s)
        .onAppear { isNaming = true }
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.jfSecondary)
            .foregroundStyle(Theme.graphite)
            .padding(.horizontal, Theme.Space.m)
            .padding(.bottom, Theme.Space.xs)
            .accessibilityAddTraits(.isHeader)
    }

    private func templateRow(_ option: ProjectTemplate) -> some View {
        let isChosen = option == template
        return Button {
            withAnimation(reduceMotion ? nil : Theme.Motion.standard) { template = option }
        } label: {
            HStack(spacing: Theme.Space.m) {
                Image(systemName: option.kind.symbol)
                    .font(.system(size: 19))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(option.title)
                        .font(.jfBody)
                        .foregroundStyle(Theme.ink)
                    Text(option.detail)
                        .font(.footnote)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(2)
                }
                Spacer(minLength: Theme.Space.s)
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .opacity(isChosen ? 1 : 0)
                    .scaleEffect(isChosen ? 1 : 0.6)
                    .symbolEffect(.drawOn, isActive: !isChosen && !reduceMotion)
            }
            .padding(.horizontal, Theme.Space.m)
            .frame(minHeight: 56)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.well)
                    .opacity(isChosen ? 0.7 : 0)
            }
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    // MARK: - Making it

    private func create() {
        let page = repository.createProject(from: template, named: name)
        try? modelContext.save()
        onCreate(page)
    }

    private func importArchive(_ url: URL) {
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let fallback = url.deletingPathExtension().lastPathComponent
            let result = try repository.importProject(zip: data, named: fallback, inflate: ZipExportFiles.inflate)
            try? modelContext.save()
            onCreate(result.root)
        } catch {
            problem = error.localizedDescription
        }
    }
}

extension ProjectTemplate {
    /// What the row says the project is.
    var title: LocalizedStringResource {
        switch self {
        case .swiftUIApp: "SwiftUI App"
        case .web: "Web Page"
        case .python: "Python Script"
        case .empty: "Empty"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .swiftUIApp: "An iPhone app that opens in Swift Playgrounds and Xcode"
        case .web: "HTML, CSS and JavaScript, ready to open in a browser"
        case .python: "A script with its tests"
        case .empty: "Only a README, for any language"
        }
    }
}

/// The files a template makes, as a tree: folders, then each file's symbol and name, its
/// extension set back. Files that change with the name (CounterApp.swift) slide into place.
private struct TemplatePreview: View {
    let files: [ProjectTemplate.File]

    private struct Line: Identifiable, Equatable {
        let id: String
        let name: String
        let depth: Int
        let isFolder: Bool
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(lines) { line in
                HStack(spacing: Theme.Space.s) {
                    FileSymbol(type: line.isFolder ? nil : FileType(projectFileName: line.name), isFolder: line.isFolder, size: 14)
                    FileNameText(name: line.name, type: line.isFolder ? nil : FileType(projectFileName: line.name))
                        .font(.jfBody)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 5)
                .padding(.leading, CGFloat(line.depth) * 20)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .offset(x: 8)),
                    removal: .opacity
                ))
            }
        }
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, Theme.Space.s)
        .animation(Theme.Motion.standard, value: lines)
        .accessibilityElement(children: .combine)
    }

    /// Folders first, then files, by name, like the project's own tree.
    private var lines: [Line] {
        final class Folder {
            var folders: [String: Folder] = [:]
            var files: [String] = []
        }
        let top = Folder()
        for file in files {
            let parts = file.path.split(separator: "/").map(String.init)
            var folder = top
            for part in parts.dropLast() {
                if folder.folders[part] == nil { folder.folders[part] = Folder() }
                folder = folder.folders[part]!
            }
            if let last = parts.last { folder.files.append(last) }
        }
        var lines: [Line] = []
        func walk(_ folder: Folder, path: String, depth: Int) {
            for name in folder.folders.keys.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
                let child = path + name + "/"
                lines.append(Line(id: child, name: name, depth: depth, isFolder: true))
                walk(folder.folders[name]!, path: child, depth: depth + 1)
            }
            for name in folder.files.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
                lines.append(Line(id: path + name, name: name, depth: depth, isFolder: false))
            }
        }
        walk(top, path: "", depth: 0)
        return lines
    }
}
