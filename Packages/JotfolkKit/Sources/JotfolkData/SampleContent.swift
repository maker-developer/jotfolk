import Foundation
import SwiftData
import JotfolkCore

/// The sample pages created on first launch: a short guide plus two complete spaces, one for
/// studying medicine and one for work, that use everything the editor can do.
///
/// Seeds use fixed UUIDs for the top-level pages, so when iCloud sync arrives each device can
/// recognize pages another device already created and skip them instead of duplicating them.
/// The samples are written in Spanish for now; they get an English version before launch.
public enum SampleContent {
    static let seededKey = "jotfolk.didSeedSamples.v2"

    /// Samples added after the first release of the seed. Each new feature ships with its own
    /// examples under its own key, so installs that already have the original samples get them
    /// too, once.
    static let dueDatesKey = "jotfolk.didSeedSamples.dueDates.v1"
    static let remindersKey = "jotfolk.didSeedSamples.reminders.v1"
    static let repeatsKey = "jotfolk.didSeedSamples.repeats.v1"
    static let canvasKey = "jotfolk.didSeedSamples.canvas.v1"
    static let assistantKey = "jotfolk.didSeedSamples.assistant.v1"
    static let studyPlanKey = "jotfolk.didSeedSamples.studyPlan.v1"
    static let groupsKey = "jotfolk.didSeedSamples.groups.v1"
    static let roadmapKey = "jotfolk.didSeedSamples.roadmap.v1"
    static let templatesKey = "jotfolk.didSeedSamples.templates.v1"
    static let chartsKey = "jotfolk.didSeedSamples.charts.v1"
    static let peopleKey = "jotfolk.didSeedSamples.people.v1"
    static let formsKey = "jotfolk.didSeedSamples.forms.v1"
    static let macGuideKey = "jotfolk.didSeedSamples.macGuide.v1"

    enum IDs {
        static let start = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000101")!
        static let medicine = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000102")!
        static let work = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000103")!
        static let week = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000104")!
        static let classTasks = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000105")!
        static let launchTasks = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000106")!
        static let reminders = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000107")!
        static let repeats = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000108")!
        static let handNotes = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000109")!
        static let assistant = UUID(uuidString: "6A0F0C1E-0000-4000-8000-00000000010A")!
        static let studyPlan = UUID(uuidString: "6A0F0C1E-0000-4000-8000-00000000010B")!
        static let roadmap = UUID(uuidString: "6A0F0C1E-0000-4000-8000-00000000010C")!
        static let macGuide = UUID(uuidString: "6A0F0C1E-0000-4000-8000-00000000010D")!
        static let project = UUID(uuidString: "6A0F0C1E-0000-4000-8000-00000000010E")!
        static let webProject = UUID(uuidString: "6A0F0C1E-0000-4000-8000-00000000010F")!

        /// Every sample that starts a tree of pages.
        static let all = [start, medicine, work, week, classTasks, launchTasks, reminders, repeats, handNotes, assistant, studyPlan, roadmap]
    }

    /// Creates the sample pages once per install, then any add-on samples this install
    /// hasn't received yet.
    @MainActor
    /// `me`: the signed-in account (id and name), so the samples can assign it tasks.
    public static func seedIfNeeded(in context: ModelContext, defaults: UserDefaults = .standard, me: (id: String, name: String)? = nil) {
        let repository = PageRepository(context: context)
        var changed = false
        if !defaults.bool(forKey: seededKey) {
            // Another device (or an earlier install) may already have created them.
            if repository.page(with: IDs.start) == nil {
                seed(using: repository)
            }
            defaults.set(true, forKey: seededKey)
            changed = true
        }
        if !defaults.bool(forKey: dueDatesKey) {
            if repository.page(with: IDs.week) == nil {
                seedDueDates(using: repository, today: .today())
            }
            defaults.set(true, forKey: dueDatesKey)
            changed = true
        }
        if !defaults.bool(forKey: remindersKey) {
            if repository.page(with: IDs.reminders) == nil {
                seedReminders(using: repository, now: .now)
            }
            defaults.set(true, forKey: remindersKey)
            changed = true
        }
        if !defaults.bool(forKey: repeatsKey) {
            if repository.page(with: IDs.repeats) == nil {
                seedRepeats(using: repository, today: .today())
            }
            defaults.set(true, forKey: repeatsKey)
            changed = true
        }
        if !defaults.bool(forKey: canvasKey) {
            if repository.page(with: IDs.handNotes) == nil {
                seedCanvases(using: repository)
            }
            defaults.set(true, forKey: canvasKey)
            changed = true
        }
        if !defaults.bool(forKey: assistantKey) {
            if repository.page(with: IDs.assistant) == nil {
                seedAssistant(using: repository)
            }
            defaults.set(true, forKey: assistantKey)
            changed = true
        }
        if !defaults.bool(forKey: studyPlanKey) {
            if repository.page(with: IDs.studyPlan) == nil {
                seedStudyPlan(using: repository, today: .now)
            }
            defaults.set(true, forKey: studyPlanKey)
            changed = true
        }
        if !defaults.bool(forKey: groupsKey) {
            seedGroups(using: repository)
            defaults.set(true, forKey: groupsKey)
            changed = true
        }
        if !defaults.bool(forKey: roadmapKey) {
            if repository.page(with: IDs.roadmap) == nil {
                seedRoadmap(using: repository, today: .now, me: me)
                defaults.set(true, forKey: peopleKey)
            }
            defaults.set(true, forKey: roadmapKey)
            changed = true
        }
        if !defaults.bool(forKey: peopleKey) {
            seedPeople(using: repository, me: me)
            defaults.set(true, forKey: peopleKey)
            changed = true
        }
        if !defaults.bool(forKey: templatesKey) {
            seedTemplates(using: repository)
            defaults.set(true, forKey: templatesKey)
            changed = true
        }
        if !defaults.bool(forKey: chartsKey) {
            seedCharts(using: repository)
            defaults.set(true, forKey: chartsKey)
            changed = true
        }
        if !defaults.bool(forKey: formsKey) {
            seedForms(using: repository, today: .now)
            defaults.set(true, forKey: formsKey)
            changed = true
        }
        if !defaults.bool(forKey: macGuideKey) {
            if repository.page(with: IDs.macGuide) == nil {
                seedMacGuide(using: repository)
            }
            defaults.set(true, forKey: macGuideKey)
            changed = true
        }
        if !defaults.bool(forKey: projectKey) {
            if repository.page(with: IDs.project) == nil {
                seedProject(using: repository)
            }
            defaults.set(true, forKey: projectKey)
            changed = true
        }
        if !defaults.bool(forKey: webProjectKey) {
            if repository.page(with: IDs.webProject) == nil {
                seedWebProject(using: repository)
            }
            defaults.set(true, forKey: webProjectKey)
            changed = true
        }
        if changed { try? context.save() }
    }

