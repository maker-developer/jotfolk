import Foundation
import Testing
@testable import JotfolkCore

struct StreamedTurnTests {
    @Test func textChunksJoinIntoOnePartWithTheirSignature() {
        var turn = StreamedTurn()
        turn.add(["text": "Fisiología, "])
        turn.add(["text": "el **20 de enero**."])
        turn.add(["text": "", "thoughtSignature": "sig=="])
        #expect(turn.parts == [["text": "Fisiología, el **20 de enero**.", "thoughtSignature": "sig=="]])
        #expect(turn.text == "Fisiología, el **20 de enero**.")
    }

    @Test func thoughtsStayApartFromTheAnswer() {
        var turn = StreamedTurn()
        turn.add(["text": "**Buscando**\n", "thought": true])
        turn.add(["text": "Miro las páginas.", "thought": true])
        turn.add(["text": "Listo."])
        #expect(turn.parts.count == 2)
        #expect(turn.text == "Listo.")
        #expect(turn.parts[0]["text"]?.stringValue == "**Buscando**\nMiro las páginas.")
    }

    @Test func functionCallsKeepTheirOwnPartsAndSignatures() {
        var turn = StreamedTurn()
        let call: JSONValue = ["functionCall": ["name": "search_notes", "args": ["query": "examen"]], "thoughtSignature": "a"]
        turn.add(call)
        turn.add(["functionCall": ["name": "list_tasks", "args": [:]]])
        #expect(turn.functionCalls.count == 2)
        #expect(turn.parts.first == call)
        #expect(turn.content["role"]?.stringValue == "model")
    }

    @Test func aSignedPartStartsANewOne() {
        var turn = StreamedTurn()
        turn.add(["text": "Uno", "thoughtSignature": "s1"])
        turn.add(["text": " dos"])
        #expect(turn.parts.count == 2)
        #expect(turn.text == "Uno dos")
    }

    @Test func emptyPiecesAreDropped() {
        var turn = StreamedTurn()
        turn.add(["text": ""])
        turn.add(.null)
        #expect(turn.parts.isEmpty)
    }

    @Test func thoughtHeadlines() {
        #expect(StreamedTurn.headline(ofThought: "**Finding the exam**\n\nI'm looking…") == "Finding the exam")
        #expect(StreamedTurn.headline(ofThought: "Plain first line\nmore") == "Plain first line")
        #expect(StreamedTurn.headline(ofThought: "") == nil)
    }

    @Test func latestThoughtFollowsTheReasoning() {
        #expect(StreamedTurn.latestThought("**Finding the exam**\n\nI'm looking…") == "Finding the exam")
        #expect(StreamedTurn.latestThought("We need the exam date. Let me search the notes for exa") == "We need the exam date")
        #expect(StreamedTurn.latestThought("One. Two.") == "Two")
        #expect(StreamedTurn.latestThought("Just started") == "Just started")
        #expect(StreamedTurn.latestThought("") == nil)
    }
}

