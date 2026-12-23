import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// A database's form: its description, one question per property it asks, and Send. Every
/// answer adds a row; the person who sent it sees a short thank-you and can send another.
struct DatabaseFormView: View {
    let database: Database
    let view: ViewDefinition
    var onOpen: (Page) -> Void = { _ in }

    @Environment(\.modelContext) private var modelContext
    @State private var title = ""
    @State private var values: [UUID: CellValue] = [:]
    /// What was typed in number questions, kept as typed while it isn't a number yet.
    @State private var numbers: [UUID: String] = [:]
    @State private var missing: Set<UUID> = []
    @State private var sent: Page?

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        let config = view.settings
        let questions = repository.formQuestions(of: view, in: database)
        let required = Set(config.formRequired ?? [])
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            if let sent {
                confirmation(sent)
            } else {
                if let note = config.formDescription, !note.isEmpty {
                    Text(note)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                question(
                    DatabaseField.title,
                    name: config.formTitleQuestion.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Name"),
                    isRequired: required.contains(DatabaseField.title)
                ) {
                    field(text: $title, prompt: "")
                }
                ForEach(questions) { property in
                    if property.type == .checkbox {
                        checkbox(property, isRequired: required.contains(property.uuid))
                    } else {
                        question(property.uuid, name: property.name, isRequired: required.contains(property.uuid)) {
                            control(for: property)
                        }
                    }
                }
                Button(action: send) {
                    Text("Send")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.accent)
                .controlSize(.large)
                .foregroundStyle(Theme.onAccent)
                .padding(.top, Theme.Space.xs)
                .jfFeedback(.warning, trigger: missing) { _, now in !now.isEmpty }
                if !missing.isEmpty {
                    Text("Answer the questions marked to send it.")
                        .font(.jfLabel)
                        .foregroundStyle(Theme.overdue)
                }
            }
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: 560, alignment: .leading)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card))
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Theme.Motion.quick, value: sent == nil)
        .animation(Theme.Motion.quick, value: missing)
    }

    // MARK: Questions

    private func question<Content: View>(_ id: UUID, name: String, isRequired: Bool, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            label(name, isRequired: isRequired, isMissing: missing.contains(id))
            content()
        }
    }

    private func label(_ name: String, isRequired: Bool, isMissing: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
            Text(verbatim: name)
                .font(.jfBody.weight(.semibold))
                .foregroundStyle(Theme.ink)
            if isRequired {
                Text(verbatim: "*")
                    .font(.jfBody.weight(.semibold))
                    .foregroundStyle(isMissing ? Theme.overdue : Theme.graphite)
                    .accessibilityLabel(Text("Required"))
            }
        }
    }

    @ViewBuilder
    private func control(for property: PropertyDefinition) -> some View {
        let id = property.uuid
        switch property.type {
        case .number:
            let typed = numbers[id] ?? ""
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                field(text: Binding(get: { typed }, set: { text in
                    numbers[id] = text
                    set(id, DatabaseForm.number(text).map { CellValue(number: $0) })
                }), prompt: "0", kind: .number)
                if !typed.isEmpty, DatabaseForm.number(typed) == nil {
                    Text("Write a number.")
                        .font(.jfLabel)
                        .foregroundStyle(Theme.overdue)
                }
            }
        case .url:
            field(text: Binding(
                get: { values[id]?.url ?? "" },
                set: { set(id, $0.isEmpty ? nil : CellValue(url: $0)) }
            ), prompt: "https://", kind: .link)
        case .date:
            dateControl(id)
        case .select, .status, .multiSelect:
            choices(property)
        default:
            field(text: Binding(
                get: { values[id]?.text ?? "" },
                set: { set(id, $0.isEmpty ? nil : CellValue(text: $0)) }
            ), prompt: "")
        }
    }

    private enum FieldKind { case text, number, link }

    private func field(text: Binding<String>, prompt: String, kind: FieldKind = .text) -> some View {
        TextField(text: text, prompt: Text(verbatim: prompt), axis: kind == .text ? .vertical : .horizontal) {
            EmptyView()
        }
        .lineLimit(kind == .text ? 1...6 : 1...1)
        .textFieldStyle(.plain)
        .font(.jfBody)
        #if os(iOS)
        .keyboardType(kind == .number ? .decimalPad : kind == .link ? .URL : .default)
        .textInputAutocapitalization(kind == .link ? .never : .sentences)
        #endif
        .autocorrectionDisabled(kind == .link)
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, Theme.Space.s + 2)
        .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.control))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.control)
                .strokeBorder(Theme.line)
        }
    }

    @ViewBuilder
    private func dateControl(_ id: UUID) -> some View {
        if let date = values[id]?.date {
            HStack(spacing: Theme.Space.s) {
                DatePicker("", selection: Binding(get: { date }, set: { set(id, CellValue(date: $0)) }), displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .tint(Theme.accent)
                Button { set(id, nil) } label: {
                    GlyphIcon(.close, size: Theme.Icon.s)
                        .foregroundStyle(Theme.graphite)
                        .frame(width: 28, height: 28)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text("Clear Date"))
            }
        } else {
            Button {
                set(id, CellValue(date: Calendar.current.startOfDay(for: .now)))
            } label: {
                Label("Pick a Date", glyph: .calendar)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.ink2)
                    .padding(.horizontal, Theme.Space.m)
                    .padding(.vertical, Theme.Space.s)
                    .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.control))
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.Radius.control)
                            .strokeBorder(Theme.line)
                    }
            }
            .buttonStyle(.pressable)
        }
    }

    /// The options as chips to tap: one for a select or status, any for a multi-select.
    private func choices(_ property: PropertyDefinition) -> some View {
        let id = property.uuid
        let chosen = Set(values[id]?.optionIDs ?? [])
        let isMulti = property.type == .multiSelect
        return FlowLayout(spacing: Theme.Space.s) {
            ForEach(property.settings.options) { option in
                let isOn = chosen.contains(option.id)
                Button {
                    var next = chosen
                    if isOn {
                        next.remove(option.id)
                    } else {
                        if !isMulti { next = [] }
                        next.insert(option.id)
                    }
                    // Keep the database's order, not the order of taps.
                    let ordered = property.settings.options.map(\.id).filter(next.contains)
                    set(id, ordered.isEmpty ? nil : CellValue(optionIDs: ordered))
                } label: {
                    HStack(spacing: Theme.Space.xs) {
                        if isOn {
                            GlyphIcon(.check, size: Theme.Icon.xs)
                        }
                        Text(option.name)
                            .lineLimit(1)
                    }
                    .font(.jfSecondary.weight(isOn ? .semibold : .regular))
                    .foregroundStyle(isOn ? option.color.text : Theme.ink2)
                    .padding(.horizontal, Theme.Space.m)
                    .padding(.vertical, Theme.Space.s)
                    .background(isOn ? option.color.fill : Theme.card, in: .capsule)
                    .overlay {
                        Capsule().strokeBorder(isOn ? Color.clear : Theme.line)
                    }
                    .contentShape(.capsule)
                }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private func checkbox(_ property: PropertyDefinition, isRequired: Bool) -> some View {
        let id = property.uuid
        let isOn = values[id]?.bool ?? false
        return Button {
            set(id, isOn ? nil : CellValue(bool: true))
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Checkbox(isChecked: isOn)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                label(property.name, isRequired: isRequired, isMissing: missing.contains(id))
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: Sending

    private func set(_ id: UUID, _ value: CellValue?) {
        values[id] = value
        missing.remove(id)
    }

    private func send() {
        let config = view.settings
        var types: [UUID: PropertyType] = [:]
        for property in database.orderedProperties { types[property.uuid] = property.type }
        let left = DatabaseForm.missing(required: config.formRequired ?? [], title: title, values: values, types: types)
        guard left.isEmpty else {
            missing = Set(left)
            return
        }
        let row = withAnimation(Theme.Motion.quick) {
            repository.submitForm(view, to: database, title: title, values: values)
        }
        Sounds.play(.create)
        sent = row
        title = ""
        values = [:]
        numbers = [:]
        missing = []
    }

    private func confirmation(_ row: Page) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            GlyphIcon(.check, size: Theme.Icon.l)
                .foregroundStyle(Theme.accent)
            Text("Sent")
                .font(.jfHeading3)
                .foregroundStyle(Theme.ink)
            Text("Your answer was added to \(database.hostPage?.displayTitle ?? String(localized: "the database")).")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
            HStack(spacing: Theme.Space.l) {
                Button("Send Another") {
                    withAnimation(Theme.Motion.quick) { sent = nil }
                }
                Button("Open Answer") { onOpen(row) }
            }
            .font(.jfSecondary.weight(.medium))
            .buttonStyle(.borderless)
            .tint(Theme.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The form's public link in its settings: anyone with it can answer, without an account.
struct FormLinkSection: View {
    let view: ViewDefinition
    @Environment(\.openURL) private var openURL
    @State private var isWorking = false
    @State private var failure: String?
    @State private var copied = false

    private var store: FormLinkStore? { AccountSpaces.shared.current?.sync.forms }
    private var link: URL? { store?.link(of: view.uuid) }

    var body: some View {
        Section {
            if !CloudAccount.shared.isSignedIn {
                Text("Sign in to share forms with a link.")
                    .foregroundStyle(Theme.graphite)
            } else {
                Toggle(isOn: Binding(get: { link != nil }, set: { on in Task { await set(on) } })) {
                    Label("Public Link", glyph: .globe)
                }
                .tint(Theme.accent)
                .disabled(isWorking)
                if let link {
                    Text(link.absoluteString)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .textSelection(.enabled)
                        .lineLimit(2)
                    Button {
                        Clipboard.copy(link.absoluteString)
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.6))
                            copied = false
                        }
                    } label: {
                        Label(copied ? "Copied" : "Copy Link", glyph: copied ? .check : .copy)
                    }
                    ShareLink(item: link) {
                        Label("Send Link", glyph: .upload)
                    }
                    Button { openURL(link) } label: {
                        Label("Open", glyph: .externalLink)
                    }
                }
            }
        } header: {
            Text("Share")
        } footer: {
            if let failure {
                Text(failure).foregroundStyle(Theme.overdue)
            } else if link != nil {
                Text("Anyone with the link can answer, without an account. Answers arrive as rows the next time the app opens.")
            } else {
                Text("Anyone with the link could answer, without an account. They see the questions, never the rows.")
            }
        }
        .task { await store?.refresh(force: true) }
    }

    private func set(_ on: Bool) async {
        guard let store, !isWorking else { return }
        isWorking = true
        failure = nil
        defer { isWorking = false }
        do {
            if on {
                try await store.open(view)
            } else {
                try await store.close(view.uuid)
            }
        } catch {
            failure = SharingClient.message(error)
        }
    }
}
