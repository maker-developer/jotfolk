import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// MARK: - Where the person types

/// What the assistant waits on: options to pick, a short form, a permission to give, a quiz or
/// suggestions to keep. Each is one calm card just above the field (`RequestCard`); the field
/// stays below it, so the person can always write instead.
struct RequestPanel: View {
    let request: AssistantRequest
    /// While a quiz runs: its answers so far, and where each new one goes.
    var quizAnswers: [StudyAnswer] = []
    var onQuizAnswer: (StudyAnswer) -> Void = { _ in }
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
                switch permission.action {
                #if os(iOS)
                case .webLogin where !JotBrowser.shared.signsOnPage: WebLoginPanel(permission: permission, onReply: onReply)
                case .webCode where !JotBrowser.shared.signsOnPage: WebCodePanel(permission: permission, onReply: onReply)
                #endif
                default: PermissionPanel(permission: permission, onReply: onReply)
                }
            case .quiz(let quiz):
                QuizPanel(quiz: quiz, answers: quizAnswers, onAnswer: onQuizAnswer, onReply: onReply)
            case .review(let review):
                ReviewPanel(review: review, onReply: onReply)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - The card

/// What the assistant waits on, as one card above the field: a title, a gray line under it, a
/// hairline, then what to pick or fill in, and at the bottom two equal capsules, the quiet way
/// out in gray and the answer in the accent. White, with a fine edge and a soft shadow, so it
/// reads as a thing to answer, apart from the conversation.
struct RequestCard<Content: View, Actions: View>: View {
    let title: Text
    var subtitle: Text?
    /// False when there is nothing between the title and the buttons.
    var hasContent = true
    /// Shows ✕ beside the title: the quiet way out, instead of a Skip button.
    var onClose: (() -> Void)?
    @ViewBuilder var content: Content
    @ViewBuilder var actions: Actions

    static var inset: CGFloat { 24 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                title
                    .font(.system(size: Theme.Size.title, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    subtitle
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .padding(.trailing, onClose == nil ? 0 : 40)
            .overlay(alignment: .topTrailing) {
                if let onClose { CardCloseButton(action: onClose).offset(x: 6, y: -4) }
            }
            .padding(.horizontal, Self.inset)
            .padding(.top, Self.inset + 2)
            .padding(.bottom, hasContent ? Theme.Space.l : 0)
            if hasContent {
                content
                    .padding(.horizontal, Self.inset)
            }
            HStack(spacing: Theme.Space.m) { actions }
                .padding(.horizontal, Self.inset)
                .padding(.top, Theme.Space.l)
                .padding(.bottom, Self.inset)
        }
        .requestSurface()
    }
}

/// One of the card's two capsules: the quiet way out in gray, or the answer in the accent.
/// Equal widths, so the pair sits square under the card.
struct RequestButton: View {
    enum Kind { case quiet, primary, destructive }

    let label: Text
    var kind: Kind = .primary
    var isEnabled = true
    let action: () -> Void

    init(_ key: LocalizedStringKey, kind: Kind = .primary, isEnabled: Bool = true, action: @escaping () -> Void) {
        self.label = Text(key)
        self.kind = kind
        self.isEnabled = isEnabled
        self.action = action
    }

    init(verbatim: String, kind: Kind = .primary, isEnabled: Bool = true, action: @escaping () -> Void) {
        self.label = Text(verbatim: verbatim)
        self.kind = kind
        self.isEnabled = isEnabled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            label
                .font(.jfBody.weight(.semibold))
                .foregroundStyle(kind == .quiet ? Theme.ink : Theme.onAccent)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, Theme.Space.m)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(fill, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.pressable)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .animation(Theme.Motion.quick, value: isEnabled)
    }

    private var fill: Color {
        switch kind {
        case .quiet: Theme.well
        case .primary: Theme.accent
        case .destructive: Theme.overdue
        }
    }
}

extension View {
    /// The cards where the assistant waits on the person: Liquid Glass, lightly papered so the
    /// words read over anything, with a soft shadow.
    func requestSurface() -> some View {
        self
            .glassEffect(.regular.tint(Theme.card.opacity(0.55)), in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
            .jfShadow(.resting)
    }
}

/// A quiet word button at a card's bottom right, like Skip.
struct CardTextButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: Theme.Size.title))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 12)
                .frame(height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
    }
}

/// ✕ at a card's top right: leaves the question without answering.
struct CardCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ChatSymbol("xmark", size: 19, weight: .regular)
                .foregroundStyle(Theme.ink)
                .frame(width: 32, height: 32)
                .contentShape(.circle)
        }
        .buttonStyle(.pressable)
        .keyboardShortcut(.escape, modifiers: [])
        .accessibilityLabel(Text("Skip"))
    }
}

/// Send, as a soft gray capsule at the card's bottom right.
struct CardSendButton: View {
    var title: String = String(localized: "Send")
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: Theme.Size.title, weight: .medium))
                .foregroundStyle(isEnabled ? Theme.ink : Theme.graphite)
                .padding(.horizontal, 18)
                .frame(height: 44)
                .background(Theme.well, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.pressable)
        .disabled(!isEnabled)
        .keyboardShortcut(.return, modifiers: .command)
        .animation(Theme.Motion.quick, value: isEnabled)
    }
}

/// A list that grows with what it holds, and scrolls inside the card past a height.
private struct CappedScroll<Content: View>: View {
    var maxHeight: CGFloat = 300
    @ViewBuilder var content: Content
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView {
            content
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .frame(height: min(max(height, 1), maxHeight))
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
    }
}

// MARK: - Options

