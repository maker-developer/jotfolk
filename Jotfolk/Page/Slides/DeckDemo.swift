#if os(iOS) && DEBUG
import JotfolkCore
import JotfolkData
import UIKit

/// A presentation to look at in the simulator: `-deckDemo`, and `-deckState …` for what's open in it.
@MainActor
enum DeckDemo {
    static func make(_ repository: PageRepository) -> Page {
        let deck = presentation
        let page = repository.makeDeck(title: deck.title, setup: deck.setup, slides: deck.pages.map(\.slide))
        for (block, one) in zip(page.slideBlocks, deck.pages) where !one.pictures.isEmpty { repository.slideCanvas(block).pictures = one.pictures }
        return page
    }

    /// Ten slides of a class, with most layouts, a chart, a table, photos, notes and steps.
    static var presentation: Presentation {
        let photos = ["dawn": photo(.dawn), "sea": photo(.sea)]
        var pages: [Presentation.Page] = [
            .init(.made(.title, [.title: "El corazón, por dentro", .subtitle: "Anatomía y función · 2.º de Medicina"], notes: "Dar la bienvenida y pedir que se tomen el pulso mientras entran los últimos.")),
            .init(.made(.content, [.title: "Lo que hay que llevarse hoy", .body: "Cuatro cavidades, dos circuitos\n\tEl derecho manda sangre a los pulmones\n\tEl izquierdo, a todo lo demás\nLas válvulas solo dejan pasar en un sentido\nEl ritmo nace en el nodo sinusal"], notes: "No leer la lista: preguntar primero cuántas cavidades recuerdan.\n\nDetenerse en el nodo sinusal, que entra en el examen.") {
                $0.edit(.body) { $0.step = 1; $0.stepsLines = true }
            }),
            .init(.made(.number, [.title: "Un músculo que no descansa", .number: "100 000", .caption: "latidos al día, unos 7 500 litros de sangre movidos sin que lo pienses."], notes: "A 70 latidos por minuto.")),
            .init(.made(.pictureRight, [.title: "Escuchar antes de mirar", .body: "El primer ruido cierra mitral y tricúspide\nEl segundo, aórtica y pulmonar\nEntre los dos, la sístole"]) { $0.edit(.picture) { $0.picture = "dawn" } }, pictures: ["dawn": photos["dawn"]!]),
            .init(.made(.comparison, [.title: "Sístole y diástole", .leftTitle: "Sístole", .left: "El ventrículo se contrae\nSe abren aórtica y pulmonar\nDura un tercio del ciclo", .rightTitle: "Diástole", .right: "El ventrículo se llena\nSe abren mitral y tricúspide\nSe acorta cuando sube el pulso"])),
            .init(circuit(isOpen: false)),
            .init(circuit(isOpen: true)),
            .init(.made(.chart, [.title: "El gasto sube con el esfuerzo"], notes: "Cifras aproximadas de un adulto sano.") {
                $0.edit(.chart) { $0.chart = SlideChart(kind: .columns, labels: ["Reposo", "Caminar", "Correr", "Máximo"], series: [.init(name: "Litros por minuto", values: [5, 8.5, 14, 21])]) }
            }),
            .init(.made(.table, [.title: "Valores normales en reposo"]) {
                $0.edit(.table) { $0.table = TableContent(rows: [["Medida", "Valor", "Unidad"], ["Frecuencia cardíaca", "60–100", "lpm"], ["Volumen sistólico", "70", "ml"], ["Fracción de eyección", "55–70", "%"], ["Gasto cardíaco", "5", "l/min"]]) }
            }),
            .init(.made(.closing, [.title: "Ahora, tómate el pulso", .subtitle: "Próxima clase: el electrocardiograma"], notes: "Dejar cinco minutos para preguntas.")),
        ]
        pages[6].slide.transition = .morph
        return Presentation(title: "El corazón", setup: DeckSetup(theme: .paper, showsNumbers: true, footer: "Fisiología"), pages: pages)
    }

