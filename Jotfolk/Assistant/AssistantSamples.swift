import Foundation
import JotfolkCore

/// Not added anymore (see `removeSeeded`). A sample conversation, once added to Jot's saved conversations, that shows what Jot can ask:
/// a short form, options to tap and a permission, with the tokens each answer used. It opens
/// from Jot's Recent list and can be continued like any other. Written in Spanish, like the
/// sample pages.
enum AssistantSamples {
    static let interactiveKey = "jotfolk.didSeedSamples.assistantQuestions.v1"

    static let quizKey = "jotfolk.didSeedSamples.assistantQuiz.v1"

    /// The sample conversations earlier versions added.
    static let seededIDs = [
        UUID(uuidString: "6A0F0C1E-0000-4000-8000-0000000002A1")!,
        UUID(uuidString: "6A0F0C1E-0000-4000-8000-0000000002A2")!,
    ]

    /// Samples are no longer added: Jot's list shows only real conversations. Removes those
    /// an earlier version added (here, or synced from another device).
    static func removeSeeded(from store: ConversationStore) {
        for id in seededIDs where store.load(id) != nil {
            store.delete(id)
        }
    }

    static func seedIfNeeded(in store: ConversationStore, defaults: UserDefaults = .standard) {
        // Just behind the newest real conversation, so the one the person left stays on top.
        let newest = store.summaries().first?.updatedAt
        let behind = newest.map { $0.addingTimeInterval(-60) } ?? .now
        if !defaults.bool(forKey: interactiveKey) {
            defaults.set(true, forKey: interactiveKey)
            store.save(interactive(updatedAt: behind))
        }
        if !defaults.bool(forKey: quizKey) {
            defaults.set(true, forKey: quizKey)
            store.save(studyQuiz(updatedAt: behind.addingTimeInterval(-60)))
        }
    }