/// A few options, the way a good assistant asks: the question with ✕ beside it, each option on
/// its own line after its number in a soft gray circle, and at the bottom a line to write
/// something else, with Send. One choice answers at a tap; with several allowed, each tap marks
/// its number and Send answers. ⌘1 to ⌘9 pick from the keyboard.
private struct ChoicePanel: View {
    let question: AssistantQuestion
    let onReply: (AssistantModel.RequestReply) -> Void
    @State private var picked: [String] = []
    @State private var other = ""
    @State private var sent: String?
    @FocusState private var isWriting: Bool

    private var hasOther: Bool { !other.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                Text(JotTextInline.parse(question.prompt))
                    .font(.system(size: Theme.Size.title, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
CardCloseButton { onReply(.answer(.dismissed)) }
                    .padding(.top, -4)
                    .padding(.trailing, -6)
            }
            .padding(.horizontal, Self.inset)
            .padding(.top, Self.inset + 2)
            .padding(.bottom, Theme.Space.m)

            CappedScroll(maxHeight: 340) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(question.options.enumerated()), id: \.element) { index, option in
                        NumberedOption(
                            number: index + 1,
                            title: option,
                            detail: question.detail(of: option),
                            isOn: picked.contains(option) || sent == option,
                            isRecommended: question.recommended == option
                        ) { tap(option) }
                        .modifier(NumberShortcut(index: index))
                    }
                }
                .padding(.horizontal, Self.inset - 8)
            }

            HStack(spacing: Theme.Space.m) {
                GlyphIcon(.pencil, size: 21)
                    .foregroundStyle(Theme.graphite)
                    .frame(width: NumberedOption.circle)
                TextField("Add something else", text: $other, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: Theme.Size.title))
                    .lineLimit(1...4)
                    .focused($isWriting)
                    .submitLabel(.send)
                    .onSubmit(send)
CardSendButton(isEnabled: canSend, action: send)
            }
            .padding(.leading, Self.inset - 8 + Theme.Space.s)
            .padding(.trailing, Theme.Space.m)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.m)
        }
        .requestSurface()
        .jfFeedback(.jfSelect, trigger: picked)
    }

    private static let inset: CGFloat = 24

    private var canSend: Bool { hasOther || (question.allowsMultiple && !picked.isEmpty) }

    private func tap(_ option: String) {
        guard sent == nil else { return }
        if question.allowsMultiple {
            if let index = picked.firstIndex(of: option) { picked.remove(at: index) } else { picked.append(option) }
        } else {
            // One choice: it lights up for a moment, then answers.
            sent = option
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(180))
                onReply(.answer(.selected([option])))
            }
        }
    }

    private func send() {
        let words = other.trimmingCharacters(in: .whitespacesAndNewlines)
        // In the order they are offered, not the order they were tapped.
        let chosen = question.options.filter(picked.contains)
        if words.isEmpty {
            guard !chosen.isEmpty else { return }
            onReply(.answer(.selected(chosen)))
        } else if chosen.isEmpty {
            onReply(.answer(.typed(words)))
        } else {
            onReply(.answer(.typed((chosen + [words]).joined(separator: "; "))))
        }
    }
}

/// One option: its number in a soft gray circle and its words; picked, the circle fills with
/// the accent and the number becomes a check.
private struct NumberedOption: View {
    /// In a quiz, once answered: the right option, the wrong pick, the rest faded.
    enum Status { case open, right, wrong, faded }

    let number: Int
    let title: String
    var detail: String?
    var isOn = false
    var isRecommended = false
    var status: Status = .open
    let action: () -> Void

    static let circle: CGFloat = 42

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: Theme.Space.l) {
                ZStack {
                    Circle().fill(circleFill)
                    if isOn || status == .right {
                        ChatSymbol("checkmark", size: 15, weight: .semibold)
                            .foregroundStyle(Theme.onAccent)
                            .transition(.symbolEffect(.drawOn))
                    } else if status == .wrong {
                        ChatSymbol("xmark", size: 14, weight: .semibold)
                            .foregroundStyle(Theme.onAccent)
                            .transition(.symbolEffect(.drawOn))
                    } else {
                        Text(verbatim: "\(number)")
                            .font(.system(size: Theme.Size.title, weight: .regular).monospacedDigit())
                            .foregroundStyle(Theme.ink)
                    }
                }
                .frame(width: Self.circle, height: Self.circle)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: Theme.Size.title))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail {
                        Text(detail)
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                            .multilineTextAlignment(.leading)
                    }
                    if isRecommended {
                        Text("Recommended")
                            .font(.jfLabel)
                            .foregroundStyle(Theme.graphite)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Space.s)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isOn ? Theme.accentWash.opacity(0.6) : .clear, in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
            .contentShape(.rect(cornerRadius: Theme.Radius.panel))
        }
        .buttonStyle(.pressable)
        .opacity(status == .faded ? 0.5 : 1)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityValue(status == .right ? Text("Right answer") : status == .wrong ? Text("Your answer, wrong") : Text(verbatim: ""))
        .animation(Theme.Motion.quick, value: isOn)
        .animation(Theme.Motion.quick, value: status)
    }

    private var circleFill: Color {
        switch status {
        case .right: Theme.accent
        case .wrong: Theme.overdue
        default: isOn ? Theme.accent : Theme.well.opacity(0.85)
        }
    }
}

/// A short form under the question: each field with its label, then Skip and Send. Long forms
/// scroll inside the card.
private struct FormPanel: View {
    let question: AssistantQuestion
    let onReply: (AssistantModel.RequestReply) -> Void
    @State private var values: [String: String] = [:]
    @State private var problems: Set<String> = []

