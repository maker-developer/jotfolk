import Foundation
import Testing
@testable import JotfolkCore

struct CalendarPlanTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        calendar.firstWeekday = 2
        return calendar
    }
    private func day(_ text: String) -> DueDay { DueDay(string: text)! }

    @Test func modesStepCloserAndFurther() {
        #expect(CalendarMode.week.stepped(1) == .month)
        #expect(CalendarMode.agenda.stepped(-1) == nil)
        #expect(CalendarMode.year.stepped(1) == nil)
    }

    @Test func monthsAreCountedAcrossYears() {
        #expect(CalendarDays.month(of: day("2026-12-21"), adding: 1) == day("2027-01-01"))
        #expect(CalendarDays.month(of: day("2026-01-05"), adding: -1) == day("2025-12-01"))
        #expect(CalendarDays.month(of: day("2026-03-05"), adding: -27) == day("2023-12-01"))
        #expect(CalendarDays.months(from: day("2026-12-21"), to: day("2027-02-01")) == 2)
        #expect(CalendarDays.same(31, in: day("2027-02-01"), calendar: calendar) == day("2027-02-28"))
    }

    @Test func aMonthIsPrintedInWholeWeeks() {
        let weeks = CalendarDays.weeks(ofMonth: day("2026-12-21"), calendar: calendar)
        #expect(weeks.count == 5)
        #expect(weeks[0][0] == day("2026-11-30"))
        #expect(weeks[4][6] == day("2027-01-03"))
        // February 2027 starts on a Monday and fills four weeks exactly.
        #expect(CalendarDays.weeks(ofMonth: day("2027-02-10"), calendar: calendar).count == 4)
        #expect(CalendarDays.week(of: day("2026-12-20"), calendar: calendar) == day("2026-12-14"))
    }

    @Test func fingersLandOnQuarters() {
        #expect(ReminderTime.snapped(minutes: 547) == ReminderTime(hour: 9))
        #expect(ReminderTime.snapped(minutes: 553) == ReminderTime(hour: 9, minute: 15))
        #expect(ReminderTime.snapped(minutes: -40) == ReminderTime(hour: 0))
        #expect(ReminderTime.snapped(minutes: 5000) == ReminderTime(hour: 23, minute: 45))
    }

    @Test func whatOverlapsStandsSideBySide() {
        let ids = (0..<5).map { _ in UUID() }
        let places = HourLanes.layout([
            .init(id: ids[0], start: 540, end: 600), .init(id: ids[1], start: 570, end: 660), .init(id: ids[2], start: 600, end: 630),
            .init(id: ids[3], start: 660, end: 700), .init(id: ids[4], start: 660, end: 720),
        ])
        #expect(places[ids[0]] == .init(lane: 0, lanes: 2))
        #expect(places[ids[1]] == .init(lane: 1, lanes: 2))
        #expect(places[ids[2]] == .init(lane: 0, lanes: 2))
        // The longer of two that start together goes first.
        #expect(places[ids[4]] == .init(lane: 0, lanes: 2))
        #expect(places[ids[3]] == .init(lane: 1, lanes: 2))
        #expect(HourLanes.layout([]).isEmpty)
        let twins = (0..<6).map { _ in HourLanes.Span(id: UUID(), start: 540, end: 570) }, side = HourLanes.layout(twins)
        #expect(twins.map { side[$0.id]?.lane } == [0, 1, 2, 3, 4, 5])
    }

    @Test func lateTasksDontPileUp() {
        let today = day("2026-12-21")
        let days = LateSpread.days(for: 4, load: [today: 3, today.adding(days: 1, calendar: calendar): 1], today: today, over: 4, calendar: calendar)
        #expect(days == [day("2026-12-22"), day("2026-12-23"), day("2026-12-23"), day("2026-12-24")])
        #expect(LateSpread.days(for: 0, load: [:], today: today).isEmpty)
    }

    @Test func whatRepeatsShowsAhead() {
        let rule = RepeatRule.weekly(weekday: 2)
        #expect(rule.days(after: day("2026-12-21"), from: day("2026-12-01"), through: day("2027-01-05"), calendar: calendar) == [day("2026-12-28"), day("2027-01-04")])
        #expect(rule.days(after: day("2026-12-21"), from: day("2027-01-01"), through: day("2027-01-12"), calendar: calendar) == [day("2027-01-04"), day("2027-01-11")])
        #expect(RepeatRule.daily.days(after: day("2026-12-21"), from: day("2026-12-01"), through: day("2026-12-21"), calendar: calendar).isEmpty)
    }
}

