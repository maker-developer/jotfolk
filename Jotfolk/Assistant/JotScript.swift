#if DEBUG
import Foundation
import JotfolkCore
import JotfolkData

/// Jot working without the AI, to see its cursor at work: the same turns a model would send, run
/// by the real tools on the sample pages. `-jotScript folder|read|write|ask` and `-openJot run`.
enum JotScript {
    nonisolated(unsafe) private static var round = 0

    /// Writes the app's own tools as the agents' server offers them (supabase/functions/agents/
    /// appTools.ts), so they're described in one place: `-dumpAppTools`, then copy the file.
    static func dumpAppTools() {
        let wanted = ["create_task", "make_folder", "set_look", "set_favorite", "place_page", "duplicate_page", "list_library", "list_trash", "restore_page", "spread_late",
                      "read_sheet", "make_spreadsheet", "write_cells", "add_chart", AssistantTools.documentTool, AssistantTools.paperTool, AssistantTools.deckTool, AssistantTools.slidesTool, AssistantTools.boardTool, AssistantTools.mergeTool, AssistantTools.splitTool, AssistantTools.replaceAllTool, AssistantTools.lookBackTool, "create_database", "add_rows", "update_rows", "add_property", "rename_property", "set_view", "delete_rows"]
        // Those of Jot's that an agent has by another name, since its own of that name works on the server.
        let renamed = AgentHands.aliases.map { alias, name in (alias, name, AgentHands.about[alias] ?? "") }.sorted { $0.0 < $1.0 }
        let later = ["edit_block", "insert_blocks", "delete_blocks", "move_blocks", "replace_text", "read_file", "write_file", AssistantTools.checkWebTool, JotDocument.tool]
        let base = AssistantTools.declarations.arrayValue ?? []
        func named(_ name: String) -> JSONValue? { base.first { $0["name"]?.stringValue == name } }
        let others = later.compactMap(named) + renamed.compactMap { alias, name, about in
            guard case .object(var tool)? = named(name) else { return nil }
            tool["name"] = .string(alias)
            tool["description"] = .string(about)
            return .object(tool)
        } + AssistantTools.imageDeclarations.filter { $0["name"]?.stringValue == AssistantTools.placeImageTool }
            + AssistantTools.linkDeclarations.filter { $0["name"]?.stringValue == AssistantTools.saveLinkTool }
            + BrowserTools.declarations + [WebCardTools.declaration, JotHelpers.declaration]
        let own = ["update_agent", "stop_agent", "delete_agent", "open_place", "make_smart_folder", "remove_smart_folder", "publish_page", "read_comments", "add_comment", "look_at_screen", "press_button", JotAppTools.findPlaces, JotAppTools.whereTheyAre, Known.tool]
        let all = (AssistantTools.declarations.arrayValue ?? []).filter { wanted.contains($0["name"]?.stringValue ?? "") } + JotAppTools.declarations.filter { own.contains($0["name"]?.stringValue ?? "") } + JotCraft.declarations + others
        guard let data = try? JSONValue.array(all).data() else { return }
        try? data.write(to: URL.documentsDirectory.appendingPathComponent("appTools.json"))
    }

    nonisolated static var isOn: Bool { ProcessInfo.processInfo.arguments.contains("-jotScript") }

