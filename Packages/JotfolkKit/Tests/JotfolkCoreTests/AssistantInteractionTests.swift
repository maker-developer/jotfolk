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

    @Test func alwaysAllowCoversWhatItsGivenFor() {
        let allowed: Set<String> = ["update_task", "add_blocks"]
        #expect(!AssistantPermission.needsPermission(tool: "update_task", targetsOpenPage: false, alwaysAllowed: allowed))
        #expect(!AssistantPermission.needsPermission(tool: "add_blocks", targetsOpenPage: false, alwaysAllowed: allowed))
        #expect(AssistantPermission.needsPermission(tool: "trash_page", targetsOpenPage: false, alwaysAllowed: allowed))
        // The Trash isn't let through for good, only for what's left of one request.
        let trash = AssistantPermissionRequest(tool: "trash_page", action: .trashPage, target: "Notas")
        #expect(!trash.canAlwaysAllow && trash.canCoverAll)
        #expect(!AssistantPermission.needsPermission(tool: "trash_page", targetsOpenPage: false, alwaysAllowed: ["trash_page"]))
        #expect(AssistantPermissionRequest(tool: "update_task", action: .updateTask, target: "Repasar").canAlwaysAllow)
        // Their calendar has a yes of its own, kept until they turn it off.
        #expect(!AssistantPermissionRequest(tool: "their_calendar", action: .seeCalendar, target: "").canAlwaysAllow)
    }

    @Test func askingForHowItWasIsLeaveEnough() {
        for text in ["recupera lo que tenía ayer", "Vuelve a la versión de antes", "deshaz lo que hiciste", "restore the previous version"] { #expect(JotRequest.asksToBringBack(text), "\(text)") }
        for text in ["escribe el resumen", "¿qué hay en esta página?", "no la recuperes"] { #expect(!JotRequest.asksToBringBack(text), "\(text)") }
        for text in ["junta estas dos notas", "divídela por capítulos", "cambia Ana por Rosa en todo"] { #expect(JotRequest.asksToReshape(text), "\(text)") }
        #expect(!JotRequest.asksToReshape("hazme una lista de la compra"))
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

    /// What the service had already read costs a tenth and counts a tenth, as on the server.
    @Test func whatItRemembersCountsATenth() throws {
        let meta = try #require(TokenUsage(chatCompletions: ["prompt_tokens": 28_600, "completion_tokens": 100, "prompt_tokens_details": ["cached_tokens": 28_000]]))
        #expect(meta == TokenUsage(input: 28_600, output: 100, remembered: 28_000) && meta.total == 3_500 && meta.whole == 28_700)
        let claude = try #require(TokenUsage(chatCompletions: ["prompt_tokens": 10_000, "completion_tokens": 50, "jot_counted_input": 1_900]))
        #expect(claude.total == 1_950)
        #expect(TokenUsage(part: meta.part) == meta)
        // Kept before there was such a thing.
        #expect(try JSONDecoder().decode(TokenUsage.self, from: Data(#"{"input":5,"output":2}"#.utf8)).total == 7)
        #expect((meta + claude).remembered == meta.remembered + claude.remembered)
    }

    @Test func aYesSaidOutLoudIsAYes() {
        for text in ["Sí.", "Sí, dale", "Vale, hazlo", "Te o sea te apruebo.", "Claro que sí", "Ok", "No hay problema, hazlo", "Yes, go ahead", "¡Adelante!"] { #expect(SpokenAnswer.read(text) == .yes, "\(text)") }
        for text in ["No.", "Mejor no", "Para", "Para ya", "Espera", "Cancélalo", "Todavía no", "Don\u{2019}t"] { #expect(SpokenAnswer.read(text) == .no, "\(text)") }
        #expect(SpokenAnswer.read("Sí, elimínalos todos") == .all)
    }

    /// Ways of giving leave that aren't a bare yes.
    @Test func givingLeaveInOtherWordsIsAYes() {
        for text in ["Claro, te lo doy. Te doy mi permiso.", "Te doy permiso", "Tienes mi permiso, dale", "Te autorizo", "You have my permission"] {
            #expect(SpokenAnswer.read(text, isFirm: true) == .yes, "\(text)")
        }
        for text in ["Sí a todas, no me preguntes más, bórralas", "Ya te dije que sí, hazlo siempre", "Tienes permiso para tirarlas, no preguntes", "Don\u{2019}t ask me, do it"] {
            #expect(SpokenAnswer.read(text, echo: SpokenAnswer.throwing) == .all, "\(text)")
        }
        #expect(SpokenAnswer.read("No te doy permiso", isFirm: true) == nil)
        #expect(SpokenAnswer.read("No, no me preguntes más") == nil)
        // With a condition it's neither.
        for text in ["Sí, pero solo la primera", "No, solo la de ayer", "Yes, except the last one"] { #expect(SpokenAnswer.read(text) == nil, "\(text)") }
    }

    @Test func aWrittenYesCountsLikeTheButton() {
        let trash = AssistantPermissionRequest(tool: "trash_page", action: .trashPage, target: ""), post = AssistantPermissionRequest(tool: "add_comment", action: .addComment, target: "Plan")
        #expect(trash.answer(in: "si", isWritten: true) == .yes && trash.answer(in: "Bórralas todas", isWritten: false) == .all && trash.answer(in: "no", isWritten: true) == .no)
        #expect(trash.answer(in: "¿Cuál es?", isWritten: true) == nil)
        // Others will see it: out loud it takes more than a yes; written in front of its card, a yes.
        #expect(post.answer(in: "sí", isWritten: false) == nil && post.answer(in: "sí", isWritten: true) == .yes)
        #expect(AssistantPermissionRequest(tool: "use_browser", action: .openAddress, target: "x.com").answer(in: "Sí", isWritten: false) == .yes)
        #expect(AssistantPermissionRequest(tool: "use_browser", action: .webCode, target: "x.com").answer(in: "Sí", isWritten: true) == nil)
    }

    /// “Sí, y además…”: the answer is one thing and what follows another, which isn't lost.
    @Test func whatGoesWithAYesIsntLost() {
        #expect(SpokenAnswer.parts("Sí, y apúntame llamar a Ana mañana") == ("Sí,", "apúntame llamar a Ana mañana"))
        #expect(SpokenAnswer.parts("Vale, te doy el permiso, y cuando acabes mírame también qué tren sale antes para Toledo").rest == "cuando acabes mírame también qué tren sale antes para Toledo")
        for text in ["Sí", "Sí, bórralas todas y no me preguntes más", "Sí, tira la página y la carpeta", "Sí, y la otra no la toques", "Sí, y muchas gracias por todo", "Compra pan y leche para mañana"] {
            #expect(SpokenAnswer.parts(text, echo: SpokenAnswer.throwing).rest == nil, "\(text)")
        }
        let trash = AssistantPermissionRequest(tool: "trash_page", action: .trashPage, target: "Ideas")
        #expect(trash.answer(in: "Sí, bórrala, y luego busca el tren que sale antes para Toledo y dime cuánto cuesta el billete", isWritten: false) == .yes)
        #expect(trash.rest(of: "Que la tires a la papelera y apunta comprar pan") == "apunta comprar pan")
        #expect(trash.answer(in: "Sí, y la otra no la toques", isWritten: true) == nil)
    }

    @Test func wordsForAnotherAssistantArentForThisOne() {
        for text in ["Oye Siri, apaga la tele", "Hey Siri sube el volumen", "Siri, pon música", "Alexa, para", "Ok Google, ¿qué hora es?"] { #expect(SpokenAnswer.isForAnother(text), "\(text)") }
        for text in ["Busca en Google un hotel", "Apunta comprar un Alexa", "Oye, apaga el ordenador a las diez", ""] { #expect(!SpokenAnswer.isForAnother(text), "\(text)") }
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

struct WaitingOnACallTests {
    @Test func whatsSaidWhileWaitingIsntSomethingElseToDo() {
        for words in ["¿Ya?", "¿Cómo vas?", "Oye, ¿cómo va eso?", "Y qué estás haciendo", "¿Ya lo tienes?", "¿Te falta mucho todavía?", "Bueno, ¿ya está listo?", "How's it going?", "Are you done yet?"] { #expect(SpokenAnswer.waits(words) == .asks, "\(words)") }
        for words in ["Me avisas cuando ya la hayas encontrado.", "Avísame en cuanto termines", "Vale, gracias", "Ok, perfecto", "Aquí te espero", "Sí", "Let me know when you're done", "Take your time"] { #expect(SpokenAnswer.waits(words) == .nods, "\(words)") }
        for words in ["", "¿Me muestras la cesta?", "Avísame cuando llegue el tren", "Avísame cuando termines y apunta comprar pan", "Que sean de color azul", "¿Qué hora es?", "Ya que estás, mira el tiempo", "Ponlo en mi lista", "Dime qué tengo mañana"] {
            #expect(SpokenAnswer.waits(words) == nil, "\(words)")
        }
    }

    @Test func whatsBeingDoneIsToldAsItHappensAndOnlyOnce() {
        var news = CallNews()
        #expect(news.hear(nil, at: 0, stillness: 9) == nil)
        // It's still saying it's on it: it only knows.
        #expect(news.hear("Abriendo tienda.prueba", at: 1, stillness: nil) == .quietly("Abriendo tienda.prueba"))
        #expect(news.hear("Abriendo tienda.prueba", at: 1.2, stillness: 0.4) == nil)
        #expect(news.hear("Abriendo tienda.prueba…", at: 3, stillness: 1.3) == .aloud("Abriendo tienda.prueba"))
        // The same thing again isn't news, however long it lasts.
        #expect(news.hear("Abriendo tienda.prueba", at: 60, stillness: 50) == nil)
        // What follows waits a little more to be said, and is known meanwhile.
        #expect(news.hear("Buscando “cuaderno”", at: 61, stillness: 1.5) == .quietly("Buscando “cuaderno”"))
        #expect(news.hear("Buscando “cuaderno”", at: 64, stillness: 6) == .aloud("Buscando “cuaderno”"))
        // Of the same kind as the last, it waits longer than another would.
        #expect(news.hear("Buscando “cuaderno verde”", at: 69, stillness: 5) == .quietly("Buscando “cuaderno verde”"))
        #expect(news.standing == "right now, “Buscando “cuaderno verde””; before that, “Abriendo tienda.prueba”, “Buscando “cuaderno””")
    }

    @Test func aLongJobIsToldLessAndLess() {
        var news = CallNews(), times: [Double] = [], spoke = 0.0
        // A new thing every second for two minutes.
        for second in 1...120 {
            let words = ["Leyendo", "Abriendo", "Mirando"][second % 3] + " \(second)"
            if case .aloud = news.hear(words, at: Double(second), stillness: Double(second) - spoke) { times.append(Double(second)); spoke = Double(second) + 2 }
        }
        #expect((8...12).contains(times.count), "\(times)")
        #expect(zip(times, times.dropFirst()).allSatisfy { $1 - $0 >= 4 } && times.suffix(4).first.map { times.last! - $0 >= 40 } == true)
    }

    @Test func anAnswerIsToldAsItsWritten() {
        var answer = CallAnswer()
        #expect(answer.next("Ya está en la", isOver: false) == nil && !answer.hasBegun)
        #expect(answer.next("Ya está en la cesta. Son 3.5", isOver: false) == "Ya está en la cesta.")
        #expect(answer.next("Ya está en la cesta. Son 3.50 euros", isOver: false) == nil)
        #expect(answer.next("Ya está en la cesta. Son 3.50 euros. ¿Lo pido?", isOver: true) == "Son 3.50 euros. ¿Lo pido?")
        #expect(answer.next("Ya está en la cesta. Son 3.50 euros. ¿Lo pido?", isOver: true) == nil)
        // Talked over, the rest isn't said; before its first word it is.
        var other = CallAnswer()
        other.cut()
        #expect(other.next("Uno. Dos. Tres", isOver: false) == "Uno. Dos.")
        other.cut()
        #expect(other.next("Uno. Dos. Tres.", isOver: true) == nil)
        // A long one stops being read.
        var long = CallAnswer()
        let text = (1...40).map { "Esta es la frase número \($0) de una respuesta larga." }.joined(separator: " ")
        #expect((long.next(text, isOver: true)?.count ?? 0) < 500 && long.next(text, isOver: true) == nil)
    }
}

struct AnswerWordsTests {
    @Test func whatsSaidOnTheWayGivesPlaceToTheAnswer() {
        var words = AnswerWords()
        words.goOn("Voy a mirar tus notas.")
        #expect(words.live() == "Voy a mirar tus notas." && words.live("Ahora") == "Ahora")
        words.goOn("Encontré dos páginas. Las leo.")
        #expect(words.live() == "Encontré dos páginas. Las leo.")
        #expect(words.ended(with: "Tienes el examen el martes.") == "Tienes el examen el martes.")
        // It ended without a word more: what it said last is what there is.
        #expect(words.ended() == "Encontré dos páginas. Las leo." && AnswerWords().ended() == "")
    }

    @Test func whatIsPartOfTheAnswerStays() {
        var words = AnswerWords()
        let list = "Esto hay:\n- Pan\n- Leche\n- Huevos"
        words.goOn(list)
        words.goOn("Lo apunto.")
        #expect(words.live() == list + "\n\nLo apunto.")
        #expect(words.ended(with: "Apuntado en Compras.") == list + "\n\nApuntado en Compras.")
        // Said whole again, it isn't there twice.
        #expect(words.ended(with: list + "\n\nApuntado.") == list + "\n\nApuntado." && words.ended(with: "- Leche") == list)
        for text in ["# Título", "1. Uno", "| a | b |", String(repeating: "Largo. ", count: 60), "Uno\nDos\nTres"] { #expect(!AnswerWords.isPassing(text), "\(text.prefix(12))") }
        #expect(AnswerWords.isPassing("Listo.\n\nAhora la segunda."))
    }

    @Test func whatWasCutGoesOnFromThere() {
        var words = AnswerWords()
        words.keep("Las causas son tres, y la última", isCut: true)
        #expect(words.live("es la") == "Las causas son tres, y la última es la")
        #expect(words.ended(with: "es la más rara.") == "Las causas son tres, y la última es la más rara.")
        #expect(words.ended(with: "Y ya está.") == "Las causas son tres, y la última\n\nY ya está.")
    }
}