    /// Every keyboard shortcut and window trick of the Mac (most work on an iPad with a
    /// keyboard too), as a page to keep open while learning them.
    @MainActor
    static func seedMacGuide(using repository: PageRepository) {
        let page = repository.createPage(title: "Jotfolk en tu Mac", icon: "command", uuid: IDs.macGuide)
        let w = Writer(page: page, repository: repository)
        w.add(.callout, "Pulsa ⌘K en cualquier momento y escribe: saltas a cualquier página sin tocar el ratón.", marks: [("⌘K", .bold)])

        w.add(.heading2, "Moverte rápido")
        w.add(.bulleted, "⌘K — Abrir rápido: busca páginas, ve a Inicio u Hoy, o crea una página con lo que escribiste.", marks: [("⌘K", .bold)])
        w.add(.bulleted, "⌘[ y ⌘] — atrás y adelante por las páginas que has visto, como en Safari.", marks: [("⌘[ y ⌘]", .bold)])
        w.add(.bulleted, "⌘1 Inicio · ⌘2 Hoy · ⌘3 Papelera · ⌘J asistente", marks: [("⌘1", .bold), ("⌘2", .bold), ("⌘3", .bold), ("⌘J", .bold)])
        w.add(.bulleted, "⌃⌘S — mostrar u ocultar la barra lateral.", marks: [("⌃⌘S", .bold)])

        w.add(.heading2, "Ventanas")
        w.add(.bulleted, "⌥⌘N — ventana nueva, con su propia navegación.", marks: [("⌥⌘N", .bold)])
        w.add(.bulleted, "⌥⌘O — abre la página que estás viendo en otra ventana. También desde el clic derecho de cualquier página: Abrir en ventana nueva.", marks: [("⌥⌘O", .bold), ("Abrir en ventana nueva", .bold)])
        w.add(.bulleted, "En Abrir rápido, ⌘↩ abre el resultado en una ventana nueva.", marks: [("⌘↩", .bold)])
        w.add(.bulleted, "Ventana › Fusionar todas las ventanas las junta en pestañas.", marks: [("Fusionar todas las ventanas", .bold)])
        w.add(.bulleted, "⌘, — Ajustes de Jotfolk.", marks: [("⌘,", .bold)])

        w.add(.heading2, "Escribir")
        w.add(.bulleted, "Tab y ⇧Tab — meter o sacar una línea, como en una lista.", marks: [("Tab y ⇧Tab", .bold)])
        w.add(.bulleted, "⌘B negrita · ⌘I cursiva · ⇧⌘H resaltar · ⇧⌘X tachar", marks: [("⌘B", .bold), ("⌘I", .bold), ("⇧⌘H", .bold), ("⇧⌘X", .bold)])
        w.add(.bulleted, "⌥⌘0 a ⌥⌘9 — convertir el bloque: texto, títulos, tarea, lista, desplegable, código, cita.", marks: [("⌥⌘0 a ⌥⌘9", .bold)])
        w.add(.bulleted, "⇧⌘↑ y ⇧⌘↓ — subir o bajar el bloque. ⌘D lo duplica.", marks: [("⇧⌘↑ y ⇧⌘↓", .bold), ("⌘D", .bold)])
        w.add(.bulleted, "⌘F buscar · ⌥⌘F buscar y reemplazar", marks: [("⌘F", .bold), ("⌥⌘F", .bold)])

        w.add(.heading2, "Prueba ahora")
        w.add(.todo, "Pulsa ⌘K, escribe «plan» y pulsa ↩")
        w.add(.todo, "Vuelve aquí con ⌘[")
        w.add(.todo, "Abre esta página en otra ventana con ⌥⌘O")
    }

