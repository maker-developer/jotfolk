import Foundation
import SwiftData
import Testing
@testable import JotfolkCore
@testable import JotfolkData

@MainActor
struct MeetingRepositoryTests {
    let repository: PageRepository
    let words = PageRepository.MeetingWords(summary: "Resumen", jobs: "Tareas", decisions: "Decisiones", questions: "Por aclarar", notes: "Mis notas") { "el \($0.day)" }

    init() throws {
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV1.self), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        repository = PageRepository(context: ModelContext(container))
    }

    @Test func aMeetingNobodyRecordedIsBlank() throws {
        let page = repository.makeMeeting()
        #expect(repository.isBlank(page))
        let block = try #require(page.meetingBlock)
        repository.setMeeting(block, Meeting(began: .now, seconds: 3, lines: [.init(at: 0, to: 1, text: "Hola a todos")]))
        #expect(!repository.isBlank(page) && page.plainTextCache.contains("Hola a todos"))
    }

    @Test func itsNotesGoAboveWhatThePersonWrote() throws {
        let page = repository.makeMeeting(title: "Reunión, 24 dic")
        let block = try #require(page.meetingBlock)
        repository.setText(page.orderedBlocks[1], "Preguntar por el precio")
        repository.setMeeting(block, Meeting(began: .now, seconds: 60, lines: [.init(at: 0, to: 1, text: "Hola")], ownTitle: "Reunión, 24 dic"))
        #expect(repository.notes(around: block) == "Preguntar por el precio")
        let minutes = MeetingMinutes(title: "Web nueva", summary: "Se aprobó.", topics: [.init(title: "Precio", points: ["2400 €"])], decisions: ["Sí"],
                                     jobs: [.init(text: "Llamar", due: DueDay(string: "2027-01-04")), .init(text: "Enviar", who: "Luis", due: DueDay(string: "2027-01-05"))])
        let made = repository.write(minutes, under: block, words: words)
        #expect(page.title == "Web nueva" && block.meeting.isWritten && block.meeting.ownTitle == nil)
        #expect(page.orderedBlocks.map(\.plainText).dropFirst() == ["Resumen", "Se aprobó.", "Tareas", "Llamar", "Luis: Enviar (el 5)", "Decisiones", "Sí", "Precio", "2400 €", "Mis notas", "Preguntar por el precio"])
        let jobs = made.filter { $0.type == .todo }
        #expect(jobs[0].dueDay?.string == "2027-01-04" && jobs[1].dueDay == nil)
        // What was said comes when the page is read, after its notes, and stays home when the page goes out.
        let reader = AssistantTools(repository: repository)
        let read = reader.readPage(page.uuid.uuidString).response["content"]?.stringValue ?? ""
        #expect(read.contains("recorded meeting") && (read.range(of: "Mis notas")?.lowerBound ?? read.endIndex) < (read.range(of: "[0:00] Hola")?.lowerBound ?? read.startIndex))
    }

    @Test func aNameThePersonGaveStays() throws {
        let page = repository.makeMeeting(title: "Con Ana")
        let block = try #require(page.meetingBlock)
        repository.write(MeetingMinutes(title: "Otra", summary: "Algo."), under: block, words: words)
        #expect(page.title == "Con Ana" && page.orderedBlocks.last?.plainText != "Mis notas")
    }

    @Test func aLongPageIsReadInParts() {
        let page = repository.createPage(title: "Larga")
        repository.appendBlock(to: page, text: String(repeating: "a", count: 20_000))
        let reader = AssistantTools(repository: repository)
        let one = reader.readPage(page.uuid.uuidString).response, two = reader.readPage(page.uuid.uuidString, part: 2).response
        #expect(one["parts"]?.intValue == 2 && one["more"] != nil && two["more"] == nil && two["content"]?.stringValue?.contains("aaa") == true)
    }
}
