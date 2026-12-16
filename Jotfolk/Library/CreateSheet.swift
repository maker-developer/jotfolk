import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// What + offers (iPhone): a page, a to-do, a reminder, a question for the assistant, or an
/// import, each a calm row with a soft patch of paint. The search field at the top filters
/// them, and what is typed there can become the thing itself: a page with that title, a
/// to-do for today, or a question for the assistant. It has no close button: the system's
/// grabber sits on top, and a swipe down closes it.
struct CreateSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var isSearching = true
    @State private var path: [Step] = []
    @State private var showsImport = false

    enum Step: Hashable { case todo(withReminder: Bool) }

    /// One thing + can make.
    struct Action: Identifiable {
        let id: String
        let title: LocalizedStringResource
        let detail: LocalizedStringResource
        let glyph: Glyph
        let paint: InkPaint
        /// Extra words it answers to in the search, in Spanish and English.
        let words: [String]
    }

    static let actions: [Action] = [
        Action(id: "page", title: "Page", detail: "A blank page for notes, plans or anything", glyph: .fileText, paint: .sky, words: ["pagina", "page", "nota", "note", "doc"]),
        Action(id: "list", title: "Checklist", detail: "A page that starts as a list to tick off", glyph: .listTodo, paint: .sage, words: ["lista", "list", "checklist", "compras"]),
        Action(id: "drawing", title: "Drawing", detail: "A page with a canvas to draw or write by hand", glyph: .penNib, paint: .peach, words: ["dibujo", "drawing", "boceto", "sketch", "lapiz", "pencil"]),
        Action(id: "table", title: "Database", detail: "A table with columns, views and filters", glyph: .table, paint: .honey, words: ["tabla", "table", "base", "database", "datos"]),
        Action(id: "todo", title: "To-do", detail: "Something to do, with a date if you like", glyph: .checkSquare, paint: .sage, words: ["tarea", "task", "todo", "pendiente"]),
        Action(id: "reminder", title: "Reminder", detail: "A to-do that reminds you at a time", glyph: .bellClassic, paint: .honey, words: ["recordatorio", "reminder", "alarma", "alarm", "aviso"]),
        Action(id: "ask", title: "Ask the Assistant", detail: "A new conversation about your notes", glyph: .message, paint: .peach, words: ["asistente", "assistant", "ia", "ai", "chat", "pregunta"]),
        Action(id: "import", title: "Import", detail: "Bring pages in from Notion or Markdown", glyph: .folder, paint: .sky, words: ["importar", "import", "notion", "markdown"]),
    ]

    private var typed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var shown: [Action] {
        guard !typed.isEmpty else { return Self.actions }
        let needle = typed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return Self.actions.filter { action in
            let title = String(localized: action.title).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            return title.contains(needle) || action.words.contains { $0.hasPrefix(needle) || needle.hasPrefix($0) }
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if !typed.isEmpty {
                    Section {
                        row(title: "Page “\(typed)”", detail: "Create a page with this title", glyph: .fileText, paint: .sky) { makePage(titled: typed) }
                        row(title: "To-do “\(typed)”", detail: "For today", glyph: .checkSquare, paint: .sage) { makeTodo(typed, due: .now, reminder: nil) }
                        row(title: "Ask “\(typed)”", detail: "Send it to the assistant", glyph: .message, paint: .peach) { ask(typed) }
                    }
                }
                if !shown.isEmpty {
                    Section {
                        ForEach(shown) { action in
                            row(title: action.title, detail: action.detail, glyph: action.glyph, paint: action.paint) { run(action) }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.page)
            .navigationTitle(Text("Create"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .searchable(text: $query, isPresented: $isSearching, prompt: Text("Search or type something to create"))
            .onSubmit(of: .search) {
                // Return: the first thing it could be.
                if let first = shown.first, typed.isEmpty { run(first) } else if !typed.isEmpty { makePage(titled: typed) }
            }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .todo(let withReminder):
                    NewTodoForm(text: typed, withReminder: withReminder) { text, due, reminder in
                        makeTodo(text, due: due, reminder: reminder)
                    }
                }
            }
        }
        // No close button: the system's grabber on top, and a swipe down puts it away.
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showsImport, onDismiss: { dismiss() }) { ImportPagesSheet() }
    }

    private func row(title: LocalizedStringResource, detail: LocalizedStringResource, glyph: Glyph, paint: InkPaint, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.m) {
                GlyphIcon(glyph, size: 22, weight: 1.7)
                    .foregroundStyle(paint.deep)
                    .frame(width: 46, height: 46)
                    .background(paint.fill.opacity(0.5), in: .rect(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.jfBody.weight(.medium))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Text(detail)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, Theme.Space.xs)
            .contentShape(.rect)
        }
        .buttonStyle(.pressableRow)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    // MARK: - Actions

    private func run(_ action: Action) {
        switch action.id {
        case "page":
            dismiss()
            // A page doesn't open over the assistant's chat: it goes to Home.
            if appModel.tab == .jot { appModel.tab = .home }
            appModel.newPageRequest += 1
        case "list", "drawing", "table": start(action.id)
        case "todo": path.append(.todo(withReminder: false))
        case "reminder": path.append(.todo(withReminder: true))
        case "ask":
            dismiss()
            if !appModel.assistant.messages.isEmpty, !appModel.assistant.isThinking {
                appModel.assistant.startNewConversation()
            }
            appModel.openJot()
        case "import": showsImport = true
        default: break
        }
    }

    private var tools: AssistantTools {
        AssistantTools(repository: PageRepository(context: modelContext), edits: EditSession())
    }

    /// A new page that starts as a checklist, a drawing or a database, then opens it (what
    /// Home's Start Something tiles did).
    private func start(_ kind: String) {
        let repository = PageRepository(context: modelContext)
        let page: Page
        switch kind {
        case "list":
            page = repository.createPage()
            repository.appendBlock(to: page, type: .todo)
        case "drawing":
            page = repository.createPage()
            repository.insertCanvas(in: page, after: nil)
        default:
            page = repository.createDatabase(parent: nil, names: .localized)
        }
        try? modelContext.save()
        dismiss()
        if appModel.tab == .jot { appModel.tab = .home }
        Sounds.play(.create)
        appModel.open(page)
    }

    /// A page with the typed title, or the one already called that at the top level.
    private func makePage(titled title: String) {
        let outcome = tools.run("create_page", ["title": .string(title)])
        try? modelContext.save()
        let id = (outcome.response["created_page_id"] ?? outcome.response["existing_page_id"])?.stringValue.flatMap(UUID.init(uuidString:))
        dismiss()
        if appModel.tab == .jot { appModel.tab = .home }
        if let id, let page = PageRepository(context: modelContext).page(with: id) {
            Sounds.play(.create)
            appModel.open(page)
        }
    }

    /// A to-do, where the assistant puts them too; it shows in Today on its day.
    private func makeTodo(_ text: String, due: Date?, reminder: Date?) {
        // Always the "Tareas" page at the top level (made the first time), never a sample.
        let list = tools.run("create_page", ["title": "Tareas"]).response
        var args: [String: JSONValue] = ["text": .string(text)]
        if let id = (list["created_page_id"] ?? list["existing_page_id"])?.stringValue { args["page"] = .string(id) }
        if let due { args["due"] = .string(Self.day.string(from: due)) }
        if let reminder { args["reminder"] = .string(Self.time.string(from: reminder)) }
        _ = tools.run("create_task", .object(args))
        try? modelContext.save()
        Sounds.play(.create)
        dismiss()
        appModel.tab = .today
    }

    private func ask(_ text: String) {
        dismiss()
        let assistant = appModel.assistant
        guard !assistant.isThinking else { appModel.openJot(); return }
        if !assistant.messages.isEmpty { assistant.startNewConversation() }
        appModel.openJot()
        assistant.send(text, attaching: [], openPageID: nil, context: modelContext)
    }

    private static let day: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
}

