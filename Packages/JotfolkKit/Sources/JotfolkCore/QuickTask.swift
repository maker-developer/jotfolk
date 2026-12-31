import Foundation

/// A task as it's said: "Dentista mañana a las 5", "Pay rent every month", "Gym on Friday from 6
/// to 7". What tells when is taken out of its words and understood, in Spanish and in English.
public struct QuickTask: Equatable, Sendable {
    /// The words left once the day, the hour and the rest are out.
    public var title: String
    public var day: DueDay?
    public var time: ReminderTime?
    /// How long it takes.
    public var minutes: Int?
    public var rule: RepeatRule?
    public var priority: TaskPriority?
    /// The day wasn't said: it's the next one that hour comes round.
    public var dayIsGuessed = false
    /// Where in what was written the understood parts are, in characters.
    public var spans: [Range<Int>] = []

    public static let empty = QuickTask(title: "")

    /// - Parameters:
    ///   - now: the moment it's written: an hour already gone today means tomorrow.
    ///   - monthFirst: whether 3/4 is the 4th of March.
    public static func read(_ text: String, now: Date = .now, monthFirst: Bool = false, calendar: Calendar = .current) -> QuickTask {
        var reader = Reader(text, now: now, monthFirst: monthFirst, calendar: calendar)
        return reader.read()
    }
}

private struct Reader {
    let letters: [Character]
    /// The same, plain and in lowercase, one unit for each character.
    var plain: String
    let now: Date
    let today: DueDay
    let monthFirst: Bool
    let calendar: Calendar
    var task = QuickTask.empty

    init(_ text: String, now: Date, monthFirst: Bool, calendar: Calendar) {
        letters = Array(text)
        plain = String(letters.map { letter -> Character in
            let folded = String(letter).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
            guard folded.utf16.count == 1, let first = folded.first, first.isASCII else { return letter.isWhitespace ? " " : "¤" }
            return first
        })
        self.now = now
        today = DueDay(now, calendar: calendar)
        self.monthFirst = monthFirst
        self.calendar = calendar
    }

    // MARK: Finding

    /// The first place `pattern` is found as whole words; its groups, `nil` those left out.
    private func find(_ pattern: String) -> (range: Range<Int>, groups: [String?])? {
        guard let expression = try? NSRegularExpression(pattern: "(?<![a-z0-9¤])(?:\(pattern))(?![a-z0-9¤])") else { return nil }
        let whole = plain as NSString
        guard let match = expression.firstMatch(in: plain, range: NSRange(location: 0, length: whole.length)) else { return nil }
        let groups = (1..<max(match.numberOfRanges, 1)).map { index -> String? in
            let range = match.range(at: index)
            return range.location == NSNotFound ? nil : whole.substring(with: range)
        }
        return (match.range.location..<match.range.location + match.range.length, groups)
    }

    /// Understood: it's out of the words, and nothing else can read it.
    private mutating func take(_ range: Range<Int>) {
        task.spans.append(range)
        var units = Array(plain)
        for index in range { units[index] = "\u{1}" }
        plain = String(units)
    }

    // MARK: Words

    private static let weekdays: [(words: String, day: Int)] = [
        ("domingos?|sundays?", 1), ("lunes|mondays?", 2), ("martes|tuesdays?", 3), ("miercoles|wednesdays?", 4),
        ("jueves|thursdays?", 5), ("viernes|fridays?", 6), ("sabados?|saturdays?", 7),
    ]
    private static let anyWeekday = weekdays.map(\.words).joined(separator: "|")
    private static let months = ["enero|ene|january|jan", "febrero|feb|february", "marzo|mar|march", "abril|abr|april|apr", "mayo|may", "junio|jun|june",
                                 "julio|jul|july", "agosto|ago|august|aug", "septiembre|setiembre|sept|sep|september", "octubre|oct|october", "noviembre|nov|november", "diciembre|dic|december|dec"]
    private static let anyMonth = months.joined(separator: "|")
    private static let numbers = ["un": 1, "una": 1, "uno": 1, "a": 1, "an": 1, "one": 1, "dos": 2, "two": 2, "tres": 3, "three": 3, "cuatro": 4, "four": 4, "cinco": 5, "five": 5,
                                  "seis": 6, "six": 6, "siete": 7, "seven": 7, "ocho": 8, "eight": 8, "nueve": 9, "nine": 9, "diez": 10, "ten": 10, "once": 11, "eleven": 11, "doce": 12, "twelve": 12, "media": 0]
    private static let count = "\\d{1,3}|un|una|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez|once|doce|an?|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve"

