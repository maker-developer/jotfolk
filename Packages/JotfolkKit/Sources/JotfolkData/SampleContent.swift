import Foundation
import SwiftData
import JotfolkCore

/// The welcome pages created on first launch.
///
/// Seeds use fixed UUIDs, so when iCloud sync arrives each device can recognize pages that
/// another device already created and skip them instead of duplicating them.
public enum SampleContent {
    static let seededKey = "jotfolk.didSeedWelcomeContent"

    enum IDs {
        static let welcome = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000001")!
        static let gettingStarted = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000002")!
        static let biology = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000003")!
        static let cell = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000004")!
        static let exams = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000005")!
        static let project = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000006")!
        static let meetings = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000007")!
    }

    /// Creates the welcome pages once per install.
    @MainActor
    public static func seedIfNeeded(in context: ModelContext, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: seededKey) else { return }
        let repository = PageRepository(context: context)
        // Another device (or an earlier install) may already have created them.
        if repository.page(with: IDs.welcome) == nil {
            seed(using: repository, spanish: prefersSpanish)
        }
        defaults.set(true, forKey: seededKey)
        try? context.save()
    }

    static var prefersSpanish: Bool {
        (Locale.preferredLanguages.first ?? "en").hasPrefix("es")
    }

    @MainActor
    static func seed(using repository: PageRepository, spanish es: Bool) {
        let welcome = repository.createPage(title: es ? "Te damos la bienvenida a Jotfolk" : "Welcome to Jotfolk", icon: "sparkle", uuid: IDs.welcome)
        repository.appendBlock(to: welcome, type: .paragraph, text: es
            ? "Jotfolk junta en cada página el texto en bloques y la escritura a mano con Apple Pencil."
            : "Jotfolk brings typed blocks and Apple Pencil handwriting together on every page.")
        repository.appendBlock(to: welcome, type: .heading2, text: es ? "Para empezar" : "To get started")
        repository.appendBlock(to: welcome, type: .todo, text: es ? "Crea una página con el botón +" : "Create a page with the + button")
        repository.appendBlock(to: welcome, type: .todo, text: es ? "Arrastra páginas en la barra lateral para ordenarlas" : "Drag pages in the sidebar to reorder them")
        repository.appendBlock(to: welcome, type: .todo, text: es ? "Mantén pulsada una página para ver más opciones" : "Long-press or right-click a page for more options")

        let gettingStarted = repository.createPage(title: es ? "Cómo organizar tus apuntes" : "How to organize your notes", icon: "graduation-cap", parent: welcome, uuid: IDs.gettingStarted)
        repository.appendBlock(to: gettingStarted, type: .paragraph, text: es
            ? "Usa una página por asignatura o proyecto, y subpáginas para cada tema, reunión o entrega."
            : "Use one page per subject or project, and subpages for each topic, meeting or deliverable.")

        let biology = repository.createPage(title: es ? "Biología" : "Biology", icon: "book", uuid: IDs.biology)
        let cell = repository.createPage(title: es ? "Tema 4 · La célula" : "Unit 4 · The cell", icon: "file-text", parent: biology, uuid: IDs.cell)
        repository.appendBlock(to: cell, type: .paragraph, text: es
            ? "La célula es la unidad básica de la vida. Las eucariotas tienen un núcleo definido."
            : "The cell is the basic unit of life. Eukaryotic cells have a defined nucleus.")
        repository.appendBlock(to: cell, type: .heading2, text: es ? "Orgánulos principales" : "Main organelles")
        repository.appendBlock(to: cell, type: .bulleted, text: es ? "Núcleo: guarda el ADN." : "Nucleus: stores the DNA.")
        repository.appendBlock(to: cell, type: .bulleted, text: es ? "Mitocondria: produce la energía (ATP)." : "Mitochondria: produce energy (ATP).")
        repository.appendBlock(to: cell, type: .todo, text: es ? "Leer páginas 40–52" : "Read pages 40–52", isChecked: true)
        repository.appendBlock(to: cell, type: .todo, text: es ? "Hacer el esquema de la membrana" : "Sketch the cell membrane")
        repository.createPage(title: es ? "Exámenes" : "Exams", icon: "calendar-check", parent: biology, uuid: IDs.exams)

        repository.createPage(title: es ? "Trabajo de fin de grado" : "Final project", icon: "notebook-pen", uuid: IDs.project)
        repository.createPage(title: es ? "Reuniones" : "Meetings", icon: "users", uuid: IDs.meetings)
    }
}