    var body: some View {
        RequestCard(
            title: Text(JotTextInline.parse(question.prompt)),
            onClose: { onReply(.answer(.dismissed)) }
        ) {
            CappedScroll {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    ForEach(question.fields) { field in
                        FieldRow(field: field, value: binding(for: field), hasProblem: problems.contains(field.id))
                    }
                }
                .padding(.bottom, Theme.Space.xxs)
            }
        } actions: {
            Spacer(minLength: 0)
            CardSendButton(title: question.submitLabel.isEmpty ? String(localized: "Send") : question.submitLabel) {
                let found = question.problems(in: values)
                if found.isEmpty {
                    onReply(.answer(.values(values)))
                } else {
                    withAnimation(Theme.Motion.quick) { problems = Set(found.map(\.id)) }
                }
            }
        }
        .onAppear { values = question.initialValues }
        .jfFeedback(.jfError, trigger: problems) { _, new in !new.isEmpty }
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
                    .font(.jfSecondary)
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
            .padding(.vertical, Theme.Space.s + 4)
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(hasProblem ? Theme.overdue : .clear, lineWidth: 1.5)
            }
    }
}

/// What Jot wants to do, with Allow and Don't Allow. Nothing changes until the person says yes.
private struct PermissionPanel: View {
    let permission: AssistantPermissionRequest
    let onReply: (AssistantModel.RequestReply) -> Void

    var body: some View {
        RequestCard(
            title: Text(verbatim: permission.title),
            subtitle: permission.details.isEmpty ? nil : Text(verbatim: permission.details.joined(separator: "\n")),
            hasContent: false
        ) {
            EmptyView()
        } actions: {
            VStack(spacing: Theme.Space.xs) {
                HStack(spacing: Theme.Space.m) {
                    RequestButton(permission.action == .webHandOver ? "Leave It" : "Don't Allow", kind: .quiet) { onReply(.decline) }
                        .keyboardShortcut(.cancelAction)
                    // What takes something away says so in its answer, in the carmine.
                    RequestButton(permission.answer, kind: permission.takesAway ? .destructive : .primary) {
                        onReply(.allow(always: permission.canCoverAll && permission.isWide == true))
                    }
                    .keyboardShortcut(.defaultAction)
                }
                // This kind of change goes through from now on, for the rest of the conversation.
                if permission.canAlwaysAllow || (permission.canCoverAll && permission.list == nil) {
                    // For what's done many times over: all of them with one yes, or only this one.
                    let isAll = permission.canCoverAll && permission.isWide != true
                    Button { onReply(.allow(always: permission.canAlwaysAllow || isAll)) } label: {
                        Text(permission.canAlwaysAllow ? "Always Allow" : isAll ? "Yes to All, This Time" : "Only This One")
                            .font(.jfSecondary.weight(.medium))
                            .foregroundStyle(Theme.graphite)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .padding(.bottom, -Theme.Space.m)
                }
            }
        }
    }
}

/// A small option of a form's choice field.
private struct OptionCapsule: View {
    let title: String
    var isOn = false
    var isSmall = false
    let action: () -> Void

    var body: some View {
        ChoiceOption(title: title, isOn: isOn, isSmall: isSmall, action: action)
    }
}

/// One option Jot offers, in Liquid Glass: a capsule, or a row when it has a line of detail.
/// Picked, it fills with the accent; the one Jot suggests says so.
private struct ChoiceOption: View {
    let title: String
    var detail: String?
    var isOn = false
    var isRecommended = false
    /// With several allowed: a check that fills when picked.
    var showsCheck = false
    var isRow = false
    var isSmall = false
    /// Its place, for ⌘1 to ⌘9.
    var shortcut: Int?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: detail == nil ? .center : .top, spacing: Theme.Space.s) {
                if showsCheck {
                    ZStack {
                        Circle()
                            .strokeBorder(isOn ? Theme.onAccent : Theme.graphite.opacity(0.6), lineWidth: 1.5)
                        if isOn {
                            ChatSymbol("checkmark", size: 10, weight: .semibold)
                                .foregroundStyle(Theme.onAccent)
                                .transition(AnyTransition.scale.combined(with: .opacity).jfMotion())
                        }
                    }
                    .frame(width: 16, height: 16)
                    .padding(.top, detail == nil ? 0 : 2)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(isSmall ? .jfSecondary : .jfSecondary.weight(.medium))
                        .foregroundStyle(isOn ? Theme.onAccent : Theme.ink)
                        .multilineTextAlignment(.leading)
                    if let detail {
                        Text(detail)
                            .font(.jfLabel)
                            .foregroundStyle(isOn ? Theme.onAccent.opacity(0.85) : Theme.graphite)
                            .multilineTextAlignment(.leading)
                    }
                }
                if isRow { Spacer(minLength: 0) }
                if isRecommended {
                    Text("Recommended")
                        .font(.jfLabel)
                        .foregroundStyle(isOn ? Theme.onAccent : Theme.accent)
                        .padding(.top, detail == nil ? 0 : 1)
                }
            }
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, isSmall ? Theme.Space.xs + 2 : (isRow ? Theme.Space.s + 2 : Theme.Space.s))
            .frame(maxWidth: isRow ? .infinity : nil, alignment: .leading)
            .contentShape(shape)
            .background(isOn ? Theme.accent : Theme.paper, in: shape)
        }
        .buttonStyle(.pressable)
        .modifier(NumberShortcut(index: shortcut))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityHint(isRecommended ? Text("Recommended") : Text(verbatim: ""))
        .animation(Theme.Motion.quick, value: isOn)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: isRow ? Theme.Radius.control : 999, style: .continuous)
    }
}

/// ⌘1 to ⌘9 for the first nine options.
private struct NumberShortcut: ViewModifier {
    let index: Int?

    func body(content: Content) -> some View {
        if let index, index < 9 {
            content.keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
        } else {
            content
        }
    }
}

