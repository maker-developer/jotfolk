import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// What + offers (iPhone), all in view at once: pages (a blank page, a checklist, a drawing, a
/// database), to-dos (a to-do, a reminder) and more (a question for the assistant, an import),
/// as quiet rows with outline Apple symbols under plain gray headings, like the drawer. The
/// sheet is exactly as tall as what it holds and floats in the system's glass; a to-do or a
/// reminder opens its form in the same sheet, which grows to make room. No close button: the
/// system's grabber sits on top, and a swipe down closes it.
struct CreateSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var path: [Step]
    /// Screenshots: a form already open (`-create todo` or `-create reminder`).
    static var debugStep: Step?
    @State private var showsImport = false
    /// The height of the menu, measured, so the sheet hugs it.
    @State private var menuHeight: CGFloat = 560
    /// The last row tapped, for the tap in the hand.
    @State private var chosen: String?

    enum Step: Hashable {
        case todo(withReminder: Bool)
        case project
    }

    /// Opened at the menu, or straight at a form (Today's New Task and New Reminder).
    init(start: Step? = nil) {
        _path = State(initialValue: (start ?? CreateSheet.debugStep).map { [$0] } ?? [])
    }

    /// The headings the rows sit under.
    enum Group: CaseIterable {
        case pages, todos, more

        var title: LocalizedStringResource {
            switch self {
            case .pages: "Pages"
            case .todos: "Tasks"
            case .more: "More"
            }
        }
    }

    /// One thing + can make.
    struct Action: Identifiable {
        let id: String
        let title: LocalizedStringResource
        let detail: LocalizedStringResource
        /// An outline Apple symbol.
        let symbol: String
        let group: Group
    }

    static let actions: [Action] = [
        Action(id: "page", title: "Page", detail: "Blank, for anything", symbol: "doc.text", group: .pages),
        Action(id: "list", title: "Checklist", detail: "Starts with boxes to tick", symbol: "checklist.unchecked", group: .pages),
        Action(id: "drawing", title: "Drawing", detail: "A canvas to draw by hand", symbol: "pencil.and.scribble", group: .pages),
        Action(id: "sheet", title: "Spreadsheet", detail: "Cells and formulas, like Excel", symbol: "squareshape.split.3x3", group: .pages),
        Action(id: "table", title: "Database", detail: "A table with views and filters", symbol: "tablecells", group: .pages),
        Action(id: "project", title: "Code Project", detail: "An app, a website or a script, with its files", symbol: "chevron.left.forwardslash.chevron.right", group: .pages),
        Action(id: "todo", title: "To-do", detail: "With a date if you like", symbol: "checkmark.circle", group: .todos),
        Action(id: "reminder", title: "Reminder", detail: "Rings at the time you choose", symbol: "bell", group: .todos),
        Action(id: "ask", title: "Ask the Assistant", detail: "A new conversation", symbol: "bubble.left", group: .more),
        Action(id: "import", title: "Import", detail: "From Notion or Markdown", symbol: "square.and.arrow.down", group: .more),
    ]

    var body: some View {
        NavigationStack(path: $path) {
            menu
                #if os(iOS)
                .toolbar(.hidden, for: .navigationBar)
                #endif
                .navigationDestination(for: Step.self) { step in
                    switch step {
                    case .todo(let withReminder):
                        NewTodoForm(text: "", withReminder: withReminder) { text, due, reminder in
                            makeTodo(text, due: due, reminder: reminder)
                        }
                    case .project:
                        NewProjectForm { project in
                            dismiss()
                            if appModel.tab == .jot { appModel.tab = .home }
                            Sounds.play(.create)
                            appModel.open(project)
                        }
                    }
                }
        }
        // The menu exactly; a form, the whole height, for its keyboard and pickers.
        .presentationDetents(path.isEmpty ? [.height(menuHeight)] : [.large])
        // No close button: the system's grabber on top, and a swipe down puts it away.
        .presentationDragIndicator(.visible)
        .jfFeedback(.jfSelect, trigger: chosen)
        .sheet(isPresented: $showsImport, onDismiss: { dismiss() }) { ImportPagesSheet() }
    }

    // MARK: - Menu

    private var menu: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Where the system's bar puts a title, without the bar.
                Text("Create")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.top, Theme.Space.xl)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(Group.allCases.enumerated()), id: \.offset) { groupIndex, group in
                    Text(group.title)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .padding(.horizontal, Theme.Space.m)
                        .padding(.top, groupIndex == 0 ? Theme.Space.m : Theme.Space.l)
                        .padding(.bottom, Theme.Space.xs)
                        .accessibilityAddTraits(.isHeader)
                        .jfArrival(order(of: group))
                    ForEach(Self.actions.filter { $0.group == group }) { action in
                        row(action)
                            .jfArrival(order(of: action))
                    }
                }
            }
            .padding(.horizontal, Theme.Space.s)
            .padding(.bottom, Theme.Space.s)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { menuHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
    }

    /// Where a heading or a row comes in the menu, for the stagger as the sheet opens.
    private func order(of group: Group) -> Int {
        let before = Group.allCases.prefix { $0 != group }
        return before.count + Self.actions.filter { before.contains($0.group) }.count
    }

    private func order(of action: Action) -> Int {
        guard let index = Self.actions.firstIndex(where: { $0.id == action.id }) else { return 0 }
        return Group.allCases.firstIndex(of: action.group).map { $0 + 1 + index } ?? index
    }

    private func row(_ action: Action) -> some View {
        Button {
            chosen = action.id
            run(action)
        } label: {
            HStack(spacing: Theme.Space.m) {
                CreateSymbol(name: action.symbol, delay: Double(order(of: action)) * Theme.Motion.stagger)
                VStack(alignment: .leading, spacing: 1) {
                    Text(action.title)
                        .font(.jfBody)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Text(action.detail)
                        .font(.footnote)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Space.m)
            .frame(minHeight: 54)
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(CreateRowStyle())
        .accessibilityHint(Text(action.detail))
    }

    // MARK: - Actions

    private func run(_ action: Action) {
        switch action.id {
        case "page":
            dismiss()
            // A page doesn't open over the assistant's chat: it goes to Home.
            if appModel.tab == .jot { appModel.tab = .home }
            appModel.newPageRequest += 1
        case "list", "drawing", "table", "sheet": start(action.id)
        case "project": withAnimation(Theme.Motion.standard) { path.append(.project) }
        case "todo": withAnimation(Theme.Motion.standard) { path.append(.todo(withReminder: false)) }
        case "reminder": withAnimation(Theme.Motion.standard) { path.append(.todo(withReminder: true)) }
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
        case "sheet":
            page = repository.createPage(icon: Glyph.spreadsheet.rawValue)
            repository.insertSheet(in: page, after: nil, sheetName: String(localized: "Sheet 1"))
        default:
            page = repository.createDatabase(parent: nil, names: .localized)
        }
        try? modelContext.save()
        dismiss()
        if appModel.tab == .jot { appModel.tab = .home }
        Sounds.play(.create)
        appModel.open(page)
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
        appModel.tab = .calendar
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

/// A row's outline symbol, which draws itself as the sheet opens, a beat after the one above.
private struct CreateSymbol: View {
    let name: String
    let delay: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHidden = true

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 20, weight: .regular))
            .foregroundStyle(Theme.ink)
            .symbolEffect(.drawOn, isActive: isHidden && !reduceMotion)
            .frame(width: 28, height: 28)
            .accessibilityHidden(true)
            .task {
                try? await Task.sleep(for: .seconds(0.12 + delay))
                withAnimation { isHidden = false }
            }
    }
}