    private static func number(_ word: String?) -> Int? { word.flatMap { Int($0) ?? numbers[$0] } }
    private static func place(_ word: String?, in words: [String]) -> Int? {
        guard let word else { return nil }
        return words.firstIndex { $0.split(separator: "|").contains(Substring(word)) }
    }
    private static func weekday(_ word: String?) -> Int? {
        guard let word else { return nil }
        return weekdays.first { entry in entry.words.split(separator: "|").contains { form in form.hasSuffix("?") ? word == form.dropLast() || word == form.dropLast(2) : word == form } }?.day
    }

    // MARK: Reading

    mutating func read() -> QuickTask {
        readPriority()
        readRepeat()
        readRange()
        readLength()
        readTime()
        readPartOfDay()
        readDay()
        settle()
        task.spans.sort { $0.lowerBound < $1.lowerBound }
        task.title = words()
        return task
    }

    private mutating func readPriority() {
        guard let found = find("(?:con |with )?(?:prioridad (alta|media|baja)|(alta|baja) prioridad|(high|medium|low) priority)"),
              let word = found.groups.compactMap({ $0 }).first, let priority = TaskPriority(word: word) else { return }
        task.priority = priority
        take(found.range)
    }

    private mutating func readRepeat() {
        if let found = find("(?:todos los dias|cada dia|a diario|diariamente|every ?day|daily)") {
            task.rule = .daily
            take(found.range)
        } else if let found = find("(?:entre semana|de lunes a viernes|(?:on )?weekdays|every weekday|monday to friday)") {
            task.rule = .weekdays
            take(found.range)
        } else if let found = find("(?:todos los|todas las|cada|every) (\(Self.anyWeekday))"), let weekday = Self.weekday(found.groups[0]) {
            task.rule = .weekly(weekday: weekday)
            task.day = next(weekday, orToday: true)
            take(found.range)
        } else if let found = find("(?:el )?(?:dia )?(\\d{1,2}) de cada mes"), let day = Self.number(found.groups[0]), (1...31).contains(day) {
            task.rule = .monthly(day: day)
            task.day = RepeatRule.monthly(day: day).first(onOrAfter: today, calendar: calendar)
            take(found.range)
        } else if let found = find("(?:cada semana|todas las semanas|semanalmente|every week|weekly)") {
            task.rule = .weekly(weekday: 1)
            take(found.range)
        } else if let found = find("(?:cada mes|todos los meses|mensualmente|every month|monthly)") {
            task.rule = .monthly(day: 1)
            take(found.range)
        }
    }

    private static let clock = "(\\d{1,2})(?:[:.](\\d{2}))?"
    /// What can follow an hour: "de la tarde", "pm", "h".
    private static let half = "(?: ?(am|pm|a\\. ?m\\.?|p\\. ?m\\.?|h|hrs?|de la manana|de la madrugada|de la tarde|de la noche|del mediodia|por la manana|por la tarde|por la noche|in the morning|in the afternoon|in the evening|at night))?"

