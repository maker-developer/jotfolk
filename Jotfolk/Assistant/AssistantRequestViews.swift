import SwiftUI
import JotfolkCore
import JotfolkDesign

// MARK: - Where the person types

/// What Jot waits on, shown right above the field: options to tap, a short form, or a
/// permission to give. The field stays below it, so the person can always write instead.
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
                PermissionPanel(permission: permission, onReply: onReply)
            case .quiz(let quiz):
                QuizPanel(quiz: quiz, answers: quizAnswers, onAnswer: onQuizAnswer, onReply: onReply)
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
    var studyResult: StudyResult?
    var studySaved = false
    var onSaveCards: () -> Void = {}
    var onOpen: (UUID) -> Void = { _ in }

    var body: some View {
        switch request {
        case .quiz(let quiz):
            if let studyResult {
                StudyResultCard(quiz: quiz, result: studyResult, isSaved: studySaved, onSave: onSaveCards, onOpen: onOpen)
            } else {
                QuizHeader(quiz: quiz, status: outcome == .waiting ? String(localized: "In progress, answer below") : nil)
                    .padding(Theme.Space.m)
                    .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.control))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.line))
            }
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

// MARK: - Quiz

/// The quiz, one question at a time where the person types. Multiple choice and true or false
/// are checked at once; short answers and flashcards show the expected answer and the person
/// says whether they had it. Each answer is kept as it is given, so the quiz picks up where it
/// was if Jot is closed.
private struct QuizPanel: View {
    let quiz: StudyQuiz
    let answers: [StudyAnswer]
    let onAnswer: (StudyAnswer) -> Void
    let onReply: (AssistantModel.RequestReply) -> Void

    /// The question answered last, kept on screen with its result until Next.
    @State private var shownID: Int?
    /// A short answer or flashcard turned over, waiting for the person to say if they had it.
    @State private var isTurned = false
    @State private var typed = ""
    @State private var contentHeight: CGFloat = 0
    @FocusState private var isTyping: Bool
    private static let maxHeight: CGFloat = 340

