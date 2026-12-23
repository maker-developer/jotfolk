#if os(iOS)
import JotfolkCore
import JotfolkDesign
import SwiftUI

extension Slide {
    /// A slide written in a few lines: the words of each place, a line per paragraph. A tab at the
    /// start of a line puts it one level in, and the lists of a layout come with their bullets.
    static func made(_ layout: SlideLayout, _ words: [SlideRole: String], notes: String = "", with change: (inout Slide) -> Void = { _ in }) -> Slide {
        var slide = Slide(layout: layout, notes: notes)
        for index in slide.items.indices {
            guard let role = slide.items[index].role, let text = words[role] else { continue }
            slide.items[index].paragraphs = text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
                let level = line.prefix { $0 == "\t" }.count
                return SlideParagraph(String(line.dropFirst(level)), level: level, marker: SlideItem.marker(role))
            }
        }
        change(&slide)
        return slide
    }

    /// Changes the thing in one of its places.
    mutating func edit(_ role: SlideRole, _ change: (inout SlideItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.role == role }) else { return }
        change(&items[index])
    }
}

/// Presentations to start from: short, with something in every place, to write over.
enum DeckStarter: String, CaseIterable, Identifiable {
    case lesson, proposal, report, portfolio

    var id: Self { self }

    var name: LocalizedStringKey {
        switch self {
        case .lesson: "Class or Talk"
        case .proposal: "Proposal"
        case .report: "Results"
        case .portfolio: "Portfolio"
        }
    }

    var theme: DeckTheme {
        switch self {
        case .lesson: .paper
        case .proposal: .ocean
        case .report: .swiss
        case .portfolio: .clay
        }
    }

    var setup: DeckSetup { DeckSetup(theme: theme, transition: self == .portfolio ? .push : .dissolve, showsNumbers: self == .report || self == .proposal) }

    static var isSpanish: Bool { Bundle.main.preferredLocalizations.first?.hasPrefix("es") == true }