    /// A form: days off a team asks for, under "Trabajo". Its first view is the form; the
    /// answers land in the table, where the team sets their status.
    @MainActor
    static func seedForms(using repository: PageRepository, today: Date, calendar: Calendar = .current) {
        guard let work = repository.page(with: IDs.work), work.trashedAt == nil,
              !repository.databasePages().contains(where: { $0.title == "Solicitudes de días libres" }) else { return }
        let names = DatabaseNames(
            status: "Estado", notStarted: "Pendiente", inProgress: "En revisión", done: "Aprobada",
            date: "Desde", table: "Solicitudes", board: "Por estado"
        )
        let page = repository.createDatabase(title: "Solicitudes de días libres", parent: work, names: names)
        guard let database = page.database,
              let status = database.orderedProperties.first(where: { $0.type == .status }),
              let from = database.orderedProperties.first(where: { $0.type == .date }) else { return }
        let to = repository.addProperty("Hasta", type: .date, to: database)
        let kind = repository.addProperty("Motivo", type: .select, to: database)
        kind.settings = PropertyConfig(options: [
            PropertyOption(id: "sample-vacation", name: "Vacaciones", color: .green),
            PropertyOption(id: "sample-personal", name: "Asuntos propios", color: .blue),
            PropertyOption(id: "sample-medical", name: "Médico", color: .orange),
        ])
        let notes = repository.addProperty("Comentarios", type: .text, to: database)
        let told = repository.addProperty("He avisado a mi equipo", type: .checkbox, to: database)

        let form = repository.addView("Pedir días", type: .form, to: database)
        form.sortKey = FractionalIndex.key(before: database.orderedViews.first?.sortKey)
        var config = form.settings
        config.formTitleQuestion = "Tu nombre"
        config.formDescription = "Cuéntanos qué días necesitas. Te responderemos en un par de días."
        config.formRequired = [DatabaseField.title, from.uuid, to.uuid, kind.uuid]
        repository.setSettings(config, of: form)

        func day(_ offset: Int) -> Date {
            calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: today)) ?? today
        }
        let options = status.settings.options
        let pending = options.first { $0.group == .toDo }?.id
        let approved = options.first { $0.group == .done }?.id
        let answers: [(String, Int, Int, String, String, Bool, String?)] = [
            ("Lucía", 14, 18, "sample-vacation", "Viaje familiar, ya tengo los billetes.", true, approved),
            ("Marcos", 3, 3, "sample-medical", "", true, pending),
        ]
        for (name, start, end, reason, comment, didTell, state) in answers {
            var values: [UUID: CellValue] = [
                from.uuid: CellValue(date: day(start)),
                to.uuid: CellValue(date: day(end)),
                kind.uuid: CellValue(optionIDs: [reason]),
                told.uuid: CellValue(bool: didTell),
            ]
            if !comment.isEmpty { values[notes.uuid] = CellValue(text: comment) }
            if let state { values[status.uuid] = CellValue(optionIDs: [state]) }
            repository.addRow(to: database, title: name, values: values)
        }
        Writer(page: work, repository: repository).link(page)
    }

    @MainActor
    static func seed(using repository: PageRepository) {
        let start = repository.createPage(title: "Empieza aquí", icon: "sparkle", uuid: IDs.start)
        let medicine = repository.createPage(title: "Medicina · 2.º curso", icon: "graduation-cap", uuid: IDs.medicine)
        let work = repository.createPage(title: "Trabajo", icon: "briefcase", uuid: IDs.work)
        for page in [start, medicine, work] { repository.setFavorite(page, true) }

        let medicinePages = seedMedicine(medicine, repository)
        let workPages = seedWork(work, repository)
        seedGuide(start, links: (medicine, work), repository)

        // Order the home screen: the richest pages show first in Recent.
        let recent = [medicinePages.cardiac, start, workPages.launch, medicinePages.neuron, workPages.weekly, medicine, work]
        let now = Date.now
        for (index, page) in recent.enumerated() {
            page.updatedAt = now.addingTimeInterval(Double(-index) * 60 * 7)
        }
    }

    // MARK: - Guide

    @MainActor
    private static func seedGuide(_ page: Page, links: (medicine: Page, work: Page), _ repository: PageRepository) {
        let w = Writer(page: page, repository: repository)
        w.add(.paragraph, "Jotfolk es tu cuaderno para estudiar y trabajar: escribe rápido, organiza en páginas y repasa lo importante.", marks: [("escribe rápido", .bold), ("repasa lo importante", .bold)])
        w.add(.callout, "Abre las dos muestras, toca cualquier texto y edítalo: son tuyas para probar y borrar.")
        w.link(links.medicine)
        w.link(links.work)

        w.add(.heading2, "Escribir")
        w.add(.bulleted, "Toca debajo del texto para seguir escribiendo al final de la página.")
        w.add(.bulleted, "Intro crea un bloque nuevo. En una lista vacía, Intro sale de la lista.")
        w.add(.bulleted, "Borrar al principio de un bloque quita el formato; si ya es texto, lo une con el de arriba.")
        w.add(.bulleted, "Pega varias líneas y cada una se convierte en un bloque.")

        w.add(.heading2, "Atajos al escribir")
        w.add(.paragraph, "Escríbelos al empezar una línea:")
        repository.setCodeLanguage(w.add(.code, "#  Título      ##  Subtítulo   ###  Apartado\n-  Lista       1.  Numerada    []  Tarea\n>  Pregunta desplegable        \"  Cita\n!  Destacado   ---  Separador  ```  Código"), .plain)

        w.add(.heading2, "La barra de cristal")
        w.add(.paragraph, "Aparece sobre el teclado mientras escribes:")
        w.add(.numbered, "Tipo de bloque: convierte la línea en título, lista, tarea…")
        w.add(.numbered, "Tarea, quitar sangría y sangrar.")
        w.add(.numbered, "+ para añadir una foto, hacer una con la cámara o enlazar una página.")
        w.add(.numbered, "… para rehacer, organizar bloques, mover, duplicar o eliminar.")
        w.add(.numbered, "Deshacer y ocultar el teclado.")

        w.add(.heading2, "Dar formato")
        w.add(.paragraph, "Selecciona texto y la barra cambia a negrita, cursiva, subrayador y tachado.", marks: [("negrita", .bold), ("cursiva", .italic), ("subrayador", .highlight), ("tachado", .strikethrough)])

        w.add(.heading2, "Fechas y Hoy")
        w.add(.paragraph, "Ponle fecha a una tarea desde el menú … de la barra. La pestaña Hoy junta las tareas con fecha de todas tus páginas: vencidas, de hoy, de mañana y de los próximos días.", marks: [("Hoy", .bold)])
        w.add(.paragraph, "Desde el mismo menú puedes añadir un recordatorio, y el iPhone te avisa a esa hora el día de la tarea.")
        w.add(.paragraph, "También puedes hacer que una tarea se repita cada día, entre semana, cada semana o cada mes. Al marcarla, pasa sola a su siguiente fecha.")
        w.add(.paragraph, "En Hoy, desliza una tarea hacia la izquierda para pasarla al día siguiente. Mira Mi semana para ver ejemplos.")

        w.add(.heading2, "Conectar páginas")
        w.add(.paragraph, "Escribe @ al empezar una palabra para enlazar otra página, o crea una nueva con ese nombre.", marks: [("@", .bold)])

        w.add(.heading2, "Preguntas frecuentes")
        w.toggle("¿Dónde se guardan mis páginas?", answer: ["En tu dispositivo, sin cuentas. La sincronización con iCloud llegará pronto."])
        w.toggle("¿Cómo borro una página?", answer: ["En Páginas, desliza hacia la izquierda o mantén pulsada. Va a la papelera durante 30 días."])
        w.toggle("¿Puedo escribir a mano?", answer: ["Muy pronto: lienzos con Apple Pencil dentro de cualquier página."])
    }

    // MARK: - Due dates

    /// To-dos with dates spread around `today`, so every section of the Today tab has
    /// something in it: a personal page, plus one page inside each sample space when that
    /// space is still there.
    @MainActor
    static func seedDueDates(using repository: PageRepository, today: DueDay, calendar: Calendar = .current) {
        func day(_ offset: Int) -> DueDay { today.adding(days: offset, calendar: calendar) }

        let week = repository.createPage(title: "Mi semana", icon: "calendar-check", uuid: IDs.week)
        repository.setFavorite(week, true)

        var spaces: [Page] = []
        if let medicine = repository.page(with: IDs.medicine), medicine.trashedAt == nil {
            let page = repository.createPage(title: "Pendientes de clase", icon: "list-todo", parent: medicine, uuid: IDs.classTasks)
            let w = Writer(page: page, repository: repository)
            w.add(.paragraph, "Entregas y repasos con fecha. También salen en Hoy.")
            w.task("Entregar el informe de prácticas de Fisiología", due: day(-2))
            w.task("Repasar el Ciclo de Krebs", due: day(0))
            w.task("Hacer 20 preguntas del Banco de preguntas", due: day(1))
            w.task("Estudiar el Tema 4 · Potencial de acción", due: day(3))
            w.task("Prácticas de Anatomía: dibujo del plexo braquial", due: day(6))
            w.task("Preparar el seminario de Bioquímica", due: day(12))
            spaces.append(page)
        }
        if let work = repository.page(with: IDs.work), work.trashedAt == nil {
            let page = repository.createPage(title: "Tareas del lanzamiento", icon: "target", parent: work, uuid: IDs.launchTasks)
            let w = Writer(page: page, repository: repository)
            w.add(.paragraph, "Lo que queda antes de publicar la app.")
            w.task("Enviar el resumen de la reunión semanal", due: day(-1))
            w.task("Revisar las capturas para la App Store", due: day(0))
            w.task("Preparar la demo para el equipo", due: day(2))
            w.task("Cerrar los objetivos del trimestre", due: day(9))
            spaces.append(page)
        }

        let w = Writer(page: week, repository: repository)
        w.add(.callout, "Estas tareas tienen fecha, así que también salen en la pestaña Hoy. Ponle fecha a cualquier tarea desde el menú … mientras escribes.", marks: [("Hoy", .bold)])
        w.add(.heading2, "Esta semana")
        w.task("Pagar el alquiler", due: day(-1))
        w.task("Hacer la compra de la semana", due: day(0), checked: true)
        w.task("Llamar a la abuela", due: day(0))
        w.task("Llevar la ropa a la lavandería", due: day(1))
        w.task("Renovar el carnet de la biblioteca", due: day(4))
        w.add(.heading2, "Más adelante")
        w.task("Pedir cita con el dentista", due: day(16))
        w.add(.todo, "Ordenar el armario")
        w.add(.paragraph, "Una tarea sin fecha, como esta última, se queda solo en su página.")
        if !spaces.isEmpty {
            w.add(.heading2, "Más tareas con fecha")
            for page in spaces { w.link(page) }
        }
    }

    // MARK: - Reminders

    /// Dated to-dos that remind you, added to "Mi semana" (or a page of their own if that one
    /// is gone). The first rings a few minutes after the app opens, so you can see one arrive.
    @MainActor
    static func seedReminders(using repository: PageRepository, now: Date, calendar: Calendar = .current) {
        let today = DueDay(now, calendar: calendar)
        func day(_ offset: Int) -> DueDay { today.adding(days: offset, calendar: calendar) }

        let page: Page
        if let week = repository.page(with: IDs.week), week.trashedAt == nil {
            page = week
        } else {
            page = repository.createPage(title: "Recordatorios", icon: "bell-classic", uuid: IDs.reminders)
            repository.setFavorite(page, true)
        }

        let w = Writer(page: page, repository: repository)
        w.add(.heading2, "Con recordatorio")
        w.add(.paragraph, "Estas tareas te avisan en el iPhone a su hora. La primera suena en unos minutos para que veas cómo llega.")
        let soon = ReminderTime.soon(after: now, calendar: calendar)
        w.task("Levantarte, tomar agua y estirar", due: soon.day, remind: soon.time)
        w.task("Repasar las tarjetas de Bioquímica", due: day(1), remind: .morning)
        w.task("Llamar al médico para pedir la cita", due: day(2), remind: .afternoon)
        w.task("Sacar la basura", due: day(3), remind: ReminderTime(hour: 20))
        w.task("Ir al gimnasio antes de clase", due: day(1), remind: ReminderTime(hour: 6, minute: 30), alarm: true)
        w.add(.paragraph, "Para ponerle un recordatorio a otra tarea, elige Recordatorio en el menú … o toca su fecha.", marks: [("Recordatorio", .bold)])
        w.add(.paragraph, "La del gimnasio suena como una alarma, aunque el iPhone esté en silencio. En Recordatorio, elige Sonar como alarma.", marks: [("Sonar como alarma", .bold)])
    }

    // MARK: - Repeats

    /// Repeating to-dos, added to "Mi semana" (or a page of their own if that one is gone):
    /// one of each kind, so checking one off shows it moving to its next day.
    @MainActor
    static func seedRepeats(using repository: PageRepository, today: DueDay, calendar: Calendar = .current) {
        let page: Page
        if let week = repository.page(with: IDs.week), week.trashedAt == nil {
            page = week
        } else {
            page = repository.createPage(title: "Rutinas", icon: "sync", uuid: IDs.repeats)
            repository.setFavorite(page, true)
        }

        let w = Writer(page: page, repository: repository)
        w.add(.heading2, "Se repiten")
        w.add(.paragraph, "Al marcar una de estas tareas no se queda hecha: pasa sola a su siguiente fecha. Pruébalo con la primera.")
        w.task("Tomar la vitamina", due: today, remind: .morning, repeats: .daily)
        w.task("Repasar el Banco de preguntas 15 minutos", due: RepeatRule.weekdays.first(onOrAfter: today, calendar: calendar), repeats: .weekdays)
        let sunday = RepeatRule.weekly(weekday: 1).first(onOrAfter: today, calendar: calendar)
        w.task("Planear la semana", due: sunday, remind: ReminderTime(hour: 19), repeats: .weekly(weekday: 1))
        w.task("Pagar la factura del teléfono", due: today.adding(days: 10, calendar: calendar), repeats: .monthly(day: 1))
        w.add(.paragraph, "Para que otra tarea se repita, elige Repetir en el menú … o toca su fecha.", marks: [("Repetir", .bold)])
    }

    // MARK: - Canvases

    /// A page of handwritten class notes: an ECG and the heart sounds, drawn as real strokes.
    /// It goes under Medicina › Fisiología (or wherever is left of it).
    @MainActor
    static func seedCanvases(using repository: PageRepository) {
        let medicine = repository.page(with: IDs.medicine).flatMap { $0.trashedAt == nil ? $0 : nil }
        let physiology = medicine?.visibleChildren.first { $0.title == "Fisiología" }
        let parent = physiology ?? medicine
        let page = repository.createPage(title: "Tema 3 · Apuntes a mano", icon: "pen-nib", parent: parent, uuid: IDs.handNotes)
        if parent == nil { repository.setFavorite(page, true) }

        #if canImport(PencilKit)
        let ecg: Data? = SampleSketch.electrocardiogram()
        let sounds: Data? = SampleSketch.heartSounds()
        #else
        let ecg: Data? = nil
        let sounds: Data? = nil
        #endif

        let w = Writer(page: page, repository: repository)
        w.add(.callout, "Apuntes hechos a mano en lienzos. En el iPad escribe con el Apple Pencil; con el dedo se desplaza la página. En el iPhone toca un lienzo para dibujar a pantalla completa.", marks: [("Apple Pencil", .bold)])
        w.add(.heading2, "Electrocardiograma")
        w.canvas(paper: .grid, height: 440, drawing: ecg)
        w.add(.paragraph, "Si escribes cerca del borde de abajo, el lienzo crece solo. También puedes arrastrar la barrita que tiene debajo.")
        w.add(.heading2, "Ruidos del corazón")
        w.canvas(paper: .dots, height: 340, drawing: sounds)
        w.add(.paragraph, "Para añadir un lienzo a cualquier página, toca + en la barra de edición y elige Lienzo.", marks: [("Lienzo", .bold)])
    }

    // MARK: - Assistant

    /// A short guide to the assistant: where it is and what to ask it.
    @MainActor
    static func seedAssistant(using repository: PageRepository) {
        let page = repository.createPage(title: "Tu asistente", icon: "message", uuid: IDs.assistant)
        repository.setFavorite(page, true)

        let w = Writer(page: page, repository: repository)
        w.add(.callout, "El asistente busca en tus páginas, crea tareas con fecha y aviso, y prepara resúmenes o preguntas de repaso. Todo lo que crea sale en una tarjeta con Deshacer.", marks: [("Deshacer", .bold)])
        w.add(.heading2, "Dónde está")
        w.add(.bulleted, "En el iPhone: el bombillo de la barra de abajo.", marks: [("el bombillo", .bold)])
        w.add(.bulleted, "Con una página abierta, el asistente sabe cuál es y puede trabajar sobre ella.")
        w.add(.bulleted, "En el iPad y el Mac: se abre en un panel al lado. En el Mac, también con ⌘J.", marks: [("⌘J", .bold)])
        w.add(.heading2, "Pruébalo con estas frases")
        w.add(.bulleted, "¿Qué tengo para hoy?")
        w.add(.bulleted, "Ponme repasar Krebs el jueves a las 9")
        w.add(.bulleted, "Abre «Tema 3 · Ciclo cardíaco» y hazme preguntas de repaso")
        w.add(.bulleted, "Resume esta página (con una página abierta)")
        w.add(.heading2, "Pégale un enlace")
        w.add(.paragraph, "Pega la dirección de una web, un artículo, un PDF o un vídeo de YouTube y pídele que lo resuma, que te pregunte sobre él o que lo guarde. Lo lee el propio iPhone.", marks: [("lo guarde", .bold)])
        w.add(.bulleted, "Resúmeme este artículo: (pega el enlace)")
        w.add(.bulleted, "Guárdalo en mis notas")
        w.add(.paragraph, "Al guardarlo, el texto se copia tal cual y arriba queda una tarjeta como esta. Tócala para abrir la web; mantenla pulsada para copiar o compartir el enlace.")
        let card = w.add(.bookmark)
        card.bookmark = Bookmark(
            url: "https://medlineplus.gov/spanish/ency/article/000010.htm",
            title: "Reanimación cardiopulmonar (RCP)",
            site: "MedlinePlus",
            summary: "Qué es la RCP, cuándo hacerla y los pasos en adultos, niños y bebés."
        )
        w.add(.heading2, "Háblale")
        w.add(.paragraph, "Toca el micrófono de la caja de escribir y habla. Con tu clave de OpenAI, al tocar ✓ la grabación se transcribe con IA: con puntuación y en cualquier idioma.", marks: [("✓", .bold)])
        w.add(.bulleted, "Si es corta, el texto aparece en la caja para revisarlo antes de enviarlo.")
        w.add(.bulleted, "Si es larga, como una clase entera, queda adjunta como transcripción. Pídele después apuntes, un resumen o preguntas de repaso.")
        w.add(.bulleted, "Para un audio o un vídeo que ya tienes: + › Transcribir audio.", marks: [("Transcribir audio", .bold)])
        w.add(.heading2, "Cómo te avisa de lo que hace")
        w.add(.bulleted, "El bombillo se enciende en la barra de abajo mientras tienes abierto el asistente.")
        w.add(.bulleted, "Mientras piensa, el borde de la caja de escribir brilla con sus colores. Cada paso que da (leer, buscar, crear) aparece en la respuesta.")
        w.add(.paragraph, "El asistente no escribe por su cuenta: solo responde a lo que le pides.")
    }

    // MARK: - Study plan

    /// Two related databases that show formulas, a relation, rollups and IDs: subjects with
    /// their exam, the topics of each, how much is done and how many days are left.
    @MainActor
    static func seedStudyPlan(using repository: PageRepository, today: Date, calendar: Calendar = .current) {
        let page = repository.createPage(title: "Plan de estudio", icon: "target", uuid: IDs.studyPlan)
        repository.setFavorite(page, true)
        let names = DatabaseNames(
            status: "Estado", notStarted: "Sin empezar", inProgress: "En curso", done: "Hecho",
            date: "Examen", table: "Tabla", board: "Tablero"
        )

        let w = Writer(page: page, repository: repository)
        w.add(.callout, "Las asignaturas leen sus temas: el progreso, las horas y los días al examen se calculan solos. Marca un tema como Hecho y mira cómo cambia su asignatura.", marks: [("Hecho", .bold)])
        w.add(.paragraph, "Toca el nombre de una columna › Editar fórmula para ver cómo está hecha.", marks: [("Editar fórmula", .bold)])

        // Topics.
        w.add(.heading2, "Temas")
        let (_, topicsPage) = repository.insertDatabase(in: page, after: page.orderedBlocks.last, names: names)
        repository.rename(topicsPage, to: "Temas")
        guard let topics = topicsPage.database, let topicStatus = topics.orderedProperties.first(where: { $0.type == .status }) else { return }
        for property in topics.orderedProperties where property.type == .date { repository.deleteProperty(property) }
        let id = repository.addProperty("ID", type: .uniqueID, to: topics)
        repository.setIDPrefix("TEMA", of: id)
        let hours = repository.addProperty("Horas", type: .number, to: topics)
        let options = topicStatus.settings.options
        func status(_ group: StatusGroup) -> CellValue {
            CellValue(optionIDs: options.first { $0.group == group }.map { [$0.id] } ?? [])
        }
        func topic(_ title: String, _ group: StatusGroup, _ time: Double) -> Page {
            repository.addRow(to: topics, title: title, values: [topicStatus.uuid: status(group), hours.uuid: CellValue(number: time)])
        }
        let physiology = [
            topic("Ciclo cardíaco", .done, 6), topic("Potencial de acción", .inProgress, 4), topic("Regulación de la presión", .toDo, 5),
        ]
        let anatomy = [topic("Miembro superior", .done, 8), topic("Miembro inferior", .inProgress, 7)]
        let biochemistry = [topic("Ciclo de Krebs", .done, 3), topic("Glucólisis", .toDo, 3), topic("β-oxidación", .toDo, 4)]

        // Subjects.
        w.add(.heading2, "Asignaturas")
        let (_, subjectsPage) = repository.insertDatabase(in: page, after: page.orderedBlocks.last, names: names)
        repository.rename(subjectsPage, to: "Asignaturas")
        guard let subjects = subjectsPage.database, let exam = subjects.orderedProperties.first(where: { $0.type == .date }) else { return }
        for property in subjects.orderedProperties where property.type == .status { repository.deleteProperty(property) }
        // A board needs a status; the subjects only need the table.
        for view in subjects.orderedViews where view.type == .board { repository.deleteView(view) }
        let related = repository.addRelation("Temas", to: subjects, target: topicsPage)
        let progress = repository.addProperty("Progreso", type: .rollup, to: subjects)
        repository.setRollup(RollupConfig(relation: related.uuid, property: topicStatus.uuid, function: .percentDone), of: progress)
        let studyHours = repository.addProperty("Horas", type: .rollup, to: subjects)
        repository.setRollup(RollupConfig(relation: related.uuid, property: hours.uuid, function: .sum), of: studyHours)
        let days = repository.addProperty("Días al examen", type: .formula, to: subjects)
        repository.setFormula("dateBetween(prop(\"Examen\"), today(), \"days\")", of: days)
        let advice = repository.addProperty("Ritmo", type: .formula, to: subjects)
        repository.setFormula(
            "if(empty(prop(\"Examen\")), \"\", if(prop(\"Días al examen\") <= 7 and prop(\"Progreso\") < 80, \"Repasar ya\", \"En marcha\"))",
            of: advice
        )
        func day(_ offset: Int) -> Date {
            calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: today)) ?? today
        }
        for (title, offset, rows) in [("Fisiología", 12, physiology), ("Anatomía", 5, anatomy), ("Bioquímica", 26, biochemistry)] {
            repository.addRow(to: subjects, title: title, values: [
                exam.uuid: CellValue(date: day(offset)),
                related.uuid: CellValue(related: rows.map(\.uuid)),
            ])
        }
        // The exams on a month, so the calendar view has something to show.
        repository.addView("Exámenes", type: .calendar, to: subjects)
    }

    /// A work project's roadmap: tasks with date ranges, shown first as a timeline.
    @MainActor
    static func seedRoadmap(using repository: PageRepository, today: Date, calendar: Calendar = .current, me: (id: String, name: String)? = nil) {
        let page = repository.createPage(title: "Hoja de ruta · Rediseño web", icon: "chart-gantt", uuid: IDs.roadmap)
        let names = DatabaseNames(
            status: "Estado", notStarted: "Sin empezar", inProgress: "En curso", done: "Hecho",
            date: "Fechas", table: "Tabla", board: "Tablero"
        )
        let w = Writer(page: page, repository: repository)
        w.add(.callout, "Mantén pulsada una barra y arrástrala para moverla; tira de su borde derecho para cambiar cuándo termina.", marks: [("Mantén pulsada", .bold)])
        let (_, tasksPage) = repository.insertDatabase(in: page, after: page.orderedBlocks.last, names: names)
        repository.rename(tasksPage, to: "Tareas")
        guard let tasks = tasksPage.database,
              let status = tasks.orderedProperties.first(where: { $0.type == .status }),
              let dates = tasks.orderedProperties.first(where: { $0.type == .date }) else { return }
        let owner = repository.addProperty("Responsable", type: .person, to: tasks)
        let timeline = repository.addView("Cronograma", type: .timeline, to: tasks)
        timeline.sortKey = FractionalIndex.key(before: tasks.orderedViews.first?.sortKey)
        var config = timeline.settings
        config.timelineScale = .month
        timeline.settings = config

        let options = status.settings.options
        func day(_ offset: Int) -> Date {
            calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: today)) ?? today
        }
        let rows: [(String, Int, Int?, StatusGroup, String)] = [
            ("Entrevistas con usuarios", -12, -6, .done, "Lucía"),
            ("Arquitectura de la información", -5, 1, .inProgress, "Marcos"),
            ("Diseño visual", 0, 9, .inProgress, "Lucía"),
            ("Prototipo navegable", 6, 12, .toDo, "Marcos"),
            ("Pruebas con usuarios", 13, 17, .toDo, "Ana"),
            ("Lanzamiento", 21, nil, .toDo, "Equipo"),
        ]
        let people = samplePeople(me: me)
        repository.addPeople(people.map { ($0.id, $0.name) }, to: owner)
        for (title, start, end, group, person) in rows {
            repository.addRow(to: tasks, title: title, values: [
                status.uuid: CellValue(optionIDs: options.first { $0.group == group }.map { [$0.id] } ?? []),
                dates.uuid: CellValue(date: day(start), dateEnd: end.map(day)),
                owner.uuid: CellValue(optionIDs: people.filter { $0.sample == person }.map(\.id)),
            ])
        }
        addMineView(to: tasks, owner: owner, repository: repository)
    }

    /// The roadmap's people: three teammates, and the account itself in place of "Equipo"
    /// (so "Mine" has something to show).
    @MainActor
    private static func samplePeople(me: (id: String, name: String)?) -> [(sample: String, id: String, name: String)] {
        let mine = me.map { (id: People.id($0.id), name: $0.name.trimmingCharacters(in: .whitespaces)) }
        return [
            ("Lucía", "sample-lucia", "Lucía"),
            ("Marcos", "sample-marcos", "Marcos"),
            ("Ana", "sample-ana", "Ana"),
            ("Equipo", mine?.id ?? "sample-me", (mine?.name).flatMap { $0.isEmpty ? nil : $0 } ?? "Tú"),
        ]
    }

    /// A list of the rows assigned to whoever looks at it.
    @MainActor
    private static func addMineView(to tasks: Database, owner: PropertyDefinition, repository: PageRepository) {
        let mine = repository.addView("Mis tareas", type: .list, to: tasks)
        var config = mine.settings
        var filter = ViewFilter(property: owner.uuid, op: .contains)
        filter.optionID = People.me
        config.filters = [filter]
        mine.settings = config
    }

    /// Installs that have the roadmap from before people: its "Responsable" becomes a person
    /// property, but only while it still holds the sample's names (never someone's own words).
    @MainActor
    static func seedPeople(using repository: PageRepository, me: (id: String, name: String)?) {
        guard let page = repository.page(with: IDs.roadmap), page.trashedAt == nil,
              let tasks = page.orderedBlocks
                .filter({ $0.type == .databaseEmbed })
                .compactMap({ $0.linkedPageID.flatMap(repository.page(with:)) })
                .first(where: { $0.trashedAt == nil })?.database,
              let owner = tasks.orderedProperties.first(where: { $0.name == "Responsable" && $0.type == .text }) else { return }
        let people = samplePeople(me: me)
        let samples = Set(people.map(\.sample))
        let rows = tasks.liveRows
        let texts = rows.map { repository.value(of: owner.uuid, in: $0).text.trimmingCharacters(in: .whitespaces) }
        guard texts.allSatisfy({ $0.isEmpty || samples.contains($0) }) else { return }
        owner.type = .person
        repository.addPeople(people.map { ($0.id, $0.name) }, to: owner)
        for (row, text) in zip(rows, texts) {
            repository.setValue(CellValue(optionIDs: people.filter { $0.sample == text }.map(\.id)), for: owner, in: row)
        }
        // Views that filtered the names as words ("De Lucía") now pick the person.
        for view in tasks.orderedViews {
            var config = view.settings
            func pick(_ filter: inout ViewFilter) {
                guard filter.property == owner.uuid, filter.optionID == nil else { return }
                filter.optionID = people.first { $0.sample == filter.text.trimmingCharacters(in: .whitespaces) }?.id
            }
            for index in config.filters.indices { pick(&config.filters[index]) }
            for group in (config.filterGroups ?? []).indices {
                for index in config.filterGroups![group].filters.indices { pick(&config.filterGroups![group].filters[index]) }
            }
            if config != view.settings { repository.setSettings(config, of: view) }
        }
        if !tasks.orderedViews.contains(where: { $0.name == "Mis tareas" }) {
            addMineView(to: tasks, owner: owner, repository: repository)
        }
    }

    /// Charts: study hours by status in the study plan, the roadmap's tasks by status.
    @MainActor
    static func seedCharts(using repository: PageRepository) {
        let pages = repository.databasePages()
        if let topics = pages.first(where: { $0.parent?.uuid == IDs.studyPlan && $0.title == "Temas" })?.database,
           !topics.orderedViews.contains(where: { $0.type == .chart }),
           let hours = topics.orderedProperties.first(where: { $0.name == "Horas" && $0.type == .number }) {
            let view = repository.addView("Horas por estado", type: .chart, to: topics)
            var config = view.settings
            config.chartValue = hours.uuid
            repository.setSettings(config, of: view)
        }
        if let tasks = pages.first(where: { $0.parent?.uuid == IDs.roadmap && $0.title == "Tareas" })?.database,
           !tasks.orderedViews.contains(where: { $0.type == .chart }) {
            let view = repository.addView("Progreso", type: .chart, to: tasks)
            var config = view.settings
            config.chartStyle = .donut
            repository.setSettings(config, of: view)
        }
    }

    /// A row template and an "and (or)" filter in the roadmap's tasks.
    @MainActor
    static func seedTemplates(using repository: PageRepository) {
        guard let tasks = repository.databasePages().first(where: { $0.parent?.uuid == IDs.roadmap && $0.title == "Tareas" })?.database,
              tasks.templates.isEmpty,
              let status = tasks.orderedProperties.first(where: { $0.type == .status }) else { return }
        let options = status.settings.options
        func option(_ group: StatusGroup) -> String? { options.first { $0.group == group }?.id }

        let template = repository.addTemplate(to: tasks, title: "Nueva tarea de diseño")
        template.icon = "pencil"
        if let todo = option(.toDo) {
            repository.setValue(CellValue(optionIDs: [todo]), for: status, in: template)
        }
        let w = Writer(page: template, repository: repository)
        w.add(.heading3, "Objetivo")
        w.add(.paragraph, "")
        w.add(.heading3, "Hecho cuando")
        w.add(.todo, "Revisado con el equipo")
        w.add(.todo, "Probado en iPhone y Mac")
        w.add(.heading3, "Notas")
        w.add(.paragraph, "")
        if let table = tasks.orderedViews.first(where: { $0.type == .table }) {
            var config = table.settings
            config.defaultTemplate = template.uuid
            repository.setSettings(config, of: table)
        }

        // Lucía's open work: her tasks that haven't started or are under way.
        if let owner = tasks.orderedProperties.first(where: { $0.name == "Responsable" }),
           let todo = option(.toDo), let doing = option(.inProgress) {
            let view = repository.addView("De Lucía", type: .list, to: tasks)
            var mine = ViewFilter(property: owner.uuid, op: .contains)
            mine.text = "Lucía"
            if owner.type == .person { mine.optionID = "sample-lucia" }
            var notStarted = ViewFilter(property: status.uuid, op: .equals)
            notStarted.optionID = todo
            var underWay = ViewFilter(property: status.uuid, op: .equals)
            underWay.optionID = doing
            var config = view.settings
            config.filters = [mine]
            config.filterGroups = [FilterGroup(match: .any, filters: [notStarted, underWay])]
            repository.setSettings(config, of: view)
        }
    }

    /// Groups the study plan's topics by status and adds totals under its tables. Only
    /// touches views still as the plan made them, so a user's own changes stay.
    @MainActor
    static func seedGroups(using repository: PageRepository) {
        let databases = repository.databasePages().filter { $0.parent?.uuid == IDs.studyPlan }
        if let topics = databases.first(where: { $0.title == "Temas" })?.database,
           let view = topics.orderedViews.first(where: { $0.type == .table }),
           let status = topics.orderedProperties.first(where: { $0.type == .status }) {
            var config = view.settings
            if config.groupBy == nil, config.calculations == nil {
                config.groupBy = status.uuid
                config.setCalculation(.count, for: DatabaseField.title)
                if let hours = topics.orderedProperties.first(where: { $0.name == "Horas" }) {
                    config.setCalculation(.sum, for: hours.uuid)
                }
                repository.setSettings(config, of: view)
            }
        }
        if let subjects = databases.first(where: { $0.title == "Asignaturas" })?.database,
           let view = subjects.orderedViews.first(where: { $0.type == .table }) {
            var config = view.settings
            if config.calculations == nil {
                for property in subjects.orderedProperties {
                    switch (property.name, property.type) {
                    case ("Horas", .rollup): config.setCalculation(.sum, for: property.uuid)
                    case ("Progreso", .rollup): config.setCalculation(.average, for: property.uuid)
                    case (_, .date): config.setCalculation(.earliest, for: property.uuid)
                    default: break
                    }
                }
                repository.setSettings(config, of: view)
            }
        }
    }

    // MARK: - Medicine

    @MainActor
    private static func seedMedicine(_ hub: Page, _ repository: PageRepository) -> (cardiac: Page, neuron: Page) {
        let physiology = repository.createPage(title: "Fisiología", icon: "brain", parent: hub)
        let anatomy = repository.createPage(title: "Anatomía", icon: "book", parent: hub)
        let biochemistry = repository.createPage(title: "Bioquímica", icon: "flashcards", parent: hub)
        let exams = repository.createPage(title: "Exámenes y entregas", icon: "calendar-check", parent: hub)
        let questions = repository.createPage(title: "Banco de preguntas", icon: "highlighter", parent: hub)

        let cardiac = repository.createPage(title: "Tema 3 · Ciclo cardíaco", icon: "file-text", parent: physiology)
        let neuron = repository.createPage(title: "Tema 4 · Potencial de acción", icon: "file-text", parent: physiology)
        let upperLimb = repository.createPage(title: "Miembro superior", icon: "file-text", parent: anatomy)
        let krebs = repository.createPage(title: "Ciclo de Krebs", icon: "file-text", parent: biochemistry)

        // Hub.
        var w = Writer(page: hub, repository: repository)
        w.add(.callout, "Semestre de primavera. Próximo examen: Fisiología, 20 de enero.", marks: [("Fisiología, 20 de enero", .bold)])
        w.add(.heading2, "Asignaturas")
        w.link(physiology)
        w.link(anatomy)
        w.link(biochemistry)
        w.add(.heading2, "Esta semana")
        w.add(.todo, "Pasar a limpio el Tema 3 de Fisiología", checked: true)
        w.add(.todo, "Repasar el Banco de preguntas (15 min al día)", marks: [("15 min al día", .highlight)])
        w.add(.todo, "Prácticas de Anatomía: miembro superior, jueves 10:00", marks: [("jueves 10:00", .bold)])
        w.add(.todo, "Resumen del Ciclo de Krebs")
        w.add(.heading2, "Organización")
        w.link(exams)
        w.link(questions)
        w.add(.divider)
        w.add(.heading3, "Cómo estudio")
        w.add(.numbered, "Leer el tema una vez sin subrayar.")
        w.add(.numbered, "Hacer apuntes con títulos y listas cortas.", marks: [("títulos y listas cortas", .bold)])
        w.add(.numbered, "Convertir lo importante en preguntas desplegables.")
        w.add(.numbered, "Repasar las preguntas a los 1, 3 y 7 días.", marks: [("1, 3 y 7 días", .highlight)])
        w.add(.quote, "Recordar es la mejor forma de aprender: pregúntate antes de releer.")

        // Physiology hub.
        w = Writer(page: physiology, repository: repository)
        w.add(.paragraph, "Profesora: Dra. Ruiz · Martes y jueves, 9:00 · Aula 2.4", marks: [("Dra. Ruiz", .bold)])
        w.add(.heading2, "Temas")
        w.link(cardiac)
        w.link(neuron)
        w.add(.heading2, "Pendiente")
        w.add(.todo, "Entregar el informe de la práctica de ECG", checked: true)
        w.add(.todo, "Ver el vídeo sobre el ciclo de Wiggers")
        w.add(.todo, "Preguntar en tutoría por la ley de Frank-Starling")

        // Topic 3: the full set of tools in a real class note.
        w = Writer(page: cardiac, repository: repository)
        w.add(.callout, "Clave para el examen: relacionar cada fase con la apertura y el cierre de las válvulas.", marks: [("apertura y el cierre de las válvulas", .bold)])
        w.add(.heading2, "Idea general")
        w.add(.paragraph, "El ciclo cardíaco es la secuencia de contracción (sístole) y relajación (diástole) del corazón en cada latido. Dura unos 0,8 s a 75 lpm.", marks: [("sístole", .bold), ("diástole", .bold), ("0,8 s", .highlight)])
        w.add(.heading2, "Fases")
        w.add(.numbered, "Contracción isovolumétrica")
        w.add(.bulleted, "Se cierran las válvulas mitral y tricúspide (primer ruido, R1).", indent: 1, marks: [("primer ruido, R1", .bold)])
        w.add(.bulleted, "La presión sube sin que cambie el volumen.", indent: 1)
        w.add(.numbered, "Eyección")
        w.add(.bulleted, "Se abren las válvulas aórtica y pulmonar.", indent: 1)
        w.add(.bulleted, "Sale el volumen sistólico: unos 70 ml.", indent: 1, marks: [("70 ml", .highlight)])
        w.add(.numbered, "Relajación isovolumétrica")
        w.add(.bulleted, "Se cierran las válvulas semilunares (segundo ruido, R2).", indent: 1, marks: [("segundo ruido, R2", .bold)])
        w.add(.numbered, "Llenado ventricular")
        w.add(.bulleted, "Llenado rápido, diástasis y contracción auricular (el último 20 %).", indent: 1, marks: [("contracción auricular", .italic)])
        w.add(.heading2, "Valores que hay que saber")
        repository.setCodeLanguage(w.add(.code, "Gasto cardíaco = Frecuencia × Volumen sistólico\n5 l/min      ≈ 70 lpm    × 70 ml"), .plain)
        w.add(.bulleted, "Fracción de eyección normal: 55–70 %.", marks: [("55–70 %", .bold)])
        w.add(.bulleted, "Presión aórtica: 120/80 mmHg.")
        w.add(.quote, "«El corazón bombea lo que recibe» — ley de Frank-Starling.")
        w.add(.divider)
        w.add(.heading2, "Repaso rápido")
        w.toggle("¿Qué produce el primer ruido cardíaco?", answer: ["El cierre de las válvulas auriculoventriculares (mitral y tricúspide) al inicio de la sístole."])
        w.toggle("¿Qué es la fracción de eyección?", answer: ["El porcentaje del volumen telediastólico que se expulsa en cada latido. Normal: 55–70 %."])
        w.toggle("¿En qué fase no cambia el volumen ventricular?", answer: ["En la contracción y en la relajación isovolumétricas: todas las válvulas están cerradas."])
        w.add(.heading2, "Tareas del tema")
        w.add(.todo, "Dibujar el diagrama de Wiggers", checked: true)
        w.add(.todo, "Hacer las preguntas del final del capítulo")
        w.add(.paragraph, "Sigue en el siguiente tema:", marks: [])
        w.link(neuron)

        // Topic 4: with the drawn chart as a photo.
        w = Writer(page: neuron, repository: repository)
        w.add(.paragraph, "Cambio rápido y breve del potencial de membrana que permite a la neurona transmitir información. Es de «todo o nada».", marks: [("«todo o nada»", .bold)])
        if let chart = SampleArtwork.actionPotential() {
            repository.insertImage(in: neuron, after: neuron.orderedBlocks.last, data: chart, filename: "potencial-de-accion.png")
        }
        w.add(.heading2, "Fases")
        w.add(.numbered, "Despolarización: se abren los canales de Na⁺ dependientes de voltaje y entra sodio.", marks: [("Despolarización", .bold), ("entra sodio", .highlight)])
        w.add(.numbered, "Repolarización: se cierran los de Na⁺ y se abren los de K⁺; sale potasio.", marks: [("Repolarización", .bold), ("sale potasio", .highlight)])
        w.add(.numbered, "Hiperpolarización: el K⁺ sigue saliendo un momento y el potencial baja de −70 mV.", marks: [("Hiperpolarización", .bold)])
        w.add(.heading2, "Ecuación de Nernst")
        repository.setCodeLanguage(w.add(.code, "E(ion) = (61 / z) · log10( [ion]fuera / [ion]dentro )   (mV, a 37 °C)"), .plain)
        w.add(.paragraph, "El potencial de reposo es de unos −70 mV, más cerca del equilibrio del potasio que del sodio.", marks: [("−70 mV", .bold)])
        w.add(.heading2, "Repaso rápido")
        w.toggle("¿Qué es el periodo refractario absoluto?", answer: ["El tiempo en que no puede generarse otro potencial de acción, porque los canales de Na⁺ están inactivados."])
        w.toggle("¿Por qué la conducción es más rápida en fibras mielinizadas?", answer: ["Por la conducción saltatoria: el impulso salta de un nódulo de Ranvier al siguiente."])

        // Anatomy.
        w = Writer(page: anatomy, repository: repository)
        w.add(.paragraph, "Prácticas en sala de disección los jueves. Llevar bata y atlas.", marks: [("jueves", .bold)])
        w.link(upperLimb)
        w = Writer(page: upperLimb, repository: repository)
        w.add(.heading2, "Plexo braquial")
        w.add(.paragraph, "Raíces C5–T1. Regla para recordarlo: Raíces, Troncos, Divisiones, Fascículos y Ramas.", marks: [("C5–T1", .bold), ("Raíces, Troncos, Divisiones, Fascículos y Ramas", .italic)])
        w.add(.bulleted, "Fascículo lateral")
        w.add(.bulleted, "Nervio musculocutáneo", indent: 1)
        w.add(.bulleted, "Fascículo posterior")
        w.add(.bulleted, "Nervio radial: extensores del brazo y antebrazo", indent: 1)
        w.add(.bulleted, "Nervio axilar: deltoides y redondo menor", indent: 1)
        w.add(.bulleted, "Fascículo medial")
        w.add(.bulleted, "Nervio cubital", indent: 1)
        w.add(.heading2, "Nombres actualizados")
        w.add(.bulleted, "Músculo supinador largo → braquiorradial", marks: [("supinador largo", .strikethrough), ("braquiorradial", .bold)])
        w.add(.bulleted, "Nervio mediano: «el nervio del ojo de la mano»", marks: [("«el nervio del ojo de la mano»", .italic)])
        w.add(.heading2, "Repaso rápido")
        w.toggle("Lesión del nervio radial: ¿qué signo aparece?", answer: ["Mano caída: no se pueden extender la muñeca ni los dedos."])

        // Biochemistry.
        w = Writer(page: biochemistry, repository: repository)
        w.link(krebs)
        w = Writer(page: krebs, repository: repository)
        w.add(.callout, "Ocurre en la matriz mitocondrial. Por cada acetil-CoA: 3 NADH, 1 FADH₂ y 1 GTP.", marks: [("3 NADH, 1 FADH₂ y 1 GTP", .bold)])
        for step in ["Citrato sintasa", "Aconitasa", "Isocitrato deshidrogenasa (genera NADH y CO₂)", "α-cetoglutarato deshidrogenasa (genera NADH y CO₂)", "Succinil-CoA sintetasa (genera GTP)", "Succinato deshidrogenasa (genera FADH₂)", "Fumarasa", "Malato deshidrogenasa (genera NADH)"] {
            w.add(.numbered, step)
        }
        w.toggle("Regla para memorizar los intermediarios", answer: ["«Cita a Isa con Alfa en el Súper Súper Fumando Mal»: citrato, isocitrato, α-cetoglutarato, succinil-CoA, succinato, fumarato, malato y oxalacetato."])

        // Exams.
        w = Writer(page: exams, repository: repository)
        w.add(.paragraph, "Todas las fechas del semestre en un sitio. Marca cada una al terminarla.")
        w.add(.heading3, "Enero")
        w.add(.todo, "Bioquímica · parcial · 13 de enero", checked: true, marks: [("13 de enero", .bold)])
        w.add(.todo, "Fisiología · final · 20 de enero", marks: [("20 de enero", .bold), ("final", .highlight)])
        w.add(.todo, "Anatomía · práctico · 27 de enero", marks: [("27 de enero", .bold)])
        w.add(.heading3, "Entregas")
        w.add(.todo, "Informe de la práctica de ECG", checked: true)
        w.add(.todo, "Trabajo en grupo de Bioquímica · 30 de enero")

        // Question bank.
        w = Writer(page: questions, repository: repository)
        w.add(.paragraph, "Cada desplegable es una pregunta con su respuesta escondida. Pronto podrás repasarlas como tarjetas.", marks: [("Pronto", .italic)])
        w.add(.heading3, "Fisiología")
        w.toggle("¿Cuál es el marcapasos natural del corazón?", answer: ["El nódulo sinoauricular, en la aurícula derecha."])
        w.toggle("¿Qué ion entra en la despolarización neuronal?", answer: ["El sodio (Na⁺)."])
        w.heading3AndToggle("Anatomía", question: "¿Qué nervio inerva el deltoides?", answer: "El nervio axilar (C5–C6).")
        w.heading3AndToggle("Bioquímica", question: "¿Dónde ocurre el ciclo de Krebs?", answer: "En la matriz mitocondrial.")

        return (cardiac, neuron)
    }

    // MARK: - Work

    @MainActor
    private static func seedWork(_ hub: Page, _ repository: PageRepository) -> (launch: Page, weekly: Page) {
        let launch = repository.createPage(title: "Proyecto · Lanzamiento de la app", icon: "target", parent: hub)
        let meetings = repository.createPage(title: "Reuniones", icon: "meeting", parent: hub)
        let goals = repository.createPage(title: "Objetivos del trimestre", icon: "star", parent: hub)
        let ideas = repository.createPage(title: "Ideas", icon: "bulb-soft", parent: hub)
        let weekly = repository.createPage(title: "Reunión semanal · 9 dic", icon: "users", parent: meetings)
        let design = repository.createPage(title: "Revisión con diseño · 11 dic", icon: "users", parent: meetings)

        // Hub.
        var w = Writer(page: hub, repository: repository)
        w.add(.callout, "Objetivo del trimestre: lanzar la versión 1.0 el 15 de febrero.", marks: [("15 de febrero", .bold)])
        w.add(.heading2, "Hoy")
        w.add(.todo, "Revisar el plan de lanzamiento con Ana", checked: true)
        w.add(.todo, "Enviar el presupuesto de marketing", marks: [("presupuesto", .bold)])
        w.add(.todo, "Preparar la demo del viernes", marks: [("viernes", .highlight)])
        w.add(.heading2, "Proyectos")
        w.link(launch)
        w.link(goals)
        w.add(.heading2, "Equipo")
        w.link(meetings)
        w.link(ideas)

        // Project.
        w = Writer(page: launch, repository: repository)
        w.add(.paragraph, "Llevar la app a la App Store con una primera versión pequeña, estable y bonita.", marks: [("pequeña, estable y bonita", .bold)])
        w.add(.callout, "Fecha de lanzamiento: 15 de febrero. Responsable: Marta.", marks: [("15 de febrero", .bold)])
        w.add(.heading2, "Equipo")
        w.add(.bulleted, "Marta · producto y coordinación", marks: [("Marta", .bold)])
        w.add(.bulleted, "Ana · diseño", marks: [("Ana", .bold)])
        w.add(.bulleted, "Luis · desarrollo", marks: [("Luis", .bold)])
        w.add(.heading2, "Hitos")
        w.add(.todo, "Diseño final aprobado", checked: true)
        w.add(.todo, "Beta con 50 usuarios", checked: true)
        w.add(.todo, "Corregir los errores de la beta")
        w.add(.todo, "Fichas de la App Store", indent: 1)
        w.add(.todo, "Capturas en español e inglés", indent: 2)
        w.add(.todo, "Lanzamiento", marks: [("Lanzamiento", .bold)])
        w.add(.heading2, "Riesgos")
        w.toggle("La revisión de Apple tarda más de lo previsto", answer: ["Enviar la versión una semana antes y tener lista una nota de prensa sin fecha cerrada."])
        w.toggle("Faltan capturas traducidas", answer: ["Ana prepara la plantilla esta semana; Luis genera las capturas automáticamente."])
        w.add(.heading2, "Decisiones")
        w.add(.quote, "Lanzamos sin modo oscuro y lo añadimos en la 1.1. — Reunión del 9 de diciembre")
        w.add(.heading2, "Configuración de la beta")
        w.add(.paragraph, "Lo que Luis sube a la app para activar funciones durante la beta.")
        let config = w.add(.code, "{\n  \"version\": \"1.0.0\",\n  \"beta\": true,\n  \"maxUsers\": 50,\n  \"features\": [\"sync\", \"jot\", \"widgets\"],\n  \"supportEmail\": null\n}")
        repository.setCodeLanguage(config, .json)
        w.add(.heading2, "Notas de reuniones")
        w.link(weekly)
        w.link(design)
        w.add(.divider)
        w.add(.paragraph, "Antes: lanzar en enero. Ahora: 15 de febrero, con la beta cerrada.", marks: [("lanzar en enero", .strikethrough), ("15 de febrero", .bold)])

        // Meetings.
        w = Writer(page: meetings, repository: repository)
        w.add(.paragraph, "Una página por reunión: asistentes, agenda, decisiones y acciones.")
        w.link(weekly)
        w.link(design)

        w = Writer(page: weekly, repository: repository)
        w.add(.paragraph, "Asistentes: Marta, Ana, Luis · 30 min", marks: [("Asistentes:", .bold)])
        w.add(.heading2, "Agenda")
        w.add(.numbered, "Estado de la beta")
        w.add(.numbered, "Fecha de lanzamiento")
        w.add(.numbered, "Presupuesto de marketing")
        w.add(.heading2, "Notas")
        w.add(.bulleted, "La beta va bien: 4,6 de valoración media y 3 errores importantes.", marks: [("4,6", .bold)])
        w.add(.bulleted, "El modo oscuro no llega a tiempo.")
        w.add(.heading2, "Decisiones")
        w.add(.callout, "Lanzamos el 15 de febrero, sin modo oscuro.", marks: [("15 de febrero", .bold)])
        w.add(.heading2, "Acciones")
        w.add(.todo, "Luis: corregir los 3 errores de la beta", marks: [("Luis:", .bold)])
        w.add(.todo, "Ana: plantilla de capturas", checked: true, marks: [("Ana:", .bold)])
        w.add(.todo, "Marta: presupuesto de marketing", marks: [("Marta:", .bold)])
        w.add(.paragraph, "Proyecto:")
        w.link(launch)

        w = Writer(page: design, repository: repository)
        w.add(.paragraph, "Asistentes: Ana, Marta", marks: [("Asistentes:", .bold)])
        w.add(.bulleted, "Iconos más finos y uniformes en toda la app.", marks: [("más finos", .highlight)])
        w.add(.bulleted, "Menos color: el azul solo para lo importante.")
        w.add(.todo, "Ana: revisar la pantalla de inicio", marks: [("Ana:", .bold)])

        // Goals.
        w = Writer(page: goals, repository: repository)
        w.add(.heading2, "1. Lanzar la versión 1.0")
        w.add(.todo, "Publicada en la App Store antes del 15 de febrero")
        w.add(.todo, "Valoración media de 4,5 o más")
        w.add(.heading2, "2. Conseguir los primeros usuarios")
        w.add(.todo, "1.000 descargas el primer mes")
        w.add(.todo, "200 personas en la lista de espera", checked: true)
        w.add(.quote, "Pocos objetivos, medibles y con fecha.")

        // Ideas.
        w = Writer(page: ideas, repository: repository)
        w.add(.paragraph, "Apuntes rápidos con la barra «Apunta algo…». Luego los ordenas.")
        w.add(.bulleted, "Widget con las tareas de hoy")
        w.add(.bulleted, "Plantilla para notas de reunión")
        w.add(.bulleted, "Modo concentración: ocultar todo menos el texto")

        return (launch, weekly)
    }
}

