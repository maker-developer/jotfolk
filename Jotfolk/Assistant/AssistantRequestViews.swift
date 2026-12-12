import SwiftUI
import JotfolkCore
import JotfolkDesign

// MARK: - Where the person types

/// What Jot waits on, shown right above the field: options to tap, a short form, or a
/// permission to give. The field stays below it, so the person can always write instead.
struct RequestPanel: View {
    let request: AssistantRequest
    let onReply: (AssistantModel.RequestReply) -> Void

    var body: some View {
        Group {
            switch request {
            case .question(let question):
                switch question.style {
                case .choice: ChoicePanel(question: question, onReply: onReply)
                case .form: FormPanel(question: question, onReply: onReply)
                }
            case .permission(let permission):
                PermissionPanel(permission: permission, onReply: onReply)
            }
        }
        .padding(Theme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
    }
}

/// A few options as capsules. One tap answers; with several allowed, they are picked first and
/// sent together.
private struct ChoicePanel: View {
    let question: AssistantQuestion
    let onReply: (AssistantModel.RequestReply) -> Void
    @State private var picked: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            FlowLayout(spacing: Theme.Space.s) {
                ForEach(question.options, id: \.self) { option in
                    OptionCapsule(title: option, isOn: picked.contains(option)) {
                        if question.allowsMultiple {
                            if let index = picked.firstIndex(of: option) { picked.remove(at: index) } else { picked.append(option) }
                        } else {
                            onReply(.answer(.selected([option])))
                        }
                    }
                }
            }
            HStack {
                SkipButton { onReply(.answer(.dismissed)) }
                Spacer()
                if question.allowsMultiple {
                    Button {
                        // In the order they are offered, not the order they were tapped.
                        onReply(.answer(.selected(question.options.filter(picked.contains))))
                    } label: {
                        Text(question.submitLabel.isEmpty ? String(localized: "Send") : question.submitLabel)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(picked.isEmpty)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: picked)
    }
}

/// A short form: each field with its label, then Send. Long forms scroll inside the panel.
private struct FormPanel: View {
    let question: AssistantQuestion
    let onReply: (AssistantModel.RequestReply) -> Void
    @State private var values: [String: String] = [:]
    @State private var problems: Set<String> = []
    @State private var contentHeight: CGFloat = 0
    private static let maxHeight: CGFloat = 300

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    ForEach(question.fields) { field in
                        FieldRow(field: field, value: binding(for: field), hasProblem: problems.contains(field.id))
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .frame(height: min(max(contentHeight, 1), Self.maxHeight))
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)

            HStack {
                SkipButton { onReply(.answer(.dismissed)) }
                Spacer()
                Button {
                    let found = question.problems(in: values)
                    if found.isEmpty {
                        onReply(.answer(.values(values)))
                    } else {
                        withAnimation(.smooth(duration: 0.2)) { problems = Set(found.map(\.id)) }
                    }
                } label: {
                    Text(question.submitLabel.isEmpty ? String(localized: "Send") : question.submitLabel)
                }
                .buttonStyle(.glassProminent)
            }
        }
        .onAppear { values = question.initialValues }
        .sensoryFeedback(.error, trigger: problems) { _, new in !new.isEmpty }
    }

    private func binding(for field: AssistantQuestion.Field) -> Binding<String> {
        Binding {
            values[field.id] ?? ""
        } set: { value in
            values[field.id] = value
            problems.remove(field.id)
        }
    }
}

private struct FieldRow: View {
    let field: AssistantQuestion.Field
    @Binding var value: String
    var hasProblem = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            HStack(spacing: Theme.Space.xs) {
                Text(field.label)
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                if hasProblem {
                    Text(value.isEmpty ? LocalizedStringKey("Needed") : LocalizedStringKey("Check this"))
                        .font(.jfLabel)
                        .foregroundStyle(Theme.accent)
                        .transition(.opacity)
                }
            }
            control
        }
    }

    @ViewBuilder
    private var control: some View {
        switch field.kind {
        case .text:
            textField(lines: 1...1)
        case .longText:
            textField(lines: 2...4)
        case .number:
            textField(lines: 1...1)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
        case .date:
            if let day = DueDay(string: value) {
                HStack {
                    DatePicker(
                        "",
                        selection: Binding { day.date() } set: { value = DueDay($0).string },
                        displayedComponents: .date
                    )
                    .labelsHidden()
                    Spacer()
                    if !field.isRequired { RemoveButton { value = "" } }
                }
            } else {
                AddValueButton(title: "Choose a Date") { value = DueDay.today().string }
            }
        case .time:
            if let time = ReminderTime(string: value) {
                HStack {
                    DatePicker(
                        "",
                        selection: Binding { time.date(on: .today()) } set: { value = ReminderTime($0).string },
                        displayedComponents: .hourAndMinute
                    )
                    .labelsHidden()
                    Spacer()
                    if !field.isRequired { RemoveButton { value = "" } }
                }
            } else {
                AddValueButton(title: "Choose a Time") { value = ReminderTime.morning.string }
            }
        case .choice:
            FlowLayout(spacing: Theme.Space.s) {
                ForEach(field.options, id: \.self) { option in
                    OptionCapsule(title: option, isOn: value == option, isSmall: true) {
                        value = value == option ? "" : option
                    }
                }
            }
        }
    }

    private func textField(lines: ClosedRange<Int>) -> some View {
        TextField(field.placeholder, text: $value, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.jfBody)
            .lineLimit(lines)
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.s)
            .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.control))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.control)
                    .strokeBorder(hasProblem ? Theme.accent : Theme.line)
            }
    }
}