private struct AddValueButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.xs) {
                ChatSymbol("plus", size: Theme.Icon.s, weight: .medium)
                Text(title)
            }
            .font(.jfSecondary)
            .foregroundStyle(Theme.ink2)
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.s)
            .background(Theme.card, in: .capsule)
            .overlay(Capsule().strokeBorder(Theme.line))
        }
        .buttonStyle(.pressable)
    }
}

private struct RemoveButton: View {
    let action: () -> Void

    var body: some View {
        Button("Remove", action: action)
            .font(.jfLabel)
            .foregroundStyle(Theme.graphite)
            .buttonStyle(.pressable)
    }
}

// MARK: - In the conversation

/// What Jot asked, as it stays in the conversation: the question's words, or the permission
/// with how it went.
struct RequestRecord: View {
    let request: AssistantRequest
    let outcome: AssistantModel.RequestOutcome?
    var reviewAccepted: [Int]?
    var studyResult: StudyResult?
    var studySaved = false
    /// A round run again on the device, not one Jot made.
    var isPractice = false
    var canPractice = false
    var onSaveCards: () -> Void = {}
    var onPractice: (_ onlyMissed: Bool) -> Void = { _ in }
    var onOpen: (UUID) -> Void = { _ in }

    var body: some View {
        switch request {
        case .quiz(let quiz):
            if let studyResult {
                StudyResultCard(
                    quiz: quiz,
                    result: studyResult,
                    isPractice: isPractice,
                    isSaved: studySaved,
                    canPractice: canPractice,
                    onSave: onSaveCards,
                    onPractice: onPractice,
                    onOpen: onOpen
                )
            } else if outcome != .waiting {
                QuizHeader(quiz: quiz, isPractice: isPractice, status: nil)
                    .padding(Theme.Space.m)
                    .jfCard(radius: Theme.Radius.control)
            }
        // Asked where it's answered, just below: here it stays once it's part of what was said.
        case .question where outcome == .waiting, .permission where outcome == .waiting, .review where outcome == .waiting: EmptyView()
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
            // Settled, it's one line of what was said.
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                ChatSymbol(outcome == .allowed ? "checkmark" : "xmark", size: 13, weight: .medium)
                (Text(permission.action == .webHandOver && outcome == .allowed ? "Done" : permissionStatus) + Text(verbatim: " · ") + Text(verbatim: permission.title))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.jfSecondary)
            .foregroundStyle(Theme.graphite)
            .accessibilityElement(children: .combine)
        case .review(let review):
            ReviewRecord(review: review, outcome: outcome, accepted: reviewAccepted)
        }
    }

    private var questionStatus: LocalizedStringKey? {
        switch outcome {
        case .skipped: "Skipped"
        default: nil
        }
    }

    private var permissionStatus: LocalizedStringKey {
        switch outcome {
        case .allowed: "Allowed"
        default: "Not allowed"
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

// MARK: - Quiz

/// The quiz, one question at a time where the person types. Multiple choice and true or false
/// are checked at once; short answers show the expected answer and flashcards turn over, and
/// the person says whether they had it. Each answer is kept as it is given, so the quiz picks
/// up where it was if Jot is closed.
private struct QuizPanel: View {
    let quiz: StudyQuiz
    let answers: [StudyAnswer]
    let onAnswer: (StudyAnswer) -> Void
    let onReply: (AssistantModel.RequestReply) -> Void

    /// The question on screen, by its place in the quiz.
    @State private var index = 0
    /// A short answer or flashcard turned over, waiting for the person to say if they had it.
    @State private var isTurned = false
    @State private var typed = ""
    @FocusState private var isTyping: Bool
    private static let maxHeight: CGFloat = 380

    private var question: StudyQuiz.Question? { quiz.questions.indices.contains(index) ? quiz.questions[index] : nil }
    private var answer: StudyAnswer? {
        guard let question else { return nil }
        return answers.first { $0.questionID == question.id }
    }
    private var result: StudyResult { StudyResult(answers: answers, total: quiz.questions.count) }
    private var isAllAnswered: Bool { answers.count >= quiz.questions.count }
    private var hasTyped: Bool { !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let question {
                CappedScroll(maxHeight: Self.maxHeight) {
                    VStack(alignment: .leading, spacing: Theme.Space.m) {
                        if question.kind != .flashcard {
                            Text(JotTextInline.parse("\(question.id). \(question.prompt)"))
                                .font(.system(size: Theme.Size.title, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                        }
                        answerArea(for: question)
                        if answer != nil || isTurned, !question.explanation.isEmpty {
                            Text(JotTextInline.parse(question.explanation))
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.graphite)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .transition(AnyTransition.opacity.combined(with: .offset(y: 4)).jfMotion())
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, Theme.Space.xs)
                }
                .id(question.id)
                .transition(AnyTransition.asymmetric(insertion: .opacity.combined(with: .offset(x: 24)), removal: .opacity.combined(with: .offset(x: -24))).jfMotion())
            }
            footer
        }
        .requestSurface()
        .animation(Theme.Motion.quick, value: answers.count)
        .animation(Theme.Motion.quick, value: isTurned)
        .animation(Theme.Motion.standard, value: index)
        .onAppear { index = firstOpen(after: -1) ?? 0 }
        .jfFeedback(trigger: answers.count) { _, _ in
            guard let last = answers.last, quiz.questions.first(where: { $0.id == last.questionID })?.isChecked == true else { return nil }
            return last.isCorrect ? .jfSuccess : .jfError
        }
    }

    /// ‹ 1/3 › to move between the questions, and ✕ to end the quiz where it is.
    private var header: some View {
        HStack(spacing: Theme.Space.s) {
            stepButton("chevron.left", label: "Previous Question", isEnabled: index > 0) { go(to: index - 1) }
            Text(verbatim: "\(index + 1)/\(quiz.questions.count)")
                .font(.system(size: Theme.Size.title, weight: .semibold).monospacedDigit())
                .foregroundStyle(Theme.ink)
                .contentTransition(.numericText())
                .frame(minWidth: 44)
            stepButton("chevron.right", label: "Next Question", isEnabled: index < quiz.questions.count - 1) { go(to: index + 1) }
            Spacer(minLength: 0)
            CardCloseButton { finish() }
                .accessibilityHint(Text("Ends the quiz now and shows how it went."))
        }
        .padding(.leading, 14)
        .padding(.trailing, 18)
        .padding(.top, 18)
        .padding(.bottom, Theme.Space.m)
    }

    private func stepButton(_ symbol: String, label: LocalizedStringKey, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ChatSymbol(symbol, size: 17, weight: .regular)
                .foregroundStyle(isEnabled ? Theme.ink : Theme.graphite.opacity(0.5))
                .frame(width: 36, height: 36)
                .contentShape(.circle)
        }
        .buttonStyle(.pressable)
        .disabled(!isEnabled)
        .accessibilityLabel(Text(label))
    }

    /// The pencil and a line to write the answer (or one's own words), and at the end Omit,
    /// Send, Next or See Results, as fits.
    private var footer: some View {
        HStack(spacing: Theme.Space.m) {
            GlyphIcon(.pencil, size: 22)
                .foregroundStyle(Theme.ink2)
                .frame(width: NumberedOption.circle)
            TextField(question?.kind == .shortAnswer ? "Your answer" : "Add something else", text: $typed, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: Theme.Size.title))
                .lineLimit(1...4)
                .focused($isTyping)
                .disabled(answer != nil || isTurned)
                .submitLabel(.send)
                .onSubmit(sendTyped)
            trailing
        }
        .padding(.leading, 24)
        .padding(.trailing, Theme.Space.m)
        .padding(.top, Theme.Space.s)
        .padding(.bottom, Theme.Space.m)
    }

    @ViewBuilder
    private var trailing: some View {
        if let question, answer == nil, !isTurned {
            if hasTyped {
                CardSendButton(action: sendTyped)
            } else if question.kind == .flashcard {
                CardTextButton("Show Answer", action: turn)
            } else {
                CardTextButton("Skip") { skip() }
            }
        } else if answer != nil {
            if isAllAnswered {
                CardSendButton(title: String(localized: "See Results")) { finish() }
            } else {
                CardSendButton(title: String(localized: "Next")) { skip() }
            }
        }
    }

    @ViewBuilder
    private func answerArea(for question: StudyQuiz.Question) -> some View {
        switch question.kind {
        case .multipleChoice:
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(question.options.enumerated()), id: \.element) { place, option in
                    NumberedOption(number: place + 1, title: option, status: status(of: option, in: question)) {
                        record(question, given: option)
                    }
                    .allowsHitTesting(answer == nil)
                    .modifier(NumberShortcut(index: answer == nil ? place : nil))
                }
            }
        case .trueFalse:
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(["true", "false"].enumerated()), id: \.element) { place, value in
                    NumberedOption(number: place + 1, title: StudyQuiz.displayTruth(value), status: status(of: value, in: question)) {
                        record(question, given: value)
                    }
                    .allowsHitTesting(answer == nil)
                    .modifier(NumberShortcut(index: answer == nil ? place : nil))
                }
            }
        case .shortAnswer:
            if isTurned || answer != nil {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    ExpectedAnswer(text: question.answer)
                    if answer == nil { selfGrade(question) }
                }
                .padding(.horizontal, 8)
                .transition(AnyTransition.opacity.combined(with: .offset(y: 4)).jfMotion())
            }
        case .flashcard:
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                FlipCard(front: question.prompt, back: question.answer, isFlipped: isTurned || answer != nil) {
                    if answer == nil, !isTurned { turn() }
                }
                if isTurned, answer == nil { selfGrade(question) }
            }
            .padding(.horizontal, 8)
        }
    }

    /// Turned over, a short answer or flashcard asks whether the person had it.
    private func selfGrade(_ question: StudyQuiz.Question) -> some View {
        HStack(spacing: Theme.Space.s) {
            RequestButton(LocalizedStringKey(question.kind == .flashcard ? "Didn't Know It" : "I Missed It"), kind: .quiet) {
                record(question, given: typed, isCorrect: false)
            }
            RequestButton(LocalizedStringKey(question.kind == .flashcard ? "Knew It" : "I Had It"), kind: .quiet) {
                record(question, given: typed, isCorrect: true)
            }
        }
    }

    private func status(of option: String, in question: StudyQuiz.Question) -> NumberedOption.Status {
        guard let answer else { return .open }
        if question.check(option) == true { return .right }
        if StudyQuiz.fold(option) == StudyQuiz.fold(answer.given) { return .wrong }
        return .faded
    }

    private func turn() {
        isTyping = false
        isTurned = true
    }

    /// Words written in the line: a short answer turns over to compare; for options, they're
    /// the answer as given, checked like a tap.
    private func sendTyped() {
        guard let question, answer == nil, hasTyped else { return }
        isTyping = false
        if question.kind == .shortAnswer || question.kind == .flashcard {
            turn()
        } else {
            record(question, given: typed.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// Keeps the answer. A checked one stays on screen with its result until Next; a
    /// self-graded one moves on at once.
    private func record(_ question: StudyQuiz.Question, given: String, isCorrect: Bool? = nil) {
        let correct = isCorrect ?? question.check(given) ?? false
        onAnswer(StudyAnswer(questionID: question.id, given: given, isCorrect: correct))
        if !question.isChecked {
            if answers.count + 1 >= quiz.questions.count {
                finishSoon()
            } else {
                skip()
            }
        }
    }

    /// On to the next question not yet answered (going round), or the results when all are.
    private func skip() {
        if let next = firstOpen(after: index) {
            go(to: next)
        } else if isAllAnswered {
            finish()
        } else {
            go(to: min(index + 1, quiz.questions.count - 1))
        }
    }

    private func firstOpen(after place: Int) -> Int? {
        let done = Set(answers.map(\.questionID))
        let count = quiz.questions.count
        guard count > 0 else { return nil }
        for step in 1...count {
            let candidate = (place + step) % count
            if candidate >= 0, !done.contains(quiz.questions[candidate].id), candidate != place { return candidate }
        }
        return nil
    }

    private func go(to place: Int) {
        guard quiz.questions.indices.contains(place) else { return }
        typed = ""
        isTurned = false
        index = place
    }

    private func finishSoon() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            finish()
        }
    }

    private func finish() {
        onReply(.quizFinished(result))
    }
}

