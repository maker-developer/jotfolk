#if os(iOS)
import JotfolkCore
import JotfolkDesign
import SwiftUI

/// Ready-made documents offered on an empty one: their parts in place and a few words of what goes in each.
enum PaperStarter: CaseIterable, Identifiable {
    case report, letter, resume, essay, minutes

    var id: Self { self }

    var name: LocalizedStringKey {
        switch self {
        case .report: "Report"
        case .letter: "Letter"
        case .resume: "Résumé"
        case .essay: "Essay (APA)"
        case .minutes: "Minutes"
        }
    }

    var title: String {
        switch self {
        case .report: String(localized: "Report")
        case .letter: String(localized: "Letter")
        case .resume: String(localized: "Résumé")
        case .essay: String(localized: "Essay (APA)")
        case .minutes: String(localized: "Minutes")
        }
    }

    var glyph: Glyph {
        switch self {
        case .report: .barChart
        case .letter: .mail
        case .resume: .user
        case .essay: .graduationCap
        case .minutes: .clipboardList
        }
    }

    var paint: OptionColor {
        switch self {
        case .report: .blue
        case .letter: .orange
        case .resume: .green
        case .essay: .purple
        case .minutes: .yellow
        }
    }

    /// The document, in the app's language, on the paper the person already had.
    func document(like old: PaperSetup) -> PaperDocument {
        func say(_ english: String, _ spanish: String) -> String { SheetWords.isSpanish ? spanish : english }
        func text(_ english: String, _ spanish: String, _ look: ParagraphLook = ParagraphLook()) -> PaperPart {
            let (words, rich) = MarkdownBlocks.inline(say(english, spanish))
            return .paragraph(PaperParagraph(.paragraph, words, rich: rich, look: look))
        }
        func kind(_ type: BlockType, _ english: String, _ spanish: String, indent: Int = 0) -> PaperPart {
            let (words, rich) = MarkdownBlocks.inline(say(english, spanish))
            return .paragraph(PaperParagraph(type, words, rich: rich, indent: indent))
        }
        func table(_ rows: [[(String, String)]]) -> PaperPart { .table(TableContent(rows: rows.map { $0.map { say($0.0, $0.1) } })) }
        let title = ParagraphLook(role: .title), subtitle = ParagraphLook(role: .subtitle), today = Date.now.formatted(date: .long, time: .omitted)
        var setup = PaperSetup(size: old.size)
        var parts: [PaperPart]
        switch self {
        case .report:
            setup.look = .modern
            setup.number = .footerRight
            setup.skipsFirst = true
            parts = [
                text("Report title", "Título del informe", title),
                text("Who it's for · \(today)", "Para quién es · \(today)", subtitle),
                kind(.heading1, "Summary", "Resumen"),
                text("Say in three or four sentences what was looked at, what was found and what you recommend. Many people will read only this.",
                     "Di en tres o cuatro frases qué se estudió, qué se encontró y qué recomiendas. Mucha gente leerá solo esto."),
                kind(.heading1, "Background", "Contexto"),
                text("Why this report is needed now, and what the reader has to know before going on.", "Por qué hace falta este informe ahora y qué tiene que saber quien lo lee antes de seguir."),
                kind(.heading1, "What we found", "Qué encontramos"),
                kind(.heading2, "First finding", "Primer hallazgo"),
                text("Begin with the fact, then the figure that proves it.", "Empieza por el hecho y sigue con la cifra que lo demuestra."),
                table([[("Measure", "Medida"), ("Before", "Antes"), ("Now", "Ahora")], [("First", "Primera"), ("", ""), ("", "")], [("Second", "Segunda"), ("", ""), ("", "")], [("Third", "Tercera"), ("", ""), ("", "")]]),
                kind(.heading2, "Second finding", "Segundo hallazgo"),
                text("Another one, with where it comes from.", "Otro más, con su fuente."),
                kind(.heading1, "What we recommend", "Qué recomendamos"),
                kind(.numbered, "The most urgent thing, and who does it", "Lo más urgente y quién lo hace"),
                kind(.numbered, "What comes next, with a date", "Lo que viene después, con fecha"),
                kind(.numbered, "What can wait", "Lo que puede esperar"),
            ]
        case .letter:
            setup.look = .classic
            setup.margins = .normal
            let right = ParagraphLook(align: .right), tight = ParagraphLook(align: .left, after: 0)
            parts = [
                text("Your name", "Tu nombre", ParagraphLook(align: .right, after: 0)),
                text("Your address\nYour city", "Tu dirección\nTu ciudad", right),
                text(today, today, ParagraphLook(align: .right, after: 26)),
                text("Name of the person", "Nombre de la persona", tight),
                text("Company or organization", "Empresa u organización", ParagraphLook(align: .left, after: 22)),
                text("Dear …:", "Estimada/o …:", ParagraphLook(align: .left)),
                text("Say in the first paragraph why you're writing. Whoever reads it should know what it's about without reaching the second.",
                     "Di en el primer párrafo por qué escribes. Quien la lea tiene que saber de qué va sin llegar al segundo."),
                text("Here goes what they need to know: the facts, the dates and what has been done so far.", "Aquí va lo que necesita saber: los hechos, las fechas y lo que ya se ha hecho."),
                text("End with what you ask for or offer, and how they can answer you.", "Termina con lo que pides u ofreces y cómo pueden contestarte."),
                text("Yours sincerely,", "Atentamente,", ParagraphLook(align: .left, before: 14, after: 44)),
                text("Your name", "Tu nombre", ParagraphLook(align: .left)),
            ]
        case .resume:
            setup.look = .modern
            setup.margins = PaperMargins(top: 54, bottom: 54, left: 60, right: 60)
            parts = [
                text("Your Name", "Tu nombre", title),
                text("What you do · City · you@email.com · phone", "A qué te dedicas · Ciudad · tu@correo.com · teléfono", subtitle),
                text("Two sentences about what you do well and what you're looking for.", "Dos frases sobre lo que haces bien y lo que buscas."),
                kind(.heading1, "Experience", "Experiencia"),
                kind(.heading2, "Position, company", "Puesto, empresa"),
                text("2023 – today", "2023 – hoy", ParagraphLook(after: 3)),
                kind(.bulleted, "What you achieved, with a figure", "Lo que lograste, con una cifra"),
                kind(.bulleted, "What you were in charge of", "De qué te encargabas"),
                kind(.heading2, "Earlier position, company", "Puesto anterior, empresa"),
                text("2020 – 2023", "2020 – 2023", ParagraphLook(after: 3)),
                kind(.bulleted, "Another result worth telling", "Otro resultado que valga la pena contar"),
                kind(.heading1, "Education", "Formación"),
                text("**Degree**, university · year", "**Título**, universidad · año"),
                kind(.heading1, "Skills", "Habilidades"),
                text("The ones asked for in this position, first.", "Primero, las que pide este puesto."),
                kind(.heading1, "Languages", "Idiomas"),
                text("Language · level", "Idioma · nivel"),
            ]
        case .essay:
            setup.look = .academic
            setup.number = .headerRight
            let center = ParagraphLook(align: .center, firstLine: 0)
            var break1 = ParagraphLook(role: .title), references = ParagraphLook(role: .title)
            break1.breaksPage = true
            references.breaksPage = true
            parts = [
                text("Title of the Essay", "Título del ensayo", ParagraphLook(role: .title, before: 150, after: 24)),
                text("Your name", "Tu nombre", center),
                text("Department, university", "Facultad, universidad", center),
                text("Course code: course name", "Código: nombre de la asignatura", center),
                text("Professor's name", "Nombre del profesor o la profesora", center),
                text(today, today, center),
                text("Title of the Essay", "Título del ensayo", break1),
                text("Present the subject, why it matters and the thesis you'll defend. The introduction has no heading of its own in APA.",
                     "Presenta el tema, por qué importa y la tesis que vas a defender. En APA la introducción no lleva título propio."),
                kind(.heading1, "First argument", "Primer argumento"),
                text("Give the idea, support it with a source (Surname, 2024) and say what it means for your thesis.",
                     "Expón la idea, apóyala en una fuente (Apellido, 2024) y di qué significa para tu tesis."),
                kind(.heading2, "A part of it", "Una parte de él"),
                text("Go deeper into what needs more room.", "Profundiza en lo que necesite más espacio."),
                kind(.heading1, "Conclusion", "Conclusión"),
                text("Go back to the thesis with what's been shown, without anything new.", "Vuelve a la tesis con lo demostrado, sin añadir nada nuevo."),
                text("References", "Referencias", references),
                text("Surname, N. (2024). *Title of the book*. Publisher.", "Apellido, N. (2024). *Título del libro*. Editorial.", ParagraphLook(firstLine: 0)),
                text("Surname, N. (2023). Title of the article. *Name of the Journal*, *12*(3), 45–67.", "Apellido, N. (2023). Título del artículo. *Nombre de la revista*, *12*(3), 45–67.", ParagraphLook(firstLine: 0)),
            ]
        case .minutes:
            setup.look = .plain
            setup.number = .footerCenter
            parts = [
                text("Minutes of the meeting", "Acta de la reunión", title),
                text(today, today, subtitle),
                table([[("Where", "Lugar"), ("", "")], [("Began", "Inicio"), ("", "")], [("Ended", "Fin"), ("", "")], [("Present", "Asistentes"), ("", "")], [("Absent", "Ausentes"), ("", "")]]),
                kind(.heading1, "Agenda", "Orden del día"),
                kind(.numbered, "First point", "Primer punto"),
                kind(.numbered, "Second point", "Segundo punto"),
                kind(.numbered, "Questions", "Ruegos y preguntas"),
                kind(.heading1, "What was discussed", "Lo que se trató"),
                text("For each point, what was said that matters and who said it.", "De cada punto, lo importante que se dijo y quién lo dijo."),
                kind(.heading1, "Agreements", "Acuerdos"),
                table([[("What", "Qué"), ("Who", "Quién"), ("When", "Cuándo")], [("", ""), ("", ""), ("", "")], [("", ""), ("", ""), ("", "")]]),
                kind(.heading1, "To do", "Pendiente"),
                kind(.todo, "Send the minutes to everyone", "Enviar el acta a todos"),
                kind(.todo, "Set the date of the next meeting", "Fijar la fecha de la próxima reunión"),
            ]
            if case .table(var facts) = parts[2] { facts.hasHeaderRow = false; facts.hasHeaderColumn = true; parts[2] = .table(facts) }
        }
        return PaperDocument(title: self.title, setup: setup, parts: parts)
    }
}

/// Over the foot of an empty document: start from one of these or from a file. Gone at the first letter.
struct PaperStartersCard: View {
    let onPick: (PaperStarter) -> Void
    let onImport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("Write, or start from here")
                .font(.system(size: Theme.Size.label, weight: .medium))
                .foregroundStyle(Theme.graphite)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Space.s), count: 3), spacing: Theme.Space.m) {
                ForEach(Array(PaperStarter.allCases.enumerated()), id: \.element) { index, starter in
                    Button { onPick(starter) } label: { StarterTile(glyph: starter.glyph, name: starter.name, paint: starter.paint.chart, variant: index) }
                        .jfArrival(index, rise: 8)
                }
                Button(action: onImport) { StarterTile(glyph: .upload, name: "Word File", paint: OptionColor.gray.chart, variant: 1) }
                    .jfArrival(5, rise: 8)
            }
            .buttonStyle(.pressable)
        }
        .startersCard()
    }
}
#endif
