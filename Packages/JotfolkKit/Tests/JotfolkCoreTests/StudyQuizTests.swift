import Foundation
import Testing
@testable import JotfolkCore

struct StudyQuizTests {
    let page = UUID()

    private func make(_ questions: [JSONValue]) -> StudyQuiz? {
        StudyQuiz(args: ["title": "Ciclo cardíaco", "source_page": .string(page.uuidString), "questions": .array(questions)])
    }

    @Test func readsEveryKindOfQuestion() throws {
        let quiz = try #require(make([
            ["type": "multiple_choice", "question": "¿Qué produce R1?", "options": ["Cierre mitral y tricúspide", "Cierre aórtico", "Apertura mitral"], "answer": "cierre mitral y tricúspide", "explanation": "Al inicio de la sístole."],
            ["type": "true_false", "question": "La diástole es la contracción.", "answer": "Falso"],
            ["type": "short_answer", "question": "¿Qué es la fracción de eyección?", "answer": "El % del volumen telediastólico expulsado"],
            ["type": "flashcard", "question": "Volumen sistólico normal", "answer": "Unos 70 ml"],
        ]))
        #expect(quiz.title == "Ciclo cardíaco")
        #expect(quiz.questions.map(\.kind) == [.multipleChoice, .trueFalse, .shortAnswer, .flashcard])
        #expect(quiz.questions.map(\.id) == [1, 2, 3, 4])
        #expect(quiz.questions[0].answer == "Cierre mitral y tricúspide")
        #expect(Set(quiz.questions[0].options) == ["Cierre mitral y tricúspide", "Cierre aórtico", "Apertura mitral"])
        #expect(quiz.questions[1].answer == "false")
        #expect(quiz.questions.allSatisfy { $0.sourcePageID == page })
    }

    @Test func leavesOutQuestionsThatCantBeAsked() {
        let quiz = make([
            ["type": "multiple_choice", "question": "¿Cuál?", "options": ["A", "B"], "answer": "C"],
            ["type": "multiple_choice", "question": "¿Solo una?", "options": ["A"], "answer": "A"],
            ["type": "true_false", "question": "¿Quizá?", "answer": "depende"],
            ["type": "short_answer", "question": "¿Qué?", "answer": ""],
            ["type": "essay", "question": "Explica todo", "answer": "Todo"],
            ["type": "flashcard", "question": "R2", "answer": "Cierre de las semilunares"],
        ])
        #expect(quiz?.questions.map(\.prompt) == ["R2"])
        #expect(quiz?.questions.first?.id == 1)
        #expect(make([["type": "true_false", "question": "", "answer": "true"]]) == nil)
    }

    @Test func readsTheRightOptionByItsLetterAndDropsLetterPrefixes() throws {
        let quiz = try #require(make([
            ["type": "multiple_choice", "question": "¿Cuánto dura un latido a 75 lpm?", "options": ["A) 0,3 s", "B) 0,8 s", "C) 1,5 s"], "answer": "B"],
        ]))
        #expect(quiz.questions[0].answer == "0,8 s")
        #expect(Set(quiz.questions[0].options) == ["0,3 s", "0,8 s", "1,5 s"])
    }

    @Test func shufflesTheSameWayEveryTime() {
        let options = ["Uno", "Dos", "Tres", "Cuatro"]
        let first = StudyQuiz.shuffled(options, seed: "¿Pregunta?")
        #expect(first == StudyQuiz.shuffled(options, seed: "¿Pregunta?"))
        #expect(Set(first) == Set(options))
        // Over many questions the right answer doesn't always stay first.
        let firsts = (0..<20).map { StudyQuiz.shuffled(options, seed: "Pregunta \($0)")[0] }
        #expect(Set(firsts).count > 1)
    }

    @Test func checksChoicesAndTruths() throws {
        let quiz = try #require(make([
            ["type": "multiple_choice", "question": "¿R1?", "options": ["Mitral", "Aórtica"], "answer": "Mitral"],
            ["type": "true_false", "question": "¿Sístole es contracción?", "answer": "true"],
            ["type": "flashcard", "question": "R2", "answer": "Semilunares"],
        ]))
        #expect(quiz.questions[0].check("mitral") == true)
        #expect(quiz.questions[0].check("Aórtica") == false)
        #expect(quiz.questions[1].check("Verdadero") == true)
        #expect(quiz.questions[1].check("false") == false)
        #expect(quiz.questions[2].check("lo que sea") == nil)
        #expect(quiz.questions[0].isChecked && !quiz.questions[2].isChecked)
    }

    @Test func caps30Questions() {
        let many: [JSONValue] = (1...40).map { .object(["type": "flashcard", "question": .string("P\($0)"), "answer": "R"]) }
        #expect(make(many)?.questions.count == 30)
    }

    @Test func resultsCountAndGoBack() throws {
        let quiz = try #require(make([
            ["type": "multiple_choice", "question": "¿R1?", "options": ["Mitral", "Aórtica"], "answer": "Mitral"],
            ["type": "true_false", "question": "¿Sístole es contracción?", "answer": "true"],
            ["type": "short_answer", "question": "¿FE?", "answer": "55–70 %"],
        ]))
        let result = StudyResult(answers: [
            StudyAnswer(questionID: 1, given: "Aórtica", isCorrect: false),
            StudyAnswer(questionID: 2, given: "true", isCorrect: true),
            StudyAnswer(questionID: 3, given: "60 %", isCorrect: true),
        ], total: 3)
        #expect(result.correctCount == 2)
        #expect(result.isComplete)
        #expect(result.missed(in: quiz).map(\.id) == [1])

        let response = result.response(for: quiz)
        #expect(response["correct"] == 2)
        #expect(response["total"] == 3)
        let items = try #require(response["questions"]?.arrayValue)
        #expect(items.count == 3)
        #expect(items[0]["given"] == "Aórtica")
        #expect(items[0]["correct"] == false)
        #expect(items[2]["self_graded"] == true)
        #expect(items[0]["self_graded"] == nil)

        let stopped = StudyResult(answers: [StudyAnswer(questionID: 1, given: "Mitral", isCorrect: true)], total: 3, reply: "Mejor otro día")
        #expect(!stopped.isComplete)
        #expect(stopped.response(for: quiz)["reply"] == "Mejor otro día")
    }

    @Test func survivesBeingSaved() throws {
        let quiz = try #require(make([["type": "flashcard", "question": "R2", "answer": "Semilunares"]]))
        let request = AssistantRequest.quiz(quiz)
        let data = try JSONEncoder().encode(request)
        #expect(try JSONDecoder().decode(AssistantRequest.self, from: data) == request)
        #expect(AssistantRequest.isInteractiveTool("start_quiz"))
        #expect(!AssistantPermission.needsPermission(tool: "start_quiz", targetsOpenPage: false, alwaysAllowed: []))
        #expect(AssistantQuestion.declarations.compactMap { $0["name"]?.stringValue } == ["ask_choice", "ask_form", "start_quiz"])
    }
}

