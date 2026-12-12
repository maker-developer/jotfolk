#!/usr/bin/env python3
"""Builds Jotfolk/Resources/Marketplace.json, the catalog bundled with the app.

Each item is a template written in English and Spanish. Paid items name the App Store product
that unlocks them (create it in App Store Connect with the same id before selling). Later the
same JSON can come from a server.

Usage: python3 scripts/build_marketplace.py
"""
import json, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'Jotfolk/Resources/Marketplace.json')
PRODUCT = 'mejiasarencibia.jotfolk.template.'

def T(en, es): return {"en": en, "es": es}
def B(type, text=None, indent=0, checked=False, rows=None):
    b = {"type": type}
    if text: b["text"] = text
    if indent: b["indent"] = indent
    if checked: b["checked"] = True
    if rows: b["rows"] = rows
    return b
def H2(en, es): return B("heading2", T(en, es))
def H3(en, es): return B("heading3", T(en, es))
def P(en="", es=""): return B("paragraph", T(en, es) if en else None)
def TODO(en="", es="", indent=0): return B("todo", T(en, es) if en else None, indent)
def BUL(en="", es="", indent=0): return B("bulleted", T(en, es) if en else None, indent)
def NUM(en="", es=""): return B("numbered", T(en, es) if en else None)
def CALL(en, es): return B("callout", T(en, es))
def QUOTE(en, es): return B("quote", T(en, es))
def TOG(en, es): return B("toggle", T(en, es))
def EQ(src): return B("equation", T(src, src))
def DIV(): return B("divider")
def TABLE(header, rows=3, filled=None):
    head = [T(*h) for h in header]
    body = filled or [[T("", "") for _ in header] for _ in range(rows)]
    return B("table", rows=[head] + body)
def cells(*pairs): return [T(*p) for p in pairs]

def item(id, name, subtitle, summary, category, palette, icon, blocks, title=None, price=None,
         new=False, featured=False, likes=0, tags=(), highlights=()):
    return {
        "id": id, "name": T(*name), "subtitle": T(*subtitle), "summary": T(*summary),
        "creator": "Jotfolk Studio", "category": category, "tags": list(tags),
        "productID": (PRODUCT + id.replace('-', '_')) if price else None,
        "price": price, "isNew": new, "isFeatured": featured, "likes": likes,
        "palette": palette, "icon": icon, "highlights": [T(*h) for h in highlights],
        "template": {"title": T(*(title or name)), "blocks": blocks},
    }

DAYS = [("Monday", "Lunes"), ("Tuesday", "Martes"), ("Wednesday", "Miércoles"), ("Thursday", "Jueves"),
        ("Friday", "Viernes"), ("Saturday", "Sábado"), ("Sunday", "Domingo")]