/// What Jot wants to do, with Allow and Don't Allow. Nothing changes until the person says yes.
private struct PermissionPanel: View {
    let permission: AssistantPermissionRequest
    let onReply: (AssistantModel.RequestReply) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            PermissionSummary(permission: permission)
            HStack(spacing: Theme.Space.s) {
                if permission.canAlwaysAllow {
                    Button("Always Allow") { onReply(.allow(always: true)) }
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                        .buttonStyle(.plain)
                        .accessibilityHint(Text("Jot won't ask again for this kind of change in this conversation."))
                }
                Spacer()
                Button("Don't Allow") { onReply(.decline) }
                    .buttonStyle(.glass)
                Button("Allow") { onReply(.allow(always: false)) }
                    .buttonStyle(.glassProminent)
            }
        }
    }
}

/// The permission in words: what, on what, and where. Shared by the panel and the record in
/// the conversation.
struct PermissionSummary: View {
    let permission: AssistantPermissionRequest
    var isCompact = false

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            GlyphIcon(permission.glyph, size: 18)
                .foregroundStyle(Theme.graphite)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(permission.title)
                    .font(.jfSecondary.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                if !isCompact {
                    ForEach(permission.details, id: \.self) { line in
                        Text(line)
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct OptionCapsule: View {
    let title: String
    var isOn = false
    var isSmall = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(isSmall ? .jfSecondary : .jfSecondary.weight(.medium))
                .foregroundStyle(isOn ? Theme.onAccent : Theme.ink)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, Theme.Space.m)
                .padding(.vertical, isSmall ? Theme.Space.xs + 2 : Theme.Space.s)
                .background(isOn ? Theme.accent : Theme.card, in: .capsule)
                .overlay(Capsule().strokeBorder(isOn ? Color.clear : Theme.line))
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .animation(.smooth(duration: 0.15), value: isOn)
    }
}

private struct SkipButton: View {
    let action: () -> Void

    var body: some View {
        Button("Skip", action: action)
            .font(.jfLabel)
            .foregroundStyle(Theme.graphite)
            .buttonStyle(.plain)
    }
}

private struct AddValueButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.xs) {
                GlyphIcon(.plus, size: 13, weight: 2)
                Text(title)
            }
            .font(.jfSecondary)
            .foregroundStyle(Theme.ink2)
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.s)
            .background(Theme.card, in: .capsule)
            .overlay(Capsule().strokeBorder(Theme.line))
        }
        .buttonStyle(.plain)
    }
}

private struct RemoveButton: View {
    let action: () -> Void

    var body: some View {
        Button("Remove", action: action)
            .font(.jfLabel)
            .foregroundStyle(Theme.graphite)
            .buttonStyle(.plain)
    }
}

// MARK: - In the conversation

/// What Jot asked, as it stays in the conversation: the question's words, or the permission
/// with how it went.
struct RequestRecord: View {
    let request: AssistantRequest
    let outcome: AssistantModel.RequestOutcome?

    var body: some View {
        switch request {
        case .question(let question):
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(JotTextInline.parse(question.prompt))
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let status = questionStatus {
                    Text(status)
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                }
            }
        case .permission(let permission):
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                PermissionSummary(permission: permission, isCompact: outcome != .waiting)
                Text(permissionStatus)
                    .font(.jfLabel)
                    .foregroundStyle(outcome == .allowed ? Theme.ink2 : Theme.graphite)
                    .padding(.leading, 18 + Theme.Space.m)
            }
            .padding(Theme.Space.m)
            .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.control))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.line))
        }
    }

    private var questionStatus: LocalizedStringKey? {
        switch outcome {
        case .waiting: "Answer below, or write your own."
        case .skipped: "Skipped"
        default: nil
        }
    }

    private var permissionStatus: LocalizedStringKey {
        switch outcome {
        case .allowed: "Allowed"
        case .declined: "Not allowed"
        default: "Waiting for your OK"
        }
    }
}

