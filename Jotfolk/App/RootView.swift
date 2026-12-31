import SwiftUI
import SwiftData
#if os(iOS)
import CoreSpotlight
#endif
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Tabs on iPhone; sidebar plus detail on iPad and Mac.
struct RootView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @State private var celebration: UUID?
    @State private var fileFailed = false
    @State private var joinFailure: String?
    // The account's week start (Account › Settings › General): calendars, timelines and date
    // pickers all read it from the environment.
    @AppStorage(Preferences.Key.weekStart) private var weekStart = WeekStart.system

    private var usesTabs: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var layout: some View {
        Group {
            #if os(iOS)
            if usesTabs {
                AppTabs()
            } else {
                AppSplitView()
            }
            #else
            AppSplitView()
            #endif
        }
        // Icons and bar buttons are ink, like the line drawings they are; blue is kept for
        // what says "on" or "go": switches and the prominent buttons, which ask for it.
        .tint(Theme.ink)
        .environment(\.calendar, weekStart.applied(to: .current))
        // ⌘K: jump anywhere (Mac and iPad with a keyboard).
        .overlay {
            if appModel.isQuickOpenPresented {
                QuickOpen()
                    .transition(AnyTransition.opacity.combined(with: .scale(scale: 0.98, anchor: .top)).jfMotion())
            }
        }
        .animation(Theme.Motion.quick, value: appModel.isQuickOpenPresented)
        .overlay {
            if let celebration {
                DayDoneCelebration()
                    .id(celebration)
                    .transition(.opacity)
            }
        }
        .overlay { HeldLayers(appModel: appModel) }
        #if os(iOS)
        .overlay { BrowserLayer() }
        .overlay { MeetingPill() }
        .overlay { CallLayer() }
        #endif
    }

    var body: some View {
        layout
        .onReceive(NotificationCenter.default.publisher(for: .jotDayDone)) { _ in
            let id = UUID()
            withAnimation(Theme.Motion.standard) { celebration = id }
            Task {
                try? await Task.sleep(for: .seconds(3.4))
                if celebration == id { withAnimation(Theme.Motion.gentle) { celebration = nil } }
            }
        }
        .onAppear {
            appModel.usesTabs = usesTabs
            AgentsStore.shared.stage = appModel.stage
            openPendingPage()
            #if DEBUG
            openForScreenshots()
            #endif
        }
        .onChange(of: usesTabs) { appModel.usesTabs = usesTabs }
        .onChange(of: appModel.pendingPageID) { openPendingPage() }
        // A link to a shared page (jotfolk://share/<token>): join it and open it.
        .onOpenURL { url in
            // A page an AI app cited (`jotfolk://page/<id>`, see Connect AI).
            if let id = AIConnectionsAPI.pageID(in: url) {
                appModel.pendingPageID = id
                return
            }
            // The call, tapped in the Dynamic Island or on the Lock Screen.
            if url.scheme == "jotfolk", url.host() == "call" {
                if JotCall.shared.isOn {
                    appModel.openJot()
                    appModel.openAgentID = JotCall.shared.who == AgentStage.jot ? nil : JotCall.shared.who
                }
                return
            }
            // A file of Word, PowerPoint or Excel, handed over from another app.
            if url.isFileURL {
                Task {
                    do { appModel.open(try await OfficeFiles.open(url, in: modelContext)) } catch { fileFailed = true }
                }
                return
            }
            guard let token = SharingAPI.token(in: url) else { return }
            Task { joinFailure = await SharingClient.join(token: token, appModel: appModel) }
        }
        #if os(iOS)
        // A page found in the iPhone's own search, or the search itself, to go on with it here.
        .onContinueUserActivity(CSSearchableItemActionType) { appModel.pendingPageID = PhoneSearch.page(in: $0) }
        .onContinueUserActivity(CSQueryContinuationActionType) { if let words = PhoneSearch.words(in: $0) { appModel.look(for: words) } }
        #endif
        .alert("That file couldn't be read", isPresented: $fileFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Jotfolk opens files of Word (.docx), PowerPoint (.pptx) and Excel (.xlsx).")
        }
        .alert("Couldn't open the shared page", isPresented: Binding(get: { joinFailure != nil }, set: { if !$0 { joinFailure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(joinFailure ?? "")
        }
        .onChange(of: appModel.newPageRequest) {
            let page = PageRepository(context: modelContext).createPage()
            appModel.open(page)
        }
    }

    #if DEBUG
    private func openForScreenshots() {
        // For screenshots from the command line: `-openJot` opens Jot, `-openJot 1` also opens
        // its newest saved conversation.
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-dumpAppTools") { JotScript.dumpAppTools() }
        // Saves a web page the way save_link does and opens it: `-saveLink <url>`.
        if let index = arguments.firstIndex(of: "-saveLink"), index + 1 < arguments.count {
            let address = arguments[index + 1]
            Task {
                switch await LinkReader.read(address) {
                case .success(let article):
                    let repository = PageRepository(context: modelContext)
                    let outcome = AssistantTools(repository: repository).run("save_link", ["url": .string(address), "clip": LinkReader.clip(article)])
                    try? modelContext.save()
                    print("SAVELINK page=\(outcome.response["created_page_id"]?.stringValue ?? "-") blocks=\(outcome.response["blocks"].map { "\($0)" } ?? "-") error=\(outcome.response["error"]?.stringValue ?? "-") note=\(outcome.response["note"]?.stringValue ?? "-")")
                    if let id = outcome.response["created_page_id"]?.stringValue.flatMap(UUID.init(uuidString:)), let page = repository.page(with: id) {
                        appModel.open(page)
                    }
                case .failure(let failure):
                    print("SAVELINK FAIL \(failure.message)")
                }
            }
        }
        // Reads web pages and prints what the assistant would get: `-readLink <url> [<url>…]`.
        if let index = arguments.firstIndex(of: "-readLink") {
            let addresses = arguments[(index + 1)...].prefix { !$0.hasPrefix("-") }
            Task.detached {
                for address in addresses {
                    switch await LinkReader.read(address) {
                    case .success(let article):
                        let specs = article.blockSpecs()
                        print("READLINK OK \(address)\n  title: \(article.title)\n  site: \(article.siteName)\n  elements: \(article.elements.count) chars: \(article.characterCount) parts: \(article.parts().count) blocks: \(specs.specs.count) thin: \(article.isThin)\n---\n\(String(article.markdown().prefix(1800)))\n=====")
                    case .failure(let failure):
                        print("READLINK FAIL \(address): \(failure.message)")
                    }
                }
            }
        }
        // Searches the web and prints what the assistant would get: `-search "<words>" ["<words>"…]`.
        if let index = arguments.firstIndex(of: "-search") {
            let queries = arguments[(index + 1)...].prefix { !$0.hasPrefix("-") }
            Task {
                for query in queries {
                    let start = Date.now, search = await AssistantWeb.search(query), text = String(decoding: (try? search.response.data()) ?? Data(), as: UTF8.self)
                    print("SEARCH \(query) · \(String(format: "%.1f", Date.now.timeIntervalSince(start))) s · \(text.count) letters · \(search.sources.map(\.title))\n\(text)\n=====")
                }
            }
        }
        if let index = arguments.firstIndex(of: "-openJot") {
            let assistant = appModel.assistant
            switch index + 1 < arguments.count ? arguments[index + 1] : "" {
            case "hands":
                // An agent using the app, as the server would ask, on the sample pages.
                Task {
                    await AgentsStore.shared.refresh()
                    guard let agent = AgentsStore.shared.agents.first else { return }
                    try? await Task.sleep(for: .seconds(1))
                    let run = UUID(), stage = appModel.stage
                    @MainActor func ask(_ id: Int, _ tool: String, _ args: JSONValue) async -> JSONValue {
                        guard let detail = try? args.data(), let step = AgentStep(row: ["id": .number(Double(id)), "kind": "question", "tool": .string("app." + tool), "subject": args["title"] ?? args["text"] ?? .null,
                                                                                        "detail": .string(String(decoding: detail, as: UTF8.self))]) else { return .null }
                        stage.say(agent.id, AgentText.line(step) ?? "")
                        guard case .answer(let said) = await AgentHands.shared.perform(step, of: agent, run: run, granted: true, stage: stage) else { return "asks" }
                        print("HANDS \(tool) \(String(String(decoding: (try? said.data()) ?? Data(), as: UTF8.self).prefix(300)))")
                        return said
                    }
                    print("HANDS where: " + AppSense.describe(appModel, PageRepository(context: modelContext)))
                    stage.begin(agent.id, name: agent.name, look: agent.look, line: "")
                    let folder = await ask(1, "make_folder", ["title": "Viaje a Lisboa", "color": "sea"])
                    _ = await ask(2, "create_database", ["title": "Sitios", "parent": folder["page_id"] ?? folder["created_page_id"] ?? .null, "properties": [["name": "Barrio", "type": "text"]], "rows": [["title": "Torre de Belém"], ["title": "Alfama"]]])
                    _ = await ask(3, "create_task", ["text": "Reservar el hotel", "due": .string(DueDay.today().adding(days: 2).string)])
                    stage.end(agent.id, .done, "Todo listo para Lisboa", stays: true)
                }
            case "agent":
                // An agent at work whose steps don't say where: it has no spot to stand on.
                Task {
                    await AgentsStore.shared.refresh()
                    guard let agent = AgentsStore.shared.agents.first, let run = AgentsStore.shared.latest[agent.id] else { return }
                    AgentsStore.shared.lead(agent, run: run.id, on: appModel.stage)
                    try? await Task.sleep(for: .seconds(6))
                    appModel.openAgent(agent.id)
                    try? await Task.sleep(for: .seconds(6))
                    appModel.tab = .projects
                    appModel.stage.forget(agent.id)
                }
            case "agents":
                // An agent's thread: the one at work, or the one that finished with -agentDone.
                Task {
                    await AgentsStore.shared.refresh()
                    let agents = AgentsStore.shared.agents, isDone = ProcessInfo.processInfo.arguments.contains("-agentDone")
                    if agents.count > 2 { appModel.openAgent(agents[ProcessInfo.processInfo.arguments.contains("-agentQuiz") ? 2 : isDone ? 1 : 0].id) }
                    if ProcessInfo.processInfo.arguments.contains("-queue") { AgentsStore.shared.queue("Y ponle un título mejor", for: agents[0].id) }
                }
            case "run":
                if let at = arguments.firstIndex(of: "-touchAfter"), at + 1 < arguments.count, let seconds = Double(arguments[at + 1]) {
                    Task {
                        try? await Task.sleep(for: .seconds(seconds))
                        if arguments.contains("-touchDrop") { appModel.stage.stay(); appModel.openJot() } else { appModel.stage.touched(at: CGPoint(x: 200, y: 300)) }
                        print("TOUCH follows=\(appModel.stage.isFollowing)")
                        for _ in 0..<12 { try? await Task.sleep(for: .milliseconds(500)); print("TOUCH follows=\(appModel.stage.isFollowing) \(appModel.stage.strip.map { "\($0.state)" } ?? "-")") }
                    }
                }
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    assistant.send(JotScript.question, openPageID: nil, context: modelContext)
                }
            case "review":
                let repository = PageRepository(context: modelContext)
                if let root = repository.livePages().first(where: { $0.title == "Calculadora" && repository.isProjectRoot($0) }) {
                    assistant.debugShowProjectReview(root: root, repository: repository)
                }
            case "choice":
                assistant.debugShow(.question(AssistantQuestion(style: .choice, prompt: "¿Cómo quieres repasar hoy?",
                                                                options: ["Preguntas tipo test", "Tarjetas", "Resumen corto"],
                                                                recommended: "Preguntas tipo test")))
            case "form":
                assistant.debugShow(.question(AssistantQuestion(style: .form, prompt: "¿Cuándo es el examen?", fields: [
                    .init(id: "day", label: "Fecha del examen", kind: .date, isRequired: true),
                    .init(id: "hours", label: "Horas de estudio al día", kind: .number, placeholder: "2"),
                ])))
            case "web":
                assistant.debugShowWebAndPicture()
            case "link":
                // The saved page is real when `-saveLink` ran first; else the card is left out.
                let saved = PageRepository(context: modelContext).livePages().first { $0.title == "Diabetes" }
                assistant.debugShowLink(savedPage: saved.map { ($0.uuid, $0.title, $0.orderedBlocks.count) })
            case "permission":
                assistant.debugShow(.permission(AssistantPermissionRequest(tool: "edit_block", action: .editPage, target: "Fisiología · Tema 3")))
            case "trash":
                assistant.debugShow(.permission(AssistantPermissionRequest(tool: "trash_page", action: .trashPage, target: "Borrador viejo", count: 2)))
            case "quiz":
                assistant.debugShow(.quiz(StudyQuiz(title: "Ciclo cardíaco", questions: [
                    .init(id: 1, kind: .multipleChoice, prompt: "¿Qué produce el primer ruido cardíaco (R1)?",
                          options: ["El cierre de las semilunares", "El cierre de mitral y tricúspide", "El llenado rápido"],
                          answer: "El cierre de mitral y tricúspide", explanation: "R1 marca el inicio de la sístole."),
                    .init(id: 2, kind: .trueFalse, prompt: "Un ciclo dura unos 0,8 s a 75 lpm.", answer: "true"),
                ])))
            default:
                break
            }
            appModel.openJot()
        }
        // `-tab calendar|projects|jot|account` and `-openPage <title>`: any screen, for
        // screenshots of the whole app.
        if let index = arguments.firstIndex(of: "-tab"), index + 1 < arguments.count {
            switch arguments[index + 1] {
            case "calendar", "today": appModel.go(to: .calendar)
            case "projects", "pages": appModel.go(to: .library)
            case "jot": if appModel.usesTabs { appModel.tab = .jot } else { appModel.openJot() }
            case "account": appModel.tab = .account
            default: break
            }
        }
        if let index = arguments.firstIndex(of: "-openPage"), index + 1 < arguments.count {
            let title = arguments[index + 1]
            if let page = PageRepository(context: modelContext).livePages().first(where: { $0.title == title }) {
                appModel.open(page)
            }
        }
        // `-sharedWithMe <title>`: as if that page were someone else's, shared with this account.
        if let index = arguments.firstIndex(of: "-sharedWithMe"), index + 1 < arguments.count,
           let page = PageRepository(context: modelContext).livePages().first(where: { $0.title == arguments[index + 1] }) {
            AccountSpaces.shared.current?.sync.pretendSharedWithMe(page)
        }
        MeetingDemo.open(in: modelContext, appModel)
        // `-list [sections|plain|new]`: a list on screen, made for the picture.
        if let index = arguments.firstIndex(of: "-list") {
            let kind = index + 1 < arguments.count ? arguments[index + 1] : "plain", repository = PageRepository(context: modelContext)
            let list = repository.createPage(title: kind == "new" ? "" : kind == "sections" ? "Compra de la semana" : "Mudanza", icon: Glyph.listTodo.rawValue)
            repository.appendBlock(to: list, type: .todo)
            if kind == "sections" {
                repository.add(Checklist.lines("# Fruta\nPlátanos\nPeras conferencia\n- [x] Uvas\n# Nevera\nLeche sin lactosa\n- [x] Yogures\nQueso fresco\n# Limpieza\nJabón de manos"), to: list)
            } else if kind != "new" {
                let made = repository.add(Checklist.lines("Reservar la furgoneta\nCambiar la dirección del banco y del seguro del coche antes de que llegue el recibo\nEmpaquetar la cocina\nVasos y platos\nOllas\nAvisar al portero\n- [x] Firmar el contrato\n- [x] Pedir cajas"), to: list)
                repository.setDue(made[0], .today()); repository.setReminder(made[0], ReminderTime(hour: 9)); repository.setPriority(made[0], .high)
                repository.setDue(made[1], .today().adding(days: -1))
                repository.setIndent(made[3], 1); repository.setIndent(made[4], 1)
                repository.setRepeat(made[5], .weekly(weekday: 2))
            }
            appModel.open(list)
        }
        #if os(iOS)
        // `-guest photo|pdf|link|words|text|docx`: as if it had been dropped from another app on what's on screen.
        if let index = arguments.firstIndex(of: "-guest"), index + 1 < arguments.count {
            Task {
                try? await Task.sleep(for: .seconds(2.5))
                let middle = CGPoint(x: 200, y: 400)
                guard let landing = appModel.landing(at: middle) else { return }
                var place = Traveller.Place(landing: landing, drop: appModel.dayLanding ?? DayDrop(day: appModel.calendar.day))
                if case .page(let id) = landing, let page = PageRepository(context: modelContext).page(with: id) { place.line = CarryLine(page: id, after: page.orderedBlocks.first?.uuid, frame: .zero) }
                if case .shelf(let id) = landing { place.folder = id }
                appModel.take(Guest.samples(arguments[index + 1]), at: place, modelContext)
            }
        }
        #endif
        if arguments.contains("-oldThread") { appModel.assistant.debugOldThread() }
        // `-project web|swiftUIApp|python|empty`: a new project on screen.
        if let index = arguments.firstIndex(of: "-project"), index + 1 < arguments.count, let template = ProjectTemplate(rawValue: arguments[index + 1]) {
            let repository = PageRepository(context: modelContext), made = repository.createProject(from: template, named: "")
            // `-projectNotes`: with something written about it; `-projectMixed`: a page of notes that has files too.
            if arguments.contains("-projectNotes") || arguments.contains("-projectMixed") {
                repository.appendBlock(to: made, type: .paragraph, text: "Para el cumpleaños de Lucía: que se vea bien en el móvil y se pueda compartir.")
                repository.refreshPlainText(of: made)
            }
            if arguments.contains("-projectMixed") { made.icon = nil }
            // `-projectFolder`: one of its folders.
            // `-webKind app|article|tabs|dark`: the page as a full-screen app, a long read, or with bars of its own.
            if let index = arguments.firstIndex(of: "-webKind"), index + 1 < arguments.count, let html = WebSamples.pages[arguments[index + 1]] {
                _ = try? repository.writeFile(at: "index.html", text: html, in: made)
                if arguments[index + 1] == "tabs" { _ = try? repository.writeFile(at: "ajustes.html", text: html, in: made) }
            }
            let folder = arguments.contains("-projectFolder") ? repository.projectTree(made).first(where: \.isFolder)?.page : nil
            appModel.open(folder ?? made)
        }
        // `-dayDone`: the last task of the day, just done.
        if arguments.contains("-dayDone") { Task { try? await Task.sleep(for: .seconds(2)); NotificationCenter.default.post(name: .jotDayDone, object: nil) } }
        // `-quickOpen [text]`: Quick Open (⌘K), with that text typed.
        if let index = arguments.firstIndex(of: "-quickOpen") {
            QuickOpen.debugQuery = index + 1 < arguments.count ? arguments[index + 1] : ""
            appModel.isQuickOpenPresented = true
        }
        // `-openTrash`: the trash.
        if arguments.contains("-openTrash") { appModel.show(.trash) }
        if arguments.contains("-watchPlay") { Watches.shared.play() }
        if arguments.contains("-drawer") { appModel.isAssistantDrawerOpen = true }
        // `-create [todo|reminder|project]`: the + open, or that form.
        if let index = arguments.firstIndex(of: "-create") {
            let next = index + 1 < arguments.count ? arguments[index + 1] : ""
            switch next {
            case "todo", "reminder": appModel.createStep = .todo(withReminder: next == "reminder")
            case "project": appModel.createStep = .project
            default: appModel.isCreating = true
            }
        }
        // `-markdownDemo`: a page written as Markdown, converted three seconds later.
        if arguments.contains("-markdownDemo") {
            let repository = PageRepository(context: modelContext)
            let page = repository.createPage(title: "Plexo braquial · demo")
            repository.appendBlock(to: page, text: "## Raíces y troncos\n\n- **Raíces (C5–T1)**: uniones medulares.\n- **Troncos**: superior (C5–C6), medio (C7), inferior (C8–T1).\n## Nombres y funciones\n- **Radial**: extensores; lesión → ==mano caída==.")
            appModel.open(page)
            Task {
                try? await Task.sleep(for: .seconds(3))
                withAnimation(Theme.Motion.quick) { _ = repository.convertMarkdown(in: page) }
            }
        }
        // `-blocksDemo`: a page with a table, a quote, a toggle, a divider and a formula,
        // for reviewing how they sit among the text.
        if arguments.contains("-blocksDemo") {
            let repository = PageRepository(context: modelContext)
            let page = repository.createPage(title: "Bloques · demo")
            var last = repository.insertBlock(in: page, after: nil, type: .paragraph, text: "Valores normales en reposo, para repasar antes del examen.")
            last = repository.insertTable(in: page, after: last, content: TableContent(rows: [
                ["Parámetro", "Valor", "Unidad"],
                ["Frecuencia cardíaca", "60–100", "lpm"],
                ["Volumen sistólico", "70", "ml"],
                ["Gasto cardíaco", "5", "l/min"],
            ]))
            last = repository.insertBlock(in: page, after: last, type: .quote, text: "El corazón late unas cien mil veces al día.")
            last = repository.insertBlock(in: page, after: last, type: .toggle, text: "¿Qué válvulas se cierran en el primer ruido?")
            last = repository.insertBlock(in: page, after: last, type: .divider, text: "")
            last = repository.insertBlock(in: page, after: last, type: .equation, text: "Q = FC \\times VS")
            last = repository.insertBlock(in: page, after: last, type: .todo, text: "Repasar la tabla")
            appModel.open(page)
        }
        // `-sheetDemo`: a spreadsheet page with a month's money, formulas included, and a
        // cell chosen, for reviewing the grid, the bar and the strip.
        // `-sheetNew`: an empty spreadsheet, as Create makes it. `-sheetState …` goes with both.
        if arguments.contains("-sheetNew") {
            let repository = PageRepository(context: modelContext)
            let page = repository.createPage(icon: Glyph.spreadsheet.rawValue)
            repository.insertSheet(in: page, after: nil, sheetName: String(localized: "Sheet 1"))
            appModel.open(page)
        }
        // `-paperDemo`, `-deckDemo`: a document and a presentation with something in them;
        // `-paperNew`, `-deckNew`: empty, as Create makes them. `-paperState …`, `-deckState …` go with them.
        #if os(iOS)
        if arguments.contains("-paperDemo") { appModel.open(PaperDemo.make(PageRepository(context: modelContext))) }
        if arguments.contains("-paperNew") { appModel.open(PageRepository(context: modelContext).makePaper()) }
        if arguments.contains("-deckDemo") { appModel.open(DeckDemo.make(PageRepository(context: modelContext))) }
        if arguments.contains("-deckNew") { appModel.open(PageRepository(context: modelContext).makeDeck()) }
        #endif
        // `-boardNew`: an empty drawing, as Create makes it. `-boardState …` goes with it.
        if arguments.contains("-boardNew") {
            let repository = PageRepository(context: modelContext)
            let page = repository.createPage(icon: Glyph.penNib.rawValue)
            repository.insertCanvas(in: page, after: nil)
            appModel.open(page)
        }
        // `-codeNew groups,loan`: a page with those ready-made functions; `code` and `sql` for a
        // block of one's own, `sheet` for a spreadsheet they read.
        if let index = arguments.firstIndex(of: "-codeNew"), index + 1 < arguments.count {
            CodeDemo.open(arguments[index + 1], in: modelContext, appModel: appModel)
        }
        // `-dbNew`: an empty database, as Create makes it. `-dbState …` goes with it.
        if arguments.contains("-dbNew") {
            appModel.open(PageRepository(context: modelContext).createDatabase(parent: nil, names: .localized))
        }
        // `-sheetBase`: a sheet whose formulas read a database.
        if arguments.contains("-sheetBase"), let plan = TablePlan(rows: [["Qué", "Tipo", "Precio"], ["Pan", "Comida", "2 €"], ["Bus", "Transporte", "5 €"], ["Cena", "Comida", "20 €"], ["Metro", "Transporte", "3 €"]]) {
            let repository = PageRepository(context: modelContext)
            repository.createDatabase(from: plan, title: "Gastos", names: .localized)
            let page = repository.createPage(title: "Resumen", icon: Glyph.spreadsheet.rawValue)
            var book = Workbook.blank(sheetName: "Resumen")
            for (row, cells) in [["Total", "=SUMA(BASE(\"Gastos\";\"Precio\"))"], ["Comida", "=SUMAR.SI(BASE(\"Gastos\";\"Tipo\");\"Comida\";BASE(\"Gastos\";\"Precio\"))"], ["Filas", "=CONTARA(BASE(\"Gastos\";\"Tipo\"))"]].enumerated() {
                for (column, input) in cells.enumerated() { book.sheets[0][CellAddress(column: column, row: row)] = SheetCell(input: input) }
            }
            repository.setWorkbook(repository.insertSheet(in: page, after: nil), book)
            appModel.open(page)
        }
        if arguments.contains("-sheetDemo") {
            let repository = PageRepository(context: modelContext)
            let page = repository.createPage(title: "Mis finanzas", icon: Glyph.spreadsheet.rawValue)
            let block = repository.insertSheet(in: page, after: nil, sheetName: "Resumen")
            let rows: [[String]] = [
                ["Concepto", "Enero", "Febrero", "Marzo"],
                ["Sueldo", "$2,400", "$2,400", "$2,550"],
                ["Alquiler", "$900", "$900", "$900"],
                ["Comida", "$320", "$295", "$340"],
                ["Transporte", "$80", "$95", "$70"],
                ["Ahorro", "=B2-SUM(B3:B5)", "=C2-SUM(C3:C5)", "=D2-SUM(D3:D5)"],
                ["% ahorrado", "=B6/B2", "=C6/C2", "=D6/D2"],
            ]
            var book = Workbook(sheets: [Sheet(name: "Resumen"), Sheet(name: "Movimientos")])
            for (r, row) in rows.enumerated() {
                for (c, input) in row.enumerated() {
                    book.sheets[0][CellAddress(column: c, row: r)] = SheetCell(input: input, bold: r == 0 || r == 5, format: r == 6 && c > 0 ? .percent : .automatic)
                }
            }
            repository.setWorkbook(block, book)
            // `-sheetInPage`: the same, among a page's words.
            if arguments.contains("-sheetInPage") {
                repository.insertBlock(in: page, after: nil, text: "Lo que entra y lo que sale cada mes.")
            }
            appModel.open(page)
        }
        // `-codeDemo`: a page of code blocks in a few languages, one left to guess its own.
        if arguments.contains("-codeDemo") {
            let repository = PageRepository(context: modelContext)
            let page = repository.createPage(title: "Código · demo")
            let samples: [(String, CodeLanguage?)] = [
                ("import SwiftUI\n\n// A row for each task\nstruct TaskRow: View {\n    let title: String\n    var body: some View {\n        Text(\"Hola, \\(title)\")\n            .padding(12)\n    }\n}", .swift),
                ("def promedio(notas):\n    \"\"\"Media de las notas.\"\"\"\n    return sum(notas) / len(notas)  # 0–10", nil),
                ("SELECT nombre, plan FROM socios\nWHERE activo = true -- solo activos\nORDER BY alta DESC LIMIT 20;", .sql),
            ]
            for (code, language) in samples {
                let block = repository.insertBlock(in: page, after: page.orderedBlocks.last, type: .code, text: code)
                if let language { repository.setCodeLanguage(block, language) }
            }
            appModel.open(page)
        }
    }
    #endif

    /// Opens the page of a tapped reminder, once the layout (tabs or sidebar) is known.
    private func openPendingPage() {
        guard let id = appModel.pendingPageID else { return }
        appModel.pendingPageID = nil
        guard let page = PageRepository(context: modelContext).page(with: id), !page.isTrashed else { return }
        appModel.open(page)
    }
}

/// What's in the hand over this window, and the menu of what's held.
private struct HeldLayers: View {
    let appModel: AppModel
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        ZStack {
            CarryLayer(carry: appModel.carry)
            #if os(iOS)
            CarryWindow(appModel: appModel, context: modelContext).allowsHitTesting(false)
            #endif
            DayCarryLayer(carry: appModel.dayCarry)
            AgentStrip(stage: appModel.stage).frame(maxHeight: .infinity, alignment: .bottom)
            StageWindow(stage: appModel.stage, isOn: appModel.stage.actors.contains { $0.isOut }).allowsHitTesting(false)
            TouchWatcher { appModel.stage.touched(at: $0) }.allowsHitTesting(false)
            FloatingMenuLayer(menu: appModel.floating)
        }
    }
}

