import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Something `/` can insert or turn a line into.
enum SlashCommand: Hashable, Identifiable {
    case type(BlockType)
    case table
    case database
    case canvas
    case spreadsheet
    case photo
    case camera
    case pdf
    case linkPage
    case subpage
    case equation
    case recipe
    case meeting

    var id: String {
        switch self {
        case .type(let type): "type.\(type.rawValue)"
        case .table: "table"
        case .database: "database"
        case .canvas: "canvas"
        case .spreadsheet: "spreadsheet"
        case .photo: "photo"
        case .camera: "camera"
        case .pdf: "pdf"
        case .linkPage: "link"
        case .subpage: "subpage"
        case .equation: "equation"
        case .recipe: "recipe"
        case .meeting: "meeting"
        }
    }

    /// Every command, in the order the menu shows them.
    static var all: [SlashCommand] {
        var commands = BlockTypeOption.all.map { SlashCommand.type($0.type) }
        commands += [.table, .meeting, .spreadsheet, .database, .recipe, .canvas, .equation, .photo]
        #if os(iOS)
        if CameraPicker.isAvailable { commands.append(.camera) }
        #endif
        commands += [.pdf, .subpage, .linkPage]
        return commands
    }

    var title: String {
        switch self {
        case .type(let type):
            switch type {
            case .paragraph: String(localized: "Text")
            case .heading1: String(localized: "Heading 1")
            case .heading2: String(localized: "Heading 2")
            case .heading3: String(localized: "Heading 3")
            case .bulleted: String(localized: "Bulleted List")
            case .numbered: String(localized: "Numbered List")
            case .todo: String(localized: "To-do")
            case .toggle: String(localized: "Toggle")
            case .quote: String(localized: "Quote")
            case .callout: String(localized: "Callout")
            case .code: String(localized: "Code")
            case .divider: String(localized: "Divider")
            default: type.rawValue
            }
        case .table: String(localized: "Table")
        case .database: String(localized: "Database")
        case .canvas: String(localized: "Canvas")
        case .spreadsheet: String(localized: "Spreadsheet")
        case .photo: String(localized: "Photo Library")
        case .camera: String(localized: "Take Photo")
        case .pdf: String(localized: "PDF")
        case .linkPage: String(localized: "Link to Page")
        case .subpage: String(localized: "Subpage")
        case .equation: String(localized: "Formula")
        case .recipe: String(localized: "Ready-made Function")
        case .meeting: String(localized: "Meeting")
        }
    }

    var subtitle: String {
        switch self {
        case .type(let type):
            switch type {
            case .paragraph: String(localized: "Plain writing")
            case .heading1: String(localized: "Big section title")
            case .heading2: String(localized: "Medium section title")
            case .heading3: String(localized: "Small section title")
            case .bulleted: String(localized: "A simple list")
            case .numbered: String(localized: "A list with numbers")
            case .todo: String(localized: "Something to do, with a date if you like")
            case .toggle: String(localized: "Question and hidden answer")
            case .quote: String(localized: "Words from someone else")
            case .callout: String(localized: "A note that stands out")
            case .code: String(localized: "Write it and run it here")
            case .divider: String(localized: "A line between sections")
            default: ""
            }
        case .table: String(localized: "Rows and columns of text")
        case .database: String(localized: "Pages with properties, as a table or board")
        case .canvas: String(localized: "Write or draw with Apple Pencil")
        case .spreadsheet: String(localized: "Cells with formulas, like Excel")
        case .photo: String(localized: "A picture from your library")
        case .camera: String(localized: "The board or a slide")
        case .pdf: String(localized: "Read and write on a PDF")
        case .linkPage: String(localized: "Point to another page")
        case .subpage: String(localized: "A new page inside this one")
        case .equation: String(localized: "Math with fractions, roots and symbols")
        case .recipe: String(localized: "Charts and answers from your data, no code needed")
        case .meeting: String(localized: "Recorded and written down, with its notes")
        }
    }

    var glyph: Glyph {
        switch self {
        case .type(let type): BlockTypeOption.all.first { $0.type == type }?.glyph ?? .pilcrow
        case .table: .table
        case .database: .layoutList
        case .canvas: .pencil
        case .spreadsheet: .spreadsheet
        case .photo: .images
        case .camera: .camera
        case .pdf: .fileText
        case .linkPage: .link
        case .subpage: .file
        case .equation: .sparkle
        case .recipe: .barChart
        case .meeting: .waveform
        }
    }