    /// A finished quiz on the cardiac cycle sample page: the questions, how it went, and what
    /// Jot said after. Its missed questions can still be saved as review cards.
    static func studyQuiz(updatedAt: Date) -> SavedConversation {
        let started = updatedAt.addingTimeInterval(-420)
        let quiz = StudyQuiz(title: "Tema 3 · Ciclo cardíaco", questions: [
            .init(id: 1, kind: .multipleChoice, prompt: "¿Qué produce el primer ruido cardíaco (R1)?",
                  options: ["El cierre de las válvulas semilunares", "El cierre de las válvulas mitral y tricúspide", "El llenado rápido del ventrículo", "La contracción auricular"],
                  answer: "El cierre de las válvulas mitral y tricúspide",
                  explanation: "R1 marca el inicio de la sístole: se cierran las auriculoventriculares."),
            .init(id: 2, kind: .trueFalse, prompt: "Un ciclo cardíaco dura unos 0,8 s a 75 lpm.",
                  answer: "true", explanation: "60 s ÷ 75 latidos ≈ 0,8 s por latido."),
            .init(id: 3, kind: .multipleChoice, prompt: "¿Cuál es la fracción de eyección normal?",
                  options: ["30–40 %", "40–50 %", "55–70 %", "80–90 %"],
                  answer: "55–70 %", explanation: "Por debajo del 40 % hablamos de función sistólica reducida."),
            .init(id: 4, kind: .shortAnswer, prompt: "¿Qué volumen sistólico aproximado aparece en tus apuntes?",
                  answer: "Unos 70 ml", explanation: "Gasto cardíaco ≈ 70 lpm × 70 ml ≈ 5 l/min."),
            .init(id: 5, kind: .flashcard, prompt: "Segundo ruido cardíaco (R2)",
                  answer: "Cierre de las válvulas semilunares (aórtica y pulmonar) al inicio de la diástole."),
        ])
        let result = StudyResult(answers: [
            StudyAnswer(questionID: 1, given: "El cierre de las válvulas mitral y tricúspide", isCorrect: true),
            StudyAnswer(questionID: 2, given: "true", isCorrect: true),
            StudyAnswer(questionID: 3, given: "40–50 %", isCorrect: false),
            StudyAnswer(questionID: 4, given: "70 ml", isCorrect: true),
            StudyAnswer(questionID: 5, given: "", isCorrect: false),
        ], total: quiz.questions.count)

        func message(isPerson: Bool, _ text: String, steps: [SavedStep] = [], seconds: Double = 0, usage: TokenUsage? = nil) -> SavedMessage {
            SavedMessage(
                isPerson: isPerson, text: text, changes: [], sources: [], steps: steps,
                startedAt: isPerson ? nil : started, finishedAt: isPerson ? nil : started.addingTimeInterval(seconds),
                wasStopped: false, isError: false,
                request: nil, outcome: nil, isAnswer: nil, usage: usage
            )
        }
        let ask = "Hazme preguntas del ciclo cardíaco"
        let intro = "Cinco preguntas sacadas de **Tema 3 · Ciclo cardíaco**. ¡Vamos!"
        var quizMessage = message(isPerson: false, intro, steps: [
            SavedStep(title: "Buscando «ciclo cardíaco» en tus notas", activity: "reading", detail: nil),
            SavedStep(title: "Leyendo «Tema 3 · Ciclo cardíaco»", activity: "reading", detail: nil),
        ], seconds: 6, usage: TokenUsage(input: 4210, output: 690))
        quizMessage.request = .quiz(quiz)
        quizMessage.outcome = .answered
        quizMessage.studyResult = result
        let after = "Muy bien con los ruidos y el volumen sistólico. Repasa la **fracción de eyección**: lo normal es 55–70 %, y por debajo de 40 % ya es reducida. Y R2 es el cierre de las **semilunares**, al empezar la diástole."
        let messages: [SavedMessage] = [
            message(isPerson: true, ask),
            quizMessage,
            message(isPerson: false, after, steps: [SavedStep(title: "Pensando", activity: "thinking", detail: nil)], seconds: 3, usage: TokenUsage(input: 4980, output: 96)),
        ]
        let history: [JSONValue] = [
            ["role": "user", "parts": [["text": .string(ask)]]],
            ["role": "model", "parts": [["text": .string(intro)]]],
            ["role": "user", "parts": [["text": "Resultado del examen: 3 de 5. Fallé la fracción de eyección (dije 40–50 %) y la tarjeta de R2."]]],
            ["role": "model", "parts": [["text": .string(after)]]],
        ]
        return SavedConversation(
            id: UUID(uuidString: "6A0F0C1E-0000-4000-8000-0000000002A2")!,
            updatedAt: updatedAt,
            messages: messages,
            history: history,
            undone: [],
            pending: nil,
            alwaysAllowed: nil,
            usage: messages.compactMap(\.usage).reduce(TokenUsage.zero, +)
        )
    }

