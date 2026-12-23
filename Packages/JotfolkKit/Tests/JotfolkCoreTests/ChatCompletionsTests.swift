import Foundation
import Testing
@testable import JotfolkCore

struct ChatCompletionsTests {
    @Test func translatesTheHistory() {
        let contents: [JSONValue] = [
            ["role": "user", "parts": [["text": "¿Cuándo es mi examen?"]]],
            ["role": "model", "parts": [
                ["text": "Pensando…", "thought": true],
                ["functionCall": ["id": "call_1", "name": "search_notes", "args": ["query": "examen"]]],
            ]],
            ["role": "user", "parts": [
                ["functionResponse": ["id": "call_1", "name": "search_notes", "response": ["results": []]]],
            ]],
            ["role": "model", "parts": [["text": "No lo encontré."]]],
        ]
        let messages = ChatCompletions.messages(system: "Eres Jot.", contents: contents)
        #expect(messages.count == 5)
        #expect(messages[0]["role"] == "system")
        #expect(messages[1]["content"] == "¿Cuándo es mi examen?")
        // The thought stays out; the call goes as a tool call with JSON arguments.
        #expect(messages[2]["content"] == nil)
        let call = messages[2]["tool_calls"]?.arrayValue?.first
        #expect(call?["id"] == "call_1")
        #expect(call?["function"]?["name"] == "search_notes")
        #expect(call?["function"]?["arguments"] == "{\"query\":\"examen\"}")
        #expect(messages[3]["role"] == "tool")
        #expect(messages[3]["tool_call_id"] == "call_1")
        #expect(messages[3]["content"] == "{\"results\":[]}")
        #expect(messages[4]["role"] == "assistant")
        #expect(messages[4]["content"] == "No lo encontré.")
    }

    @Test func wrapsDeclarationsAsFunctions() {
        let tools = ChatCompletions.tools([["name": "list_tasks", "parameters": ["type": "object"]]])
        #expect(tools.arrayValue?.first?["type"] == "function")
        #expect(tools.arrayValue?.first?["function"]?["name"] == "list_tasks")
    }

    @Test func readsStreamedTextReasoningAndToolCalls() {
        var reader = ChatCompletions.Reader()
        let thought = reader.read(["choices": [["delta": ["reasoning": "Need the date."]]]])
        #expect(thought == [["text": "Need the date.", "thought": true]])

        #expect(reader.read(["choices": [["delta": ["tool_calls": [
            ["index": 0, "id": "call_9", "function": ["name": "search_notes", "arguments": "{\"que"]],
        ]]]]]).isEmpty)
        #expect(reader.read(["choices": [["delta": ["tool_calls": [
            ["index": 0, "function": ["arguments": "ry\":\"examen\"}"]],
        ]]]]]).isEmpty)
        let calls = reader.read(["choices": [["delta": [:], "finish_reason": "tool_calls"]]])
        #expect(calls == [["functionCall": ["id": "call_9", "name": "search_notes", "args": ["query": "examen"]]]])

        let text = reader.read(["choices": [["delta": ["content": "Listo"]]]])
        #expect(text == [["text": "Listo"]])
        #expect(reader.sawContent)
        #expect(reader.flush().isEmpty)
    }

    @Test func readsWorkersAIStyleChunks() {
        // Workers AI names the reasoning `reasoning_content`, and some servers send whole tool
        // calls with no index and their arguments as an object.
        var reader = ChatCompletions.Reader()
        let thought = reader.read(["choices": [["delta": ["reasoning_content": "Two tasks."]]]])
        #expect(thought == [["text": "Two tasks.", "thought": true]])

        _ = reader.read(["choices": [["delta": ["tool_calls": [
            ["id": "a", "function": ["name": "create_task", "arguments": ["title": "Leer"]]],
        ]]]]])
        _ = reader.read(["choices": [["delta": ["tool_calls": [
            ["id": "b", "function": ["name": "create_task", "arguments": ["title": "Correr"]]],
        ]]]]])
        let calls = reader.read(["choices": [["delta": [:], "finish_reason": "tool_calls"]]])
        #expect(calls == [
            ["functionCall": ["id": "a", "name": "create_task", "args": ["title": "Leer"]]],
            ["functionCall": ["id": "b", "name": "create_task", "args": ["title": "Correr"]]],
        ])
    }

    @Test func keepsReasoningBlocksForTheNextTurn() {
        var reader = ChatCompletions.Reader()
        _ = reader.read(["choices": [["delta": ["reasoning_details": [
            ["type": "reasoning.text", "index": 0, "text": "Need the "],
        ]]]]])
        _ = reader.read(["choices": [["delta": ["reasoning_details": [
            ["type": "reasoning.text", "index": 0, "text": "date.", "signature": "sig"],
        ], "tool_calls": [["index": 0, "id": "c1", "function": ["name": "list_tasks", "arguments": "{}"]]]]]]])
        let parts = reader.read(["choices": [["delta": [:], "finish_reason": "tool_calls"]]])
        #expect(parts.count == 2)
        #expect(parts[0] == ["reasoningDetails": [["type": "reasoning.text", "index": 0, "text": "Need the date.", "signature": "sig"]]])

        var turn = StreamedTurn()
        for part in parts { turn.add(part) }
        let messages = ChatCompletions.messages(system: "s", contents: [turn.content])
        #expect(messages[1]["reasoning_details"]?.arrayValue?.first?["signature"] == "sig")
        #expect(messages[1]["tool_calls"]?.arrayValue?.count == 1)
    }

    /// Photos go as photos, by themselves if they came so, and only the last ones.
    @Test func photosGoAsTheyAre() throws {
        func photo(_ number: Int) throws -> JSONValue { try #require(ChatCompletions.photo(JotDocument(name: "Foto", kind: .photo, pages: [""], file: "hash\(number)", aspect: 1.5))) }
        let alone = ChatCompletions.messages(system: "s", contents: [["role": "user", "parts": .array([try photo(1), try photo(2)])]])
        #expect(alone[1]["content"]?.arrayValue?.map { $0["image_url"]?["url"]?.stringValue } == ["jotfolk-file:hash1", "jotfolk-file:hash2"])
        let both = ChatCompletions.messages(system: "s", contents: [["role": "user", "parts": .array([["text": "Mira"], try photo(1)])]])
        #expect(both[1]["content"]?.arrayValue?.map { $0["type"]?.stringValue } == ["text", "image_url"])
        // Words alone stay as they've always been.
        #expect(ChatCompletions.messages(system: "s", contents: [["role": "user", "parts": [["text": "Hola"]]]])[1]["content"]?.stringValue == "Hola")
        let many = try (0..<20).map { JSONValue.object(["role": "user", "parts": .array([try photo($0)])]) }
        let told = ChatCompletions.messages(system: "s", contents: many)
        #expect(told.count { $0["content"]?.arrayValue != nil } == ChatCompletions.photosSeen)
        #expect(told[1]["content"]?.stringValue?.contains("isn't shown any more") == true)
        #expect(ChatCompletions.photos(in: many).last?.hash == "hash19")
        // A PDF is read, not looked at.
        #expect(ChatCompletions.photo(JotDocument(name: "Tema", kind: .pdf, pages: ["a"], file: "x")) == nil)
    }
}