    /// "de 5 a 7", "from 6 to 7:30 pm".
    private mutating func readRange() {
        guard let found = find("(?:de|desde las?|entre las?|from|between) (?:las? )?\(Self.clock)\(Self.half) (?:a|hasta|y|to|until|and|-) (?:las? )?\(Self.clock)(?: y (media|cuarto))?\(Self.half)(?! de (?:\(Self.anyMonth)))"),
              let from = hour(found.groups[0], found.groups[1], found.groups[2] ?? found.groups[6]), var to = hour(found.groups[3], found.groups[4], found.groups[6]) else { return }
        if let more = found.groups[5] { to = ReminderTime(minutes: to.minutes + (more == "media" ? 30 : 15)) }
        // "de 11 a 1": the end comes after the start.
        if to.minutes <= from.minutes, to.hour < 12 { to = ReminderTime(hour: to.hour + 12, minute: to.minute) }
        guard to.minutes > from.minutes else { return }
        task.time = from
        task.minutes = to.minutes - from.minutes
        take(found.range)
    }

    /// "durante 2 horas", "for 45 min", "1h30".
    private mutating func readLength() {
        guard task.minutes == nil else { return }
        if let found = find("(?:durante|for) (?:(\(Self.count)) (?:horas?|hours?|hrs?|h)(?: y (media))?|media hora|half an hour|(\(Self.count)) ?(?:minutos?|minutes?|mins?))") {
            let total = if let hours = Self.number(found.groups[0]) { hours * 60 + (found.groups[1] == nil ? 0 : 30) } else { Self.number(found.groups[2]) ?? 30 }
            guard (1...24 * 60).contains(total) else { return }
            task.minutes = total
            take(found.range)
        } else if let found = find("(\\d{1,3}) ?(?:minutos?|minutes?|mins?)"), let minutes = Self.number(found.groups[0]), minutes > 0, find("(?:en|in) \(found.groups[0]!) ?(?:minutos?|minutes?|mins?)") == nil {
            task.minutes = minutes
            take(found.range)
        }
    }

    private mutating func readTime() {
        guard task.time == nil else { return }
        if let found = find("(?:en|dentro de|in) (\(Self.count)) ?(minutos?|minutes?|mins?|horas?|hours?|h)"), let count = Self.number(found.groups[0]), count > 0 {
            // From now, to the next five minutes.
            let seconds = Double(count) * (found.groups[1]!.hasPrefix("h") ? 3600 : 60)
            let moment = Date(timeIntervalSinceReferenceDate: ((now.timeIntervalSinceReferenceDate + seconds) / 300).rounded(.up) * 300)
            task.time = ReminderTime(moment, calendar: calendar)
            task.day = DueDay(moment, calendar: calendar)
            take(found.range)
        } else if let found = find("(?:a|sobre|hacia|para) las? \(Self.clock)(?: (y media|y cuarto|menos cuarto))?\(Self.half)") ?? find("(?:at|by|around) \(Self.clock)()?\(Self.half)"),
                  var time = hour(found.groups[0], found.groups[1], found.groups[3]) {
            switch found.groups[2] {
            case "y media": time = ReminderTime(minutes: time.minutes + 30)
            case "y cuarto": time = ReminderTime(minutes: time.minutes + 15)
            case "menos cuarto": time = ReminderTime(minutes: time.minutes - 15)
            default: break
            }
            task.time = time
            take(found.range)
        } else if let found = find("(\\d{1,2}):(\\d{2})\(Self.half)"), let time = hour(found.groups[0], found.groups[1], found.groups[2] ?? "h") {
            task.time = time
            take(found.range)
        } else if let found = find("(\\d{1,2}) ?(am|pm|a\\. ?m\\.?|p\\. ?m\\.?|h)"), let time = hour(found.groups[0], nil, found.groups[1]) {
            task.time = time
            take(found.range)
        } else if let found = find("(?:al|a) (?:mediodia|medio dia)|at noon|at midday") {
            task.time = ReminderTime(hour: 12)
            take(found.range)
        }
    }