    static func interactive(updatedAt: Date, calendar: Calendar = .current) -> SavedConversation {
        let today = DueDay.today(calendar: calendar)
        let exam = today.adding(days: 9, calendar: calendar)
        let started = updatedAt.addingTimeInterval(-300)

        let form = AssistantQuestion(
            style: .form,
            prompt: "Vale. Antes de armar el plan, dime un par de cosas:",
            fields: [
                .init(id: "exam_day", label: "Día del examen", kind: .date, isRequired: true, initial: exam.string),
                .init(id: "hours", label: "Horas al día", kind: .number, initial: "2"),
                .init(id: "hardest", label: "Lo que más te cuesta", kind: .choice, options: ["Cardio", "Respiratorio", "Renal"]),
            ],
            submitLabel: "Crear plan"
        )
        let formAnswer = AssistantAnswer.values(["exam_day": exam.string, "hours": "2", "hardest": "Cardio"])
        let choice = AssistantQuestion(
            style: .choice,
            prompt: "¿Cómo quieres repasar hoy?",
            options: ["Preguntas tipo test", "Tarjetas", "Resumen corto"]
        )
        let permission = AssistantPermissionRequest(
            tool: "update_task",
            action: .updateTask,
            target: "Repasar Krebs",
            place: "Mi semana",
            changes: ["done": "true"]
        )

        func step(_ title: String, _ activity: String = "thinking") -> SavedStep {
            SavedStep(title: title, activity: activity, detail: nil)
        }
        func jot(_ text: String, steps: [SavedStep], seconds: Double, usage: TokenUsage, request: AssistantRequest? = nil, outcome: AssistantModel.RequestOutcome? = nil) -> SavedMessage {
            SavedMessage(
                isPerson: false, text: text, changes: [], sources: [], steps: steps,
                startedAt: started, finishedAt: started.addingTimeInterval(seconds),
                wasStopped: false, isError: false,
                request: request, outcome: outcome, isAnswer: nil, usage: usage
            )
        }
        func person(_ text: String, isAnswer: Bool = false) -> SavedMessage {
            SavedMessage(
                isPerson: true, text: text, changes: [], sources: [], steps: [],
                startedAt: nil, finishedAt: nil, wasStopped: false, isError: false,
                request: nil, outcome: nil, isAnswer: isAnswer ? true : nil, usage: nil
            )
        }

        let planText = "Te propongo **Cardio** los primeros cuatro días, luego Respiratorio y Renal, y los dos últimos días repaso general con preguntas."
        let doneText = "Hecho: **Repasar Krebs** ya está marcada en Mi semana."
        let messages: [SavedMessage] = [
            person("Ayúdame a preparar el examen de Fisiología"),
            jot("", steps: [step("Pensando"), step("Buscando «Fisiología» en tus notas", "reading")], seconds: 3, usage: TokenUsage(input: 3120, output: 164), request: .question(form), outcome: .answered),
            person(form.summary(of: formAnswer), isAnswer: true),
            jot(planText, steps: [step("Pensando"), step("Escribiendo", "writing")], seconds: 4, usage: TokenUsage(input: 3410, output: 212), request: .question(choice), outcome: .answered),
            person("Preguntas tipo test", isAnswer: true),
            jot("Empezamos cuando quieras. Pídeme «hazme 10 preguntas de Cardio».", steps: [step("Pensando")], seconds: 2, usage: TokenUsage(input: 3560, output: 41)),
            person("Marca como hecha la tarea de repasar Krebs"),
            jot(doneText, steps: [step("Comprobando tus tareas", "reading"), step("Marcando «Repasar Krebs»", "creating")], seconds: 5, usage: TokenUsage(input: 3890, output: 88), request: .permission(permission), outcome: .allowed),
        ]
        // What the model sees if the person goes on: the same conversation in words.
        let history: [JSONValue] = [
            ["role": "user", "parts": [["text": "Ayúdame a preparar el examen de Fisiología"]]],
            ["role": "model", "parts": [["text": .string(form.prompt)]]],
            ["role": "user", "parts": [["text": .string("Examen el \(exam.string), 2 horas al día, me cuesta más Cardio.")]]],
            ["role": "model", "parts": [["text": .string(planText + "\n\n" + choice.prompt)]]],
            ["role": "user", "parts": [["text": "Preguntas tipo test"]]],
            ["role": "model", "parts": [["text": "Empezamos cuando quieras. Pídeme «hazme 10 preguntas de Cardio»."]]],
            ["role": "user", "parts": [["text": "Marca como hecha la tarea de repasar Krebs"]]],
            ["role": "model", "parts": [["text": .string(doneText)]]],
        ]
        let usage = messages.compactMap(\.usage).reduce(TokenUsage.zero, +)
        return SavedConversation(
            id: UUID(uuidString: "6A0F0C1E-0000-4000-8000-0000000002A1")!,
            updatedAt: updatedAt,
            messages: messages,
            history: history,
            undone: [],
            pending: nil,
            alwaysAllowed: nil,
            usage: usage
        )
    }
}
