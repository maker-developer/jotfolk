import SwiftUI
import JotfolkDesign

/// Every Glyphfolk icon the app has, for a project's mark: in families (writing, time, work
/// and study, people and messages, things, signs and arrows), with a field to find one by name.
/// Each family's icons are drawn at the controls' line, in ink; the chosen one sits in a quiet
/// rounded well.
struct IconPicker: View {
    let selection: String?
    /// The page's own paint, for the chosen icon.
    var ink: AccountInk = .sky
    let onPick: (String?) -> Void

    @State private var query = ""

    private let columns = [GridItem(.adaptive(minimum: 48, maximum: 56), spacing: Theme.Space.xs)]

    var body: some View {
        VStack(spacing: 0) {
            searchField
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.l)
                .padding(.bottom, Theme.Space.s)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Space.l) {
                    let families = IconFamily.matching(query)
                    if families.isEmpty {
                        Text("No icons match.")
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                            .frame(maxWidth: .infinity)
                            .padding(.top, Theme.Space.xl)
                    }
                    ForEach(families) { family in
                        VStack(alignment: .leading, spacing: Theme.Space.xs) {
                            Text(family.title)
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.graphite)
                                .padding(.horizontal, Theme.Space.xs)
                            LazyVGrid(columns: columns, spacing: Theme.Space.xs) {
                                ForEach(family.glyphs, id: \.self) { glyph in
                                    cell(glyph)
                                }
                            }
                        }
                    }
                    if selection != nil {
                        Button {
                            onPick(nil)
                        } label: {
                            Label("Remove Icon", glyph: .close)
                                .font(.jfBody)
                                .foregroundStyle(Theme.graphite)
                        }
                        .buttonStyle(.pressable)
                        .frame(maxWidth: .infinity)
                        .padding(.top, Theme.Space.s)
                    }
                }
                .padding(.horizontal, Theme.Space.l - Theme.Space.xs)
                .padding(.bottom, Theme.Space.xl)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        #if os(macOS)
        .frame(width: 380, height: 460)
        #endif
    }

    private var searchField: some View {
        HStack(spacing: Theme.Space.s) {
            GlyphIcon(.searchSoft, size: 18, weight: GlyphStroke.control)
                .foregroundStyle(Theme.graphite)
            TextField("Search icons", text: $query)
                .textFieldStyle(.plain)
                .font(.jfBody)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
            if !query.isEmpty {
                Button { query = "" } label: {
                    GlyphIcon(.close, size: 16, weight: GlyphStroke.control)
                        .foregroundStyle(Theme.graphite)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Clear"))
            }
        }
        .padding(.horizontal, Theme.Space.m)
        .frame(height: 40)
        .background(Theme.paper, in: .capsule)
    }

    private func cell(_ glyph: Glyph) -> some View {
        let isChosen = selection == glyph.rawValue
        return Button {
            onPick(glyph.rawValue)
        } label: {
            GlyphIcon(glyph, size: 26, weight: GlyphStroke.control)
                .foregroundStyle(Theme.ink)
                .frame(width: 48, height: 48)
                // The chosen icon sits in a quiet rounded well: no paint, so the icon itself is
                // never blurred.
                .background {
                    if isChosen {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Theme.paper)
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Theme.accent.opacity(0.55), lineWidth: 1.5)
                            }
                    }
                }
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(verbatim: glyph.rawValue.replacingOccurrences(of: "-", with: " ")))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// A family of icons in the picker. Every glyph is in one: what no family names goes in the last.
struct IconFamily: Identifiable {
    let id: String
    let title: LocalizedStringResource
    let glyphs: [Glyph]