struct StudyQuizRoundTests {
    private let questions: [StudyQuiz.Question] = (1...6).map { index in
        StudyQuiz.Question(id: index + 10, kind: .multipleChoice, prompt: "Q\(index)", options: ["a\(index)", "b\(index)", "c\(index)", "d\(index)"], answer: "a\(index)")
    }

    @Test func numbersAgainFromOneAndKeepsEveryQuestion() {
        let round = StudyQuiz.round(of: questions, title: "Repaso", seed: 7)
        #expect(round.title == "Repaso")
        #expect(round.questions.map(\.id) == Array(1...6))
        #expect(Set(round.questions.map(\.prompt)) == Set(questions.map(\.prompt)))
        for question in round.questions {
            let original = try! #require(questions.first { $0.prompt == question.prompt })
            #expect(question.answer == original.answer)
            #expect(Set(question.options) == Set(original.options))
            #expect(question.options != original.options)
        }
    }

    @Test func theSameSeedGivesTheSameRound() {
        #expect(StudyQuiz.round(of: questions, title: "", seed: 42) == StudyQuiz.round(of: questions, title: "", seed: 42))
        #expect(StudyQuiz.round(of: questions, title: "", seed: 42) != StudyQuiz.round(of: questions, title: "", seed: 43))
    }

    @Test func leavesOtherKindsAsTheyAre() {
        let card = StudyQuiz.Question(id: 3, kind: .flashcard, prompt: "R2", answer: "Semilunares")
        let round = StudyQuiz.round(of: [card], title: "", seed: 1)
        #expect(round.questions == [StudyQuiz.Question(id: 1, kind: .flashcard, prompt: "R2", answer: "Semilunares")])
    }
}
