import Foundation
import Testing
@testable import JotfolkCore

/// What the agents see to by themselves.
@Suite struct WatchTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func watch(_ cause: WatchNote.Cause = .row, of agent: UUID? = nil, at place: UUID? = UUID(), _ order: String = "Ponle su categoría") -> WatchNote.Watch {
        .init(agent: agent, cause: cause, place: place, name: "Gastos", order: order, said: "Cuando apunte un gasto, ponle su categoría", date: now)
    }

    // MARK: The note

    @Test func itTravelsWhole() throws {
        var note = WatchNote()
        note.add(watch())
        note.claim(["a"], by: "phone", at: now)
        note.changedAt = now
        let record = try #require(note.record)
        #expect(WatchNote(in: [record]) == note)
        #expect(record.id != KnownNote.recordID && record.id != CrewNote.recordID)
    }

    @Test func whatOneDeviceTakesOffIsGoneFromTheOther() {
        var phone = WatchNote()
        let first = watch(.late, at: nil), second = watch(.done, at: nil)
        phone.add(first)
        var pad = phone
        phone.erase(first.id)
        phone.changedAt = now
        pad.add(second)
        pad.changedAt = now.addingTimeInterval(5)
        #expect(phone.joined(with: pad).watches == [second])
        #expect(pad.joined(with: phone).watches == [second])
    }

    @Test func theFirstDeviceToSayItHasIt() {
        var phone = WatchNote(), pad = WatchNote()
        phone.claim(["late 1"], by: "phone", at: now.addingTimeInterval(1))
        pad.claim(["late 1", "late 2"], by: "pad", at: now)
        let both = phone.joined(with: pad)
        #expect(both.isClaimed("late 1", by: "pad") && !both.isClaimed("late 1", by: "phone") && both.isClaimed("late 2"))
        // Said already, it isn't said over.
        var later = both
        later.claim(["late 1"], by: "phone", at: now.addingTimeInterval(9))
        #expect(later.isClaimed("late 1", by: "pad"))
        // The same in the two, there's nothing to send again.
        #expect(both.joined(with: pad) == both && pad.joined(with: both) == both)
    }

    @Test func theSameAskedAgainIsOne() throws {
        var note = WatchNote()
        let place = UUID()
        note.add(watch(at: place))
        note.add(watch(at: place))
        #expect(note.watches.count == 1)
        for turn in 0..<40 { note.add(watch(at: place, "\(turn)")) }
        #expect(note.watches.count == WatchNote.most)
        let hasRoom = note.add(watch(at: place, "one more"))
        #expect(!hasRoom)
        #expect(note.watch("[\(note.watches[3].mark)]")?.id == note.watches[3].id)
        note.eraseAll(of: nil)
        #expect(note.watches.isEmpty)
    }

    // MARK: When it goes

    private func next(_ desk: inout WatchDesk, _ watches: [WatchNote.Watch], after seconds: Double, isAway: Bool = false, state: WatchDesk.State = .ready) -> [UUID]? {
        desk.next(watches, at: now.addingTimeInterval(seconds), isAway: isAway, isFree: { _ in true }, state: { _, _ in state })?.items.map(\.thing)
    }

    @Test func itWaitsUntilTheyHaveFinished() {
        var desk = WatchDesk()
        let one = watch(), first = UUID(), second = UUID()
        desk.notice(first, for: one.id, at: now)
        let found1 = next(&desk, [one], after: 10)
        #expect(found1 == nil)
        // They go on: another one, and then they come back to the first.
        desk.notice(second, for: one.id, at: now.addingTimeInterval(15))
        desk.notice(first, for: one.id, at: now.addingTimeInterval(18))
        let found2 = next(&desk, [one], after: 30)
        #expect(found2 == nil)
        let found3 = next(&desk, [one], after: 39)
        #expect(found3 == [first, second])
        // Leaving the app is having finished.
        let found4 = next(&desk, [one], after: 19, isAway: true)
        #expect(found4 == [first, second])
    }

    @Test func whatIsBlankWaitsAndWhatWentIsForgotten() {
        var desk = WatchDesk()
        let one = watch()
        desk.notice(UUID(), for: one.id, at: now)
        let found5 = next(&desk, [one], after: 60, state: .notYet)
        #expect(found5 == nil && desk.items.count == 1)
        let found6 = next(&desk, [one], after: 60, state: .gone)
        #expect(found6 == nil && desk.items.isEmpty)
        // Nor what nobody's told of any more.
        desk.notice(UUID(), for: one.id, at: now)
        let found7 = next(&desk, [], after: 60)
        #expect(found7 == nil && desk.items.isEmpty)
    }

    @Test func itDoesNotGoWithoutEnd() {
        var desk = WatchDesk()
        let one = watch(.late, at: nil)
        for turn in 0..<WatchDesk.hourly {
            desk.notice(UUID(), for: one.id, key: "\(turn)", at: now)
            let found = desk.next([one], at: now, isFree: { _ in true }, state: { _, _ in .ready })
            #expect(found != nil)
            desk.take(found?.items ?? [], by: nil, at: now)
        }
        desk.notice(UUID(), for: one.id, key: "last", at: now)
        let found8 = next(&desk, [one], after: 60)
        #expect(found8 == nil && desk.items.count == 1)
        #expect(desk.hasRoom(UUID(), at: now))
        let found9 = next(&desk, [one], after: 3_700)
        #expect(found9?.count == 1)
    }

    @Test func whatCouldNotGoWaits() throws {
        var desk = WatchDesk()
        let one = watch()
        desk.notice(UUID(), for: one.id, at: now)
        let found = desk.next([one], at: now.addingTimeInterval(30), isFree: { _ in true }, state: { _, _ in .ready })
        let items = try #require(found?.items)
        desk.take(items, by: nil, at: now)
        #expect(desk.items.isEmpty)
        desk.putBack(items, of: nil)
        let found10 = next(&desk, [one], after: 40)
        #expect(found10?.count == 1)
        // At something else, it isn't interrupted.
        let interrupts = desk.next([one], at: now.addingTimeInterval(60), isFree: { _ in false }, state: { _, _ in .ready }) != nil
        #expect(!interrupts)
    }

    // MARK: What it's told

    @Test func whyItWentTravelsWithWhatItIsAsked() {
        let news = WatchNews(cause: .row, place: "Gastos", page: UUID(), things: ["Café"], count: 1, said: "Cuando apunte un gasto, ponle su categoría")
        let sent = AgentApp.request("(Nobody is saying this…)\nPonle su categoría", device: "phone", place: "On the iPhone", news: news)
        let read = AgentApp.split(sent)
        #expect(read.news == news && read.words.isEmpty && read.device == "phone")
        let away = AgentApp.split(AgentApp.request("Ponle su categoría", news: news))
        #expect(away.news == news && away.device == nil && away.words.isEmpty)
        #expect(AgentApp.split(AgentApp.request("Hola", device: "phone", place: "")).news == nil)
    }

    @Test(arguments: ["Cuando se me atrase una tarea, pásala a mañana", "cada vez que apunte algo en Compras ponle precio", "Whenever I add a recipe, find a picture for it", "quédate pendiente de las respuestas del formulario", "Every time I finish a task, cheer me up"])
    func askingForItIsLeaveEnough(_ words: String) { #expect(JotRequest.asksToWatch(words)) }

    @Test func nothingToDoIsNotSaid() {
        let news = WatchNews(cause: .page, place: "Recetas", page: nil, things: ["Lentejas"], count: 1, said: "Cuando haya una receta nueva, ponle foto")
        func run(_ summary: String, _ request: String) -> AgentRun? {
            AgentRun(row: ["id": .string(UUID().uuidString), "agent_id": .string(UUID().uuidString), "status": "done", "request": .string(request), "summary": .string(summary)])
        }
        let sent = AgentApp.request("Ponle foto", news: news)
        #expect(run("—", sent)?.quiet == true && run("—.", sent)?.quiet == true)
        #expect(run("Le puse una foto.", sent)?.quiet == false)
        // What they asked for themselves always has its answer.
        #expect(run("—", "¿Falta algo?")?.quiet == false)
    }

    @Test func pastedTextAsksForNothing() {
        #expect(!JotRequest.asksToWatch("Cuando llegues, avísame. " + String(repeating: "Esto es de un correo largo. ", count: 12)))
    }

    @Test(arguments: ["Ponle categoría a mis gastos", "Pasa las atrasadas a hoy", "Add a picture to this recipe"])
    func onceIsNotEachTime(_ words: String) { #expect(!JotRequest.asksToWatch(words)) }
}