/// One mark per question, in order: right in the accent, missed in red, the current one
/// darker, the rest waiting. The quiz's path at a glance, while it runs and in the results.
private struct QuizTrack: View {
    let quiz: StudyQuiz
    let answers: [StudyAnswer]
    var currentID: Int?

    var body: some View {
        let byID = Dictionary(answers.map { ($0.questionID, $0.isCorrect) }, uniquingKeysWith: { _, last in last })
        HStack(spacing: quiz.questions.count > 16 ? 2 : 3) {
            ForEach(quiz.questions) { question in
                Capsule()
                    .fill(color(byID[question.id], isCurrent: question.id == currentID))
                    .frame(maxWidth: .infinity)
                    .frame(height: question.id == currentID ? 5 : 4)
            }
        }
        .frame(height: 5)
        .animation(Theme.Motion.quick, value: answers.count)
        .animation(Theme.Motion.quick, value: currentID)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(byID.values.filter { $0 }.count) right, \(byID.values.filter { !$0 }.count) missed"))
    }

    private func color(_ isCorrect: Bool?, isCurrent: Bool) -> Color {
        switch isCorrect {
        case true: Theme.accent
        case false: Theme.overdue
        // Over glass a hairline color disappears in dark mode; a light gray reads in both.
        case nil: isCurrent ? Theme.ink2 : Theme.graphite.opacity(0.3)
        }
    }
}