    /// The same drawing before and after: what `morph` follows.
    private static func circuit(isOpen: Bool) -> Slide {
        func id(_ digit: Int) -> UUID { UUID(uuidString: "00000000-0000-4000-8000-00000000000\(digit)")! }
        func shape(_ digit: Int, _ kind: BoardShape, _ rect: BoardRect, _ fill: SlidePaint, _ words: String) -> SlideItem {
            var item = SlideItem(id: id(digit), .shape, frame: rect, paragraphs: words.isEmpty ? [] : [SlideParagraph(words)])
            item.shape = kind
            item.fill = fill
            item.size = 22
            return item
        }
        var slide = Slide.made(.titleOnly, [.title: isOpen ? "Dos circuitos en uno" : "Parece una sola bomba"])
        slide.items[0].id = id(1)
        if isOpen {
            slide.items += [shape(2, .ellipse, BoardRect(x: 150, y: 190, width: 210, height: 210), .theme(.accent), "Derecho"), shape(3, .ellipse, BoardRect(x: 600, y: 190, width: 210, height: 210), .theme(.second), "Izquierdo"),
                            shape(4, .pill, BoardRect(x: 400, y: 150, width: 160, height: 60), .theme(.third), "Pulmones")]
            var arrow = SlideItem(id: id(5), .line, frame: BoardRect(x: 376, y: 296, width: 208, height: 0))
            arrow.stroke = .theme(.soft)
            arrow.strokeWidth = 4
            arrow.hasHead = true
            slide.items.append(arrow)
        } else {
            slide.items += [shape(2, .ellipse, BoardRect(x: 330, y: 160, width: 300, height: 300), .theme(.accent), "Corazón"), shape(3, .ellipse, BoardRect(x: 540, y: 360, width: 90, height: 90), .theme(.second), "")]
        }
        return slide
    }

    enum Scene { case dawn, sea }

    /// A landscape painted in code, as a photo.
    static func photo(_ scene: Scene) -> Data {
        let size = CGSize(width: 1500, height: 1700)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let sky: [UInt32] = scene == .dawn ? [0x2B2D5B, 0xC4566B, 0xF6B26B, 0xFBE3B4] : [0x0F3350, 0x2D7C97, 0x9ED2CF, 0xF3E9D2]
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: sky.map { UIColor(slide: $0).cgColor } as CFArray, locations: [0, 0.4, 0.62, 0.72])!
            cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [.drawsAfterEndLocation])
            cg.setFillColor(UIColor(white: 1, alpha: 0.9).cgColor)
            cg.fillEllipse(in: CGRect(x: 900, y: 760, width: 170, height: 170))
            let hills: [UInt32] = scene == .dawn ? [0x8C4E6B, 0x5B3558, 0x2F2140] : [0x3E8C9B, 0x1F6079, 0x123A54]
            for (index, hill) in hills.enumerated() {
                let base = size.height * (0.6 + CGFloat(index) * 0.12)
                cg.move(to: CGPoint(x: 0, y: size.height))
                for x in stride(from: 0, through: size.width, by: 10) {
                    let t = x / size.width * .pi * 2
                    cg.addLine(to: CGPoint(x: x, y: base - sin(t * (1.1 + CGFloat(index) * 0.5) + CGFloat(index) * 1.9) * 90 - sin(t * 3.7 + CGFloat(index)) * 26))
                }
                cg.addLine(to: CGPoint(x: size.width, y: size.height))
                cg.closePath()
                cg.setFillColor(UIColor(slide: hill).cgColor)
                cg.fillPath()
            }
        }.jpegData(compressionQuality: 0.85)!
    }

    // MARK: - Every theme with every layout

    /// One slide of each kind, to look at how a theme does on all of them.
    static var samples: [Presentation.Page] {
        let deck = presentation.pages, sea = photo(.sea)
        return [
            deck[0],
            .init(.made(.section, [.title: "Segunda parte", .subtitle: "Cuando algo falla"])),
            deck[1], deck[2], deck[3], deck[4], deck[7], deck[8],
            .init(.made(.quote, [.quote: "El corazón tiene razones que la razón no entiende.", .author: "Blaise Pascal"])),
            .init(.made(.pictureFull, [.title: "Tres mil millones de veces en una vida"]) { $0.edit(.picture) { $0.picture = "sea" } }, pictures: ["sea": sea]),
            deck[6], deck[9],
        ]
    }

    /// A sheet of small slides, `columns` across.
    static func contact(_ pages: [(DeckSetup, Presentation.Page)], columns: Int, width: CGFloat) -> UIImage {
        let gap: CGFloat = 12, rows = (pages.count + columns - 1) / columns
        let tall = width * 540 / 960, size = CGSize(width: (width + gap) * CGFloat(columns) + gap, height: (tall + gap) * CGFloat(rows) + gap)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: 0.55, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for (index, (setup, page)) in pages.enumerated() {
                let image = SlidePicture.image(of: page, setup: setup, width: width, scale: 1)
                image.draw(at: CGPoint(x: gap + (width + gap) * CGFloat(index % columns), y: gap + (tall + gap) * CGFloat(index / columns)))
            }
        }
    }
}
#endif
