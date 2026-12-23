import Foundation
import Testing
@testable import JotfolkCore

struct AssistantQuestionTests {
    @Test func readsAChoiceAndCleansItsOptions() throws {
        let question = try #require(AssistantQuestion(tool: "ask_choice", args: [
            "question": "  ¿Qué tema repasamos?  ",
            "options": ["Tema 3", " tema 3 ", "", "Tema 4", ["label": "Tema 5"]],
        ]))
        #expect(question.style == .choice)
        #expect(question.prompt == "¿Qué tema repasamos?")
        #expect(question.options == ["Tema 3", "Tema 4", "Tema 5"])
        #expect(question.allowsMultiple == false)
    }

    @Test func readsDetailsAndTheRecommendedOption() throws {
        let listed = try #require(AssistantQuestion(tool: "ask_choice", args: [
            "question": "¿Qué tipo de test?",
            "options": ["Rápido", "Completo", "Biología", "Biologia"],
            "details": ["5 preguntas", "15 preguntas", ""],
            "recommended": "completo",
        ]))
        #expect(listed.options == ["Rápido", "Completo", "Biología"])
        #expect(listed.detail(of: "Rápido") == "5 preguntas")
        #expect(listed.detail(of: "Biología") == nil)
        #expect(listed.recommended == "Completo")

        let inside = try #require(AssistantQuestion(tool: "ask_choice", args: [
            "question": "¿Cuál?",
            "options": [["label": "A", "detail": "La primera"], ["text": "B", "recommended": true]],
        ]))
        #expect(inside.options == ["A", "B"])
        #expect(inside.detail(of: "A") == "La primera")
        #expect(inside.recommended == "B")

        let byPlace = try #require(AssistantQuestion(tool: "ask_choice", args: ["question": "¿Cuál?", "options": ["A", "B"], "recommended": 2]))
        #expect(byPlace.recommended == "B")
        #expect(byPlace.optionDetails == nil)
    }

    @Test func refusesAQuestionWithoutWordsOrOptions() {
        #expect(AssistantQuestion(tool: "ask_choice", args: ["question": "", "options": ["A"]]) == nil)
        #expect(AssistantQuestion(tool: "ask_choice", args: ["question": "¿Cuál?", "options": []]) == nil)
        #expect(AssistantQuestion(tool: "ask_form", args: ["question": "Datos", "fields": [["label": " "]]]) == nil)
        #expect(AssistantQuestion(tool: "search_notes", args: ["question": "¿Cuál?", "options": ["A"]]) == nil)
    }

    @Test func keepsAtMostEightOptions() throws {
        let options: [JSONValue] = (1...12).map { .string("Opción \($0)") }
        let question = try #require(AssistantQuestion(tool: "ask_choice", args: ["question": "¿Cuál?", "options": .array(options)]))
        #expect(question.options.count == 8)
    }

    @Test func readsAFormWithLooseFieldTypes() throws {
        let question = try #require(AssistantQuestion(tool: "ask_form", args: [
            "question": "Preparemos tu examen",
            "fields": [
                ["label": "Asignatura", "type": "string", "required": true],
                ["label": "Día del examen", "type": "date", "default": "2026-12-18"],
                ["label": "Hora", "type": "time", "default": "9 de la mañana"],
                ["label": "Preguntas", "type": "integer", "default": "10"],
                ["label": "Tipo", "type": "select", "options": ["Test", "Respuesta corta"]],
                ["label": "Notas", "type": "textarea"],
                ["label": "Asignatura", "type": "choice"],
            ],
            "submit": "Empezar",
        ]))
        #expect(question.style == .form)
        #expect(question.submitLabel == "Empezar")
        #expect(question.fields.map(\.id) == ["asignatura", "dia_del_examen", "hora", "preguntas", "tipo", "notas", "asignatura_2"])
        #expect(question.fields.map(\.kind) == [.text, .date, .time, .number, .choice, .longText, .text])
        #expect(question.fields[0].isRequired)
        #expect(question.fields[1].initial == "2026-12-18")
        // A starting value that doesn't fit its field is dropped.
        #expect(question.fields[2].initial == "")
        #expect(question.fields[3].initial == "10")
        #expect(question.fields[4].options == ["Test", "Respuesta corta"])
    }

    @Test func findsMissingAndInvalidValues() throws {
        let question = AssistantQuestion(style: .form, prompt: "Examen", fields: [
            .init(id: "subject", label: "Asignatura", isRequired: true),
            .init(id: "count", label: "Preguntas", kind: .number),
            .init(id: "day", label: "Día", kind: .date),
            .init(id: "kind", label: "Tipo", kind: .choice, options: ["Test"]),
        ])
        let problems = question.problems(in: ["subject": "  ", "count": "diez", "day": "2026-12-18", "kind": "Otro"])
        #expect(problems.map(\.id) == ["subject", "count", "kind"])
        #expect(question.problems(in: ["subject": "Fisiología", "count": "7,5"]).isEmpty)
    }

    @Test func answersGoBackInTheirOwnForms() throws {
        let form = AssistantQuestion(style: .form, prompt: "Examen", fields: [
            .init(id: "subject", label: "Asignatura"),
            .init(id: "count", label: "Preguntas", kind: .number),
            .init(id: "day", label: "Día", kind: .date),
        ])
        let values = form.response(for: .values(["subject": " Fisiología ", "count": "12", "day": "", "extra": "x"]))
        #expect(values == ["values": ["subject": "Fisiología", "count": 12]])

        let single = AssistantQuestion(style: .choice, prompt: "¿Cuál?", options: ["A", "B"])
        #expect(single.response(for: .selected(["B"])) == ["selected": "B"])
        let multiple = AssistantQuestion(style: .choice, prompt: "¿Cuáles?", options: ["A", "B"], allowsMultiple: true)
        #expect(multiple.response(for: .selected(["A", "B"])) == ["selected": ["A", "B"]])

        #expect(single.response(for: .typed("Ninguna"))["reply"] == "Ninguna")
        #expect(single.response(for: .dismissed)["dismissed"] == true)
    }

    @Test func survivesBeingSaved() throws {
        let question = try #require(AssistantQuestion(tool: "ask_form", args: [
            "question": "Datos", "fields": [["label": "Día", "type": "date"]],
        ]))
        let request = AssistantRequest.question(question)
        let data = try JSONEncoder().encode(request)
        #expect(try JSONDecoder().decode(AssistantRequest.self, from: data) == request)
    }
}