// MARK: - iPad and Mac

/// Sidebar with the page tree; the detail column follows the selection.
private struct AppSplitView: View {
    @Environment(AppModel.self) private var appModel
    /// `-sidebar`: in sight from the start, for pictures.
    @State private var columns: NavigationSplitViewVisibility = ProcessInfo.processInfo.arguments.contains("-sidebar") ? .all : .automatic

    /// What's chosen in the sidebar.
    private var detail: some View {
        NavigationStack {
            Group {
                switch appModel.selection {
                case .calendar:
                    CalendarView()
                case .library, nil:
                    ProjectsView()
                case .folder(let id):
                    FolderDetail(id: id)
                        .id(id)
                case .smart(let id):
                    SmartFolderView(id: id)
                        .id(id)
                case .trash:
                    TrashView()
                case .page(let id):
                    PageDetail(id: id)
                        .id(id)
                }
            }
            .transition(.opacity)
            .animation(Theme.Motion.quick, value: appModel.selection)
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button {
                        withAnimation {
                            columns = columns == .detailOnly ? .all : .detailOnly
                        }
                    } label: {
                        Image(systemName: "sidebar.left")
                    }
                    .tint(Theme.ink)
                    .accessibilityLabel(columns == .detailOnly ? Text("Show Sidebar") : Text("Hide Sidebar"))
                }
                #if os(macOS)
                // Back and forward through the places this window has shown (⌘[ ⌘]).
                ToolbarItemGroup(placement: .navigation) {
                    Button { appModel.goBack() } label: {
                        Image(systemName: "chevron.left")
                    }
                    .tint(Theme.ink)
                    .disabled(!appModel.canGoBack)
                    .help(Text("Back"))
                    .accessibilityLabel(Text("Back"))
                    Button { appModel.goForward() } label: {
                        Image(systemName: "chevron.right")
                    }
                    .tint(Theme.ink)
                    .disabled(!appModel.canGoForward)
                    .help(Text("Forward"))
                    .accessibilityLabel(Text("Forward"))
                }
                #endif
            }
        }
    }

    var body: some View {
        @Bindable var appModel = appModel
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView(mode: .sidebar)
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 340)
                // Its own toggle (below) has the Glyphfolk icon.
                .toolbar(removing: .sidebarToggle)
        } detail: {
            detail
        }
        // Beside everything, from top to bottom: in the page's column, the page's bar went over it.
        .inspector(isPresented: $appModel.isAssistantPresented) {
            // Only while it's open: closed, its search field would show up over the page.
            Group {
                if appModel.isAssistantPresented { AssistantDrawerHost {
                    if let agent = appModel.openAgentID {
                        AgentDetailView(id: agent, showsMenu: true, isPanel: true).id(agent)
                    } else if Crew.shared.hasJot {
                        AssistantPanel(pageID: appModel.visiblePageID)
                    } else {
                        NobodyYet()
                    }
                } }
            }
            .overlay(alignment: .leading) { Rectangle().fill(Theme.line).frame(width: 1).ignoresSafeArea() }
            .inspectorColumnWidth(min: 300, ideal: 360, max: 480)
        }
    }
}

