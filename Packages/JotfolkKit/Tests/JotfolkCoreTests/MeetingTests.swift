import Foundation
import Testing
@testable import JotfolkCore

struct MeetingTests {
    @Test func whatFollowsCloselyIsOneParagraph() {
        var lines: [Meeting.Line] = []
        Meeting.add(.init(at: 0, to: 3, text: "Buenos días a todos."), to: &lines)
        Meeting.add(.init(at: 3.4, to: 6, text: " Empezamos. "), to: &lines)
        Meeting.add(.init(at: 6, to: 6, text: "  "), to: &lines)
        #expect(lines.count == 1 && lines[0].text == "Buenos días a todos. Empezamos." && lines[0].to == 6)
        // A silence starts another one.
        Meeting.add(.init(at: 9, to: 12, text: "Otra cosa."), to: &lines)
        #expect(lines.count == 2 && lines[1].at == 9)
        // And so does having said enough, at the end of a sentence.
        Meeting.add(.init(at: 12.1, to: 30, text: String(repeating: "palabra ", count: 30) + "fin."), to: &lines)
        Meeting.add(.init(at: 30.1, to: 31, text: "Sigue."), to: &lines)
        #expect(lines.count == 3 && lines[2].text == "Sigue.")
        // Two are never known by the same moment.
        Meeting.add(.init(at: 30.1, to: 40, text: String(repeating: "x", count: 420) + "."), to: &lines)
        Meeting.add(.init(at: 30, to: 41, text: "Más"), to: &lines)
        #expect(Set(lines.map(\.id)).count == lines.count)
    }

    @Test func theClockAndTheLineBeingHeard() {
        #expect(Meeting.clock(0) == "0:00" && Meeting.clock(247.9) == "4:07" && Meeting.clock(3847) == "1:04:07" && Meeting.clock(.nan) == "0:00")
        let meeting = Meeting(lines: [.init(at: 0, to: 4, text: "a"), .init(at: 9, to: 12, text: "b")])
        #expect(meeting.line(at: 5)?.text == "a" && meeting.line(at: 9)?.text == "b" && meeting.timedText == "[0:00] a\n[0:09] b")
    }

    @Test func theWaveKeepsTheLoudestOfEachStretch() {
        #expect(Meeting.wave(of: [0, 0.5, 1, 0.2], count: 2) == [50, 100])
        #expect(Meeting.wave(of: [0.3], count: 3) == [30, 30, 30])
        #expect(Meeting.wave(of: []).isEmpty)
    }

    @Test func aMeetingFromAnotherVersionIsStillRead() throws {
        let meeting = try JSONDecoder().decode(Meeting.self, from: Data(#"{"seconds":12,"speakers":["Ana"]}"#.utf8))
        #expect(meeting.seconds == 12 && meeting.lines.isEmpty && !meeting.isWritten)
    }

    @Test func itsNotesAreReadHoweverTheyCome() throws {
        let answer = """
        Aquí tienes:
        ```json
        {"title": "Presupuesto de la web", "summary": "Se aprobó **el presupuesto**.", "topics": [{"title": "Web", "points": ["- 2400 € al año", ""]}, {"title": "Vacío", "points": []}],
         "decisions": ["Se aprueba"], "tasks": [{"text": "Enviar el contrato", "who": "Luis", "due": "2026-12-31"}, {"text": "Revisar", "who": "null", "due": "el jueves"}, {"text": ""}], "questions": null}
        ```
        """
        let minutes = try #require(MeetingMinutes.read(answer))
        #expect(minutes.title == "Presupuesto de la web" && minutes.summary == "Se aprobó el presupuesto.")
        #expect(minutes.topics == [.init(title: "Web", points: ["2400 € al año"])] && minutes.questions.isEmpty)
        #expect(minutes.jobs == [.init(text: "Enviar el contrato", who: "Luis", due: DueDay(string: "2026-12-31")), .init(text: "Revisar")])
        #expect(MeetingMinutes.read("No puedo") == nil && MeetingMinutes.read("{}") == nil && MeetingMinutes.read("{roto") == nil)
    }

    @Test func theRequestSaysTheDayAndWhatThePersonWrote() {
        let began = DueDay(string: "2026-12-24")!.date()
        let meeting = Meeting(began: began, seconds: 65, lines: [.init(at: 2, to: 4, text: "Hola")])
        let request = MeetingMinutes.request(meeting, notes: "Ojo con el precio", person: "Marta", today: DueDay(string: "2027-01-02")!)
        #expect(request.message.contains("2026-12-24 (Thursday)") && request.message.contains("[0:02] Hola") && request.message.contains("Ojo con el precio"))
        #expect(request.system.contains("Marta"))
        #expect(!MeetingMinutes.request(meeting, notes: " ", person: "", today: .today()).message.contains("<notes>"))
    }
}