    private var question: StudyQuiz.Question? {
        if let shownID, let shown = quiz.questions.first(where: { $0.id == shownID }) { return shown }
        let done = Set(answers.map(\.questionID))
        return quiz.questions.first { !done.contains($0.id) }
    }
    private var answer: StudyAnswer? {
        guard let question else { return nil }
        return answers.first { $0.questionID == question.id }
    }
    private var result: StudyResult { StudyResult(answers: answers, total: quiz.questions.count) }
    private var isLast: Bool { answers.count >= quiz.questions.count }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            progress
            if let question {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Space.m) {
                        Text(JotTextInline.parse(question.prompt))
                            .font(.jfBody.weight(.medium))
                            .foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        answerArea(for: question)
                        if answer != nil || isTurned, !question.explanation.isEmpty {
                            Text(JotTextInline.parse(question.explanation))
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.graphite)
                                .transition(.opacity)
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .frame(height: min(max(contentHeight, 1), Self.maxHeight))
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .id(question.id)
            }
            actions
        }
        .animation(.smooth(duration: 0.2), value: answers.count)
        .animation(.smooth(duration: 0.2), value: isTurned)
        .animation(.smooth(duration: 0.2), value: shownID)
        .sensoryFeedback(trigger: answers.count) { _, _ in
            guard let last = answers.last, quiz.questions.first(where: { $0.id == last.questionID })?.isChecked == true else { return nil }
            return last.isCorrect ? .success : .error
        }
    }

    /// The quiz's name, where the person is, the score so far and a thin bar.
    private var progress: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.s) {
                GlyphIcon(.graduationCap, size: 15)
                    .foregroundStyle(Theme.graphite)
                Text(quiz.title.isEmpty ? String(localized: "Quiz") : quiz.title)
                    .font(.jfLabel)
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(1)
                Text(verbatim: "·")
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                Text("\(min(answers.count + (answer == nil ? 1 : 0), quiz.questions.count)) of \(quiz.questions.count)")
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                    .monospacedDigit()
                Spacer(minLength: 0)
                HStack(spacing: Theme.Space.xxs) {
                    GlyphIcon(.check, size: 13, weight: 2)
                    Text(result.correctCount, format: .number)
                        .monospacedDigit()
                }
                .font(.jfLabel)
                .foregroundStyle(result.correctCount > 0 ? Theme.accent : Theme.graphite)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(result.correctCount) right"))
            }
            GeometryReader { proxy in
                Capsule()
                    .fill(Theme.line)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(Theme.accent)
                            .frame(width: proxy.size.width * CGFloat(answers.count) / CGFloat(max(quiz.questions.count, 1)))
                    }
            }
            .frame(height: 3)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func answerArea(for question: StudyQuiz.Question) -> some View {
        switch question.kind {
        case .multipleChoice:
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                ForEach(question.options, id: \.self) { option in
                    QuizOptionRow(title: option, state: state(of: option, in: question)) {
                        record(question, given: option)
                    }
                    .allowsHitTesting(answer == nil)
                }
            }
        case .trueFalse:
            HStack(spacing: Theme.Space.s) {
                ForEach(["true", "false"], id: \.self) { value in
                    QuizOptionRow(title: StudyQuiz.displayTruth(value), state: state(of: value, in: question), isCentered: true) {
                        record(question, given: value)
                    }
                    .allowsHitTesting(answer == nil)
                }
            }
        case .shortAnswer:
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                TextField("Your answer", text: $typed, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.jfBody)
                    .lineLimit(1...4)
                    .focused($isTyping)
                    .disabled(isTurned)
                    .padding(.horizontal, Theme.Space.m)
                    .padding(.vertical, Theme.Space.s)
                    .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.control))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.line))
                    .onSubmit(turn)
                if isTurned {
                    ExpectedAnswer(text: question.answer)
                        .transition(.opacity)
                }
            }
        case .flashcard:
            if isTurned {
                ExpectedAnswer(text: question.answer)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        HStack(spacing: Theme.Space.s) {
            if !isLast {
                Button("Finish") { finish() }
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("Ends the quiz now and shows how it went."))
            }
            Spacer()
            if let question {
                if answer != nil {
                    if isLast {
                        Button("See Results") { finish() }
                            .buttonStyle(.glassProminent)
                    } else {
                        Button("Next") { next() }
                            .buttonStyle(.glassProminent)
                    }
                } else if question.kind == .shortAnswer || question.kind == .flashcard {
                    if isTurned {
                        Button(LocalizedStringKey(question.kind == .flashcard ? "Didn't Know It" : "I Missed It")) {
                            record(question, given: typed, isCorrect: false)
                        }
                        .buttonStyle(.glass)
                        Button(LocalizedStringKey(question.kind == .flashcard ? "Knew It" : "I Had It")) {
                            record(question, given: typed, isCorrect: true)
                        }
                        .buttonStyle(.glassProminent)
                    } else if question.kind == .flashcard {
                        Button("Show Answer", action: turn)
                            .buttonStyle(.glassProminent)
                    } else {
                        Button("Check", action: turn)
                            .buttonStyle(.glassProminent)
                    }
                }
            } else {
                Button("See Results") { finish() }
                    .buttonStyle(.glassProminent)
            }
        }
    }

    private func state(of option: String, in question: StudyQuiz.Question) -> QuizOptionRow.Status {
        guard let answer else { return .open }
        if question.check(option) == true { return .right }
        if StudyQuiz.fold(option) == StudyQuiz.fold(answer.given) { return .wrong }
        return .faded
    }

    private func turn() {
        isTyping = false
        isTurned = true
    }

    /// Keeps the answer and leaves the question on screen with its result. A short answer or
    /// flashcard already showed its answer, so the quiz moves on at once.
    private func record(_ question: StudyQuiz.Question, given: String, isCorrect: Bool? = nil) {
        let correct = isCorrect ?? question.check(given) ?? false
        onAnswer(StudyAnswer(questionID: question.id, given: given, isCorrect: correct))
        if question.isChecked || answers.count + 1 >= quiz.questions.count {
            // Stays on screen: with its result, or as the last one before See Results.
            shownID = question.id
        } else {
            typed = ""
            isTurned = false
            shownID = nil
        }
    }

    private func next() {
        typed = ""
        isTurned = false
        shownID = nil
    }

    private func finish() {
        onReply(.quizFinished(result))
    }
}

/// One option of a quiz question. Once answered, the right one is marked, the one picked by
/// mistake says so, and the rest fade.
private struct QuizOptionRow: View {
    enum Status { case open, right, wrong, faded }