    /// An hour with its half of the day; without it, 1 to 7 are in the afternoon.
    private func hour(_ hour: String?, _ minute: String?, _ half: String?) -> ReminderTime? {
        guard var value = Self.number(hour), (0...23).contains(value) else { return nil }
        let minutes = minute.flatMap(Int.init) ?? 0
        guard (0...59).contains(minutes) else { return nil }
        let half = half?.replacingOccurrences(of: "[. ]", with: "", options: .regularExpression)
        switch half {
        case "pm", "delatarde", "delanoche", "delmediodia", "porlatarde", "porlanoche", "intheafternoon", "intheevening", "atnight":
            if value < 12 { value += 12 }
        case "am", "delamanana", "delamadrugada", "porlamanana", "inthemorning":
            if value == 12 { value = 0 }
        case "h", "hr", "hrs": break
        default:
            // "a las 05:30" is what a clock says.
            if (1...7).contains(value), hour?.count == 1 { value += 12 }
        }
        return ReminderTime(hour: value, minute: minutes)
    }

    /// "por la tarde": it moves an hour already read, or gives one.
    private mutating func readPartOfDay() {
        let parts: [(String, Int)] = [("(?:por|en) la manana|in the morning|this morning|esta manana", 9), ("(?:por|en) la tarde|in the afternoon|this afternoon|esta tarde", 17),
                                      ("(?:por|en) la noche|in the evening|at night|tonight|esta noche", 21)]
        for (pattern, usual) in parts {
            guard let found = find(pattern) else { continue }
            let words = (plain as NSString).substring(with: NSRange(location: found.range.lowerBound, length: found.range.count))
            if let time = task.time {
                if usual > 12, time.hour < 12 { task.time = ReminderTime(hour: time.hour + 12, minute: time.minute) }
                if usual == 9, (13...19).contains(time.hour) { task.time = ReminderTime(hour: time.hour - 12, minute: time.minute) }
            } else {
                task.time = ReminderTime(hour: usual)
            }
            if task.day == nil, words.hasPrefix("esta") || words.hasPrefix("this") || words == "tonight" { task.day = today }
            take(found.range)
            return
        }
    }

    private mutating func readDay() {
        guard task.day == nil || task.rule == nil else { return }
        func day(_ offset: Int) -> DueDay { today.adding(days: offset, calendar: calendar) }
        if let found = find("pasado manana|(?:the )?day after tomorrow") {
            task.day = day(2)
            take(found.range)
        } else if let found = find("(?:para )?manana|tomorrow") {
            task.day = day(1)
            take(found.range)
        } else if let found = find("(?:para )?hoy|today") {
            task.day = today
            take(found.range)
        } else if let found = find("(?:en|dentro de|in) (\(Self.count)) (dias?|days?|semanas?|weeks?|mes(?:es)?|months?)"), let count = Self.number(found.groups[0]) {
            let unit = found.groups[1]!
            if unit.hasPrefix("d") { task.day = day(count) } else if unit.hasPrefix("m") { task.day = CalendarDays.same(today.day, in: CalendarDays.month(of: today, adding: count), calendar: calendar) } else { task.day = day(count * 7) }
            take(found.range)
        } else if let found = find("(?:la )?(?:semana que viene|proxima semana)|next week") {
            task.day = day(7)
            take(found.range)
        } else if let found = find("(?:el |este |the |this |on )?(?:fin de semana|finde|weekend)") {
            task.day = next(7, orToday: true)
            take(found.range)
        } else if let found = find("(?:el |para el |on )?(?:dia )?(\\d{1,2})(?:st|nd|rd|th)?(?: de)? (\(Self.anyMonth))(?:(?: del?|,)? (\\d{4}))?"), let number = Self.number(found.groups[0]),
                  let month = Self.place(found.groups[1], in: Self.months), let date = date(number, month + 1, found.groups[2]) {
            task.day = date
            take(found.range)
        } else if let found = find("(?:on )?(\(Self.anyMonth)) (\\d{1,2})(?:st|nd|rd|th)?(?:,? (\\d{4}))?"), let number = Self.number(found.groups[1]),
                  let month = Self.place(found.groups[0], in: Self.months), let date = date(number, month + 1, found.groups[2]) {
            task.day = date
            take(found.range)
        } else if let found = find("(?:el |on )?(\\d{1,2})[/-](\\d{1,2})(?:[/-](\\d{2,4}))?"), let a = Self.number(found.groups[0]), let b = Self.number(found.groups[1]),
                  let date = date(monthFirst ? b : a, monthFirst ? a : b, found.groups[2]) {
            task.day = date
            take(found.range)
        } else if let found = find("(?:el |este |el proximo |proximo |para el |on |this |next )?(\(Self.anyWeekday))(?: que viene| proximo)?"), let weekday = Self.weekday(found.groups[0]) {
            task.day = next(weekday, orToday: false)
            take(found.range)
        } else if let found = find("(?:para )?(?:el (?:dia )?|dia |on the )(\\d{1,2})(?:st|nd|rd|th)?"), let number = Self.number(found.groups[0]), (1...31).contains(number) {
            // The next month that has one.
            var month = CalendarDays.month(of: today)
            for _ in 0..<12 {
                let candidate = CalendarDays.same(number, in: month, calendar: calendar)
                if candidate.day == number, candidate >= today { task.day = candidate; break }
                month = CalendarDays.month(of: month, adding: 1)
            }
            if task.day != nil { take(found.range) }
        }
    }