struct AssistantPermissionTests {
    @Test func onlyChangesAsk() {
        for tool in ["search_notes", "read_page", "list_tasks", "ask_choice", "ask_form", "create_page", "create_task"] {
            #expect(!AssistantPermission.needsPermission(tool: tool, targetsOpenPage: false, alwaysAllowed: []))
        }
        #expect(AssistantPermission.needsPermission(tool: "update_task", targetsOpenPage: true, alwaysAllowed: []))
        #expect(AssistantPermission.needsPermission(tool: "trash_page", targetsOpenPage: true, alwaysAllowed: []))
        // Another folder can be one that others see.
        #expect(AssistantPermission.needsPermission(tool: "move_page", targetsOpenPage: true, alwaysAllowed: []))
        #expect(AssistantPermission.needsPermission(tool: "place_page", targetsOpenPage: true, alwaysAllowed: []))
        // A name is undone from its card.
        #expect(!AssistantPermission.needsPermission(tool: "rename_page", targetsOpenPage: false, alwaysAllowed: []))
        // An unknown tool counts as a change.
        #expect(AssistantPermission.needsPermission(tool: "paint_the_house", targetsOpenPage: true, alwaysAllowed: []))
    }

    @Test func addingToTheOpenPageGoesAhead() {
        #expect(!AssistantPermission.needsPermission(tool: "add_blocks", targetsOpenPage: true, alwaysAllowed: []))
        #expect(AssistantPermission.needsPermission(tool: "add_blocks", targetsOpenPage: false, alwaysAllowed: []))
    }

    @Test func alwaysAllowCoversChangesButNeverTheTrash() {
        let allowed: Set<String> = ["update_task", "add_blocks", "trash_page"]
        #expect(!AssistantPermission.needsPermission(tool: "update_task", targetsOpenPage: false, alwaysAllowed: allowed))
        #expect(!AssistantPermission.needsPermission(tool: "add_blocks", targetsOpenPage: false, alwaysAllowed: allowed))
        #expect(AssistantPermission.needsPermission(tool: "trash_page", targetsOpenPage: false, alwaysAllowed: allowed))
        #expect(!AssistantPermissionRequest(tool: "trash_page", action: .trashPage, target: "Notas").canAlwaysAllow)
        #expect(AssistantPermissionRequest(tool: "update_task", action: .updateTask, target: "Repasar").canAlwaysAllow)
    }