items = [
    item("semester-planner", ("Semester Planner 2027", "Agenda semestral 2027"),
         ("Every subject, date and grade in one page", "Todas tus asignaturas, fechas y notas en una página"),
         ("Plan the whole semester before it starts: your subjects and schedule, every deadline and exam, a weekly rhythm that works and a grade tracker that tells you where you stand.",
          "Planifica el semestre entero antes de que empiece: asignaturas y horario, cada entrega y examen, un ritmo semanal que funciona y un registro de notas que te dice cómo vas."),
         "planners", "lavender", "calendar-days", price=3.99, new=True, featured=True, likes=214, tags=["planners", "study"],
         highlights=[("Subjects, professors and rooms", "Asignaturas, profesores y aulas"), ("All deadlines and exams in one table", "Todas las entregas y exámenes en una tabla"),
                     ("Grade tracker with weights", "Registro de notas con ponderación"), ("Mid-term reflection", "Reflexión a mitad de semestre")],
         blocks=[
            CALL("My three goals this semester: ", "Mis tres metas este semestre: "),
            H2("Subjects", "Asignaturas"),
            TABLE([("Subject", "Asignatura"), ("Professor", "Profesor"), ("Schedule", "Horario"), ("Room", "Aula")], 5),
            H2("Key Dates", "Fechas clave"),
            TABLE([("Date", "Fecha"), ("What", "Qué"), ("Subject", "Asignatura"), ("Done", "Hecho")], 6),
            H2("My Weekly Rhythm", "Mi ritmo semanal"),
            TODO("Review the week's notes every Sunday", "Repasar los apuntes de la semana cada domingo"),
            TODO("Plan study blocks for the next 7 days", "Planificar bloques de estudio para los próximos 7 días"),
            TODO("Check upcoming deadlines", "Revisar las próximas entregas"),
            H2("Grades", "Notas"),
            TABLE([("Subject", "Asignatura"), ("Assessment", "Evaluación"), ("Weight", "Peso"), ("Grade", "Nota")], 5),
            H2("Mid-term Reflection", "Reflexión a mitad de semestre"),
            TOG("What is working?", "¿Qué está funcionando?"),
            TOG("What will I change?", "¿Qué voy a cambiar?"),
         ]),
    item("cornell-notes", ("Cornell Notes", "Apuntes Cornell"),
         ("The note-taking method that makes you review", "El método de apuntes que te obliga a repasar"),
         ("Take notes in class, write the questions they answer, and finish with a summary in your own words. The fastest way to turn notes into memory.",
          "Toma apuntes en clase, escribe las preguntas que responden y termina con un resumen con tus palabras. La forma más rápida de convertir apuntes en memoria."),
         "study", "sky", "notebook-pen", likes=388, tags=["study", "notes"],
         highlights=[("Cues, notes and summary", "Pistas, apuntes y resumen"), ("Built-in review checklist", "Lista de repaso incluida")],
         blocks=[
            CALL("Subject · Topic · Date", "Asignatura · Tema · Fecha"),
            H2("Notes", "Apuntes"),
            P("Write during class: ideas, examples, diagrams.", "Escribe durante la clase: ideas, ejemplos, esquemas."),
            BUL(), BUL(),
            H2("Cues and Questions", "Pistas y preguntas"),
            P("After class, write the questions your notes answer.", "Después de clase, escribe las preguntas que responden tus apuntes."),
            TOG("Question 1", "Pregunta 1"), TOG("Question 2", "Pregunta 2"), TOG("Question 3", "Pregunta 3"),
            H2("Summary", "Resumen"),
            QUOTE("Explain the whole class in three sentences.", "Explica toda la clase en tres frases."),
            H2("Review", "Repaso"),
            TODO("Within 24 hours", "En menos de 24 horas"), TODO("After a week", "Al cabo de una semana"), TODO("Before the exam", "Antes del examen"),
         ]),
    item("exam-sprint", ("Exam Sprint · 14 Days", "Sprint de examen · 14 días"),
         ("A two-week plan with spaced repetition", "Un plan de dos semanas con repaso espaciado"),
         ("Split the syllabus, schedule spaced reviews, track your confidence topic by topic and arrive at the exam calm. Includes a day-before checklist.",
          "Divide el temario, programa repasos espaciados, mide tu seguridad tema a tema y llega tranquilo al examen. Incluye una lista para el día anterior."),
         "study", "rose", "flashcards", price=2.99, featured=True, likes=301, tags=["exams", "study"],
         highlights=[("14-day schedule", "Calendario de 14 días"), ("Confidence tracker", "Medidor de seguridad"),
                     ("Flashcard toggles", "Tarjetas desplegables"), ("Day-before checklist", "Lista para el día anterior")],
         title=("Exam: ", "Examen: "),
         blocks=[
            CALL("Exam date · Room · What I can bring", "Fecha del examen · Aula · Qué puedo llevar"),
            H2("Topics and Confidence", "Temas y seguridad"),
            TABLE([("Topic", "Tema"), ("Studied", "Estudiado"), ("Reviewed", "Repasado"), ("Confidence 1–5", "Seguridad 1–5")], 6),
            H2("The 14-Day Plan", "El plan de 14 días"),
            TABLE([("Day", "Día"), ("New", "Nuevo"), ("Review", "Repaso")], filled=[
                cells(("1–3", "1–3"), ("Topics 1–2", "Temas 1–2"), ("—", "—")),
                cells(("4–6", "4–6"), ("Topics 3–4", "Temas 3–4"), ("Topics 1–2", "Temas 1–2")),
                cells(("7–9", "7–9"), ("Topics 5–6", "Temas 5–6"), ("Topics 1–4", "Temas 1–4")),
                cells(("10–12", "10–12"), ("Past exams", "Exámenes anteriores"), ("Weak topics", "Temas flojos")),
                cells(("13", "13"), ("—", "—"), ("Everything, quickly", "Todo, rápido")),
                cells(("14", "14"), ("Rest", "Descanso"), ("Summary only", "Solo el resumen")),
            ]),
            H2("Flashcards", "Tarjetas"),
            TOG("Question", "Pregunta"), TOG("Question", "Pregunta"), TOG("Question", "Pregunta"),
            H2("Mistakes I Won't Repeat", "Errores que no repetiré"),
            BUL(),
            H2("The Day Before", "El día anterior"),
            TODO("Pack ID, pens and calculator", "Preparar DNI, bolígrafos y calculadora"),
            TODO("Read the summary once, then stop", "Leer el resumen una vez y parar"),
            TODO("Sleep 8 hours", "Dormir 8 horas"),
         ]),
    item("weekly-focus", ("Weekly Focus", "Semana enfocada"),
         ("Three priorities, seven days, one review", "Tres prioridades, siete días, un repaso"),
         ("A calm weekly planner: choose the three things that matter, plan each day around them, track your habits and close the week with a short review.",
          "Una agenda semanal tranquila: elige las tres cosas que importan, planifica cada día en torno a ellas, sigue tus hábitos y cierra la semana con un repaso corto."),
         "planners", "mint", "calendar-check", price=1.99, new=True, likes=167, tags=["planners", "habits"],
         highlights=[("Top 3 of the week", "Las 3 de la semana"), ("A section per day", "Una sección por día"), ("Habit grid", "Cuadrícula de hábitos")],
         title=("Week of {date}", "Semana del {date}"),
         blocks=[H2("This Week's Top 3", "Las 3 prioridades de la semana"), TODO(), TODO(), TODO()]
            + sum([[H3(*d), TODO()] for d in DAYS], [])
            + [H2("Habits", "Hábitos"),
               TABLE([("Habit", "Hábito"), ("M", "L"), ("T", "M"), ("W", "X"), ("T", "J"), ("F", "V"), ("S", "S"), ("S", "D")], 3),
               H2("Weekly Review", "Repaso semanal"),
               TOG("What went well?", "¿Qué salió bien?"), TOG("What did I learn?", "¿Qué aprendí?"), TOG("Next week I will…", "La próxima semana voy a…")]),
    item("daily-page", ("Daily Page", "Página del día"),
         ("Plan your day in time blocks", "Planifica tu día por bloques de tiempo"),
         ("One page per day with your priorities, a time-blocked schedule, notes and a moment of gratitude. Simple enough to use every single day.",
          "Una página por día con tus prioridades, un horario por bloques, notas y un momento de gratitud. Tan sencilla que la usarás cada día."),
         "planners", "sand", "clock", likes=242, tags=["planners", "daily"],
         highlights=[("Time blocks from 8 to 20", "Bloques de 8 a 20"), ("Priorities and gratitude", "Prioridades y gratitud")],
         title=("{date}", "{date}"),
         blocks=[
            H3("Most Important", "Lo más importante"), TODO(), TODO(),
            H3("Schedule", "Horario"),
            TABLE([("Time", "Hora"), ("Plan", "Plan")], filled=[cells((f"{h}:00", f"{h}:00"), ("", "")) for h in range(8, 21, 2)]),
            H3("Notes", "Notas"), P(),
            H3("Grateful For", "Agradezco"), BUL(),
         ]),
    item("meeting-minutes", ("Meeting Minutes", "Acta de reunión"),
         ("Decisions and action items nobody forgets", "Decisiones y tareas que nadie olvida"),
         ("Everything a good meeting leaves behind: who was there, the agenda, the decisions and a table of action items with owners and dates.",
          "Todo lo que deja una buena reunión: quién estuvo, el orden del día, las decisiones y una tabla de tareas con responsable y fecha."),
         "work", "slate", "meeting", likes=196, tags=["work", "meetings"],
         highlights=[("Attendees and agenda", "Asistentes y orden del día"), ("Action items with owner", "Tareas con responsable")],
         title=("Meeting {date}", "Reunión {date}"),
         blocks=[
            CALL("Goal of this meeting: ", "Objetivo de esta reunión: "),
            H2("Attendees", "Asistentes"), BUL(),
            H2("Agenda", "Orden del día"), NUM(), NUM(), NUM(),
            H2("Notes", "Notas"), P(),
            H2("Decisions", "Decisiones"), BUL(),
            H2("Action Items", "Tareas"),
            TABLE([("Task", "Tarea"), ("Owner", "Responsable"), ("Due", "Fecha"), ("Done", "Hecho")], 4),
         ]),
    item("project-launch", ("Project Launch Kit", "Kit de lanzamiento"),
         ("From idea to launch, without losing track", "De la idea al lanzamiento, sin perder el hilo"),
         ("A complete project page: the goal and scope, milestones with dates, risks and how to handle them, the task list and a retrospective for when you're done.",
          "Una página de proyecto completa: objetivo y alcance, hitos con fechas, riesgos y cómo afrontarlos, la lista de tareas y una retrospectiva para cuando termines."),
         "work", "cinnamon", "target", price=3.99, featured=True, likes=158, tags=["work", "projects"],
         highlights=[("Scope in and out", "Qué entra y qué no"), ("Milestones and risks", "Hitos y riesgos"), ("Retrospective", "Retrospectiva")],
         blocks=[
            CALL("Goal: what will be true when this is done?", "Objetivo: ¿qué será cierto cuando esto acabe?"),
            H2("Scope", "Alcance"), H3("In", "Entra"), BUL(), H3("Out", "No entra"), BUL(),
            H2("Milestones", "Hitos"),
            TABLE([("Milestone", "Hito"), ("Date", "Fecha"), ("Owner", "Responsable"), ("Status", "Estado")], 4),
            H2("Risks", "Riesgos"),
            TABLE([("Risk", "Riesgo"), ("Likelihood", "Probabilidad"), ("Plan", "Plan")], 3),
            H2("Tasks", "Tareas"), TODO(), TODO(), TODO(),
            H2("Retrospective", "Retrospectiva"),
            TOG("Keep", "Mantener"), TOG("Change", "Cambiar"), TOG("Try next time", "Probar la próxima vez"),
         ]),
    item("okr-quarter", ("Quarterly OKRs", "OKR trimestrales"),
         ("Ambitious goals you can actually measure", "Metas ambiciosas que puedes medir"),
         ("Set up to three objectives for the quarter, define measurable key results, track progress every week and score the quarter at the end.",
          "Define hasta tres objetivos para el trimestre, resultados clave medibles, sigue el progreso cada semana y puntúa el trimestre al final."),
         "work", "ocean", "briefcase", price=2.99, likes=89, tags=["work", "goals"],
         highlights=[("3 objectives × 3 key results", "3 objetivos × 3 resultados clave"), ("Weekly check-ins", "Revisiones semanales")],
         blocks=[
            CALL("Quarter · Team or person", "Trimestre · Equipo o persona"),
            H2("Objective 1", "Objetivo 1"),
            TABLE([("Key result", "Resultado clave"), ("Start", "Inicio"), ("Target", "Meta"), ("Now", "Ahora")], 3),
            H2("Objective 2", "Objetivo 2"),
            TABLE([("Key result", "Resultado clave"), ("Start", "Inicio"), ("Target", "Meta"), ("Now", "Ahora")], 3),
            H2("Objective 3", "Objetivo 3"),
            TABLE([("Key result", "Resultado clave"), ("Start", "Inicio"), ("Target", "Meta"), ("Now", "Ahora")], 3),
            H2("Weekly Check-ins", "Revisiones semanales"),
            TOG("Week 1", "Semana 1"), TOG("Week 2", "Semana 2"), TOG("Week 3", "Semana 3"),
            H2("End of Quarter Score", "Puntuación final"), P(),
         ]),
    item("habit-tracker", ("Habit Tracker", "Seguimiento de hábitos"),
         ("Small habits, visible progress", "Pequeños hábitos, progreso visible"),
         ("Pick up to five habits, tick them off each day of the week and reflect at the end of the month. Based on the 'never miss twice' rule.",
          "Elige hasta cinco hábitos, márcalos cada día de la semana y reflexiona a final de mes. Basado en la regla de «nunca fallar dos veces»."),
         "life", "peach", "target", price=1.99, new=True, likes=275, tags=["habits", "life"],
         highlights=[("5 habits × 4 weeks", "5 hábitos × 4 semanas"), ("Monthly reflection", "Reflexión mensual")],
         blocks=[
            QUOTE("Never miss twice.", "Nunca falles dos veces."),
            H2("My Habits", "Mis hábitos"), NUM(), NUM(), NUM(),
        ] + sum([[H3(f"Week {w}", f"Semana {w}"),
                  TABLE([("Habit", "Hábito"), ("M", "L"), ("T", "M"), ("W", "X"), ("T", "J"), ("F", "V"), ("S", "S"), ("S", "D")], 3)] for w in range(1, 5)], [])
          + [H2("End of Month", "Final de mes"), TOG("Which habit stuck?", "¿Qué hábito se quedó?"), TOG("What made it hard?", "¿Qué lo hizo difícil?")]),
    item("monthly-budget", ("Monthly Budget", "Presupuesto mensual"),
         ("Know where your money goes", "Sabe a dónde va tu dinero"),
         ("A clear monthly budget: income, fixed and variable expenses by category, savings goals and a quick end-of-month review.",
          "Un presupuesto mensual claro: ingresos, gastos fijos y variables por categoría, metas de ahorro y un repaso rápido a final de mes."),
         "life", "forest", "clipboard-list", price=2.99, likes=133, tags=["money", "life"],
         highlights=[("Income and expenses", "Ingresos y gastos"), ("Savings goals", "Metas de ahorro")],
         title=("Budget · ", "Presupuesto · "),
         blocks=[
            H2("Income", "Ingresos"), TABLE([("Source", "Origen"), ("Expected", "Previsto"), ("Actual", "Real")], 2),
            H2("Fixed Expenses", "Gastos fijos"),
            TABLE([("Item", "Concepto"), ("Budget", "Presupuesto"), ("Actual", "Real")], filled=[
                cells(("Rent", "Alquiler"), ("", ""), ("", "")), cells(("Phone and internet", "Teléfono e internet"), ("", ""), ("", "")),
                cells(("Transport", "Transporte"), ("", ""), ("", "")), cells(("Subscriptions", "Suscripciones"), ("", ""), ("", ""))]),
            H2("Variable Expenses", "Gastos variables"),
            TABLE([("Category", "Categoría"), ("Budget", "Presupuesto"), ("Actual", "Real")], filled=[
                cells(("Food", "Comida"), ("", ""), ("", "")), cells(("Going out", "Salir"), ("", ""), ("", "")),
                cells(("Shopping", "Compras"), ("", ""), ("", "")), cells(("Other", "Otros"), ("", ""), ("", ""))]),
            H2("Savings Goals", "Metas de ahorro"), TODO(), TODO(),
            H2("End of Month", "Final de mes"), TOG("Where did I overspend?", "¿Dónde gasté de más?"), TOG("One change for next month", "Un cambio para el mes que viene"),
         ]),
    item("reading-journal", ("Reading Journal", "Diario de lectura"),
         ("Remember what you read", "Recuerda lo que lees"),
         ("One page per book: what it's about, your favourite quotes, notes by chapter and what you'll take with you.",
          "Una página por libro: de qué trata, tus citas favoritas, notas por capítulo y lo que te llevas."),
         "life", "rose", "book", likes=121, tags=["books", "life"],
         highlights=[("Quotes and chapter notes", "Citas y notas por capítulo"), ("Takeaways", "Lo que me llevo")],
         blocks=[
            CALL("Author · Started · Finished · Rating ★★★★★", "Autor · Empezado · Terminado · Valoración ★★★★★"),
            H2("In One Sentence", "En una frase"), P(),
            H2("Favourite Quotes", "Citas favoritas"), QUOTE("", ""),
            H2("Chapter Notes", "Notas por capítulo"),
            TOG("Chapter 1", "Capítulo 1"), TOG("Chapter 2", "Capítulo 2"), TOG("Chapter 3", "Capítulo 3"),
            H2("What I'll Take With Me", "Lo que me llevo"), BUL(),
         ]),
    item("lab-report", ("Lab Report", "Informe de laboratorio"),
         ("The structure teachers expect", "La estructura que esperan los profesores"),
         ("A complete lab report: objective, hypothesis, materials, procedure, a data table, results with formulas and a conclusion.",
          "Un informe de laboratorio completo: objetivo, hipótesis, materiales, procedimiento, tabla de datos, resultados con fórmulas y conclusión."),
         "study", "mint", "brain", price=1.99, new=True, likes=94, tags=["science", "study"],
         highlights=[("Every section, in order", "Todas las secciones, en orden"), ("Data table and formulas", "Tabla de datos y fórmulas")],
         title=("Lab: ", "Práctica: "),
         blocks=[
            CALL("Subject · Group · Date", "Asignatura · Grupo · Fecha"),
            H2("Objective", "Objetivo"), P(),
            H2("Hypothesis", "Hipótesis"), P(),
            H2("Materials", "Materiales"), BUL(), BUL(),
            H2("Procedure", "Procedimiento"), NUM(), NUM(), NUM(),
            H2("Data", "Datos"),
            TABLE([("Trial", "Prueba"), ("Measure 1", "Medida 1"), ("Measure 2", "Medida 2"), ("Result", "Resultado")], 4),
            H2("Results", "Resultados"),
            EQ(r"\bar{x} = \frac{1}{n} \sum_{i=1}^{n} x_i"),
            P(),
            H2("Conclusion", "Conclusión"), P(),
         ]),
    item("travel-planner", ("Trip Planner", "Planificador de viaje"),
         ("Itinerary, packing and budget", "Itinerario, maleta y presupuesto"),
         ("Everything for a trip in one page: a day-by-day itinerary, bookings, a packing checklist and the budget.",
          "Todo un viaje en una página: itinerario día a día, reservas, lista para la maleta y presupuesto."),
         "life", "sky", "cloud", price=2.99, likes=112, tags=["travel", "life"],
         highlights=[("Day-by-day itinerary", "Itinerario día a día"), ("Packing checklist", "Lista para la maleta")],
         title=("Trip to ", "Viaje a "),
         blocks=[
            CALL("Dates · Who's coming · Budget", "Fechas · Quién viene · Presupuesto"),
            H2("Itinerary", "Itinerario"),
            TABLE([("Day", "Día"), ("Morning", "Mañana"), ("Afternoon", "Tarde"), ("Night", "Noche")], 4),
            H2("Bookings", "Reservas"),
            TABLE([("What", "Qué"), ("Where", "Dónde"), ("Confirmation", "Confirmación")], 3),
            H2("Packing", "Maleta"),
            TODO("Passport or ID", "Pasaporte o DNI"), TODO("Chargers", "Cargadores"), TODO("Medicines", "Medicinas"), TODO(),
            H2("Budget", "Presupuesto"),
            TABLE([("Item", "Concepto"), ("Planned", "Previsto"), ("Spent", "Gastado")], 4),
         ]),
    item("thesis-tracker", ("Thesis Tracker", "Seguimiento del TFG"),
         ("Write your thesis one chapter at a time", "Escribe tu TFG capítulo a capítulo"),
         ("Keep your final project under control: chapters and their status, a weekly writing log, sources to cite and notes from every advisor meeting.",
          "Mantén tu trabajo final bajo control: capítulos y su estado, un registro semanal de escritura, fuentes para citar y notas de cada tutoría."),
         "study", "cinnamon", "graduation-cap", price=4.99, featured=True, likes=187, tags=["thesis", "study"],
         highlights=[("Chapter status board", "Estado de cada capítulo"), ("Writing log", "Registro de escritura"),
                     ("Sources to cite", "Fuentes para citar"), ("Advisor meetings", "Tutorías")],
         blocks=[
            CALL("Title · Advisor · Deadline", "Título · Tutor · Fecha de entrega"),
            H2("Chapters", "Capítulos"),
            TABLE([("Chapter", "Capítulo"), ("Status", "Estado"), ("Words", "Palabras"), ("Due", "Fecha")], filled=[
                cells(("Introduction", "Introducción"), ("", ""), ("", ""), ("", "")), cells(("State of the art", "Estado del arte"), ("", ""), ("", ""), ("", "")),
                cells(("Method", "Metodología"), ("", ""), ("", ""), ("", "")), cells(("Results", "Resultados"), ("", ""), ("", ""), ("", "")),
                cells(("Conclusions", "Conclusiones"), ("", ""), ("", ""), ("", ""))]),
            H2("Writing Log", "Registro de escritura"),
            TABLE([("Week", "Semana"), ("Words", "Palabras"), ("Notes", "Notas")], 4),
            H2("Sources", "Fuentes"), BUL(),
            H2("Advisor Meetings", "Tutorías"),
            TOG("Meeting 1", "Tutoría 1"), TOG("Meeting 2", "Tutoría 2"),
            H2("Next Steps", "Próximos pasos"), TODO(),
         ]),
]

with open(OUT, 'w') as f:
    json.dump({"version": 1, "items": items}, f, ensure_ascii=False, indent=1)
    f.write('\n')
print(f"{len(items)} items, {sum(1 for i in items if i['price'])} paid -> {OUT}")
