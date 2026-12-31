#if os(iOS) && DEBUG
import JotfolkCore
import JotfolkData
import PencilKit
import SwiftUI
import UIKit

/// What `-deckState` opens, several apart by commas and in order: a number for that slide,
/// `writing`, `selected`, `picked`, `layouts`, `new`, `add`, `color`, `words`, `frame`, `arrange`, `entrance`, `background`,
/// `transition`, `theme`, `notes`, `chart`, `table`, `draw`, `ink`, `slide`, `accent`, `empty`, a starter's name, a theme's, `classic`,
/// `show` (with `controls`, `shownotes`, `all`, `steps`, `over` before it), `showmorph`, `presenter`, `contact`, `lying`, `standing`, `checks`;
/// `go-push` and the like for how slides change. `-deckWide` lays it out as on an iPad.
enum DeckStates {
    static var showsControls = false, showsShowNotes = false, showsAllSlides = false
    private static var isOpen = false

    static var asked: [String] {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-deckState"), index + 1 < arguments.count else { return [] }
        return arguments[index + 1].split(separator: ",").map(String.init)
    }

    static func open(_ model: DeckModel, panel: Binding<DeckPanel?>, setup: Binding<Bool>, chart: @escaping (UUID) -> Void, table: @escaping (UUID) -> Void, show: Binding<DeckShow?>) {
        guard !isOpen, !asked.isEmpty else { return }
        isOpen = true
        func begin(at index: Int) { show.wrappedValue = DeckShow(shots: model.state.order.map { model.shot($0) }, ids: model.state.order, start: index) }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.9))
            for state in asked {
                switch state {
                case "writing": if let item = model.slide.items.first(where: { $0.role == .body || $0.role == .title && model.slide.layout.isCover }) { model.write(in: item.id) }
                case "selectall": model.canvas?.field?.selectAll(nil)
                case "selected": if let item = model.slide.items.last(where: { $0.kind != .line }) { model.selection = [item.id] }
                case "picked": model.selection = Set(model.slide.items.map(\.id))
                case "layouts": panel.wrappedValue = .layout
                case "new": panel.wrappedValue = .newSlide
                case "add": panel.wrappedValue = .add
                case "color": panel.wrappedValue = .color
                case "words": panel.wrappedValue = .text
                case "frame": panel.wrappedValue = .frame
                case "arrange": panel.wrappedValue = .arrange
                case "entrance": panel.wrappedValue = .entrance
                case "background": panel.wrappedValue = .background
                case "transition": panel.wrappedValue = .transition
                case "notes": panel.wrappedValue = .notes
                case "theme": setup.wrappedValue = true
                case "chart":
                    if let id = model.state.order.first(where: { model.slide($0)[.chart] != nil }) { model.show(id); chart(model.slide[.chart]!.id) }
                case "table":
                    if let id = model.state.order.first(where: { model.slide($0)[.table] != nil }) { model.show(id); table(model.slide[.table]!.id) }
                case "slide": model.addSlide(.content)
                case "accent": model.setSetup { $0.accent = 0x7A3FA8 }
                case "draw": model.isDrawing = true
                case "ink": model.setInk(scribble)
                case "empty": model.bring(Presentation(pages: [.init(Slide(layout: .title))]))
                case "classic": model.setSetup { $0.shape = .classic }
                case "controls": showsControls = true
                case "shownotes": showsShowNotes = true
                case "all": showsAllSlides = true
                case "show": begin(at: model.index)
                case "steps": show.wrappedValue?.next(); try? await Task.sleep(for: .seconds(0.6)); show.wrappedValue?.next()
                case "next": show.wrappedValue?.next()
                case "over": show.wrappedValue?.jump(to: (show.wrappedValue?.count ?? 1) - 1); show.wrappedValue?.next()
                case "laser": show.wrappedValue?.laser = CGPoint(x: 520, y: 250)
                case "showmorph": begin(at: 5); try? await Task.sleep(for: .seconds(1.2)); show.wrappedValue?.next()
                case "presenter": DeckAudience.pretends = true; begin(at: max(model.index, 1))
                case "contact": contact()
                case "lying": turn(.landscapeRight); try? await Task.sleep(for: .seconds(1))
                case "standing": turn(.portrait); try? await Task.sleep(for: .seconds(1))
                case "checks": await DeckChecks(model).run()
                case "wait": try? await Task.sleep(for: .seconds(1.5))
                default:
                    if let number = Int(state), model.state.order.indices.contains(number - 1) { model.show(model.state.order[number - 1]) }
                    if let starter = DeckStarter(rawValue: state) { model.bring(Presentation(setup: starter.setup, pages: starter.slides().map { .init($0) })) }
                    if state.hasPrefix("go-"), let one = SlideChange(rawValue: String(state.dropFirst(3))) { model.setSetup { $0.transition = one } }
                    if let theme = DeckTheme(rawValue: state) { model.setSetup { $0.theme = theme } }
                }
                try? await Task.sleep(for: .seconds(0.35))
            }
        }
    }

    private static func turn(_ way: UIInterfaceOrientationMask) {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes { scene.requestGeometryUpdate(.iOS(interfaceOrientations: way)) }
    }

    /// Every theme with every layout, as pictures in the app's temporary folder.
    private static func contact() {
        let samples = DeckDemo.samples
        for theme in DeckTheme.allCases {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("contact-\(theme.rawValue).png")
            try? DeckDemo.contact(samples.map { (DeckSetup(theme: theme, showsNumbers: true), $0) }, columns: 3, width: 480).pngData()?.write(to: url)
            print("CONTACT \(url.path)")
        }
    }

    static var scribble: PKDrawing {
        let points = (0...40).map { step -> PKStrokePoint in
            let t = CGFloat(step) / 40 * .pi * 2
            return PKStrokePoint(location: CGPoint(x: 300 + cos(t) * 250, y: 270 + sin(t) * 60), timeOffset: Double(step) / 40, size: CGSize(width: 6, height: 6), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .systemRed), path: PKStrokePath(controlPoints: points, creationDate: .now))])
    }
}