/// Inline Markdown (bold, italics) for one line Jot wrote.
enum JotTextInline {
    static func parse(_ line: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: line, options: options)) ?? AttributedString(line)
    }
}

// MARK: - Words

extension AssistantQuestion {
    /// The person's answer as it shows in their bubble: the options picked, or the form's
    /// values joined with a middle dot, dates and times in their own format.
    func summary(of answer: AssistantAnswer) -> String {
        switch answer {
        case .selected(let picked):
            return picked.joined(separator: ", ")
        case .values(let values):
            let parts = fields.compactMap { field -> String? in
                let value = (values[field.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty else { return nil }
                switch field.kind {
                case .date:
                    return DueDay(string: value)?.date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) ?? value
                case .time:
                    return ReminderTime(string: value)?.date(on: .today()).formatted(date: .omitted, time: .shortened) ?? value
                default:
                    return value
                }
            }
            return parts.isEmpty ? String(localized: "Sent") : parts.joined(separator: " · ")
        case .typed(let text):
            return text
        case .dismissed:
            return String(localized: "Skipped")
        }
    }
}

extension AssistantPermissionRequest {
    var glyph: Glyph {
        switch action {
        case .addToPage: .plus
        case .updateTask: .checkSquare
        case .trashPage: .trash
        }
    }

    /// What Jot wants to do, in one line.
    var title: String {
        let target = target.isEmpty ? String(localized: "Untitled") : target
        switch action {
        case .addToPage:
            return count == 1
                ? String(localized: "Add 1 block to “\(target)”")
                : String(localized: "Add \(count) blocks to “\(target)”")
        case .updateTask:
            if changes.count == 1, let done = changes["done"] {
                return done == "true" ? String(localized: "Check off “\(target)”") : String(localized: "Reopen “\(target)”")
            }
            return String(localized: "Change the to-do “\(target)”")
        case .trashPage:
            return String(localized: "Move “\(target)” to the Trash")
        }
    }

    /// The details under the title: each change, and where it happens.
    var details: [String] {
        switch action {
        case .addToPage:
            return [String(localized: "It's not the page you have open.")]
        case .updateTask:
            var lines: [String] = []
            if changes.count > 1, let done = changes["done"] {
                lines.append(done == "true" ? String(localized: "Mark as done") : String(localized: "Mark as not done"))
            }
            if let text = changes["text"] { lines.append(String(localized: "Rename to “\(text)”")) }
            if let due = changes["due"] {
                if let day = DueDay(string: due) {
                    let date = day.date().formatted(.dateTime.weekday(.wide).day().month(.wide))
                    lines.append(String(localized: "Due \(date)"))
                } else {
                    lines.append(String(localized: "Remove the due date"))
                }
            }
            if let reminder = changes["reminder"] {
                if let time = ReminderTime(string: reminder) {
                    let clock = time.date(on: .today()).formatted(date: .omitted, time: .shortened)
                    lines.append(String(localized: "Remind at \(clock)"))
                } else {
                    lines.append(String(localized: "Remove the reminder"))
                }
            }
            if !place.isEmpty { lines.append(String(localized: "In “\(place)”")) }
            return lines
        case .trashPage:
            var lines: [String] = []
            if count == 1 {
                lines.append(String(localized: "With its subpage."))
            } else if count > 1 {
                lines.append(String(localized: "With its \(count) subpages."))
            }
            lines.append(String(localized: "You can restore it from the Trash for 30 days."))
            return lines
        }
    }
}

extension TokenUsage {
    /// "1.2K tokens".
    var shortDescription: String {
        let number = total.formatted(.number.notation(.compactName))
        return String(localized: "\(number) tokens")
    }
}

// MARK: - Layout

/// Lays its views out in rows, wrapping to the next row when one is full, like words.
/// Nonisolated, since layout isn't tied to the main actor.
nonisolated struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
                x += min(size.width, bounds.width) + spacing
            }
            y += row.height + spacing
        }
    }

    nonisolated private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil))
            let itemWidth = min(size.width, width)
            if !row.indices.isEmpty, row.width + spacing + itemWidth > width {
                rows.append(row)
                row = Row()
            }
            row.width += (row.indices.isEmpty ? 0 : spacing) + itemWidth
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}