    private static let named: [(id: String, title: LocalizedStringResource, names: [String])] = [
        ("writing", "Writing and Notes", [
            "file-text", "file", "file-plus", "file-search", "notebook", "notebook-pen", "book", "bookmark",
            "pen-nib", "pencil", "compose", "highlighter", "eraser", "quote", "pilcrow", "type",
            "heading-1", "heading-2", "heading-3", "bold", "italic", "strikethrough", "text-cursor",
        ]),
        ("organizing", "Organizing", [
            "folder", "archive", "clipboard-list", "list-todo", "check-square", "list", "list-ordered",
            "table", "kanban", "grid", "layout", "layout-list", "flashcards", "tag", "pin", "filter", "sort",
        ]),
        ("time", "Dates and Time", [
            "calendar", "calendar-check", "calendar-days", "calendar-minus", "clock", "alarm", "history",
            "sun", "sunrise",
        ]),
        ("work", "Work and Study", [
            "briefcase", "graduation-cap", "brain", "target", "meeting", "chart-donut", "chart-gantt",
            "bar-chart", "sigma", "function", "hash", "code", "command", "git-branch", "keyboard",
        ]),
        ("people", "People and Messages", [
            "users", "user", "message", "mail", "at-sign", "send", "reply", "bell-classic", "volume", "mic",
            "waveform", "link", "share", "upload", "globe", "compass", "cloud",
        ]),
        ("things", "Everyday Things", [
            "bulb", "bulb-lit", "bulb-soft", "sparkle", "star", "heart", "flag", "gift", "bag", "store",
            "home", "key", "lock", "image", "images", "camera", "play", "eye", "scissors", "duplicate",
            "copy", "trash",
        ]),
    ]

    static let all: [IconFamily] = {
        var used = Set<Glyph>()
        var families = named.map { family -> IconFamily in
            let glyphs = family.names.compactMap { Glyph(rawValue: $0) }.filter { used.insert($0).inserted }
            return IconFamily(id: family.id, title: family.title, glyphs: glyphs)
        }
        let rest = Glyph.allCases.filter { !used.contains($0) }
        families.append(IconFamily(id: "signs", title: "Signs and Arrows", glyphs: rest))
        return families.filter { !$0.glyphs.isEmpty }
    }()

    /// The families with the icons whose name holds `query` (by any of its words); all of them
    /// for an empty query.
    static func matching(_ query: String) -> [IconFamily] {
        let words = query.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .split(separator: " ").map(String.init)
        guard !words.isEmpty else { return all }
        return all.compactMap { family in
            let title = String(localized: family.title).lowercased()
            let glyphs = family.glyphs.filter { glyph in
                let name = glyph.rawValue.replacingOccurrences(of: "-", with: " ") + " " + (spanish[glyph.rawValue] ?? "")
                return words.allSatisfy { word in
                    name.folding(options: .diacriticInsensitive, locale: nil).contains(word) || title.contains(word)
                }
            }
            return glyphs.isEmpty ? nil : IconFamily(id: family.id, title: family.title, glyphs: glyphs)
        }
    }