    private func next(_ weekday: Int, orToday: Bool) -> DueDay {
        let now = calendar.component(.weekday, from: today.date(calendar: calendar))
        let away = (weekday - now + 7) % 7
        return today.adding(days: away == 0 && !orToday ? 7 : away, calendar: calendar)
    }

    /// A date that exists: without its year, the next one to come.
    private func date(_ day: Int, _ month: Int, _ year: String?) -> DueDay? {
        guard (1...12).contains(month), day >= 1 else { return nil }
        var years = year.flatMap(Int.init).map { [$0 < 100 ? 2000 + $0 : $0] } ?? Array(today.year...today.year + 8)
        years.removeAll { CalendarDays.same(day, in: DueDay(year: $0, month: month, day: 1), calendar: calendar).day != day }
        return years.map { DueDay(year: $0, month: month, day: day) }.first { year != nil || $0 >= today }
    }

    /// What was left unsaid.
    private mutating func settle() {
        if let time = task.time, task.day == nil, task.rule == nil {
            task.day = time.date(on: today, calendar: calendar) > now ? today : today.adding(days: 1, calendar: calendar)
            task.dayIsGuessed = true
        }
        if let rule = task.rule {
            let start: DueDay
            switch rule {
            case .daily, .weekdays:
                let isGone = task.time.map { $0.date(on: today, calendar: calendar) <= now } ?? false
                start = task.day ?? rule.first(onOrAfter: isGone ? today.adding(days: 1, calendar: calendar) : today, calendar: calendar)
            case .weekly, .monthly:
                start = task.day ?? today
            }
            task.day = start
            if case .monthly(let day) = rule, day != 1 || start.day == 1 { return }
            task.rule = rule.anchored(to: start, calendar: calendar)
        }
    }

    /// The words that weren't understood as when, tidy.
    private func words() -> String {
        var taken = Set<Int>()
        for span in task.spans { taken.formUnion(span) }
        let left = String(letters.indices.map { taken.contains($0) ? "\u{1}" : letters[$0] })
        var title = left.replacingOccurrences(of: "\u{1}+", with: "\u{1}", options: .regularExpression)
            // A comma that only held a date.
            .replacingOccurrences(of: "\\s*[,;]?\\s*\u{1}\\s*[,;]?\\s*", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;-–")))
        // A word that was waiting for the date.
        if !taken.isEmpty {
            title = title.replacingOccurrences(of: "(?i)\\s(?:el|la|a|para|para el|on|at|the|by|for)$", with: "", options: .regularExpression)
        }
        if title.isEmpty { title = String(letters).trimmingCharacters(in: .whitespacesAndNewlines) }
        return title
    }
}