/// A row that, held, sits in a soft well and gives a little, like a system menu.
private struct CreateRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.well)
                    .opacity(configuration.isPressed ? 1 : 0)
            }
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.08) : Theme.Motion.quick, value: configuration.isPressed)
    }
}

/// The words of a to-do, its day, and for a reminder the time it rings. Native controls.
private struct NewTodoForm: View {
    @State var text: String
    let withReminder: Bool
    let onCreate: (String, Date?, Date?) -> Void

    @State private var hasDay = true
    @State private var day: Date
    @State private var hasReminder = false
    @State private var time: Date
    @FocusState private var isFocused: Bool

    init(text: String, withReminder: Bool, onCreate: @escaping (String, Date?, Date?) -> Void) {
        _text = State(initialValue: text)
        self.withReminder = withReminder
        self.onCreate = onCreate
        _hasReminder = State(initialValue: withReminder)
        let ring = Self.firstRing()
        _day = State(initialValue: ring)
        _time = State(initialValue: ring)
    }

    /// When a new reminder rings unless changed: the person's usual time (Settings) today if
    /// it's still ahead, else the next whole hour, and late at night the usual time tomorrow.
    @MainActor
    private static func firstRing(now: Date = .now, calendar: Calendar = .current) -> Date {
        let usual = AccountPreferences.current.reminderTime
        let today = usual.date(on: .today())
        if today > now { return today }
        if let next = calendar.nextDate(after: now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime),
           calendar.component(.hour, from: next) < 23, calendar.isDate(next, inSameDayAs: now) {
            return next
        }
        return calendar.date(byAdding: .day, value: 1, to: today) ?? today
    }

    private var canCreate: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        Form {
            Section {
                TextField("What do you need to do?", text: $text, axis: .vertical)
                    .font(.jfBody)
                    .focused($isFocused)
                    .submitLabel(.done)
                    // A to-do is one line: Return makes it.
                    .onChange(of: text) {
                        guard text.contains("\n") else { return }
                        text = text.replacingOccurrences(of: "\n", with: "")
                        if canCreate { create() }
                    }
            }
            .listRowBackground(Theme.paper)
            Section {
                Toggle("Date", isOn: $hasDay.animation(Theme.Motion.standard))
                if hasDay {
                    DatePicker("Day", selection: $day, displayedComponents: .date)
                        .transition(.opacity)
                }
                Toggle("Reminder", isOn: $hasReminder.animation(Theme.Motion.standard))
                if hasReminder {
                    DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                        .transition(.opacity)
                }
            }
            .listRowBackground(Theme.paper)
            .tint(Theme.accent)
        }
        .jfGroupedBackground()
        .navigationTitle(withReminder ? Text("New Reminder") : Text("New To-do"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(role: .confirm, action: create)
                    .disabled(!canCreate)
            }
        }
        .onAppear { isFocused = true }
    }

    private func create() {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // A reminder needs its day: today unless one was picked.
        onCreate(words, hasDay || hasReminder ? day : nil, hasReminder ? time : nil)
    }
}
