import Foundation
import JotfolkCore

/// A sample conversation, added once to Jot's saved conversations, that shows what Jot can ask:
/// a short form, options to tap and a permission, with the tokens each answer used. It opens
/// from Jot's Recent list and can be continued like any other. Written in Spanish, like the
/// sample pages.
enum AssistantSamples {
    static let interactiveKey = "jotfolk.didSeedSamples.assistantQuestions.v1"

    static func seedIfNeeded(in store: ConversationStore, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: interactiveKey) else { return }
        defaults.set(true, forKey: interactiveKey)
        // Just behind the newest real conversation, so the one the person left stays on top.
        let newest = store.summaries().first?.updatedAt
        store.save(interactive(updatedAt: newest.map { $0.addingTimeInterval(-60) } ?? .now))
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