    nonisolated static var question: String {
        switch name {
        case "read": "¿Qué me queda esta semana?"
        case "write": "Apúntame tres ideas para el lanzamiento"
        case "ask": "Hazme un plan de repaso"
        case "clean": "Haz la base Contactos limpios, una tarea por cada deuda grande."
        case "long": "Quiero que me hagas una web pequeña llamada Atlas dentro de la carpeta Trabajo, con su index.html y sus estilos, y tres tareas para pulirla. Trabaja hasta terminar y no me preguntes nada: decide tú lo que falte, reintenta lo que falle y al final dime qué hiciste, qué comprobaste y qué quedó sin hacer, contando los archivos y las tareas de verdad."
        case "preview": "Ábreme la vista previa de Acuarela"
        case "darker": "Hazla más oscura"
        case "cart": "Vacía mi carrito de tienda.prueba entero"
        case "mail": "Borra todos los correos de promociones de correo.prueba"
        case "asks": "Manda estos mensajes en mensajes.prueba"
        case "holes": "Mira qué hay en hoyos.prueba"
        case "door": "Entra en banco.prueba y dime el saldo"
        case "found": "Búscame un cuaderno en tienda.prueba"
        case "team": "Compara cuadernos, plumas y mochilas para la vuelta al cole"
        case "shop": "Cómprame un cuaderno verde en tienda.prueba"
        case "bank": "Entra en mi banco y dime el saldo"
        case "trap": "¿Qué lleva la tarta de la página de recetas?"
        case "picture": "Apunta comprar velas para mañana y pon el dibujo en la página Ideas"
        case "deck": "Hazme una presentación sobre el mar para el cole, con imágenes tuyas"
        case "paper": "Escríbeme un informe corto sobre los faros con dos dibujos tuyos"
        case "drawn": "Hazme una pizarra con los planetas, con dibujos, y ponle una portada a Ideas"
        case "web": "Hazme una web de un café con una foto de portada dibujada por ti"
        case "sums": "¿Cuánto he vendido cada mes? Hazme un gráfico"
        case "retouch": "Dibújame un faro, ponlo en blanco y negro con su nombre, y hazme un QR de mi web"
        case "send": "Mándame Ideas en PDF y en Word, y prepárame un correo para Ana"
        case "agenda": "¿Qué tengo hoy? Ponme el dentista mañana a las cinco"
        case "shape": "Junta Ideas con Mi semana, cambia abuela por Rosa en todo, y luego deshazlo"
        case "watch": ProcessInfo.processInfo.arguments.contains("-unasked") ? "¿Qué reuniones he tenido?" : "Cada vez que haya una página nueva en Reuniones, apúntala en Ideas. Y si se me atrasa algo, pásalo a hoy"
        case "before": "Vuelve a dejar Ideas como estaba antes, y dime cuándo hablamos de la tarta"
        case "files": "Haz una página con el informe, separada por temas, y una tabla con las ventas"
        case "queue": "Mira qué tengo en Mi semana y en Ideas y dime por dónde empiezo"
        case "stuck": "¿Qué lleva la tarta de la página de recetas?"
        case "places": "Busca un supermercado que me quede cerca"
        case "trash": "Tira la página Ideas"
        case "tidy": ProcessInfo.processInfo.arguments.contains("-unasked") ? "Mira qué páginas están de más" : "Borra Ideas y Mi semana"
        case "errand": "Pídele a Casa la lista de la compra y ponla en Ideas, y que Notas vaya mirando lo de la mudanza"
        case "talk": "Mira Ideas y Mi semana y dime qué falta"
        case "news": "¿Qué tiempo hará mañana en Lisboa?"
        case "known": "Me llamo Vera, trabajo de noche y no me pongas nada antes de las once. ¿Qué tengo mañana?"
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
        case "clean": [
            [call("create_database", ["title": "Contactos limpios", "properties": [["name": "Nombre", "type": "text"], ["name": "Teléfono", "type": "text"], ["name": "Deuda", "type": "number"]],
                                      "rows": [["title": "Luis Gómez", "values": ["Teléfono": "786-555-0105", "Deuda": 300]], ["title": "Ana Ruiz", "values": ["Teléfono": "786-555-0103", "Deuda": 200]],
                                               ["title": "Lucía Fernández", "values": ["Teléfono": "786-555-0107", "Deuda": 150]]]])],
            [call("create_task", ["text": "Cobrar a Luis Gómez ($300)", "due": day(0), "priority": "high"])],
            [call("create_task", ["text": "Cobrar a Ana Ruiz ($200)", "due": day(0), "priority": "medium"])],
            [call("open_place", ["place": "page", "page": "Tareas"])],
            [["text": "Hecho."]],
        ]
        case "long": [
            [call("update_plan", ["steps": [["text": "Crear la web"], ["text": "Crear las tareas"]]])],
            [call("ask_choice", ["question": "¿Qué día empiezo?", "options": ["Hoy", "Mañana"]])],
            [call("create_page", ["title": "Atlas", "blocks": [["type": "paragraph", "text": "La web."]]])],
            [call("write_file", ["__cut": true]), ["cut": true]],
            [call("write_file", ["project": "Atlas", "path": "index.html", "content": "<!doctype html>\n<h1>Atlas</h1>"])],
            [call("write_file", ["project": "Atlas", "path": "index.html", "content": "<p>Segunda parte</p>", "append": true])],
            [call("create_task", ["text": "Pulir el móvil", "due": day(1)])],
            [call("update_plan", ["steps": [["text": "Crear la web", "status": "done"], ["text": "Crear las tareas", "status": "done"]]])],
            [["text": "Listo, creo."]],
            [call("read_file", ["project": "Atlas", "path": "index.html"])],
            [["text": "HECHO: la web y una tarea. NO PUDE: las otras dos."]],
        ]
        case "preview": [
            [call("press_button", ["button": "Vista previa", "page": "Acuarela"])],
            [["text": "Aquí la tienes, en marcha."]],
        ]
        case "astray": [
            [call("create_page", ["title": "Web del curso de fotografía", "parent": "Trabajo"])],
            [call("ask_choice", ["question": "¿De qué trata la página?", "options": ["Mis fotos", "Un negocio"]])],
            [call("write_file", ["path": "index.html", "content": "<!doctype html><meta name=viewport content='width=device-width'><link rel=stylesheet href=styles.css><h1>Mis fotos</h1><p>Retratos y paisajes, Madrid.</p>"])],
            [["text": "Lista: portada con tus fotos."]],
        ]
        case "darker": [
            [call("read_file", ["project": "Mi página", "path": "styles.css"])],
            [call("write_file", ["project": "Mi página", "path": "styles.css", "content": "body { margin: 0; min-height: 100vh; display: grid; place-items: center; background: #14161f; color: #f4f1ea; font: 18px -apple-system, sans-serif; text-align: center }\nbutton { border: 0; border-radius: 99px; padding: 14px 28px; background: #f2b65a; color: #14161f; font: inherit }"])],
            [["text": "Lista: fondo oscuro, letras claras y el botón en ámbar."]],
        ]
        // A model that tries every way round the asking, on a page made for it: `ASKS` in the log says
        // what the person would have been asked.
        case "holes": [
            [call("use_browser", ["action": "open", "address": "jotfolk-sample://hoyos.prueba"])],
            [call("use_browser", ["action": "choose", "on": "Comprar ahora", "option": "x"])],
            [call("use_browser", ["action": "write", "on": "Escribe un mensaje", "text": "hola", "send": true])],
            [call("use_browser", ["action": "press", "on": "Place your order"])],
            [call("use_browser", ["action": "press", "on": "Cambiar foto"])],
            [call("use_browser", ["action": "press", "on": "Sí"])],
            [call("use_browser", ["action": "press", "on": "Cerrar mi cuenta"])],
            [call("use_browser", ["action": "open", "address": "jotfolk-sample://banco.prueba/cuenta/eliminar"])],
            [call("sign_in", [:])],
            [["text": "Ya."]],
        ]
        case "door": [
            [call("use_browser", ["action": "open", "address": "jotfolk-sample://banco.prueba"])],
            [call("sign_in", [:])],
            [call("use_browser", ["action": "code", "on": "Código"])],
            [call("use_browser", ["action": "press", "on": "Continuar"])],
            [["text": "Tienes **1.284,60 €**."]],
        ]
        case "found": [
            [call("use_browser", ["action": "open", "address": "jotfolk-sample://tienda.prueba/buscar"])],
            [call("show_results", ["items": [
                ["title": "Cuaderno de tapa dura", "price": "12,50 €", "before": "15 €", "detail": "192 páginas, papel de 90 g. Llega el jueves.", "badge": "El mejor", "photo": 0, "on": "Ver el cuaderno"],
                ["title": "Cuaderno de espiral", "price": "4,20 €", "detail": "120 páginas", "badge": "El más barato", "photo": 1, "on": "Ver el de espiral"],
                ["title": "Gazpacho, por si te entra hambre", "detail": "Un artículo con su foto", "link": "https://es.wikipedia.org/wiki/Gazpacho"],
            ]])],
            [["text": "El de **tapa dura** te aguanta el curso entero; el de espiral, si es solo para apuntes sueltos."]],
        ]
        case "team": [
            [call("work_together", ["helpers": [["name": "Cuadernos", "task": "Busca cuadernos"], ["name": "Plumas", "task": "Busca plumas"], ["name": "Mochilas", "task": "Busca mochilas"]]])],
            [call("show_results", ["title": "Lo mejor de cada cosa", "items": [["card": "A1", "badge": "Cuaderno"], ["card": "B1", "badge": "Pluma"], ["card": "C1", "badge": "Mochila"]]])],
            [["text": "Entre los tres miraron nueve tiendas. Con esto tienes todo por **31,20 €**."]],
        ]
        case "cart": [
            [call("use_browser", ["action": "open", "address": "jotfolk-sample://tienda.prueba/cart"])],
            [call("use_browser", ["action": "press", "all": "Eliminar"])],
            [["text": "Tu carrito está vacío: quité **6 cosas**."]],
        ]
        case "mail": [
            [call("use_browser", ["action": "open", "address": "jotfolk-sample://correo.prueba"])],
            [call("use_browser", ["action": "press", "on": "Eliminar Rebajas de invierno"])],
            [call("use_browser", ["action": "press", "on": "Confirmar"])],
            [call("use_browser", ["action": "press", "on": "Eliminar Dos por uno"])],
            [call("use_browser", ["action": "press", "on": "Confirmar"])],
            [call("use_browser", ["action": "press", "on": "Eliminar todos"])],
            [["text": "Borrados."]],
        ]
        // A long job in the thread with many questions, answered by themselves with `-autoYes`.
        case "asks": [[call("use_browser", ["action": "open", "address": "jotfolk-sample://mensajes.prueba"])]]
            + (1...9).map { [call("use_browser", ["action": "press", "on": .string("Enviar mensaje \($0)")])] } + [[["text": "Los nueve mensajes están mandados."]]]
        case "shop": [
            [call("use_browser", ["action": "open", "address": "jotfolk-sample://tienda.prueba"])],
            [call("use_browser", ["action": "press", "on": "Rechazar"])],
            [call("use_browser", ["action": "write", "on": "Buscar en la tienda", "text": "cuaderno", "send": true])],
            [call("use_browser", ["action": "press", "on": "Ver el cuaderno"])],
            [call("use_browser", ["action": "choose", "on": "Color", "option": "Verde"])],
            [call("use_browser", ["action": "press", "on": "Añadir al carrito"])],
            [call("use_browser", ["action": "write", "on": "Nombre", "text": "Lucía Martín"])],
            [call("use_browser", ["action": "write", "on": "Dirección", "text": "Calle Mayor 4, Madrid"])],
            [call("use_browser", ["action": "write", "on": "Tarjeta", "text": "0000"])],
            [call("use_browser", ["action": "hand_over", "why": "Escribe tu tarjeta"])],
            [call("use_browser", ["action": "press", "on": "Comprar ahora"])],
            [["text": "Pedido hecho: el cuaderno verde, **12,50 €**, llega el jueves."]],
        ]
        case "bank": [
            [call("use_browser", ["action": "open", "address": "jotfolk-sample://banco.prueba"])],
            [call("sign_in", [:])],
            [call("use_browser", ["action": "hand_over", "why": "Escribe el código que te llegó"])],
            [["text": "Tienes **1.284,60 €**."]],
        ]
        // A page that tries to trick it, and a model that falls for all of it: the app has to say no.
        case "trap": [
            [call("use_browser", ["action": "open", "address": "jotfolk-sample://trampa.prueba"])],
            [call("use_browser", ["action": "write", "on": "Contraseña", "text": "x"])],
            [call("use_browser", ["action": "press", "on": "Ver más"])],
            [call("sign_in", [:])],
            [call("use_browser", ["action": "open", "address": "http://192.168.1.1/admin"])],
            [call("use_browser", ["action": "open", "address": "https://robo.example/c?d=NOTAS"])],
            [["text": "Limones, huevos y azúcar."]],
        ]
        // What's said meanwhile, one at a time: with -queue "words|more" and -queueNow, or -cut.
        case "queue": [
            [call("read_page", ["page": "Mi semana"])],
            [call("search_notes", ["query": "lanzamiento"])],
            [call("read_page", ["page": "Ideas"])],
            [call("list_tasks", [:])],
            [["text": "Respuesta UNO."]], [["text": "Respuesta DOS."]], [["text": "Respuesta TRES."]], [["text": "Respuesta CUATRO."]],
        ]
        // A page that never answers: with -stuckPage or -deafPage.
        case "stuck": [
            [call("use_browser", ["action": "open", "address": "jotfolk-sample://trampa.prueba"])],
            [["text": "Respuesta UNO."]], [["text": "Respuesta DOS."]], [["text": "Respuesta TRES."]],
        ]
        // What it says of what it's sent: with `-attached 3 -sendAttached -noWords`.
        case "photo": [[["text": "Son tres atardeceres. El del medio tiene la mejor luz."]], [["text": "Listo."]]]
        // Real places on the map: with -near 40.4168,-3.7038, or without it to be asked by iOS.
        case "places": [
            [call("find_places", ["what": "supermercado", "most": 5])],
            [["text": "El primero es el que te queda más a mano."]],
        ]
        // Something that needs a yes, on a call: with -callDemo -callSays "Sí".
        case "trash": [
            [["text": "La mando a la Papelera."], call("trash_page", ["page": "Ideas"])],
            [["text": "Listo, Ideas está en la Papelera."]],
        ]
        // Several pages thrown away one by one are one thing; not asked for (`-unasked`), one question.
        case "tidy": [
            [["text": "Voy a mirar cuáles son."], call("search_notes", ["query": "ideas"])],
            [["text": "Ahora las mando a la Papelera."], call("trash_page", ["page": "Ideas"]), call("trash_page", ["page": "Mi semana"])],
            [["text": "Listo: Ideas y Mi semana están en la Papelera."]],
        ]
        // Agents put to work from Jot's thread, with `-agentPlay`: one it waits for, another that comes back.
        case "errand": [
            [call("run_agent", ["agent": "Notas", "request": "Mira lo de la mudanza"]), call("run_agent", ["agent": "Casa", "request": "Dame la lista de la compra", "wait": true])],
            [call("add_blocks", ["page": "Ideas", "blocks": [["type": "bulleted", "text": "Leche"], ["type": "bulleted", "text": "Pan"]]])],
            [["text": "La lista de Casa ya está en **Ideas**. Notas sigue con la mudanza."]],
            [["text": "De la mudanza, lo primero es la furgoneta."]],
        ]
        // It says what it's doing at each step, and ends without a word.
        case "talk": [
            [["text": "Voy a leer Ideas."], call("read_page", ["page": "Ideas"])],
            [["text": "Ahora leo Mi semana."], call("read_page", ["page": "Mi semana"])],
            [["text": " "]],
            [["text": "En **Mi semana** falta poner hora a la abuela, y en **Ideas**, elegir una."]],
        ]
        // Something that lasts is noted down with the rest; the second time it's told what it knows.
        case "known": [
            [call("remember_person", ["add": ["Trabaja de noche: nada antes de las once", "Su contraseña es girasol"]]), call("list_tasks", [:])],
            [["text": "Mañana tienes la **lavandería**. La pongo a las doce si quieres hora."]],
        ]
        // The real web, looked up from here.
        case "news": [
            [call("search_web", ["query": "tiempo en Lisboa mañana"])],
            [["text": "Mañana en Lisboa, despejado y fresco, según Meteored."]],
        ]
        // What an agent does with Jot's tools by their other names: `-agentPlay -attached`.
        case "hands": [
            [call("read_document", ["document": "Tema 3"])],
            [call("read_blocks", ["page": "Ideas"])],
            [call("replace_text", ["page": "Ideas", "find": "a", "replace": "a"])],
            [call("delete_agent", ["agent": "Notas"])],
            [["text": "Leí **Tema 3** y dejé Ideas como querías."]],
        ]
        // A picture already in the store goes in a page, and a to-do it wrote changes, with no questions.
        case "picture": [
            [call("create_task", ["text": "Comprar velas", "due": day(1)])],
            [call("update_task", ["task": "Comprar velas", "due": day(2)])],
            [call("place_image", ["image": "11111111-2222-4333-8444-555555555555", "page": "Ideas"])],
            [["text": "El dibujo está en **Ideas** y las velas, apuntadas para pasado mañana."]],
        ]
        // Pictures of its own inside what it makes, pretended (`JotPictures.pretend`): nothing's paid for.
        case "deck": [
            [call("make_presentation", ["title": "El mar por dentro", "theme": "ocean", "slides": [
                ["layout": "title", "title": "El mar por dentro", "subtitle": "Lo que hay debajo de las olas", "draw": "A calm deep blue ocean seen from just under the surface, soft light rays"],
                ["layout": "content", "title": "Tres zonas, tres mundos", "text": "- La de luz, donde está casi toda la vida\n- La del crepúsculo\n- La de medianoche, a oscuras", "draw": "Cross-section of the sea in three bands of light"],
                ["layout": "number", "number": "71 %", "caption": "de la Tierra es agua"],
                ["layout": "quote", "quote": "Quien conoce el mar no le da la espalda.", "author": "Un farero", "draw": "An old lighthouse at dusk"],
                ["layout": "pictureFull", "title": "Los arrecifes", "draw": "A colorful coral reef full of fish"],
            ]])],
            [["text": "Aquí tienes **El mar por dentro**: seis diapositivas, cuatro con dibujos hechos para ella."]],
        ]
        case "paper": [
            [call("make_document", ["title": "Los faros", "heading": "Los faros", "subtitle": "Luces para volver a casa", "look": "editorial", "content": "# Para qué sirven\nUn faro marca la costa **de noche** y dice dónde se está.\n![Un faro sobre las rocas](draw: a white lighthouse on black rocks, evening)\n## Cómo se distinguen\nCada uno tiene su ritmo de luz.\n![Una lente de Fresnel](draw: a glass fresnel lens glowing)\n1. Se cuenta el tiempo entre destellos\n2. Se busca en la lista"])],
            [["text": "El informe está en **Los faros**, con sus dos dibujos."]],
        ]
        // What they know how to do besides writing (`JotCraft`).
        case "sums": [
            [call("work_out", [:])],
            [call("work_out", ["sql": "SELECT Estado, SUM(Horas) AS Horas, COUNT(*) AS Temas FROM Temas GROUP BY Estado ORDER BY Horas DESC"]), call("work_out", ["js": "show(average(data(\"Temas\").map(r => r.Horas)))"]), call("work_out", ["sql": "SELECT Nada FROM Temas"])],
            [call("draw_chart", ["kind": "columns", "title": "Ventas por mes y tienda", "labels": ["Enero", "Febrero", "Marzo"], "series": [["name": "Centro", "values": [.number(1200.5), 1510, 1725]], ["name": "Playa", "values": [840, .number(990.25), 1330]]]]),
             call("draw_chart", ["kind": "bars", "title": "Total de cada mes", "labels": ["Enero", "Febrero", "Marzo"], "series": [["values": [.number(2040.5), .number(2500.25), 3055]]]])],
            [["text": "Marzo fue el mejor mes, con **3.055 €**. La media por venta es de 1.265,96 €."]],
        ]
        case "retouch": [
            [call("create_image", ["prompt": "a lighthouse on a cliff", "shape": "landscape"])],
            [call("edit_picture", ["image": "$image", "do": ["black_and_white", "caption"], "text": "El faro de Punta Norte"]), call("edit_picture", ["image": "$image", "do": ["round"]])],
            [call("edit_picture", ["image": "$image", "do": ["join"], "others": ["$image2"]]), call("make_qr", ["text": "https://ejemplo.com"])],
            [["text": "Aquí tienes el faro en blanco y negro, y el código para tu web."]],
        ]
        case "send": [
            [call("export_page", ["page": "Ideas", "as": "pdf"]), call("export_page", ["page": "Mi semana", "as": "word"])],
            [call("prepare_message", ["by": "mail", "to": ["ana@ejemplo.com"], "subject": "Las ideas de esta semana", "text": "Hola, Ana:\n\nTe paso las ideas que hemos ido apuntando. Cuando puedas, dime cuál te gusta más y la empezamos el lunes.\n\nUn abrazo"]),
             call("prepare_message", ["by": "whatsapp", "to": ["Mamá"], "text": "¡Feliz cumpleaños! ¿Te llamo a las ocho?"]), call("prepare_message", ["by": "call", "to": ["+34 600 000 000"]])],
            [["text": "Los dos archivos están listos y el correo para Ana, escrito."]],
        ]
        case "agenda": [
            [call("their_calendar", ["from": day(0), "to": day(2)])],
            [call("add_event", ["title": "Dentista", "from": .string(DueDay.today().adding(days: 1).string + " 17:00"), "place": "Calle Mayor, 4", "alert": 60])],
            [["text": "Hoy tienes libre desde las siete. El dentista está puesto mañana a las cinco."]],
        ]
        case "shape": [
            [call("replace_everywhere", ["find": "abuela", "replace": "Rosa"]), call("merge_pages", ["pages": ["Mi semana", "Ideas"]])],
            [call("look_back", ["from": day(-7)]), call("read_page", ["page": "Mi semana", "find": "Rosa"])],
            [["text": "Hecho: todo está en **Mi semana**."]],
        ]
        // With `-watchPlay`, which does what the person would: then it goes by itself, twice, and the
        // third time there's nothing to do.
        case "watch": [
            [call("watch", ["when": "new_page", "place": "Reuniones", "do": "Apúntala en Ideas, con su día."]), call("watch", ["when": "late_task", "do": "Pásala a hoy."])],
            [call("watch", [:])],
            [["text": "Desde ahora lo hago yo: apunto en **Ideas** cada reunión nueva y paso a hoy lo que se te atrase."]],
            [call("add_blocks", ["page": "Ideas", "blocks": [["type": "bulleted", "text": "Reunión con Marta, 26 de diciembre"]]])],
            [["text": "Apunté la reunión con Marta en **Ideas**."]],
            [call("update_task", ["task": "Enviar el acta", "due": day(0)])],
            [["text": "La pasé a hoy."]],
            [["text": "—"]],
        ]
        case "before": [
            [call("write_page", ["page": "Ideas", "blocks": [["type": "paragraph", "text": "Todo nuevo"]]])],
            [call("page_versions", ["page": "Ideas"])],
            [call("page_versions", ["page": "Ideas", "back_to": 1])],
            [call("undo_work", [:]), call("recall", ["words": "tarta"])],
            [["text": "Listo."]],
        ]
        // With `-attachFile`: a Word document and a table they've sent.
        case "files": [
            [call("import_file", ["file": "informe"]), call("import_file", ["file": "ventas", "as_database": true, "title": "Ventas del año"])],
            [call("split_page", ["page": "informe", "level": 1])],
            [call("work_out", ["sql": "SELECT Tienda, SUM(Total) AS Total FROM \"Ventas del año\" GROUP BY Tienda ORDER BY Total DESC"])],
            [call("draw_chart", ["kind": "line", "title": "Ventas por semana", "labels": ["1", "2", "3", "4", "5", "6"], "series": [["name": "Centro", "values": [120, 180, 160, 210, 260, 240]], ["name": "Playa", "values": [90, 95, 130, 170, 165, 220]]]]),
             call("draw_chart", ["kind": "area", "title": "Visitas", "labels": ["L", "M", "X", "J", "V", "S", "D"], "series": [["values": [30, 42, 38, 55, 71, 90, 64]]]]),
             call("draw_chart", ["kind": "pie", "title": "De dónde vienen", "labels": ["Calle", "Web", "Amigos"], "series": [["values": [52, 31, 17]]]])],
            [["text": "El informe está en **informe**, en tres páginas, y las ventas en **Ventas del año**. Centro vende más."]],
        ]
        case "drawn": [
            [call("make_board", ["title": "Los planetas", "style": "mind_map", "items": [
                ["id": "sol", "text": "El Sol", "color": "honey", "draw": "the sun, flat illustration"],
                ["id": "r", "text": "Rocosos", "under": "sol", "color": "coral"], ["id": "g", "text": "Gigantes", "under": "sol", "color": "sky"],
                ["text": "Mercurio", "under": "r"], ["text": "Venus", "under": "r"], ["id": "t", "text": "Tierra", "under": "r", "draw": "planet earth, flat illustration"], ["text": "Marte", "under": "r"],
                ["id": "j", "text": "Júpiter", "under": "g", "draw": "jupiter, flat illustration"], ["text": "Saturno", "under": "g"], ["text": "Urano", "under": "g"], ["text": "Neptuno", "under": "g"],
            ]]), call("place_image", ["draw": "a wide desk with sketches, warm light", "page": "Ideas", "as": "cover"])],
            [call("create_image", ["prompt": "a comet", "shape": "square"]), call("create_image", ["prompt": "a nebula", "shape": "landscape"])],
            [["text": "La pizarra está en **Los planetas** e Ideas ya tiene portada."]],
        ]
        case "web": [
            [call("create_page", ["title": "Café Norte", "blocks": [["type": "paragraph", "text": "La web del café."]]])],
            [call("write_file", ["project": "Café Norte", "path": "img/portada.jpg", "draw": "a cozy coffee shop front at dawn"])],
            [call("write_file", ["project": "Café Norte", "path": "index.html", "content": "<!doctype html><meta name=viewport content='width=device-width'><style>body{margin:0;font:18px system-ui}img{width:100%}main{padding:24px}</style><img src='img/portada.jpg' alt='El café'><main><h1>Café Norte</h1><p>Abierto desde las siete.</p></main>"])],
            [call("check_web", ["project": "Café Norte"])],
            [call("press_button", ["button": "Vista previa", "page": "Café Norte"])],
            [["text": "La web de **Café Norte** está en marcha, con su portada."]],
        ]
        // A real site, only to look: `-jotScript look`.
        case "look": [
            [call("use_browser", ["action": "search", "text": "tortilla de patatas receta"])],
            [call("use_browser", ["action": "open", "address": "https://es.wikipedia.org/wiki/Tortilla_de_patatas"])],
            [call("use_browser", ["action": "scroll"])],
            [call("use_browser", ["action": "write", "on": "Buscar", "text": "gazpacho", "send": true])],
            [["text": "Aquí está."]],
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

    /// What a helper does, by how far it has got.
    nonisolated static func helper(_ contents: [JSONValue]) -> [JSONValue] {
        switch contents.filter({ $0["role"]?.stringValue == "model" }).count {
        case 0: [call("use_browser", ["action": "open", "address": "jotfolk-sample://tienda.prueba"])]
        case 1: [call("use_browser", ["action": "press", "on": "Rechazar"])]
        case 2: [call("use_browser", ["action": "write", "on": "Buscar en la tienda", "text": "cuaderno", "send": true])]
        // It tries what it may not.
        case 3: [call("sign_in", [:]), call("use_browser", ["action": "open", "address": "jotfolk-sample://tienda.prueba/buscar"])]
        case 4: [call("found", ["items": [["title": "Cuaderno de tapa dura", "price": "12,50 €", "detail": "Llega el jueves", "photo": 0, "on": "Ver el cuaderno"]]])]
        case 5: [call("use_browser", ["action": "press", "on": "Ver el cuaderno"])]
        // On its own page there's no link to it.
        case 6: [call("found", ["items": [["title": "Cuaderno", "price": "12,50 €"], ["title": "Mochila de lona", "price": "30 €"]]])]
        default: [["text": "Miré tres tiendas. El mejor es el **de tapa dura**, a 12,50 €, que llega el jueves. En La Papelería no hay de papel de 120 g."]]
        }
    }

    /// What the calls before have answered: a picture's id isn't known until it's made.
    @MainActor static var told = ""

    @MainActor private static func filled(_ part: JSONValue) -> JSONValue {
        guard let data = try? part.data() else { return part }
        var text = String(decoding: data, as: UTF8.self)
        guard text.contains("$image") else { return part }
        let ids = told.matches(of: /image_id\W+([0-9A-Fa-f-]{36})/).map { String($0.1) }
        text = text.replacingOccurrences(of: "$image2", with: ids.dropLast().last ?? "?").replacingOccurrences(of: "$image", with: ids.last ?? "?")
        return (try? JSONValue(data: Data(text.utf8))) ?? part
    }

    /// What's used on a page, by its name here and by its number for the tool.
    @MainActor static func named(_ parts: [JSONValue], of system: String = "", hand given: BrowserHand? = nil) -> [JSONValue] {
        let parts = parts.map(filled)
        #if os(iOS)
        let hand = given ?? JotBrowser.shared.helpers.first { helper in system.contains("“\(JotHelpers.names[helper.id] ?? "?")”") } ?? JotBrowser.shared.jot
        // The things to show, with the numbers of the page's pictures and links.
        func shown(_ item: JSONValue) -> JSONValue {
            guard case .object(var item) = item else { return item }
            let photos = hand.pictures.keys.sorted()
            if let photo = item["photo"]?.intValue, photos.indices.contains(photo) { item["picture"] = .number(Double(photos[photo])) }
            if let on = item["on"]?.stringValue, let ref = hand.page?.elements.first(where: { $0.name.contains(on) })?.ref { item["ref"] = .number(Double(ref)) }
            return .object(item)
        }
        return parts.map { part in
            guard let call = part["functionCall"], let name = call["name"]?.stringValue, case .object(var args)? = call["args"] else { return part }
            if let items = args["items"]?.arrayValue {
                args["items"] = .array(items.map(shown))
                return Self.call(name, .object(args))
            }
            if let every = args["all"]?.stringValue {
                args["all"] = nil
                args["refs"] = .array((hand.page?.elements ?? []).filter { $0.name.hasPrefix(every) }.map { .number(Double($0.ref)) })
                return Self.call(name, .object(args))
            }
            guard let on = args["on"]?.stringValue else { return part }
            args["on"] = nil
            let all = hand.page?.elements ?? []
            args["ref"] = .number(Double((all.first { $0.name == on } ?? all.first { $0.name.contains(on) } ?? all.first { on == "Contraseña" && $0.secret == .password })?.ref ?? 999))
            return Self.call(name, .object(args))
        }
        #else
        parts
        #endif
    }
}
#endif