    let title: String
    let state: Status
    var isCentered = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.s) {
                if isCentered { Spacer(minLength: 0) }
                Text(title)
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(state == .faded ? Theme.graphite : Theme.ink)
                    .multilineTextAlignment(isCentered ? .center : .leading)
                Spacer(minLength: 0)
                switch state {
                case .right:
                    GlyphIcon(.check, size: 14, weight: 2)
                        .foregroundStyle(Theme.accent)
                case .wrong:
                    Text("Your answer")
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                default:
                    EmptyView()
                }
            }
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.s + 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.control))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.control)
                    .strokeBorder(state == .right ? Theme.accent : Theme.line, lineWidth: state == .right ? 1.5 : 1)
            }
            .opacity(state == .faded ? 0.6 : 1)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(accessibilityValue)
        .animation(.smooth(duration: 0.2), value: state)
    }

    private var accessibilityValue: Text {
        switch state {
        case .right: Text("Right answer")
        case .wrong: Text("Your answer, wrong")
        default: Text(verbatim: "")
        }
    }
}

/// The expected answer of a short-answer question or the back of a flashcard.
private struct ExpectedAnswer: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            Text("Answer")
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
            Text(JotTextInline.parse(text))
                .font(.jfBody)
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Theme.Space.m)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
    }
}

/// The quiz's name and size, as it shows in the conversation.
private struct QuizHeader: View {
    let quiz: StudyQuiz
    var status: String?

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            GlyphIcon(.graduationCap, size: 18)
                .foregroundStyle(Theme.graphite)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(quiz.title.isEmpty ? String(localized: "Quiz") : quiz.title)
                    .font(.jfSecondary.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Text(status ?? String(localized: "\(quiz.questions.count) questions"))
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// How the quiz went: the score, the questions missed with their answers and where they come
/// from, and a button to keep them as review cards.
private struct StudyResultCard: View {
    let quiz: StudyQuiz
    let result: StudyResult
    let isSaved: Bool
    let onSave: () -> Void
    let onOpen: (UUID) -> Void

    var body: some View {
        let missed = result.missed(in: quiz)
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            QuizHeader(quiz: quiz, status: result.isComplete
                ? String(localized: "\(quiz.questions.count) questions")
                : String(localized: "Stopped after \(result.answeredCount) of \(quiz.questions.count)"))

            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Text("\(result.correctCount) of \(result.answeredCount)")
                    .font(.jfHeading2)
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
                Text(verdict)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
            }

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

            if isSaved {
                HStack(spacing: Theme.Space.xs) {
                    GlyphIcon(.check, size: 13, weight: 2)
                    Text("Saved as review cards")
                }
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
            } else if result.answeredCount > 0 {
                Button(action: onSave) {
                    HStack(spacing: Theme.Space.xs) {
                        GlyphIcon(.flashcards, size: 14)
                        Text(LocalizedStringKey(missed.isEmpty ? "Save as Review Cards" : "Save Missed as Review Cards"))
                    }
                    .font(.jfLabel)
                    .foregroundStyle(Theme.accent)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(Theme.Space.m)
        .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.control))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.line))
        .animation(.smooth(duration: 0.2), value: isSaved)
    }

    private var verdict: LocalizedStringKey {
        guard result.answeredCount > 0 else { return "No answers yet" }
        let share = Double(result.correctCount) / Double(result.answeredCount)
        if share == 1 { return "All right" }
        if share >= 0.7 { return "Well done" }
        if share >= 0.4 { return "Getting there" }
        return "Worth another look"
    }
}

private struct MissedQuestion: View {
    let question: StudyQuiz.Question
    let given: String?
    let onOpen: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            Text(JotTextInline.parse(question.prompt))
                .font(.jfSecondary)
                .foregroundStyle(Theme.ink2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Answer: \(question.kind == .trueFalse ? StudyQuiz.displayTruth(question.answer) : question.answer)")
                .font(.jfSecondary.weight(.medium))
                .foregroundStyle(Theme.ink)
            if question.isChecked, let given, !given.isEmpty {
                Text("You said: \(question.kind == .trueFalse ? StudyQuiz.displayTruth(given) : given)")
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
            }
            if let page = question.sourcePageID {
                Button {
                    onOpen(page)
                } label: {
                    HStack(spacing: Theme.Space.xs) {
                        GlyphIcon(.fileText, size: 12)
                        Text("Open the page")
                    }
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.top, Theme.Space.xxs)
            }
        }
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