    /// Other words that find it, in English and Spanish, so `/h1` or `/tarea` work.
    private var keywords: [String] {
        switch self {
        case .type(let type):
            switch type {
            case .paragraph: ["text", "paragraph", "texto", "parrafo"]
            case .heading1: ["h1", "heading", "title", "titulo", "encabezado"]
            case .heading2: ["h2", "heading", "subtitle", "titulo", "subtitulo"]
            case .heading3: ["h3", "heading", "titulo"]
            case .bulleted: ["bullet", "list", "ul", "lista", "vinetas"]
            case .numbered: ["number", "list", "ol", "lista", "numerada"]
            case .todo: ["todo", "task", "check", "tarea", "pendiente"]
            case .toggle: ["toggle", "question", "flashcard", "desplegable", "pregunta"]
            case .quote: ["quote", "cita"]
            case .callout: ["callout", "note", "nota", "aviso"]
            case .code: ["code", "codigo", "formula"]
            case .divider: ["divider", "line", "hr", "separador", "linea"]
            default: []
            }
        case .table: ["table", "grid", "tabla", "cuadro"]
        case .database: ["database", "board", "kanban", "db", "base de datos", "tablero"]
        case .canvas: ["canvas", "draw", "pencil", "handwriting", "lienzo", "dibujo", "lapiz"]
        case .spreadsheet: ["spreadsheet", "sheet", "excel", "numbers", "formula", "hoja", "calculo", "hoja de calculo"]
        case .photo: ["photo", "image", "picture", "foto", "imagen"]
        case .camera: ["camera", "photo", "camara", "foto"]
        case .pdf: ["pdf", "document", "documento"]
        case .linkPage: ["link", "page", "mention", "enlace", "pagina"]
        case .subpage: ["page", "subpage", "pagina", "subpagina"]
        case .equation: ["equation", "math", "latex", "formula", "ecuacion", "matematicas", "tex"]
        case .recipe: ["function", "calculator", "chart", "analyze", "run", "funcion", "calculadora", "grafico", "analizar", "ejecutar", "prestamo"]
        case .meeting: ["meeting", "record", "audio", "transcribe", "class", "voice", "reunion", "grabar", "clase", "transcribir", "acta"]
        }
    }

    func matches(_ query: String) -> Bool {
        let query = SlashFold.fold(query)
        guard !query.isEmpty else { return true }
        // The start of a word of the title, or of one of the other words.
        let words = SlashFold.fold(title).split(separator: " ").map(String.init)
        return SlashFold.fold(title).hasPrefix(query)
            || words.contains { $0.hasPrefix(query) }
            || keywords.contains { $0.hasPrefix(query) }
    }

    static func matching(_ query: String) -> [SlashCommand] {
        all.filter { $0.matches(query) }
    }
}

/// Lowercased, without accents, for matching what's typed after `/`.
enum SlashFold {
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
    }
}

/// The list `/` opens above the keyboard. It narrows as you type; Return picks the first.
struct SlashMenu: View {
    let editor: PageEditor
    let request: PageEditor.SlashRequest
    @Namespace private var highlight

    var body: some View {
        let commands = SlashCommand.matching(request.query)
        VStack(spacing: 0) {
            if commands.isEmpty {
                HStack(spacing: Theme.Space.s) {
                    InkSceneDrawIn(scene: .noResults, width: 64)
                    Text("No results")
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.Space.s)
                .padding(.vertical, Theme.Space.xs)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(commands.enumerated()), id: \.element) { index, command in
                            Button {
                                editor.runSlash(command)
                            } label: {
                                row(command, isFirst: index == 0)
                            }
                            .buttonStyle(.pressable)
                            .jfArrival(index, rise: 6)
                        }
                    }
                    .padding(Theme.Space.xs)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 248)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .glassEffect(.regular, in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
        // As you type, the list narrows in place and the highlight slides to the new first row.
        .animation(Theme.Motion.quick, value: commands)
        .padding(.horizontal, Theme.Space.m)
        .transition(.jfRise)
    }

    private func row(_ command: SlashCommand, isFirst: Bool) -> some View {
        HStack(spacing: Theme.Space.m) {
            // The icon sits on the glass itself, in Apple's outline, as in the + sheet.
            Group {
                if command == .equation {
                    ChatSymbol("function", size: 21.25, weight: .regular)
                } else {
                    ControlSymbol(command.glyph, size: 20)
                }
            }
            .foregroundStyle(Theme.ink)
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(command.title)
                    .font(.jfBody.weight(.medium))
                    .foregroundStyle(Theme.ink)
                Text(command.subtitle)
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if isFirst {
                Image(systemName: "return")
                    .font(.system(size: Theme.Size.note, weight: .semibold))
                    .foregroundStyle(Theme.graphite.opacity(0.7))
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Theme.Space.s)
        .padding(.vertical, Theme.Space.rowCompact)
        .background {
            if isFirst {
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .fill(Theme.ink.opacity(0.05))
                    .matchedGeometryEffect(id: "first", in: highlight)
            }
        }
        .contentShape(.rect)
    }
}