/// The words of a to-do, its day, and for a reminder the time it rings. Native controls.
private struct NewTodoForm: View {
    @State var text: String
    let withReminder: Bool
    let onCreate: (String, Date?, Date?) -> Void

    @State private var hasDay = true
    @State private var day = Date.now
    @State private var hasReminder = false
    @State private var time = Calendar.current.date(byAdding: .hour, value: 1, to: .now) ?? .now
    @FocusState private var isFocused: Bool

    init(text: String, withReminder: Bool, onCreate: @escaping (String, Date?, Date?) -> Void) {
        _text = State(initialValue: text)
        self.withReminder = withReminder
        self.onCreate = onCreate
        _hasReminder = State(initialValue: withReminder)
    }

    private var canCreate: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        Form {
            Section {
                TextField("What do you need to do?", text: $text, axis: .vertical)
                    .font(.jfBody)
                    .focused($isFocused)
            }
            Section {
                Toggle("Date", isOn: $hasDay.animation())
                if hasDay {
                    DatePicker("Day", selection: $day, displayedComponents: .date)
                }
                Toggle("Reminder", isOn: $hasReminder.animation())
                if hasReminder {
                    DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                }
            }
        }
        .navigationTitle(withReminder ? Text("New Reminder") : Text("New To-do"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(role: .confirm) {
                    let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    // A reminder needs its day: today unless one was picked.
                    onCreate(words, hasDay || hasReminder ? day : nil, hasReminder ? time : nil)
                }
                .disabled(!canCreate)
            }
        }
        .onAppear { isFocused = true }
    }
}