    @Test func declinedSaysNothingChanged() {
        #expect(AssistantPermission.declined()["declined"] == true)
        #expect(AssistantPermission.declined(reply: "Mejor el viernes")["reply"] == "Mejor el viernes")
    }
}

struct TokenUsageTests {
    @Test func readsGeminiUsage() {
        let usage = TokenUsage(gemini: ["promptTokenCount": 1200, "candidatesTokenCount": 80, "thoughtsTokenCount": 40, "totalTokenCount": 1320])
        #expect(usage == TokenUsage(input: 1200, output: 120))
        #expect(usage?.total == 1320)
        #expect(TokenUsage(gemini: [:]) == nil)
        #expect(TokenUsage(gemini: nil) == nil)
    }

    @Test func readsChatCompletionsUsage() {
        #expect(TokenUsage(chatCompletions: ["prompt_tokens": 900, "completion_tokens": 60, "total_tokens": 960]) == TokenUsage(input: 900, output: 60))
        #expect(TokenUsage(chatCompletions: .null) == nil)
    }

    @Test func travelsAsAPartTheTurnIgnores() {
        let usage = TokenUsage(input: 10, output: 5)
        #expect(TokenUsage(part: usage.part) == usage)
        #expect(TokenUsage(part: ["text": "Hola"]) == nil)
        var turn = StreamedTurn()
        turn.add(["text": "Hola"])
        turn.add(usage.part)
        #expect(turn.parts == [["text": "Hola"]])
    }

    @Test func readerKeepsTheLastReportedUsage() {
        var reader = ChatCompletions.Reader()
        _ = reader.read(["choices": [["delta": ["content": "Hola"]]], "usage": .null])
        #expect(reader.usage == nil)
        _ = reader.read(["choices": [["delta": [:], "finish_reason": "stop"]]])
        _ = reader.read(["choices": [], "usage": ["prompt_tokens": 50, "completion_tokens": 7]])
        #expect(reader.usage == TokenUsage(input: 50, output: 7))

        var groq = ChatCompletions.Reader()
        _ = groq.read(["choices": [["delta": [:], "finish_reason": "stop"]], "x_groq": ["usage": ["prompt_tokens": 30, "completion_tokens": 3]]])
        #expect(groq.usage == TokenUsage(input: 30, output: 3))
    }

    @Test func ledgerAddsUpDaysAndForgetsOldOnes() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let today = DueDay(year: 2026, month: 12, day: 12)
        var ledger = UsageLedger()
        ledger.add(TokenUsage(input: 100, output: 10), service: "gemini", on: today, calendar: calendar)
        ledger.add(TokenUsage(input: 50, output: 5), service: "groq", on: today, calendar: calendar)
        ledger.add(TokenUsage(input: 1, output: 1), service: "gemini", on: today, calendar: calendar)
        ledger.add(TokenUsage(input: 200, output: 20), service: "gemini", on: today.adding(days: -3, calendar: calendar), calendar: calendar)
        ledger.add(TokenUsage(input: 999, output: 9), service: "gemini", on: today.adding(days: -10, calendar: calendar), calendar: calendar)

        #expect(ledger.total(on: today) == TokenUsage(input: 151, output: 16))
        #expect(ledger.total(days: 7, endingOn: today, calendar: calendar) == TokenUsage(input: 351, output: 36))
        #expect(ledger.services(on: today).map(\.service) == ["gemini", "groq"])

