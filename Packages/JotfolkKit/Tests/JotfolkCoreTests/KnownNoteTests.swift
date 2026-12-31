import Foundation
import Testing
@testable import JotfolkCore

@Suite("What the agents know of the person")
struct KnownNoteTests {
    private let agent = UUID()

    @Test func keepsWhatLasts() throws {
        var note = KnownNote()
        try note.add("  - Prefiere las reuniones\n por la mañana ", by: agent)
        #expect(note.facts.map(\.text) == ["Prefiere las reuniones por la mañana"])
        #expect(throws: KnownNote.Refusal.known) { try note.add("prefiere las reuniones por la manana.") }
        #expect(throws: KnownNote.Refusal.empty) { try note.add(" - ") }
        try note.add(String(repeating: "a", count: 400))
        #expect(note.facts[1].text.count == 240)
        for index in 0..<78 { try note.add("Dato \(index)") }
        #expect(throws: KnownNote.Refusal.full) { try note.add("Uno más") }
    }

    @Test func neverKeepsSecrets() {
        for secret in ["Su contraseña es girasol", "El PIN del portal: 4821", "La clave del wifi 88231", "Tarjeta 4242 4242 4242 4242", "Paga con 4242-4242-4242-4242."] {
            #expect(KnownNote.isSecret(secret), "\(secret)")
        }
        for plain in ["Su teléfono es +52 1 55 1234 5678", "Vive en el 4242 de la calle Mayor", "Le gusta escribir código", "La palabra clave de su marca es calma", "Nació el 12 de marzo de 1994"] {
            #expect(!KnownNote.isSecret(plain), "\(plain)")
        }
    }

    @Test func isNamedByAnAI() throws {
        var note = KnownNote()
        try note.add("Tiene una hija, Vera")
        try note.add("Trabaja de enfermera")
        #expect(note.fact("[\(note.facts[0].mark)]")?.text == "Tiene una hija, Vera")
        #expect(note.fact("trabaja de enfermera")?.id == note.facts[1].id)
        #expect(note.fact("ab") == nil)
        #expect(note.newest(within: 25).map(\.text) == ["Trabaja de enfermera"])
        note.write("Trabaja de médica", in: note.facts[1].id)
        #expect(note.facts[1].text == "Trabaja de médica")
        note.write(" ", in: note.facts[0].id)
        #expect(note.facts.map(\.text) == ["Trabaja de médica"])
    }

    @Test func twoDevicesKeepWhatEachNoted() throws {
        var phone = KnownNote()
        try phone.add("Uno", at: Date(timeIntervalSince1970: 100.7))
        phone.changedAt = Date(timeIntervalSince1970: 100)
        let sent = try #require(phone.record)
        var tablet = try #require(KnownNote(in: [sent]))
        #expect(tablet == phone)

        try tablet.add("Dos", at: Date(timeIntervalSince1970: 200))
        tablet.changedAt = Date(timeIntervalSince1970: 200)
        phone.erase(phone.facts[0].id)
        try phone.add("Tres", at: Date(timeIntervalSince1970: 300))
        phone.changedAt = Date(timeIntervalSince1970: 300)

        let both = phone.joined(with: tablet)
        #expect(both.facts.map(\.text) == ["Dos", "Tres"])
        // Whoever has it all already learns nothing, so it isn't sent round and round.
        #expect(tablet.joined(with: both) == both)
        #expect(both.joined(with: tablet) == both)
        #expect(both.joined(with: phone) == both)
    }
}