// MARK: - iPhone

#if os(iOS)
/// The bar along the bottom: Projects, Calendar, the agents and the account together, and + (a new
/// page) apart at its end. Each place has its own stack. The icons are open line drawings, the same
/// family and weight as the chat's, in outline even when open; the one in front says its name.
private struct AppTabs: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var projectsZoom
    @State private var showsImport = false
    /// How far the + has turned into a × (`PlusTabIcon`).
    @State private var turn = 0

    /// The + : a new page, opened on the tab in front (Projects when an agent or the account is).
    private var selection: Binding<AppTab> {
        Binding(get: { appModel.tab }, set: { tab in
            guard tab == .create else {
                appModel.isCreating = false
                appModel.tab = tab
                return
            }
            // + lets out what it can make, and the × it became puts it away.
            appModel.isCreating.toggle()
        })
    }

    /// The + stands apart in the system's prominent style where there is one.
    private var createRole: TabRole? {
        // Only Xcode 27 knows it: GitHub's machines may build with an older one.
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) { .prominent } else { nil }
        #else
        nil
        #endif
    }

    var body: some View {
        @Bindable var appModel = appModel
        TabView(selection: selection) {
            Tab(value: AppTab.projects) {
                NavigationStack(path: $appModel.projectsPath) {
                    SidebarView(mode: .tab).withRoutes()
                }
                .environment(\.pageZoom, projectsZoom)
                .accessibilityHidden(appModel.isCreating)
                .overlay { createMenu(over: .projects) }
            } label: {
                NamedTab(Text("Projects"), isOn: appModel.tab == .projects) { Glyph.notebook.image(size: NamedTab.size, weight: NamedTab.stroke) }
            }

            Tab(value: AppTab.calendar) {
                NavigationStack(path: $appModel.calendarPath) {
                    CalendarView().withRoutes()
                }
                .accessibilityHidden(appModel.isCreating)
                .overlay { createMenu(over: .calendar) }
            } label: {
                NamedTab(Text("Calendar"), isOn: appModel.tab == .calendar) { Glyph.calendar.image(size: NamedTab.size, weight: NamedTab.stroke) }
            }

            Tab(value: AppTab.jot) {
                // The thread is the tab; the agents are in the drawer behind it.
                AssistantDrawerHost(canOpen: appModel.jotPath.isEmpty, fullScreen: true) {
                    NavigationStack(path: $appModel.jotPath) {
                        // Jot's chat, or an agent's chat picked in the drawer, in the same place:
                        // the tab bar stays below both, and the drawer too.
                        Group {
                            if let agent = appModel.openAgentID {
                                AgentDetailView(id: agent, showsMenu: true)
                                    .id(agent)
                                    .transition(.thread(from: appModel.threadSide))
                            } else if Crew.shared.hasJot {
                                AssistantPanel(pageID: appModel.lastPageID, style: .screen)
                                    .transition(.thread(from: appModel.threadSide))
                            } else {
                                NobodyYet().transition(.opacity)
                            }
                        }
                        .animation(Theme.Motion.standard, value: appModel.openAgentID)
                        #if os(iOS)
                        .navigationBarTitleDisplayMode(.inline)
                        #endif
                        .withRoutes()
                    }
                }
                .accessibilityHidden(appModel.isCreating)
                .overlay { createMenu(over: .jot) }
            } label: {
                NamedTab(Text("Agents"), isOn: appModel.tab == .jot) { JotTabIcon.image(Crew.shared.front.look.shape) }
            }

            Tab(value: AppTab.account) {
                AccountView(isTab: true)
                    .accessibilityHidden(appModel.isCreating)
                    .overlay { createMenu(over: .account) }
            } label: {
                NamedTab(Text("Account"), isOn: appModel.tab == .account) { AccountTabIcon.image(ProfilePictureStore.shared.image) }
            }

            Tab(value: AppTab.create, role: createRole) {
                Color.clear
            } label: {
                PlusTabIcon.image(step: turn, size: NamedTab.size, weight: NamedTab.stroke)
                    .accessibilityLabel(appModel.isCreating ? Text("Close") : Text("Create"))
            }
        }
        .environment(\.hasTabBar, true)
        // The bar tucks to the sides on scroll everywhere but the assistant: there the field
        // sits right above it, and a tucked bar would leave an empty strip under the field.
        .tabBarMinimizeBehavior(appModel.tab == .jot || appModel.carry.isOn ? .never : .onScrollDown)
        .sheet(item: $appModel.createStep) { CreateSheet(step: $0) }
        .sheet(isPresented: $showsImport) { ImportPagesSheet() }
        // A light tap in the hand as + opens.
        .jfFeedback(.jfSelect, trigger: appModel.isCreating) { _, isOpen in isOpen }
        .task(id: appModel.isCreating) { await turnPlus() }
    }

    /// Over the screen of the tab in front only, and under the bar.
    @ViewBuilder
    private func createMenu(over tab: AppTab) -> some View {
        if appModel.tab == tab {
            CreateMenu { appModel.createStep = $0 } onImport: { showsImport = true }
        }
    }

    private func turnPlus() async {
        let end = appModel.isCreating ? PlusTabIcon.steps : 0
        if reduceMotion { turn = end }
        while turn != end {
            turn += turn < end ? 1 : -1
            try? await Task.sleep(for: .milliseconds(22))
            if Task.isCancelled { return }
        }
    }
}