/// A flashcard: the question on its face; a tap (or Show Answer) turns it over to the answer.
private struct FlipCard: View {
    let front: String
    let back: String
    let isFlipped: Bool
    let onTap: () -> Void

    @State private var showsBack = false
    @State private var angle: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: Theme.Space.s) {
                Text(showsBack ? LocalizedStringKey("Answer") : LocalizedStringKey("Question"))
                    .font(.jfLabel)
                    .foregroundStyle(showsBack ? Theme.accent : Theme.graphite)
                Text(JotTextInline.parse(showsBack ? back : front))
                    .font(showsBack ? .jfBody : .jfBody.weight(.medium))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                if !showsBack {
                    Text("Tap to turn over")
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                        .padding(.top, Theme.Space.xxs)
                }
            }
            .padding(Theme.Space.l)
            .frame(maxWidth: .infinity, minHeight: 150)
            .glassEffect(showsBack ? .regular.tint(Theme.accent.opacity(0.12)) : .regular.interactive(), in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
            .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(showsBack ? Text(verbatim: "") : Text("Shows the answer"))
        .onAppear { showsBack = isFlipped }
        .onChange(of: isFlipped) { _, flipped in turn(to: flipped) }
    }

    /// Turns halfway, swaps the face while it is edge-on, and turns the rest of the way.
    private func turn(to flipped: Bool) {
        guard flipped != showsBack else { return }
        guard !reduceMotion else {
            withAnimation(Theme.Motion.quick) { showsBack = flipped }
            return
        }
        withAnimation(Theme.Motion.quick) {
            angle = flipped ? 90 : -90
        } completion: {
            showsBack = flipped
            angle = flipped ? -90 : 90
            withAnimation(Theme.Motion.lively) { angle = 0 }
        }
    }
}

/// The expected answer of a short-answer question.
private struct ExpectedAnswer: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            Text("Answer")
                .font(.jfLabel)
                .foregroundStyle(Theme.accent)
            Text(JotTextInline.parse(text))
                .font(.jfBody)
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Theme.Space.m)
        .glassEffect(.regular.tint(Theme.accent.opacity(0.1)), in: .rect(cornerRadius: Theme.Radius.control, style: .continuous))
    }
}

/// The quiz's name and size, as it shows in the conversation.
private struct QuizHeader: View {
    let quiz: StudyQuiz
    var isPractice = false
    var status: String?

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            GlyphIcon(isPractice ? .redo : .graduationCap, size: Theme.Icon.m)
                .foregroundStyle(Theme.graphite)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(quiz.title.isEmpty ? String(localized: "Quiz") : quiz.title)
                    .font(.jfSecondary.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Text(status ?? (isPractice
                    ? String(localized: "Practice · \(quiz.questions.count) questions")
                    : String(localized: "\(quiz.questions.count) questions")))
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// How the quiz went: a ring with the share right, the path question by question, the ones
/// missed with what the person said, and ways to go on: practice again on the device, or keep
/// the questions as review cards.
private struct StudyResultCard: View {
    let quiz: StudyQuiz
    let result: StudyResult
    var isPractice = false
    let isSaved: Bool
    var canPractice = false
    let onSave: () -> Void
    var onPractice: (_ onlyMissed: Bool) -> Void = { _ in }
    let onOpen: (UUID) -> Void

    var body: some View {
        let missed = result.missed(in: quiz)
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            QuizHeader(quiz: quiz, isPractice: isPractice, status: result.isComplete
                ? (isPractice ? String(localized: "Practice · \(quiz.questions.count) questions") : String(localized: "\(quiz.questions.count) questions"))
                : String(localized: "Stopped after \(result.answeredCount) of \(quiz.questions.count)"))

            HStack(spacing: Theme.Space.l) {
                ScoreRing(share: share)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(result.correctCount) of \(result.answeredCount)")
                        .jfText(.heading2)
                        .foregroundStyle(Theme.ink)
                        .monospacedDigit()
                    Text(verdict)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                }
                Spacer(minLength: 0)
            }

            QuizTrack(quiz: quiz, answers: result.answers)

            if !missed.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    Text("To review")
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                    ForEach(missed) { question in
                        MissedQuestion(question: question, given: result.answers.first { $0.questionID == question.id }?.given, onOpen: onOpen)
                    }
                }
            }

