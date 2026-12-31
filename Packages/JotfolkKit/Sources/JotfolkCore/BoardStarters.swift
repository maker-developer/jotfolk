import Foundation

/// Ready-made boards, centered on the origin. Their words come from `say` (English, Spanish), so
/// they're made in the app's language.
public enum BoardStarter: String, CaseIterable, Identifiable, Sendable {
    case mindMap, brainstorm, week, study, flow

    public var id: String { rawValue }

    public func board(say: (_ english: String, _ spanish: String) -> String) -> Board {
        var board = Board()
        @discardableResult
        func add(_ item: BoardItem) -> UUID { board.items.append(item); return item.id }
        func box(_ cx: Double, _ cy: Double, _ w: Double, _ h: Double) -> BoardRect { BoardRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h) }
        func title(_ text: String, _ x: Double, _ y: Double, width: Double = 560, size: Double = 34) {
            add(BoardItem(.text, frame: BoardRect(x: x, y: y, width: width, height: size * 1.35), text: text, paint: .ink, fontSize: size))
        }

        switch self {
        case .mindMap:
            let core = add(BoardItem(.shape, frame: box(0, 0, 220, 104), text: say("Main idea", "Idea principal"), paint: .violet, shape: .pill, fontSize: 24))
            let branches: [(Double, Double, BoardPaint, String, [String])] = [
                (-330, -150, .coral, say("Why", "Por qué"), [say("Reason", "Motivo"), say("Example", "Ejemplo")]),
                (330, -150, .sky, say("What", "Qué"), [say("Detail", "Detalle"), say("Question", "Pregunta")]),
                (-330, 150, .sage, say("How", "Cómo"), [say("Step", "Paso"), say("Tool", "Herramienta")]),
                (330, 150, .honey, say("When", "Cuándo"), [say("Date", "Fecha"), say("Next", "Después")]),
            ]
            for (x, y, paint, name, leaves) in branches {
                let branch = add(BoardItem(.shape, frame: box(x, y, 160, 68), text: name, paint: paint, shape: .pill, fontSize: 19))
                var line = BoardItem.arrow(joining: core, branch, paint: paint)
                line.hasHead = false
                add(line)
                for (index, leaf) in leaves.enumerated() {
                    let end = add(BoardItem(.shape, frame: box(x + (x < 0 ? -250 : 250), y + (index == 0 ? -46 : 46), 150, 56), text: leaf, paint: .paper, shape: .pill, fontSize: 16))
                    var twig = BoardItem.arrow(joining: branch, end, paint: paint)
                    twig.hasHead = false
                    add(twig)
                }
            }

        case .brainstorm:
            title(say("What if…?", "¿Y si…?"), -500, -330)
            let columns: [(String, BoardPaint, [String])] = [
                (say("Ideas", "Ideas"), .honey, [say("The craziest one", "La más loca"), say("The simplest one", "La más simple"), ""]),
                (say("I like", "Me gusta"), .rose, [say("Easy to start", "Fácil de empezar"), "", ""]),
                (say("Let's do it", "A por ello"), .sage, [say("First step", "Primer paso"), "", ""]),
            ]
            for (column, (name, paint, notes)) in columns.enumerated() {
                let x = -500 + Double(column) * 344
                add(BoardItem(.section, frame: BoardRect(x: x, y: -230, width: 320, height: 560), text: name, paint: paint))
                for (index, text) in notes.enumerated() {
                    add(BoardItem(.note, frame: BoardRect(x: x + 18 + Double(index % 2) * 146, y: -208 + Double(index / 2) * 146, width: 138, height: 138), text: text, paint: paint))
                }
            }

        case .week:
            title(say("My week", "Mi semana"), -700, -350)
            let days = [say("Monday", "Lunes"), say("Tuesday", "Martes"), say("Wednesday", "Miércoles"), say("Thursday", "Jueves"), say("Friday", "Viernes"), say("Weekend", "Finde")]
            let paints: [BoardPaint] = [.sky, .teal, .sage, .honey, .coral, .rose]
            for (index, day) in days.enumerated() {
                add(BoardItem(.section, frame: BoardRect(x: -700 + Double(index) * 236, y: -250, width: 218, height: 560), text: day, paint: paints[index]))
            }
            add(BoardItem(.note, frame: BoardRect(x: -688, y: -236, width: 194, height: 120), text: say("The one thing that matters", "Lo único que importa hoy"), paint: .sky))

        case .study:
            title(say("Topic", "Tema"), -480, -400)
            add(BoardItem(.section, frame: BoardRect(x: -480, y: -290, width: 280, height: 540), text: say("Key ideas", "Ideas clave"), paint: .honey))
            add(BoardItem(.section, frame: BoardRect(x: -180, y: -290, width: 660, height: 540), text: say("Notes", "Apuntes"), paint: .sky))
            add(BoardItem(.section, frame: BoardRect(x: -480, y: 300, width: 960, height: 180), text: say("In my own words", "Con mis palabras"), paint: .sage))
            add(BoardItem(.note, frame: BoardRect(x: -460, y: -268, width: 240, height: 120), text: say("What could they ask?", "¿Qué me podrían preguntar?"), paint: .honey))

        case .flow:
            let start = add(BoardItem(.shape, frame: box(0, -330, 190, 72), text: say("Start", "Inicio"), paint: .sage, shape: .pill, fontSize: 20))
            let step = add(BoardItem(.shape, frame: box(0, -170, 230, 92), text: say("Do something", "Hacer algo"), paint: .sky, shape: .rectangle, fontSize: 20))
            let ask = add(BoardItem(.shape, frame: box(0, 30, 230, 160), text: say("Did it work?", "¿Funciona?"), paint: .honey, shape: .diamond, fontSize: 18))
            let fix = add(BoardItem(.shape, frame: box(330, 30, 200, 92), text: say("Change it", "Cambiarlo"), paint: .coral, shape: .rectangle, fontSize: 20))
            let end = add(BoardItem(.shape, frame: box(0, 240, 190, 72), text: say("Done", "Listo"), paint: .violet, shape: .pill, fontSize: 20))
            for (a, b, words) in [(start, step, ""), (step, ask, ""), (ask, end, say("Yes", "Sí")), (ask, fix, "No"), (fix, step, "")] {
                var arrow = BoardItem.arrow(joining: a, b)
                arrow.text = words
                add(arrow)
            }
        }
        return board
    }
}