    /// Spanish words for each icon, so it can be found in the app's own language.
    private static let spanish: [String: String] = [
        "alarm": "alarma despertador",
        "archive": "archivo caja",
        "arrow-down": "flecha abajo",
        "arrow-right": "flecha derecha",
        "arrow-up": "flecha arriba",
        "arrow-up-right": "flecha diagonal",
        "at-sign": "arroba correo",
        "bag": "bolsa compras",
        "bar-chart": "gráfico barras estadística",
        "bell-classic": "campana aviso",
        "bold": "negrita",
        "book": "libro lectura",
        "bookmark": "marcador",
        "brain": "cerebro mente",
        "briefcase": "maletín trabajo",
        "bulb": "bombilla idea",
        "bulb-lit": "bombilla idea luz",
        "bulb-soft": "bombilla idea",
        "calendar": "calendario fecha",
        "calendar-check": "calendario hecho",
        "calendar-days": "calendario días",
        "calendar-minus": "calendario",
        "camera": "cámara foto",
        "chart-donut": "gráfico circular",
        "chart-gantt": "gantt cronograma",
        "check": "hecho visto",
        "check-circle": "hecho círculo",
        "check-square": "casilla tarea",
        "chevron-down": "abajo",
        "chevron-left": "izquierda",
        "chevron-right": "derecha",
        "clipboard-list": "portapapeles lista",
        "clock": "reloj hora",
        "close": "cerrar cruz",
        "cloud": "nube",
        "code": "código programación",
        "command": "comando mac",
        "compass": "brújula viaje",
        "compose": "escribir redactar",
        "copy": "copiar",
        "duplicate": "duplicar",
        "eraser": "goma borrar",
        "external-link": "enlace externo",
        "eye": "ojo ver",
        "file": "archivo documento",
        "file-plus": "documento nuevo",
        "file-text": "documento página texto",
        "filter": "filtro",
        "flashcards": "tarjetas estudio",
        "folder": "carpeta",
        "function": "función matemáticas",
        "gift": "regalo",
        "globe": "mundo web",
        "graduation-cap": "graduación universidad estudio",
        "grid": "cuadrícula galería",
        "grip-vertical": "mover",
        "hash": "almohadilla número",
        "heading-1": "título",
        "heading-2": "título",
        "heading-3": "título",
        "heart": "corazón amor salud",
        "highlighter": "resaltador subrayar",
        "history": "historial",
        "home": "casa inicio hogar",
        "image": "imagen foto",
        "images": "imágenes fotos",
        "indent": "sangría",
        "info": "información",
        "italic": "cursiva",
        "kanban": "tablero",
        "key": "llave clave",
        "keyboard": "teclado",
        "lasso": "lazo selección",
        "layout": "diseño plantilla",
        "layout-list": "lista diseño",
        "link": "enlace",
        "list": "lista",
        "list-ordered": "lista numerada",
        "list-todo": "tareas pendientes",
        "lock": "candado privado",
        "log-out": "salir",
        "mail": "correo carta",
        "maximize": "ampliar",
        "meeting": "reunión",
        "menu": "menú",
        "message": "mensaje chat",
        "mic": "micrófono voz",
        "minus": "menos",
        "more-horizontal": "más puntos",
        "notebook": "cuaderno libreta",
        "notebook-pen": "cuaderno apuntes",
        "outdent": "sangría",
        "paperclip": "clip adjunto",
        "pen-nib": "pluma dibujo",
        "pencil": "lápiz",
        "pilcrow": "párrafo",
        "pin": "chincheta fijar",
        "play": "reproducir vídeo",
        "plus": "más añadir",
        "quote": "cita",
        "redo": "rehacer",
        "refresh": "actualizar",
        "reply": "responder",
        "search-soft": "buscar lupa",
        "send": "enviar",
        "settings": "ajustes",
        "share": "compartir",
        "sidebar": "barra lateral",
        "sigma": "suma matemáticas",
        "sort": "ordenar",
        "sort-desc": "ordenar",
        "sparkle": "destello brillo magia",
        "star": "estrella favorito",
        "star-off": "estrella",
        "store": "tienda",
        "strikethrough": "tachado",
        "sun": "sol día",
        "sunrise": "amanecer mañana",
        "sync": "sincronizar repetir",
        "table": "tabla",
        "tag": "etiqueta",
        "target": "objetivo meta diana",
        "text-cursor": "cursor texto",
        "toggle": "interruptor",
        "trash": "papelera basura",
        "type": "texto letra",
        "undo": "deshacer",
        "upload": "subir exportar",
        "user": "persona usuario",
        "users": "personas equipo grupo",
        "volume": "volumen sonido música",
        "window-plus": "ventana",
        "help-circle": "ayuda pregunta",
        "file-search": "buscar documento",
        "flag": "bandera",
        "waveform": "audio onda sonido",
        "corner-down-right": "respuesta",
        "git-branch": "rama git",
        "scissors": "tijeras cortar"
    ]
}