    func slides(spanish: Bool = Self.isSpanish) -> [Slide] {
        func say(_ english: String, _ spanishText: String) -> String { spanish ? spanishText : english }
        switch self {
        case .lesson:
            return [
                .made(.title, [.title: say("Photosynthesis", "La fotosíntesis"), .subtitle: say("How a leaf turns light into sugar", "Cómo una hoja convierte la luz en azúcar")],
                      notes: say("Start with a question: what does a tree eat?", "Empieza con una pregunta: ¿qué come un árbol?")),
                .made(.content, [.title: say("Today", "Hoy veremos"), .body: say("What a plant takes in and what it gives back\nWhere it happens, inside the leaf\nWhy we'd have no air without it", "Qué toma una planta y qué devuelve\nDónde ocurre, dentro de la hoja\nPor qué sin ella no tendríamos aire")]) {
                    $0.edit(.body) { $0.step = 1; $0.stepsLines = true }
                },
                .made(.comparison, [.title: say("Two moments", "Dos momentos"), .leftTitle: say("With light", "Con luz"), .left: say("It splits water\nIt lets oxygen go\nIt charges up with energy", "Rompe el agua\nSuelta oxígeno\nSe carga de energía"),
                                    .rightTitle: say("Without it", "Sin luz"), .right: say("It takes carbon dioxide from the air\nIt builds sugar with that energy", "Toma dióxido de carbono del aire\nFabrica azúcar con esa energía")]),
                .made(.number, [.title: say("Not only on land", "No solo en tierra"), .number: "50 %", .caption: say("of the oxygen made on Earth, about half, comes from the sea.", "del oxígeno que se produce en la Tierra, más o menos la mitad, sale del mar.")],
                      notes: say("Plankton, algae and some bacteria.", "Plancton, algas y algunas bacterias.")),
                .made(.quote, [.quote: say("Everything we eat was light once.", "Todo lo que comemos fue luz alguna vez."), .author: say("To remember", "Para recordar")]),
                .made(.closing, [.title: say("Questions?", "¿Preguntas?"), .subtitle: say("Next class: how plants breathe", "Próxima clase: cómo respiran las plantas")]),
            ]
        case .proposal:
            return [
                .made(.title, [.title: say("A garden on the roof", "Un huerto en la azotea"), .subtitle: say("Proposal for the neighbors, spring", "Propuesta para los vecinos, primavera")]),
                .made(.content, [.title: say("The roof is empty all year", "La azotea está vacía todo el año"), .body: say("200 m² in full sun that nobody uses\nThe top floor is over 30 °C in summer\nWe barely know each other", "200 m² a pleno sol que nadie usa\nEl último piso pasa de 30 °C en verano\nApenas nos conocemos entre vecinos")]),
                .made(.twoColumns, [.title: say("What we'd do", "Qué haríamos"), .left: say("Twelve raised beds\nDrip watering with rainwater\nA table for everyone", "Doce bancales elevados\nRiego por goteo con agua de lluvia\nUna mesa para todos"),
                                    .right: say("A bed for each home that wants it\nTurns to water, two a week\nOne party per harvest", "Un bancal por casa que lo quiera\nTurnos de riego, dos por semana\nUna fiesta por cosecha")]),
                .made(.table, [.title: say("In three months", "En tres meses")]) {
                    $0.edit(.table) {
                        $0.table = TableContent(rows: [[say("When", "Cuándo"), say("What", "Qué"), say("Who", "Quién")], [say("March", "Marzo"), say("Permit and check of the roof", "Permiso y revisión de la cubierta"), say("Management", "Administración")],
                                                       [say("April", "Abril"), say("Beds, soil and watering", "Bancales, tierra y riego"), say("Volunteers", "Voluntarios")], [say("May", "Mayo"), say("First planting", "Primera siembra"), say("Everyone", "Todos")]])
                    }
                },
                .made(.number, [.title: say("What it costs", "Cuánto cuesta"), .number: "35 €", .caption: say("per home, once. Water comes from the rain and seeds are shared.", "por casa, una sola vez. El agua viene de la lluvia y las semillas se comparten.")]),
                .made(.closing, [.title: say("Shall we start?", "¿Empezamos?"), .subtitle: say("Today we only need your yes", "Hoy solo necesitamos tu visto bueno")]),
            ]
        case .report:
            return [
                .made(.title, [.title: say("Results of the quarter", "Resultados del trimestre"), .subtitle: say("January to March", "De enero a marzo")]),
                .made(.number, [.title: say("In one figure", "En una cifra"), .number: "+18 %", .caption: say("in sales over the same quarter last year.", "en ventas frente al mismo trimestre del año pasado.")]),
                .made(.chart, [.title: say("March made the difference", "Marzo marcó la diferencia")]) {
                    $0.edit(.chart) {
                        $0.chart = SlideChart(kind: .columns, labels: [say("Oct", "Oct"), say("Nov", "Nov"), say("Dec", "Dic"), say("Jan", "Ene"), say("Feb", "Feb"), say("Mar", "Mar")],
                                              series: [.init(name: say("Sales, thousands", "Ventas, miles"), values: [42, 45, 58, 47, 51, 66])])
                    }
                },
                .made(.comparison, [.title: say("What we learned", "Qué aprendimos"), .leftTitle: say("It worked", "Funcionó"), .left: say("Shipping in 24 hours\nFewer products, better shown", "El envío en 24 horas\nMenos productos, mejor mostrados"),
                                    .rightTitle: say("It didn't", "No funcionó"), .right: say("Discounts at the end of the month\nThe weekly newsletter", "Los descuentos de fin de mes\nEl boletín semanal")]),
                .made(.table, [.title: say("By product", "Por producto")]) {
                    $0.edit(.table) {
                        $0.table = TableContent(rows: [[say("Product", "Producto"), say("Units", "Unidades"), say("Sales", "Ventas"), say("Change", "Cambio")], [say("Notebooks", "Cuadernos"), "1 240", "18 600 €", "+24 %"],
                                                       [say("Inks", "Tintas"), "860", "12 900 €", "+15 %"], [say("Brushes", "Pinceles"), "410", "7 380 €", "−3 %"], [say("Papers", "Papeles"), "2 030", "10 150 €", "+9 %"]])
                    }
                },
                .made(.content, [.title: say("Next quarter", "El próximo trimestre"), .body: say("Shipping in 24 hours to the whole country\nTwo products less and one new\nA call to every customer who left", "Envío en 24 horas a todo el país\nDos productos menos y uno nuevo\nUna llamada a cada cliente que se fue")]),
            ]
        case .portfolio:
            return [
                .made(.title, [.title: "Lucía Prado", .subtitle: say("Illustration and children's books", "Ilustración y libros infantiles")]),
                .made(.pictureRight, [.title: say("I draw to explain things", "Dibujo para explicar cosas"), .body: say("Ten years with publishers and schools\nWatercolor and pencil first, the screen after\nI live and work by the sea", "Diez años con editoriales y escuelas\nPrimero acuarela y lápiz, después la pantalla\nVivo y trabajo junto al mar")]),
                .made(.pictureFull, [.title: say("The whale who counted boats", "La ballena que contaba barcos")]),
                .made(.twoColumns, [.title: say("What I can do for you", "Qué puedo hacer por ti"), .left: say("Picture books\nCovers\nMaps and diagrams", "Álbumes ilustrados\nCubiertas\nMapas y esquemas"), .right: say("Workshops at schools\nMurals\nPosters", "Talleres en colegios\nMurales\nCarteles")]),
                .made(.quote, [.quote: say("My daughter asks for the whale every night.", "Mi hija me pide la ballena todas las noches."), .author: say("A reader's mother", "La madre de una lectora")]),
                .made(.closing, [.title: say("Shall we make a book?", "¿Hacemos un libro?"), .subtitle: say("Your address and phone here", "Aquí, tu correo y tu teléfono")]),
            ]
        }
    }
}

/// Over an empty presentation: an example to write over, or a file.
struct DeckStartersCard: View {
    let onPick: (DeckStarter) -> Void
    let onImport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("Tap the slide and write, or start from here")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.graphite)
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: Theme.Space.xs)], spacing: Theme.Space.s) {
                ForEach(Array(DeckStarter.allCases.enumerated()), id: \.element) { index, starter in
                    Button { onPick(starter) } label: {
                        VStack(spacing: 4) {
                            GeometryReader { room in SlideThumb(shot: SlideShot(slide: starter.slides()[0], setup: starter.setup), width: room.size.width - 7).slideEdge(corner: 6) }.aspectRatio(16 / 9, contentMode: .fit)
                            Text(starter.name).font(.caption.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.85)
                        }
                        .contentShape(.rect)
                    }
                    .jfArrival(index, rise: 8)
                }
            }
            .buttonStyle(.pressable)
            Button(action: onImport) { Label("Open a PowerPoint File", glyph: .upload).font(.subheadline.weight(.medium)).foregroundStyle(Theme.accent).frame(minHeight: 36).contentShape(.rect) }
                .buttonStyle(.pressable)
        }
        .startersCard()
    }
}
#endif
