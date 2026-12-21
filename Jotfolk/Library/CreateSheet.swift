import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The form of something that needs a few words before it's made: a to-do, a reminder or a code
/// project. + (`CreateMenu`) and Calendar open it. No close button: the system's grabber sits on
/// top, and a swipe down closes it.
struct CreateSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    enum Step: Hashable, Identifiable {
        case todo(withReminder: Bool)
        case project

        var id: Self { self }
    }

    let step: Step

    var body: some View {
        NavigationStack {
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
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var tools: AssistantTools {
        AssistantTools(repository: PageRepository(context: modelContext), edits: EditSession())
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
