#if DEBUG
import Foundation
import JotfolkCore
import JotfolkData

/// Jot working without the AI, to see its cursor at work: the same turns a model would send, run
/// by the real tools on the sample pages. `-jotScript folder|read|write|ask|home` and `-openJot run`.
enum JotScript {
    nonisolated(unsafe) private static var round = 0

    /// Writes the app's own tools as the agents' server offers them (supabase/functions/agents/
    /// appTools.ts), so they're described in one place: `-dumpAppTools`, then copy the file.
    static func dumpAppTools() {
        let wanted = ["create_task", "make_folder", "set_look", "set_favorite", "place_page", "duplicate_page", "list_library", "list_trash", "restore_page", "spread_late",
                      "read_sheet", "make_spreadsheet", "write_cells", "add_chart", "create_database", "add_rows", "update_rows", "add_property", "rename_property", "set_view", "delete_rows"]
        let own = ["open_place", "read_home", "change_home", "make_smart_folder", "remove_smart_folder", "publish_page", "read_comments", "add_comment", "look_at_screen", "press_button"]
        let all = (AssistantTools.declarations.arrayValue ?? []).filter { wanted.contains($0["name"]?.stringValue ?? "") } + JotAppTools.declarations.filter { own.contains($0["name"]?.stringValue ?? "") }
        guard let data = try? JSONValue.array(all).data() else { return }
        try? data.write(to: URL.documentsDirectory.appendingPathComponent("appTools.json"))
    }

    nonisolated static var isOn: Bool { ProcessInfo.processInfo.arguments.contains("-jotScript") }

    nonisolated static var question: String {
        switch name {
        case "read": "¿Qué me queda esta semana?"
        case "write": "Apúntame tres ideas para el lanzamiento"
        case "ask": "Hazme un plan de repaso"
        case "preview": "Ábreme la vista previa de Acuarela"
        case "home": "Ponme en Inicio una cuenta atrás para el examen"
        default: "Quiero lanzar una marca de ropa en marzo"
        }
    }

    private nonisolated static var name: String {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "-jotScript").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "folder"
    }

    private nonisolated static func call(_ name: String, _ args: JSONValue) -> JSONValue { ["functionCall": ["name": .string(name), "args": args]] }
    private nonisolated static func day(_ offset: Int) -> JSONValue { .string(DueDay.today().adding(days: offset).string) }

    /// The next turn, as parts.
    nonisolated static func next() -> [JSONValue] {
        defer { round += 1 }
        let turns: [[JSONValue]] = switch name {
        case "read": [
            [call("read_page", ["page": "Mi semana"])],
            [["text": "Te quedan **cuatro cosas**: llamar a la abuela, llevar la ropa a la lavandería, renovar el carnet y pedir cita con el dentista. "], ["text": "Lo más urgente es la abuela, que es hoy."]],
        ]
        case "write": [
            [call("add_blocks", ["page": "Ideas", "blocks": [
                ["type": "heading2", "text": "Para el lanzamiento"],
                ["type": "bulleted", "text": "Enseñar el proceso: un vídeo corto de cómo se hace cada prenda, de la tela a la etiqueta."],
                ["type": "bulleted", "text": "Lista de espera con un detalle para los primeros cincuenta."],
                ["type": "bulleted", "text": "Un día de puertas abiertas en el taller, con café y las muestras colgadas."],
            ]])],
            [["text": "Te dejé tres ideas en **Ideas**, bajo «Para el lanzamiento»."]],
        ]
        case "ask": [
            [call("ask_choice", ["question": "¿Para qué examen es?", "options": ["Fisiología", "Anatomía", "Los dos"], "recommended": "Fisiología"])],
            [["text": "Perfecto."]],
        ]
        case "preview": [
            [call("press_button", ["button": "Vista previa", "page": "Acuarela"])],
            [["text": "Aquí la tienes, en marcha."]],
        ]
        case "home": [
            [call("read_home", [:])],
            [call("change_home", ["action": "add", "kind": "countdown", "size": "small", "color": "coral", "title": "Examen de Anatomía", "day": day(12)])],
            [call("change_home", ["action": "add", "kind": "focus", "size": "small", "color": "leaf", "minutes": 25])],
            [["text": "Ya tienes la cuenta atrás en Inicio, y a su lado un temporizador para estudiar."]],
        ]
        default: [
            [call("make_folder", ["title": "Marca de ropa", "color": "coral", "icon": "bag"])],
            [call("create_page", ["title": "Idea y público", "parent": "Marca de ropa", "blocks": [
                ["type": "paragraph", "text": "Ropa cómoda y bien hecha para gente que trabaja de pie todo el día: enfermeras, camareros, profesores."],
                ["type": "heading2", "text": "Qué la hace distinta"],
                ["type": "bulleted", "text": "Tejidos que aguantan cien lavados sin perder el color."],
                ["type": "bulleted", "text": "Tallas reales, probadas con personas de verdad."],
                ["type": "todo", "text": "Hablar con diez personas que trabajen de pie"],
            ]])],
            [call("create_task", ["text": "Elegir 3 diseños", "page": "Idea y público", "due": day(3)]), call("create_task", ["text": "Pedir muestras a dos talleres", "page": "Idea y público", "due": day(6)])],
            [["text": "Ya tienes **Marca de ropa** en marcha: la idea escrita y las dos primeras tareas en tu calendario."]],
        ]
        }
        return round < turns.count ? turns[round] : [["text": "Listo."]]
    }
}
#endif