/// A tab's icon, a Glyphfolk outline, and under it its name while it's the one in front: where one
/// is gets said, and the rest stays quiet. The icon goes in as a plain template image, so the bar
/// keeps it in outline instead of filling it when its tab is open.
private struct NamedTab: View {
    let name: Text
    let isOn: Bool
    let icon: Image

    /// The bar's icons: a touch larger than the chat's, at the same fine line on the 24 grid.
    static let size: CGFloat = 26
    static let stroke: CGFloat = 1.55

    init(_ name: Text, isOn: Bool, icon: () -> Image) {
        self.name = name
        self.isOn = isOn
        self.icon = icon()
    }

    var body: some View {
        if isOn {
            Label { name } icon: { icon }
        } else {
            // With no words rather than none, or the bar keeps the ones it had.
            Label { Text(verbatim: "") } icon: { icon }.accessibilityLabel(name)
        }
    }
}
#endif

extension View {
    /// The screens a tab's navigation stack can push.
    func withRoutes() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .page(let id):
                PageDetail(id: id)
                    .glyphBackButton()
                    .pageZoomDestination(id)
            case .folder(let id):
                FolderDetail(id: id)
                    .glyphBackButton()
                    .pageZoomDestination(id)
            case .smart(let id):
                SmartFolderView(id: id)
                    .glyphBackButton()
                    .pageZoomDestination(id)
            case .trash:
                TrashView()
                    .glyphBackButton()
            }
        }
    }
}

/// Looks up a page and shows it, or an empty state if it no longer exists.
struct PageDetail: View {
    @Environment(AppModel.self) private var appModel
    @Query private var matches: [Page]

    init(id: UUID) {
        _matches = Query(filter: #Predicate<Page> { $0.uuid == id })
    }

    var body: some View {
        if let page = matches.first, page.trashedAt == nil {
            PageView(page: page)
                // One an agent opened by itself isn't the person's open page.
                .onAppear { if !appModel.stage.opened.contains(page.uuid) { appModel.lastPageID = page.uuid } }
        } else {
            InkVignette(scene: .noResults, width: 200, title: Text("Page not found"), detail: Text("It may have been moved to the trash."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.page)
        }
    }
}