/// Appends blocks to a page, with inline marks given as substrings of the text.
@MainActor
private struct Writer {
    let page: Page
    let repository: PageRepository

    @discardableResult
    func add(_ type: BlockType, _ text: String = "", indent: Int = 0, checked: Bool = false, marks: [(String, TextMarks)] = []) -> Block {
        let block = repository.appendBlock(to: page, type: type, text: text, indent: indent, isChecked: checked)
        if !marks.isEmpty {
            let ns = text as NSString
            var rich = RichText.empty
            for (substring, mark) in marks {
                let range = ns.range(of: substring)
                guard range.location != NSNotFound else { continue }
                rich = rich.toggling(mark, in: range.location..<(range.location + range.length), textLength: ns.length)
            }
            repository.setText(block, text, rich: rich)
        }
        return block
    }

    /// A collapsed question with its answer inside.
    func toggle(_ question: String, answer: [String]) {
        let block = add(.toggle, question)
        for line in answer {
            add(.paragraph, line, indent: 1)
        }
        repository.setCollapsed(block, true)
    }

    func heading3AndToggle(_ heading: String, question: String, answer: String) {
        add(.heading3, heading)
        toggle(question, answer: [answer])
    }

    func link(_ target: Page) {
        repository.insertPageLink(in: page, after: page.orderedBlocks.last, to: target)
    }

    /// A handwriting canvas with an optional drawing (`PKDrawing.dataRepresentation()`).
    @discardableResult
    func canvas(paper: PaperStyle, height: Double, drawing: Data?) -> Block {
        let block = repository.insertCanvas(in: page, after: page.orderedBlocks.last, paper: paper, height: height)
        if let drawing, let canvas = block.canvas {
            repository.setDrawing(canvas, drawing)
        }
        return block
    }

    /// A to-do with a due date and, optionally, a reminder and a repeat (weekly and monthly
    /// repeats take the due day's weekday or day of the month).
    @discardableResult
    func task(_ text: String, due: DueDay, remind: ReminderTime? = nil, alarm: Bool = false, repeats: RepeatRule? = nil, checked: Bool = false) -> Block {
        let block = add(.todo, text, checked: checked)
        repository.setDue(block, due)
        if let remind { repository.setReminder(block, remind) }
        if alarm { repository.setAlarm(block, true) }
        if let repeats { repository.setRepeat(block, repeats) }
        return block
    }
}