        // Five weeks later, only the newest day is left.
        let later = today.adding(days: 40, calendar: calendar)
        ledger.add(TokenUsage(input: 1, output: 0), service: "gemini", on: later, calendar: calendar)
        #expect(ledger.days.keys.sorted() == [later.string])
    }

    @Test func aYesSaidOutLoudIsAYes() {
        for text in ["Sí.", "Sí, dale", "Vale, hazlo", "Te o sea te apruebo.", "Claro que sí", "Ok", "No hay problema, hazlo", "Yes, go ahead", "¡Adelante!"] { #expect(SpokenAnswer.read(text) == .yes, "\(text)") }
        for text in ["No.", "Mejor no", "Espera", "Cancélalo", "Todavía no", "Don\u{2019}t"] { #expect(SpokenAnswer.read(text) == .no, "\(text)") }
        #expect(SpokenAnswer.read("Sí, elimínalos todos") == .all)
    }

    @Test func whatIsntClearIsNeither() {
        for text in ["", "¿Sí?", "No, bueno, sí", "¿Y eso qué borra?", "Hola", "Mm", "Oye y mañana qué tengo", "Que lo pases a la papelera",
                     "Pues mira si te soy sincero yo lo que quería era que me contaras un poco más de todo eso antes"] { #expect(SpokenAnswer.read(text) == nil, "\(text)") }
    }

    @Test func sayingBackWhatWasAskedIsAYes() {
        #expect(SpokenAnswer.read("Que lo pases a la papelera.", echo: SpokenAnswer.throwing) == .yes)
        #expect(SpokenAnswer.read("Que no la borres", echo: SpokenAnswer.throwing) == nil)
        #expect(SpokenAnswer.read("¿A la papelera?", echo: SpokenAnswer.throwing) == nil)
        // Where it takes a firm yes, that isn't one.
        #expect(SpokenAnswer.read("Bórralo", isFirm: true, echo: SpokenAnswer.throwing) == nil)
    }

    @Test func whatCantBeUndoneTakesAFirmYes() {
        #expect(SpokenAnswer.read("Ok", isFirm: true) == nil)
        #expect(SpokenAnswer.read("Sí", isFirm: true) == nil)
        #expect(SpokenAnswer.read("Sí, confirmo", isFirm: true) == .yes)
        #expect(SpokenAnswer.read("Te apruebo", isFirm: true) == .yes)
        #expect(SpokenAnswer.read("No confirmo", isFirm: true) == nil)
        #expect(SpokenAnswer.read("No", isFirm: true) == .no)
        #expect(SpokenAnswer.saysDone("Listo, ya está") && !SpokenAnswer.saysDone("No está listo") && !SpokenAnswer.saysDone("¿Listo?"))
    }

    @Test func theCallEndsOnlyWhenTheyClearlyAskForIt() {
        for words in ["Cuelga", "Vale, ya puedes colgar", "Bueno, eso es todo, cuelga tú", "¿Puedes colgar?", "Quiero que cuelgues ya, gracias", "Okay, you can hang up now"] { #expect(SpokenAnswer.asksToHangUp(words), "\(words)") }
        for words in ["", "Cuelga el cuadro en la lista", "No cuelgues todavía", "Apunta colgar las cortinas", "Vale, gracias", "What's up"] { #expect(!SpokenAnswer.asksToHangUp(words), "\(words)") }
        for words in ["Hecho, que descanses. Cuelgo.", "¡Hasta luego! ¡Cuelgo!", "Talk soon. Hanging up."] { #expect(SpokenAnswer.hangsUp(words), "\(words)") }
        for words in ["¿Cuelgo?", "Cuelgo el cuadro en tu lista.", "Voy con ello."] { #expect(!SpokenAnswer.hangsUp(words), "\(words)") }
        #expect(SpokenAnswer.isGoodbye("Chao, gracias") && !SpokenAnswer.isGoodbye("Espera, apunta leche") && !SpokenAnswer.isGoodbye(""))
    }

    @Test func onlyWordsThatAskForItStopTheWork() {
        for words in ["Para", "Detente ya, por favor", "para eso", "No sigas", "Cancela lo que estás haciendo", "Stop it please"] { #expect(SpokenAnswer.stop(words) == .only, "\(words)") }
        for words in ["Para, mejor hazlo en azul", "No, para y busca otro hotel", "Olvídalo, haz la lista", "Cancela eso, y dime la hora"] { #expect(SpokenAnswer.stop(words) == .forThis, "\(words)") }
        for words in ["", "Para mañana compra pan", "para el informe usa azul", "Cancela la cita del martes", "Ponle un título mejor", "Y luego añade una foto", "Vale, gracias", "Deja la ropa en la lavandería"] { #expect(SpokenAnswer.stop(words) == nil, "\(words)") }
    }
}
