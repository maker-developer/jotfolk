#if os(iOS) && DEBUG
import JotfolkCore
import JotfolkData
import JotfolkDesign
import UIKit

/// A document to look at in the simulator: `-paperDemo`, and `-paperState …` for what's open in it.
@MainActor
enum PaperDemo {
    static var state: String? {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "-paperState").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
    }

    static func make(_ repository: PageRepository) -> Page {
        switch state {
        case "empty", "checks", "fuzz", "speed": return repository.makePaper(title: "")
        case "long": return repository.makePaper(title: "Manual largo", setup: PaperSetup(header: "Manual largo", number: .footerCenter), parts: long())
        case "book": return repository.makePaper(title: "Manual largo", setup: PaperSetup(look: .classic, number: .footerCenter), parts: long())
        case "apa": return repository.makePaper(title: "Ensayo", setup: PaperSetup(size: .letter, look: .academic, number: .headerRight), parts: report())
        case "editorial": return repository.makePaper(title: "Informe", setup: PaperSetup(look: .editorial, number: .footerRight), parts: report())
        case "classic": return repository.makePaper(title: "Informe", setup: PaperSetup(size: .letter, look: .classic, number: .footerCenter), parts: report())
        case "plain": return repository.makePaper(title: "Informe", setup: PaperSetup(look: .plain, number: .footerCenter), parts: report())
        default:
            let setup = PaperSetup(look: .modern, header: "Huerto urbano · Informe anual", footer: "Asociación Vecinal La Rambla", number: .footerRight, skipsFirst: true)
            return repository.makePaper(title: "Informe del huerto", setup: setup, parts: report())
        }
    }

    /// The way a state is seen, when it says.
    static func sight(_ state: String) -> PaperSight? {
        if ProcessInfo.processInfo.arguments.contains("-onSheets") { return .sheets }
        if ProcessInfo.processInfo.arguments.contains("-across") { return .write }
        return ["sheets", "foot", "zoomed"].contains(state) ? .sheets : ["writing", "empty", "checks", "fuzz", "speed"].contains(state) ? .write : nil
    }

    static func run(_ state: String, _ model: PaperModel) async {
        guard let view = model.view else { return }
        switch state {
        case "checks", "fuzz", "speed": await PaperChecks(model).run(state)
        case "writing":
            view.becomeFirstResponder()
            try? await Task.sleep(for: .seconds(0.9))
            if let index = model.lines.firstIndex(where: { $0.type == .paragraph && $0.look.role == nil && $0.isWords }) {
                view.selectedRange = NSRange(location: model.galley.starts[index] + 34, length: 19)
                view.reveal(view.selectedRange)
            }
        case "sheets": break
        case "foot": view.setContentOffset(CGPoint(x: 0, y: view.contentSize.height - view.bounds.height + view.adjustedContentInset.bottom), animated: false)
        case "zoomed":
            view.zoom(to: 1.5)
        case "find": model.isFinding = true; model.query = "riego"; try? await Task.sleep(for: .seconds(1)); model.showFound()
        case "table":
            if let line = model.lines.first(where: { $0.type == .table }) {
                view.go(to: line.id)
                try? await Task.sleep(for: .seconds(0.7))
                model.begin(PaperCell(line: line.id, row: 1, column: 3))
            }
        case "picture":
            if let line = model.lines.first(where: { $0.type == .image }) {
                view.select(PaperSelection(start: PaperSpot(line: line.id, offset: 0), end: PaperSpot(line: line.id, offset: 1)), scrolls: true)
            }
        case "pages": model.isScrolling = true
        default:
            // `at <n>`: scrolled to that sheet or that many screens down.
            if state.hasPrefix("at"), let place = Double(state.dropFirst(2)) { view.setContentOffset(CGPoint(x: 0, y: place * view.bounds.height * 0.8), animated: false) }
        }
    }

    /// A report with every kind of thing in it.
    static func report() -> [PaperPart] {
        func text(_ text: String, _ look: ParagraphLook = ParagraphLook()) -> PaperPart {
            let (words, rich) = MarkdownBlocks.inline(text)
            return .paragraph(PaperParagraph(.paragraph, words, rich: rich, look: look))
        }
        func kind(_ type: BlockType, _ text: String, indent: Int = 0, done: Bool = false, _ look: ParagraphLook = ParagraphLook()) -> PaperPart {
            let (words, rich) = MarkdownBlocks.inline(text)
            return .paragraph(PaperParagraph(type, words, rich: rich, indent: indent, isChecked: done, look: look))
        }
        let justified = ParagraphLook(align: .justify)
        return [
            text("El huerto urbano de La Rambla", ParagraphLook(role: .title)),
            text("Informe anual de actividades, cosechas y cuentas · 2026", ParagraphLook(role: .subtitle)),
            .contents,
            kind(.heading1, "Un año de tierra compartida"),
            text("El huerto cumple su tercer año con **veintiocho familias** inscritas, seis más que el año pasado, y una lista de espera que obliga a pensar en ampliarlo. Lo que empezó como un solar vacío es hoy un lugar donde se encuentran tres generaciones: quien planta, quien riega al volver del colegio y quien baja solo a sentarse a la sombra de la parra.", justified),
            text("Este informe resume lo que se hizo entre enero y diciembre, lo que dio la tierra y en qué se gastó el dinero. Las cifras salen del cuaderno común que se rellena los sábados, y pueden consultarse enteras en https://jotfolk.app/huerto cuando alguien lo necesite.", justified),
            kind(.heading2, "Qué se cultivó"),
            text("La rotación de cultivos se respetó en todos los bancales menos en uno. En verano mandaron el tomate y el calabacín; en invierno, las hojas:", justified),
            kind(.bulleted, "Tomate **rosa** y de colgar, con semilla propia del año anterior"),
            kind(.bulleted, "Calabacín, pepino y judía de mata baja"),
            kind(.bulleted, "La judía de enrame necesita cañas nuevas", indent: 1),
            kind(.bulleted, "Lechuga, espinaca y acelga, de octubre a marzo"),
            .picture(PaperPicture(data: picture(), mime: "image/png", width: 1200, height: 620, share: 0.75, words: "Cosecha de cada mes")),
            text("Figura 1. Kilos recogidos cada mes, de enero a diciembre.", ParagraphLook(role: .caption)),
            kind(.heading2, "Las cuentas claras"),
            text("Las cuotas cubrieron casi todo. La única sorpresa fue la bomba de riego, que hubo que cambiar en plena ola de calor.", justified),
            .table(TableContent(rows: [
                ["Concepto", "Previsto", "Gastado", "Notas"],
                ["Agua", "420 €", "465 €", "Julio y agosto, por encima de la media"],
                ["Semillas y plantel", "180 €", "142 €", "Buena parte, semilla propia"],
                ["Herramientas", "150 €", "138 €", "Dos azadas y una carretilla"],
                ["Bomba de riego", "0 €", "310 €", "Avería del 18 de julio"],
                ["Compost", "90 €", "60 €", "El resto lo hacemos aquí"],
                ["Total", "840 €", "1.115 €", ""],
            ])),
            kind(.quote, "Aquí no se viene a recoger tomates. Se viene a ver cómo crecen, y los tomates son lo que te llevas a casa de propina."),
            kind(.heading1, "Cómo se riega sin tirar el agua"),
            text("El riego por goteo se programa por bancales. El tiempo de cada uno sale de la superficie y de lo que evapora la planta, según la fórmula que usa la escuela agraria:", justified),
            .equation(#"t = \frac{S \cdot ET_0 \cdot K_c}{q \cdot n}"#, nil),
            text("Donde *S* es la superficie, *q* el caudal de cada gotero y *n* cuántos hay. En la práctica basta con mirar la tabla del cobertizo y seguir estos pasos:", justified),
            kind(.numbered, "Comprobar a mano que la tierra está seca a dos dedos de hondo."),
            kind(.numbered, "Abrir solo la llave del bancal que toca, nunca dos a la vez."),
            kind(.numbered, "Anotar la hora en el cuaderno al abrir y al cerrar."),
            kind(.callout, "Entre las doce y las seis de la tarde no se riega: se pierde casi un tercio del agua antes de llegar a la raíz."),
            kind(.heading1, "Lo que queda por hacer"),
            text("La asamblea de enero decidirá si se pide al ayuntamiento el solar de al lado. Antes hay que dejar listo lo siguiente:", justified),
            kind(.todo, "Reparar la valla del lado norte", done: true),
            kind(.todo, "Pedir tres presupuestos para el depósito de lluvia"),
            kind(.todo, "Repartir los turnos de Semana Santa"),
            kind(.heading3, "Para el que lo quiera automatizar"),
            kind(.code, "si humedad < 0.35 {\n    abrir(bancal)\n    esperar(minutos: 12)\n    cerrar(bancal)\n}"),
            .rule,
            text("Redactado por la comisión del huerto y aprobado por unanimidad el 19 de diciembre de 2026. Gracias a quienes sostienen esto cada semana sin que nadie se lo pida.", justified),
        ]
    }

    /// Some sixty pages, to see that typing stays light and the sheets come out right.
    static func long() -> [PaperPart] {
        var parts: [PaperPart] = [.paragraph(PaperParagraph(.paragraph, "Manual largo", look: ParagraphLook(role: .title))), .contents]
        let words = "El corazón es un músculo que late unas cien mil veces al día y mueve la sangre por todo el cuerpo sin descanso, y cada latido empieza con una señal eléctrica que nace en el nodo sinusal y se reparte por las aurículas antes de llegar a los ventrículos."
        for chapter in 1...21 {
            parts.append(.paragraph(PaperParagraph(.heading1, "Capítulo \(chapter)")))
            for section in 1...4 {
                parts.append(.paragraph(PaperParagraph(.heading2, "Sección \(chapter).\(section)")))
                for paragraph in 1...3 {
                    let times = (chapter * 7 + section * 3 + paragraph) % 4 + 1
                    parts.append(.paragraph(PaperParagraph(.paragraph, Array(repeating: words, count: times).joined(separator: " "), look: ParagraphLook(align: paragraph == 2 ? .justify : nil))))
                }
                if section == 2 { for item in 1...4 { parts.append(.paragraph(PaperParagraph(.numbered, "Paso \(item) de la sección, que también puede ocupar algo más de una línea si hace falta explicarlo."))) } }
                if section == 3, chapter.isMultiple(of: 3) {
                    parts.append(.table(TableContent(rows: [["Medida", "Valor", "Unidad"]] + (1...14).map { ["Medida número \($0)", "\($0 * 12)", "ml"] })))
                }
            }
        }
        return parts
    }

    /// A chart made here, so the demo needs no file.
    static func picture() -> Data {
        let size = CGSize(width: 1200, height: 620), values: [CGFloat] = [18, 22, 31, 40, 58, 92, 134, 128, 86, 52, 30, 21]
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { renderer in
            UIColor(red: 0.98, green: 0.98, blue: 0.97, alpha: 1).setFill()
            renderer.fill(CGRect(origin: .zero, size: size))
            for (month, value) in values.enumerated() {
                let height = value / 140 * 480, x = 70 + CGFloat(month) * 90
                (month == 6 ? PaperInk.plain(0x2552A5) : PaperInk.plain(0xAFC3E8)).setFill()
                UIBezierPath(roundedRect: CGRect(x: x, y: 550 - height, width: 62, height: height), cornerRadius: 10).fill()
                let letter = ["E", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"][month] as NSString
                letter.draw(at: CGPoint(x: x + 20, y: 562), withAttributes: [.font: UIFont.systemFont(ofSize: 30, weight: .medium), .foregroundColor: PaperInk.plain(0x676A71)])
            }
        }
    }
}
#endif
