import Testing
@testable import JotfolkCore

struct RunawayGuardTests {
    @Test func aNormalAnswerIsFine() {
        let text = "Hecho: **Repasar Krebs** ya está marcada en Mi semana.\n\n- Cardio\n- Respiratorio"
        #expect(RunawayGuard.check(text, personText: "Marca como hecha") == .fine)
    }

    @Test func anEmojiFloodIsCut() {
        let text = "¡Claro! Aquí tienes " + String(repeating: "🐶", count: 40)
        guard case .repeating(let keep) = RunawayGuard.check(text, personText: "hola") else {
            Issue.record("expected a loop")
            return
        }
        let kept = RunawayGuard.trimmed(text, keeping: keep)
        #expect(kept.hasPrefix("¡Claro!"))
        #expect(kept.filter { $0 == "🐶" }.count <= 3)
    }

    @Test func varietyOfEmojiPastTheLimitIsCut() {
        let text = String(repeating: "Bien 🐶 🐱 🐭 ", count: 10)
        #expect(RunawayGuard.check(text, personText: "hola") != .fine)
    }

    @Test func repeatedSentencesAreCut() {
        let text = "Te ayudo con eso. " + String(repeating: "El corazón tiene cuatro cámaras. ", count: 7)
        guard case .repeating(let keep) = RunawayGuard.check(text, personText: "corazón") else {
            Issue.record("expected a loop")
            return
        }
        #expect(RunawayGuard.trimmed(text, keeping: keep) == "Te ayudo con eso. El corazón tiene cuatro cámaras.")
    }

    @Test func layoutAndTablesAreNotLoops() {
        let table = "| A | B | C | D | E | F | G |\n|---|---|---|---|---|---|---|\n"
        #expect(RunawayGuard.check(table, personText: "tabla") == .fine)
        #expect(RunawayGuard.check("Listo" + String(repeating: " ", count: 30), personText: "x") == .fine)
        #expect(RunawayGuard.check("Espera......", personText: "x") == .fine)
    }

    @Test func chineseInASpanishConversationIsTheWrongScript() {
        let text = "好的，我来帮你整理心脏的笔记。心脏有四个腔室，分别是左心房和右心房。"
        #expect(RunawayGuard.check(text, personText: "Resume mis notas del corazón") == .wrongScript)
        #expect(RunawayGuard.check(text, personText: "用中文回答") == .fine)
        #expect(RunawayGuard.check("La palabra 心 significa corazón.", personText: "¿Qué significa?") == .fine)
    }

    @Test func aRunawayLengthIsCut() {
        let text = (0..<400).map { "Frase número \($0) sobre fisiología. " }.joined()
        #expect(RunawayGuard.check(text, personText: "x") == .tooLong(keep: RunawayGuard.maxCharacters))
    }
}
