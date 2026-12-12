import Foundation
import Testing
@testable import JotfolkCore

struct JSONValueTests {
    @Test func unknownFieldsSurviveARoundTrip() throws {
        let text = #"{"parts":[{"functionCall":{"name":"search_notes","args":{"query":"Krebs"}},"thoughtSignature":"abc=="}],"role":"model"}"#
        let value = try JSONValue(data: Data(text.utf8))
        #expect(try JSONValue(data: value.data()) == value)
        #expect(value["parts"]?.arrayValue?.first?["thoughtSignature"]?.stringValue == "abc==")
    }

    @Test func wholeNumbersStayWhole() throws {
        let value: JSONValue = ["count": 3, "ratio": .number(0.5), "done": true, "note": .null]
        let text = String(decoding: try value.data(), as: UTF8.self)
        #expect(text == #"{"count":3,"done":true,"note":null,"ratio":0.5}"#)
    }

    @Test func readersAreForgiving() {
        #expect(JSONValue.string("12").intValue == 12)
        #expect(JSONValue.number(4).stringValue == "4")
        #expect(JSONValue.string("true").boolValue == true)
        #expect(JSONValue.null["x"] == nil)
    }
}