            if result.answeredCount > 0 {
                GlassEffectContainer(spacing: Theme.Space.s) {
                    HStack(spacing: Theme.Space.s) {
                        if !missed.isEmpty {
                            Button {
                                onPractice(true)
                            } label: {
                                Label("Practice Missed", glyph: .refresh)
                            }
                            .buttonStyle(.glassProminent)
                            .tint(Theme.accent)
                        }
                        Button {
                            onPractice(false)
                        } label: {
                            Text("Retake All")
                        }
                        .buttonStyle(.glass)
                        Spacer(minLength: 0)
                    }
                    .font(.jfLabel)
                    .controlSize(.small)
                    .disabled(!canPractice)
                }
            }

            if isSaved {
                HStack(spacing: Theme.Space.xs) {
                    ChatSymbol("checkmark", size: Theme.Icon.s, weight: .medium)
                    Text("Saved as review cards")
                }
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
            } else if result.answeredCount > 0 {
                Button(action: onSave) {
                    HStack(spacing: Theme.Space.xs) {
                        ChatSymbol("rectangle.on.rectangle", size: Theme.Icon.s)
                        Text(LocalizedStringKey(missed.isEmpty ? "Save as Review Cards" : "Save Missed as Review Cards"))
                    }
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                    .contentShape(.rect)
                }
                .buttonStyle(.pressable)
            }
        }
        .padding(Theme.Space.m)
        .jfCard(radius: Theme.Radius.control)
        .animation(Theme.Motion.quick, value: isSaved)
    }

    private var share: Double {
        result.answeredCount == 0 ? 0 : Double(result.correctCount) / Double(result.answeredCount)
    }

    private var verdict: LocalizedStringKey {
        guard result.answeredCount > 0 else { return "No answers yet" }
        if share == 1 { return "All right" }
        if share >= 0.7 { return "Well done" }
        if share >= 0.4 { return "Getting there" }
        return "Worth another look"
    }
}

