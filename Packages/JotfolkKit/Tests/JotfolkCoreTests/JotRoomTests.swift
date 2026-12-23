import Foundation
import Testing
@testable import JotfolkCore

/// What's asked from a project is heard with that project's own conversation, not the thread's.
struct JotRoomTests {
    private let web = UUID(), app = UUID()
    private func says(_ text: String) -> JSONValue { ["role": "user", "parts": [["text": .string(text)]]] }
    private func answers(_ text: String) -> JSONValue { ["role": "model", "parts": [["text": .string(text)]]] }
    private func writes(_ file: String) -> [JSONValue] {
        [["role": "model", "parts": [["text": "Voy"], ["functionCall": ["name": "write_file", "args": ["path": .string(file)]]]]],
         ["role": "user", "parts": [["functionResponse": ["name": "write_file", "response": ["ok": true]]]]]]
    }
    private func words(_ turns: [JSONValue]) -> String {
        turns.map { turn in (turn["role"]!.stringValue == "user" ? "P" : "J") + (turn["parts"]!.arrayValue!.map { $0["text"]?.stringValue ?? ($0["functionCall"] != nil ? "<call>" : "<result>") }.joined(separator: "+")) }.joined(separator: " | ")
    }

    @Test func aProjectHearsOnlyItsOwn() {
        var history = [says("Hazme un curso de fotografía"), answers("Hecho el curso")]
        var start = history.count
        history += [says("Que sea web y profesional")]
        #expect(words(JotRoom.contents(history, from: start, in: web)) == "PQue sea web y profesional")

        history += writes("index.html") + [answers("Lista")]
        history = JotRoom.marked(history, from: start, as: web)
        history += [says("¿Qué tengo mañana?"), answers("El barbero")]
        start = history.count
        history += [says("Hazla oscura")]
        #expect(words(JotRoom.contents(history, from: start, in: web)) == "PQue sea web y profesional | JVoy+<call> | P<result> | JLista | PHazla oscura")
        #expect(words(JotRoom.contents(history, from: start, in: app)) == "PHazla oscura")
        #expect(!JotRoom.contents(history, from: start, in: web).contains { $0["room"] != nil })
    }

    /// Out of the project the thread knows what was done there, in a few words.
    @Test func theThreadHearsItInShort() {
        var history = [says("Hola"), answers("Hola")]
        let start = history.count
        history += [says("Hazla oscura")] + writes("styles.css") + [answers("Lista: fondo oscuro")]
        history = JotRoom.marked(history, from: start, as: web) + [says("¿Qué hiciste?")]
        let heard = JotRoom.contents(history, from: history.count - 1, in: nil)
        #expect(words(heard) == "PHola | JHola | PHazla oscura | JVoy+Lista: fondo oscuro | P¿Qué hiciste?")
        for (one, next) in zip(heard, heard.dropFirst()) { #expect(one["role"] != next["role"]) }
    }

    /// While it waits for the person, what's being answered goes on whole.
    @Test func whatWaitsGoesOnWhole() {
        var history = [says("Otra cosa"), answers("Vale")]
        let start = history.count
        history += [says("Cámbiala")] + [writes("a.html")[0]]
        history = JotRoom.marked(history, from: start, as: web)
        let resumed = history.count
        history += [["role": "user", "parts": [["functionResponse": ["name": "ask_choice", "response": ["answer": "Azul"]]]]]]
        #expect(words(JotRoom.contents(history, from: resumed, in: web)) == "PCámbiala | JVoy+<call> | P<result>")
    }

    @Test func onlyTheLastThingsAreCarriedWhole() {
        var history: [JSONValue] = []
        for index in 0..<10 { history += [says("Cambio \(index)")] + writes("f\(index).css") + [answers("Hecho \(index)")] }
        history = JotRoom.marked(history, from: 0, as: web)
        let heard = JotRoom.contents(history + [says("Otro")], from: history.count, in: web)
        #expect(heard.first?["parts"]?.arrayValue?.first?["text"]?.stringValue == "Cambio 4")
        let settled = JotRoom.settled(history)
        #expect(settled.count == 6 * 4 + 4 * 3)
        #expect(words(JotRoom.contents(settled + [says("Otro")], from: settled.count, in: web)) == words(heard))
        #expect(JotRoom.settled([says("Hola"), answers("Hola")]) == [says("Hola"), answers("Hola")])
    }
}