/// Drives the presentation as a person would and says how it went: `-deckState checks`.
@MainActor
struct DeckChecks {
    let model: DeckModel
    private var page: Page { model.page }

    init(_ model: DeckModel) { self.model = model }

    private func check(_ name: String, _ isRight: Bool) { print("DECK \(isRight ? "PASS" : "FAIL") \(name)") }
    /// What's kept is what's seen.
    private var isKept: Bool { page.slideBlocks.map(\.slide) == model.state.order.map { model.slide($0) } && page.deckBlock?.deckSetup == model.setup }
    private func rest(_ seconds: Double = 0.35) async { try? await Task.sleep(for: .seconds(seconds)) }
    private func frame(_ id: UUID) -> BoardRect { model.setup.frame(of: model.slide[id]!, in: model.slide.layout) }

    func run() async {
        guard let canvas = model.canvas else { check("canvas", false); return }
        let first = model.state, count = first.order.count
        // Words
        model.show(first.order[1])
        let body = model.slide[.body]!.id
        model.write(in: body)
        await rest()
        canvas.field?.selectedRange = NSRange(location: (canvas.field?.text as NSString?)?.length ?? 0, length: 0)
        canvas.field?.insertText("\nEl pulso se nota en la muñeca")
        await rest(1)
        check("written words are kept before leaving them", page.slideBlocks[1].slide[.body]?.text.hasSuffix("muñeca") == true)
        check("a new line has the bullet of the one before", model.slide[.body]?.paragraphs.last?.marker == .bullet)
        canvas.field?.indent(1)
        check("it goes in a level", model.slide[.body]?.paragraphs.last?.level == 1)
        let whole = (canvas.field?.text as NSString?)?.length ?? 0
        canvas.field?.selectedRange = NSRange(location: whole - 6, length: 6)
        canvas.field?.toggle(.bold)
        check("only the picked word is bold", model.slide[.body]?.paragraphs.last.map { $0.rich.runs.count == 1 && $0.rich.runs[0].length == 6 && $0.rich.runs[0].marks == .bold } == true)
        model.stopWriting()
        await rest()
        check("the words close", model.writing == nil && canvas.field == nil && isKept)
        model.undo()
        check("all the writing is one step", model.state == first && isKept)
        model.redo()
        check("and comes back", model.slide[.body]?.text.hasSuffix("muñeca") == true && isKept)
        model.undo()

        // Moving and pulling, through the canvas itself
        model.show(first.order[5])
        await rest()
        let round = model.slide.items[1].id, was = frame(round)
        model.selection = [round]
        canvas.pretend(CGPoint(x: was.center.x, y: was.center.y), CGPoint(x: was.center.x + 63, y: was.center.y + 41))
        check("it moves with the finger", abs(frame(round).center.x - was.center.x - 63) < 8 && abs(frame(round).width - was.width) < 0.01 && isKept)
        model.undo()
        check("undone, where it was", frame(round) == was && isKept)
        canvas.pretend(CGPoint(x: was.maxX, y: was.maxY), CGPoint(x: was.maxX + 60, y: was.maxY + 20))
        let grown = frame(round)
        check("a circle pulled by its corner stays round", grown.width > was.width + 20 && abs(grown.width - grown.height) < 0.5 && abs(grown.x - was.x) < 0.5)
        canvas.pretend(CGPoint(x: grown.center.x, y: grown.center.y), CGPoint(x: 480 + 3, y: 270 + 2))
        check("near the middle it falls in the middle", abs(frame(round).center.x - 480) < 0.01 && abs(frame(round).center.y - 270) < 0.01)
        model.duplicatePicked()
        check("a copy is another thing", model.slide.items.count == 4 && model.selection.count == 1 && !model.selection.contains(round))
        model.raise(toFront: false)
        check("it goes to the back", model.slide.items.first.map { model.selection.contains($0.id) } == true)
        model.deletePicked()
        check("and away", model.slide.items.count == 3)
        for _ in 0..<5 { model.undo() }
        check("undone to the start", model.state == first && isKept && !model.canUndo)

        // Touching
        model.show(first.order[5])
        await rest()
        let heart = CGPoint(x: 400, y: 330)
        check("nothing moves until it's touched", !canvas.moves(heart))
        canvas.pretend(touch: heart)
        check("a touch picks", model.selection == [round] && canvas.moves(heart))
        canvas.pretend(touch: CGPoint(x: 100, y: 70), adds: true)
        check("another one comes too", model.selection.count == 2)
        canvas.pretend(CGPoint(x: 400, y: 330), CGPoint(x: 400, y: 347))
        check("both move", model.slide.items[0].frame != nil && abs(frame(round).y - was.y) > 5)
        model.backToPlace()
        check("the title goes back to its place", model.slide.items[0].frame == nil)
        canvas.pretend(touch: CGPoint(x: 900, y: 500))
        check("a touch on nothing lets go", model.selection.isEmpty)
        canvas.pretend(touch: heart)
        canvas.pretend(touch: heart)
        await rest()
        check("a second touch writes", model.writing == round && canvas.field != nil)
        model.stopWriting()
        canvas.pretend(CGPoint(x: 700, y: 480), CGPoint(x: 340, y: 200))
        check("a frame opened over things picks them", model.selection.contains(round) && model.selection.count == 2)
        model.selection = [round]
        if let turner = canvas.turner {
            let middle = frame(round).center, reach = hypot(turner.x - middle.x, turner.y - middle.y)
            canvas.pretend(turner, CGPoint(x: middle.x - reach * sin(0.8), y: middle.y + reach * cos(0.8)))
            check("turning it stops at 45°", abs((model.slide[round]?.angle ?? 0) - .pi / 4) < 0.001)
        } else { check("there's a handle to turn it", false) }
        model.addLine(hasHead: true)
        if let line = model.single, let ends = canvas.lineEnds {
            canvas.pretend(ends.1, CGPoint(x: 200, y: 150))
            let now = canvas.lineEnds!
            check("the end of an arrow goes where it's taken, backwards too", hypot(now.1.x - 200, now.1.y - 150) < 8 && hypot(now.0.x - ends.0.x, now.0.y - ends.0.y) < 1 && model.slide[line.id] != nil)
        }
        while model.canUndo { model.undo() }
        check("all of that undone", model.state == first && isKept)

        // Slides
        model.show(first.order[1])
        model.relayout(.twoColumns)
        check("another layout keeps the words", model.slide[.left]?.text == first.slides[first.order[1]]?[.body]?.text && isKept)
        model.move(first.order[1], to: 4)
        check("it moves among the slides", model.state.order[4] == first.order[1] && isKept)
        model.show(first.order[3])
        model.duplicate(first.order[3])
        check("a copied slide keeps its photo and its ids", model.photos(model.current).count == 1 && model.slide.items.map(\.id) == model.slide(first.order[3]).items.map(\.id) && isKept && page.slideBlocks[model.index].canvas?.pictures.count == 1)
        model.hide(model.current)
        check("one is skipped", model.slide.isHidden && DeckShow(shots: model.state.order.map { model.shot($0) }, ids: model.state.order, start: 0).count == count)
        model.delete(model.current)
        check("deleted", model.state.order.count == count && isKept)
        model.undo()
        check("deleted and back, with its photo", model.state.order.count == count + 1 && isKept && page.slideBlocks[model.index].canvas?.pictures.count == 1)
        model.setSetup { $0.theme = .night; $0.shape = .classic }
        check("another theme and shape", page.deckBlock?.deckSetup.theme == .night && isKept)
        while model.canUndo { model.undo() }
        check("everything undone is as at first", model.state == first && isKept)
        while model.canRedo { model.redo() }
        while model.canUndo { model.undo() }
        check("and again, after redoing it all", model.state == first && isKept)

        // Someone else, meanwhile
        model.show(first.order[5])
        await rest()
        model.selection = [round]
        model.live { $0[round]?.opacity = 0.5 }
        if let context = page.modelContext {
            let repository = PageRepository(context: context)
            var theirs = page.slideBlocks[5].slide
            theirs[theirs.items[0].id]?.paragraphs = [SlideParagraph("Cambiado desde otro lado")]
            repository.setSlide(page.slideBlocks[5], theirs)
            model.refresh()
            check("what comes from outside is seen without letting go", model.slide.items[0].text == "Cambiado desde otro lado" && model.slide[round]?.opacity == 0.5 && model.selection == [round])
            model.settle()
            check("both changes are kept", page.slideBlocks[5].slide.items[0].text == "Cambiado desde otro lado" && page.slideBlocks[5].slide[round]?.opacity == 0.5)
            model.undo()
            check("undoing takes back only mine", model.slide.items[0].text == "Cambiado desde otro lado" && model.slide[round]?.opacity == 1 && isKept)
            // Nobody says it's changed, as when Jot writes: the screen finds out.
            var another = page.slideBlocks[2].slide
            another.edit(.caption) { $0.paragraphs = [SlideParagraph("Lo escribió Jot")] }
            repository.setSlide(page.slideBlocks[2], another)
            await rest(0.6)
            check("a change by Jot shows by itself", model.slide(model.state.order[2])[.caption]?.text == "Lo escribió Jot")
            model.editor.agentScroll = page.slideBlocks[2].uuid
            await rest(0.6)
            check("and the canvas goes to that slide", model.index == 2)
            model.show(model.state.order[5])
            repository.deleteBlock(page.slideBlocks[5])
            model.refresh()
            check("the slide it was on is deleted elsewhere", model.state.order.count == count - 1 && model.state.order.contains(model.current) && isKept)
        }

        // The last one
        while model.state.order.count > 1 { model.delete(model.current) }
        model.delete(model.current)
        check("there's always a slide", model.state.order.count == 1 && model.isEmpty && isKept)
        model.undo()
        check("the last one comes back", !model.isEmpty && isKept)

        // Paint
        model.setInk(DeckStates.scribble)
        check("ink is kept with its slide", page.slideBlocks[model.index].canvas?.drawing.isEmpty == false && SlidePicture.ink(of: page.slideBlocks[model.index]) != nil)
        model.undo()
        check("and undone", model.state.ink[model.current] == nil && page.slideBlocks[model.index].canvas?.drawing.isEmpty != false)
        let deck = DeckDemo.presentation, pdf = SlidePicture.pdf(deck), pages = CGPDFDocument(CGDataProvider(data: pdf as CFData)!)
        check("a page of the PDF for each slide", pages?.numberOfPages == deck.pages.count)

        // Many
        let base = deck.pages
        model.bring(Presentation(setup: deck.setup, pages: (0..<60).map { base[$0 % base.count] }))
        await rest(1.5)
        let clock = ContinuousClock()
        let turning = clock.measure { for step in 1...10 { model.turn(by: step < 6 ? 1 : -1) } } / 10
        let changing = clock.measure { for step in 1...10 { model.edit { $0.notes = "\(step)" } } } / 10
        let reading = clock.measure { for _ in 1...10 { model.refresh() } } / 10
        model.selection = [model.slide.items[0].id]
        let dragging = clock.measure { for step in 1...60 { model.live { $0.items[0].frame = BoardRect(x: Double(step), y: 40, width: 800, height: 90) } } } / 60
        model.settle()
        print("DECK TIME sixty slides: turning \(turning), a change \(changing), reading them again \(reading), a step of a drag \(dragging)")
        check("sixty slides are quick", dragging < .milliseconds(6) && turning < .milliseconds(40) && changing < .milliseconds(60))
        print("DECK DONE")
    }
}
#endif