/// The share right as a ring that draws itself in, with the percentage inside.
private struct ScoreRing: View {
    let share: Double
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.well, lineWidth: 5)
            Circle()
                .trim(from: 0, to: drawn ? share : 0)
                .stroke(share == 1 ? Theme.accent : Theme.accent.opacity(0.85), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(share, format: .percent.precision(.fractionLength(0)))
                .font(.jfLabel.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .monospacedDigit()
        }
        .frame(width: 56, height: 56)
        .onAppear {
            guard !drawn else { return }
            if reduceMotion {
                drawn = true
            } else {
                withAnimation(Theme.Motion.gentle.delay(0.1)) { drawn = true }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct MissedQuestion: View {
    let question: StudyQuiz.Question
    let given: String?
    let onOpen: (UUID) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s) {
            Capsule()
                .fill(Theme.overdue.opacity(0.7))
                .frame(width: 3)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(JotTextInline.parse(question.prompt))
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Answer: \(question.kind == .trueFalse ? StudyQuiz.displayTruth(question.answer) : question.answer)")
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(Theme.ink)
                if let given, !given.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("You said: \(question.kind == .trueFalse ? StudyQuiz.displayTruth(given) : given)")
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                }
                if let page = question.sourcePageID {
                    Button {
                        onOpen(page)
                    } label: {
                        HStack(spacing: Theme.Space.xs) {
                            ChatSymbol("doc.text", size: Theme.Icon.xs)
                            Text("Open the page")
                        }
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .padding(.top, Theme.Space.xxs)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

extension StudyQuiz {
    /// "True" or "False" in the person's language, for a true-or-false answer.
    static func displayTruth(_ value: String) -> String {
        switch truth(value) {
        case true: String(localized: "True")
        case false: String(localized: "False")
        case nil: value
        }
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
                    return DueDay(string: value)?.date().formatted(.written.weekday(.abbreviated).day().month(.abbreviated)) ?? value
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
        case .editPage: .pencil
        case .publishPage, .unpublishPage: .globe
        case .addComment: .message
        case .changeAgent: .pencil
        case .deleteAgent, .trashRows: .trash
        case .useSite, .webAct, .openAddress, .webHandOver: .globe
        case .webSignIn, .webLogin, .webCode: .lock
        case .seeCalendar: .calendarDays
        case .watch: .eye
        }
    }

    /// The word of its yes.
    var answer: LocalizedStringKey {
        switch action {
        case .trashPage where tool == AssistantTools.mergeTool: "Join Them"
        case .trashPage: list == nil ? "Trash Page" : "Trash Them"
        case .deleteAgent: "Delete"
        case .trashRows: "Trash Them"
        case .publishPage: "Publish"
        case .webSignIn: "Sign In"
        case .webHandOver, .webLogin, .webCode: "Done"
        case .webAct: canCoverAll && isWide == true ? "Yes to All" : "Yes, do it"
        default: "Allow"
        }
    }

    /// What Jot wants to do, in one line.
    var title: String {
        let target = target.isEmpty ? String(localized: "Untitled") : target
        switch tool {
        case AssistantTools.mergeTool:
            let place = place.isEmpty ? String(localized: "Untitled") : place
            return list.map { String(localized: "Join \($0.count) pages to “\(place)”") } ?? String(localized: "Join “\(target)” to “\(place)”")
        case AssistantTools.splitTool: return String(localized: "Split “\(target)”")
        case AssistantTools.replaceAllTool: return String(localized: "Change “\(changes["find"] ?? "")” to “\(changes["replace"] ?? "")”")
        case JotCraft.versions: return String(localized: "Put “\(target)” back as it was")
        default: break
        }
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
            return list.map { String(localized: "Move \($0.count) pages to the Trash") } ?? String(localized: "Move “\(target)” to the Trash")
        case .editPage:
            return String(localized: "Edit “\(target)”")
        case .publishPage: return String(localized: "Publish “\(target)” on the web")
        case .unpublishPage: return String(localized: "Take “\(target)” off the web")
        case .addComment: return String(localized: "Comment on “\(target)”")
        case .changeAgent: return String(localized: "Change the agent “\(target)”")
        case .deleteAgent: return String(localized: "Delete the agent “\(target)”")
        case .trashRows: return String(localized: "Move \(count) rows of “\(target)” to the Trash")
        case .useSite: return String(localized: "Use \(target)")
        case .webAct:
            if let list, list.count > 1 { return kind == "delete" ? String(localized: "Delete \(list.count) things") : String(localized: "Press \(list.count) buttons") }
            if writes == true { return String(localized: "Write in “\(target.count > 60 ? target.prefix(58) + "…" : target)”") }
            return String(localized: "Press “\(target.count > 60 ? target.prefix(58) + "…" : target)”")
        case .webSignIn, .webLogin: return String(localized: "Sign in to \(place)")
        case .webCode: return String(localized: "The code from \(place)")
        case .webHandOver: return target
        case .openAddress: return String(localized: "Open an address of \(target)")
        case .seeCalendar: return String(localized: "Look at your calendar")
        case .watch: return String(localized: "Do this by itself each time")
        }
    }

    /// The details under the title: each change, and where it happens.
    var details: [String] {
        switch tool {
        case AssistantTools.mergeTool: return (list.map(Self.names) ?? []) + [String(localized: "What's in them goes under it, and they go to the Trash. You can undo it.")]
        case AssistantTools.splitTool: return [String(localized: "Each part becomes a page inside it. You can undo it.")]
        case AssistantTools.replaceAllTool: return Self.names(list ?? [target]) + [String(localized: "You can undo it.")]
        case JotCraft.versions: return [String(localized: "How it is now is kept in its History.")]
        default: break
        }
        switch action {
        case .addToPage, .editPage:
            return [String(localized: "It's not the page you have open.")]
        case .publishPage: return [String(localized: "Anyone with the link will be able to read it.")]
        case .unpublishPage: return [String(localized: "Its link will stop working.")]
        case .addComment: return [changes["text"] ?? "", String(localized: "In your name.")]
        case .changeAgent: return []
        case .deleteAgent: return [String(localized: "With its thread, for good. What it wrote stays in your pages.")]
        case .trashRows: return [String(localized: "You can restore them from the Trash for 30 days.")]
        case .useSite:
            let what = String(localized: "To read, press and write there for you. What counts, it will ask each time.")
            return changes["others"].map { [what, String(localized: "It has also been on \($0).")] } ?? [what]
        case .webAct:
            var lines = [String(localized: "On \(place)")] + (question.map { ["«\($0)»"] } ?? []) + changes.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
            if let list, Set(list).count > 1 { lines += Self.names(list) }
            return lines
        case .webSignIn: return [String(localized: "As \(target). Your password goes straight to the page: \(Crew.shared.front.name) doesn't see it.")]
        case .webHandOver, .webLogin, .webCode: return [String(localized: "It's your turn. Say when you're done and \(Crew.shared.front.name) goes on.")]
        case .openAddress: return [changes["address"] ?? "", String(localized: "It says something to the site, not only where to go.")]
        case .seeCalendar: return [String(localized: "What's on the days you ask about goes to the AI, so your agents can answer you. You can turn it off in Account, under Agents.")]
        case .watch: return [place, target, String(localized: "You can take it off in its details.")]
        case .updateTask:
            var lines: [String] = []
            if changes.count > 1, let done = changes["done"] {
                lines.append(done == "true" ? String(localized: "Mark as done") : String(localized: "Mark as not done"))
            }
            if let text = changes["text"] { lines.append(String(localized: "Rename to “\(text)”")) }
            if let due = changes["due"] {
                if let day = DueDay(string: due) {
                    let date = day.date().formatted(.written.weekday(.wide).day().month(.wide))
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
            if let priority = changes["priority"] { lines.append(String(localized: TaskPriority(rawValue: priority)?.title ?? "No Priority")) }
            if !place.isEmpty { lines.append(String(localized: "In “\(place)”")) }
            return lines
        case .trashPage:
            var lines = list.map(Self.names) ?? []
            if count == 1 {
                lines.append(String(localized: "With its subpage."))
            } else if count > 1 {
                lines.append(String(localized: "With its \(count) subpages."))
            }
            lines.append(list == nil ? String(localized: "You can restore it from the Trash for 30 days.") : String(localized: "You can restore them from the Trash for 30 days."))
            return lines
        }
    }

    /// The first of them by name, and how many more there are.
    private static func names(_ list: [String]) -> [String] {
        list.prefix(4).map { "· " + ($0.isEmpty ? String(localized: "Untitled") : $0.count > 44 ? $0.prefix(42) + "…" : $0) } + (list.count > 4 ? [String(localized: "and \(list.count - 4) more")] : [])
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