/// Written on Monday 21 December 2026, at 15:30.
struct QuickTaskTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        calendar.firstWeekday = 2
        return calendar
    }
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 15, minute: 30))! }
    private func read(_ text: String, monthFirst: Bool = false) -> QuickTask { QuickTask.read(text, now: now, monthFirst: monthFirst, calendar: calendar) }

    private func check(_ text: String, _ title: String, _ day: String?, _ time: String? = nil, minutes: Int? = nil, rule: String? = nil, _ place: SourceLocation = #_sourceLocation) {
        let task = read(text)
        #expect(task.title == title, "\(text)", sourceLocation: place)
        #expect(task.day?.string == day, "\(text)", sourceLocation: place)
        #expect(task.time?.string == time, "\(text)", sourceLocation: place)
        #expect(task.minutes == minutes, "\(text)", sourceLocation: place)
        #expect(task.rule?.string == rule, "\(text)", sourceLocation: place)
    }

    @Test func aPriorityIsReadOutOfTheWords() {
        let task = read("Llamar a Luis mañana prioridad alta")
        #expect(task.title == "Llamar a Luis" && task.priority == .high && task.day?.string == "2026-12-22")
        #expect(read("Pay rent with high priority").priority == .high)
        #expect(read("Comprar pan").priority == nil)
        #expect(TaskPriority(word: "Prioridad Media") == .medium && TaskPriority(word: "azul") == nil)
    }

    @Test func plainWordsStayAsTheyAre() {
        check("Comprar pan", "Comprar pan", nil)
        check("Leer 3 capítulos", "Leer 3 capítulos", nil)
        check("Llamar a Marta", "Llamar a Marta", nil)
        check("Mayonesa y marzipán 🍞", "Mayonesa y marzipán 🍞", nil)
        check("Tema 3.2 de Fisiología", "Tema 3.2 de Fisiología", nil)
        check("", "", nil)
    }

    @Test func daysInSpanish() {
        check("Dentista mañana", "Dentista", "2026-12-22")
        check("Dentista pasado mañana", "Dentista", "2026-12-23")
        check("Hoy llamar al banco", "llamar al banco", "2026-12-21")
        check("Entregar informe el viernes", "Entregar informe", "2026-12-25")
        check("Reunión el lunes", "Reunión", "2026-12-28")
        check("Examen el 20 de enero", "Examen", "2027-01-20")
        check("Examen el 20 de enero de 2028", "Examen", "2028-01-20")
        check("Pagar el 5", "Pagar", "2027-01-05")
        check("Pagar el 24", "Pagar", "2026-12-24")
        check("Viaje 15/3", "Viaje", "2027-03-15")
        check("Revisar en 3 días", "Revisar", "2026-12-24")
        check("Revisar dentro de dos semanas", "Revisar", "2027-01-04")
        check("Ordenar el armario este finde", "Ordenar el armario", "2026-12-26")
    }

    @Test func hoursInSpanish() {
        check("Dentista mañana a las 5", "Dentista", "2026-12-22", "17:00")
        check("Dentista mañana a las 10 y media", "Dentista", "2026-12-22", "10:30")
        check("Cena el sábado a las 9 de la noche", "Cena", "2026-12-26", "21:00")
        check("Correr mañana por la mañana", "Correr", "2026-12-22", "09:00")
        check("Correr mañana a las 7 de la mañana", "Correr", "2026-12-22", "07:00")
        check("Médico a las 14:45", "Médico", "2026-12-22", "14:45")
        check("Médico a las 17:15", "Médico", "2026-12-21", "17:15")
        check("Tren 8:05 mañana", "Tren", "2026-12-22", "08:05")
        check("Gimnasio de 6 a 7 y media", "Gimnasio", "2026-12-21", "18:00", minutes: 90)
        check("Clase el martes de 11 a 1", "Clase", "2026-12-22", "11:00", minutes: 120)
        check("Estudiar hoy a las 18:00 durante 2 horas", "Estudiar", "2026-12-21", "18:00", minutes: 120)
        check("Llamar en 20 minutos", "Llamar", "2026-12-21", "15:50")
        check("Película esta noche", "Película", "2026-12-21", "21:00")
        check("Comida mañana al mediodía", "Comida", "2026-12-22", "12:00")
    }

    @Test func whatRepeats() {
        check("Tomar la vitamina todos los días a las 9", "Tomar la vitamina", "2026-12-22", "09:00", rule: "daily")
        check("Yoga todos los martes a las 19:00", "Yoga", "2026-12-22", "19:00", rule: "weekly-3")
        check("Basura cada lunes", "Basura", "2026-12-21", rule: "weekly-2")
        check("Alquiler el 1 de cada mes", "Alquiler", "2027-01-01", rule: "monthly-1")
        check("Madrugar entre semana", "Madrugar", "2026-12-21", rule: "weekdays")
        check("Informe cada semana", "Informe", "2026-12-21", rule: "weekly-2")
        check("Revisar gastos cada mes", "Revisar gastos", "2026-12-21", rule: "monthly-21")
    }

    @Test func english() {
        check("Dentist tomorrow at 5pm", "Dentist", "2026-12-22", "17:00")
        check("Gym on Friday from 6 to 7", "Gym", "2026-12-25", "18:00", minutes: 60)
        check("Pay rent every month", "Pay rent", "2026-12-21", rule: "monthly-21")
        check("Call mom next Tuesday", "Call mom", "2026-12-22")
        check("Exam on January 20th", "Exam", "2027-01-20")
        check("Standup every weekday at 9:30", "Standup", "2026-12-22", "09:30", rule: "weekdays")
        check("Read for 45 minutes tonight", "Read", "2026-12-21", "21:00", minutes: 45)
        #expect(read("Trip 3/15", monthFirst: true).day?.string == "2027-03-15")
    }

    @Test func saysWhereItRead() {
        let text = "Ñoquis mañana a las 9"
        let spans = read(text).spans.map { String(Array(text)[$0]) }
        #expect(spans == ["mañana", "a las 9"])
        #expect(read("mañana").title == "mañana")
    }
}
