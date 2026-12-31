import Foundation

// What a database does with a lot of rows at once: numbers with a look, a row written in one
// line, and tables from Excel or a spreadsheet read as typed columns.

/// How a number property draws its numbers.
public struct NumberLook: Codable, Equatable, Sendable {
    public enum Style: String, Codable, CaseIterable, Sendable { case plain, currency, percent, bar, stars }

    public var style: Style
    /// Money: its code ("EUR").
    public var currency: String?
    public var decimals: Int?
    /// Bars: the number that fills them (100 when unset).
    public var top: Double?

    public init(_ style: Style, currency: String? = nil, decimals: Int? = nil, top: Double? = nil) {
        self.style = style
        self.currency = currency
        self.decimals = decimals
        self.top = top
    }

    public func text(_ value: Double, locale: Locale = .current) -> String {
        switch style {
        case .plain, .stars, .bar:
            guard let decimals else { return value.formatted(.number.locale(locale)) }
            return value.formatted(.number.precision(.fractionLength(decimals)).locale(locale))
        case .percent:
            return value.formatted(.number.precision(.fractionLength(0...(decimals ?? 2))).locale(locale)) + " %"
        case .currency:
            return SheetNumber.formatted(value, .currency, decimals: decimals, currency: currency, locale: locale)
        }
    }

    /// How full a bar is, from 0 to 1.
    public func share(_ value: Double) -> Double {
        let top = top ?? 100
        return top > 0 ? min(max(value / top, 0), 1) : 0
    }
}

extension PropertyConfig {
    /// A number as this property shows it.
    public func text(_ value: Double, locale: Locale = .current) -> String {
        (number ?? NumberLook(.plain)).text(value, locale: locale)
    }
}

// MARK: - A row in one line

/// A row written in one line, "Cena viernes #Comida 26€": the words that say a day, a choice,
/// a price or a link go to their properties, and the rest is the title.
public struct QuickRow: Equatable, Sendable {
    public struct Field: Sendable {
        public var id: UUID
        public var name: String
        public var type: PropertyType
        public var options: [PropertyOption]

        public init(id: UUID, name: String, type: PropertyType, options: [PropertyOption] = []) {
            self.id = id
            self.name = name
            self.type = type
            self.options = options
        }
    }

    /// Something understood: which property it fills and the words that said it.
    public struct Found: Equatable, Identifiable, Sendable {
        public var property: UUID
        public var words: String
        public var value: CellValue
        /// A choice that doesn't exist yet, by name.
        public var newOption: String?
        public var id: String { "\(property)|\(words)" }
    }

    public var title = ""
    public var found: [Found] = []

    /// `keeping`: words the person wants left in the title, as `Found.words` gave them.
    public static func read(
        _ text: String, fields: [Field], keeping: Set<String> = [], now: Date = .now,
        calendar: Calendar = .current, monthFirst: Bool = false
    ) -> QuickRow {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var row = QuickRow()
        var title: [String] = []
        var filled: Set<UUID> = []
        var index = 0

        func field(_ types: Set<PropertyType>, where fits: (Field) -> Bool = { _ in true }) -> Field? {
            fields.first { types.contains($0.type) && !filled.contains($0.id) && fits($0) }
        }
        func take(_ field: Field, _ count: Int, _ value: CellValue, newOption: String? = nil) -> Bool {
            let said = words[index..<(index + count)].joined(separator: " ")
            guard !keeping.contains(said) else { return false }
            row.found.append(Found(property: field.id, words: said, value: value, newOption: newOption))
            // Several tags can go in one property.
            if field.type != .multiSelect { filled.insert(field.id) }
            index += count
            return true
        }

        while index < words.count {
            let word = words[index]
            if word.count > 1, let mark = word.first, mark == "#" || mark == "@" {
                let types: Set<PropertyType> = mark == "#" ? [.select, .multiSelect, .status] : [.person]
                // The longest choice that starts here: "#En curso" is one choice of two words.
                var taken = false
                for count in stride(from: min(4, words.count - index), through: 1, by: -1) where !taken {
                    let name = JotCell.fold(String(words[index..<(index + count)].joined(separator: " ").dropFirst()))
                    for candidate in fields where types.contains(candidate.type) && !filled.contains(candidate.id) {
                        if let option = candidate.options.first(where: { JotCell.fold($0.name) == name }) {
                            taken = take(candidate, count, CellValue(optionIDs: [option.id]))
                            break
                        }
                    }
                }
                if !taken, mark == "#", let home = field([.multiSelect]) ?? field([.select]) {
                    taken = take(home, 1, CellValue(), newOption: String(word.dropFirst()))
                }
                if taken { continue }
            } else if let named = named(words, index, fields.filter { !filled.contains($0.id) }), take(named.field, named.count, named.value) {
                continue
            } else if let link = field([.url]), word.contains("."), word.hasPrefix("http://") || word.hasPrefix("https://") || word.hasPrefix("www."),
                      take(link, 1, CellValue(url: word)) {
                continue
            } else if word.contains("@"), word.contains("."),
                      let mail = field([.text], where: { ["email", "e-mail", "correo", "mail"].contains(JotCell.fold($0.name)) }),
                      take(mail, 1, CellValue(text: word)) {
                continue
            } else if let price = price(words, index), let money = field([.number]), take(money, price.count, CellValue(number: price.value)) {
                continue
            } else if let day = QuickDay.read(words, at: index, now: now, calendar: calendar, monthFirst: monthFirst),
                      let date = field([.date]), take(date, day.count, CellValue(date: day.date)) {
                continue
            }
            title.append(word)
            index += 1
        }
        row.title = title.joined(separator: " ")
        return row
    }

    /// "20€", "$20" or "20 €".
    private static func price(_ words: [String], _ index: Int) -> (value: Double, count: Int)? {
        let word = words[index]
        if SheetNumber.currency(in: word) != nil, let number = SheetNumber.parse(word)?.value { return (number, 1) }
        if index + 1 < words.count, ["€", "$", "£", "euros", "eur", "usd"].contains(words[index + 1].lowercased()),
           let number = SheetNumber.parse(word)?.value { return (number, 2) }
        return nil
    }

    /// A property by its name, then its value: "precio 20", "Estado: Hecho".
    private static func named(_ words: [String], _ index: Int, _ fields: [Field]) -> (field: Field, value: CellValue, count: Int)? {
        for field in fields {
            let name = field.name.split(whereSeparator: \.isWhitespace).map { JotCell.fold(String($0)) }
            guard !name.isEmpty, index + name.count < words.count else { continue }
            var said = words[index..<(index + name.count)].map(JotCell.fold)
            let hasColon = said.last?.hasSuffix(":") == true
            if hasColon { said[said.count - 1].removeLast() }
            guard Array(said) == name else { continue }
            let start = index + name.count
            switch field.type {
            case .number:
                if let number = SheetNumber.parse(words[start])?.value { return (field, CellValue(number: number), name.count + 1) }
            case .select, .status, .multiSelect:
                guard hasColon else { continue }
                for count in stride(from: min(4, words.count - start), through: 1, by: -1) {
                    let choice = JotCell.fold(words[start..<(start + count)].joined(separator: " "))
                    if let option = field.options.first(where: { JotCell.fold($0.name) == choice }) {
                        return (field, CellValue(optionIDs: [option.id]), name.count + count)
                    }
                }
            case .text:
                if hasColon { return (field, CellValue(text: words[start]), name.count + 1) }
            default:
                continue
            }
        }
        return nil
    }
}

/// Days as people write them, in Spanish and English.
public enum QuickDay {
    private static let weekdays: [String: Int] = [
        "domingo": 1, "lunes": 2, "martes": 3, "miercoles": 4, "jueves": 5, "viernes": 6, "sabado": 7,
        "sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5, "friday": 6, "saturday": 7,
    ]
    private static let months: [String: Int] = {
        let spanish = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]
        let english = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
        var out: [String: Int] = ["sept": 9]
        for names in [spanish, english] {
            for (index, name) in names.enumerated() {
                out[name] = index + 1
                out[String(name.prefix(3))] = index + 1
            }
        }
        return out
    }()

    /// The day said at `index`, and how many words said it ("el", "para el" and "on" included).
    public static func read(_ words: [String], at index: Int, now: Date = .now, calendar: Calendar = .current, monthFirst: Bool = false) -> (date: Date, count: Int)? {
        let said = words[index...].prefix(7).map { JotCell.fold($0).trimmingCharacters(in: CharacterSet(charactersIn: ",.;")) }
        var skip = 0
        while skip < said.count, skip < 2, ["el", "para", "on", "for", "by"].contains(said[skip]) { skip += 1 }
        let rest = Array(said.dropFirst(skip))
        guard let (date, count) = day(rest, now: now, calendar: calendar, monthFirst: monthFirst) else { return nil }
        return (date, count + skip)
    }

    private static func day(_ words: [String], now: Date, calendar: Calendar, monthFirst: Bool) -> (Date, Int)? {
        guard let first = words.first else { return nil }
        let today = calendar.startOfDay(for: now)
        func after(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: today) ?? today }
        let second = words.count > 1 ? words[1] : ""
        switch first {
        case "hoy", "today": return (today, 1)
        case "manana", "tomorrow": return (after(1), 1)
        case "ayer", "yesterday": return (after(-1), 1)
        case "pasado" where second == "manana": return (after(2), 2)
        case "en", "in":
            guard words.count > 2, let count = Int(second), (1...366).contains(count) else { return nil }
            if ["dia", "dias", "day", "days"].contains(words[2]) { return (after(count), 3) }
            if ["semana", "semanas", "week", "weeks"].contains(words[2]) { return (after(count * 7), 3) }
            return nil
        default: break
        }
        if let weekday = weekdays[first] {
            let ahead = (weekday - calendar.component(.weekday, from: today) + 7) % 7
            return (after(ahead == 0 ? 7 : ahead), 1)
        }
        func date(_ year: Int?, _ month: Int, _ day: Int) -> Date? {
            let current = calendar.component(.year, from: today)
            func made(_ year: Int) -> Date? {
                let parts = DateComponents(year: year, month: month, day: day)
                guard (1...12).contains(month), (1...31).contains(day), let date = calendar.date(from: parts),
                      calendar.component(.day, from: date) == day else { return nil }
                return date
            }
            if let year { return made(year < 100 ? 2000 + year : year) }
            // Without a year, the next one that comes; a few weeks back still means this year.
            guard let date = made(current) else { return made(current + 1) }
            return date < after(-60) ? made(current + 1) : date
        }
        // 2027-01-15, 15/1, 15/01/2027
        for mark in ["-", "/"] where first.contains(mark) {
            let parts = first.components(separatedBy: mark)
            let numbers = parts.compactMap { Int($0) }
            guard numbers.count == parts.count else { continue }
            if numbers.count == 3, parts[0].count == 4 { return date(numbers[0], numbers[1], numbers[2]).map { ($0, 1) } }
            guard mark == "/", numbers.count == 2 || numbers.count == 3 else { continue }
            let (day, month) = monthFirst ? (numbers[1], numbers[0]) : (numbers[0], numbers[1])
            return date(numbers.count == 3 ? numbers[2] : nil, month, day).map { ($0, 1) }
        }
        // "15 de enero de 2027", "15 jan", "january 15"
        func year(at place: Int) -> (Int?, Int) {
            var place = place
            if place < words.count, words[place] == "de" { place += 1 }
            if place < words.count, let year = Int(words[place]), (1990...2100).contains(year) { return (year, place + 1) }
            return (nil, 0)
        }
        if let day = Int(first), words.count > 1 {
            let place = second == "de" ? 2 : 1
            guard place < words.count, let month = months[words[place]] else { return nil }
            let (said, end) = year(at: place + 1)
            return date(said, month, day).map { ($0, said == nil ? place + 1 : end) }
        }
        // A short month alone ("mar", "may") is too often a word; it needs its day.
        if let month = months[first], let day = Int(second) {
            let (said, end) = year(at: 2)
            return date(said, month, day).map { ($0, said == nil ? 2 : end) }
        }
        return nil
    }
}

// MARK: - A table as typed columns

/// A table from a file or a spreadsheet, read as a database: which column names the rows, and
/// what each of the others holds.
public struct TablePlan: Equatable, Sendable {
    public struct Column: Equatable, Sendable {
        public var name: String
        public var type: PropertyType
        public var options: [String] = []
        public var number: NumberLook?
        /// Which column of the table it comes from.
        public var source: Int
        var dateFormat: String?

        /// A cell as a value; choices are given by name in `optionIDs`.
        public func value(of cell: String) -> CellValue {
            let text = cell.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return CellValue() }
            return TablePlan.value(text, as: type, number: number, dateFormat: dateFormat)
        }
    }

    public var titleName: String
    public var titleSource: Int
    public var columns: [Column]
    public var rows: [[String]]

    public static let maxRows = 5000

    /// `nil` when there is nothing to read. `columnName` names a column without a heading.
    public init?(rows all: [[String]], monthFirst: Bool = false, columnName: (Int) -> String = { "Column \($0 + 1)" }) {
        var table = Self.mainTable(all)
        // A title over the table ("Gastos de marzo") isn't its headings.
        while table.count > 2, table[0].filter({ !$0.isEmpty }).count == 1 {
            let next = table[1].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            guard next.count > 2, Set(next).count == next.count, next.allSatisfy({ SheetNumber.parse($0) == nil && SheetDate.parse($0) == nil }) else { break }
            table.removeFirst()
        }
        let width = table.map(\.count).max() ?? 0
        guard width > 0, let first = table.first else { return nil }
        let padded = table.map { $0 + Array(repeating: "", count: width - $0.count) }
        // The first line names the columns when it's all words, none of them twice.
        let names = first.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let hasHeader = padded.count > 1 && Set(names).count == names.count && names.count * 2 > width
            && names.allSatisfy { SheetNumber.parse($0) == nil && SheetDate.parse($0) == nil && $0.count < 60 }
        let body = Array((hasHeader ? Array(padded.dropFirst()) : padded).prefix(Self.maxRows))
        guard !body.isEmpty else { return nil }

        var taken: Set<String> = []
        var found: [Column] = []
        for index in 0..<width {
            var name = hasHeader ? padded[0][index].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let values = body.map { $0[index].trimmingCharacters(in: .whitespacesAndNewlines) }
            if name.isEmpty {
                guard values.contains(where: { !$0.isEmpty }) else { continue }
                name = columnName(index)
            }
            let base = name
            var n = 2
            while !taken.insert(name).inserted { name = "\(base) \(n)"; n += 1 }
            found.append(Self.column(name, values, source: index, monthFirst: monthFirst))
        }
        // The rows are named by the first column of words; a choice that repeats is no name.
        guard let title = found.firstIndex(where: { $0.type == .text })
            ?? found.firstIndex(where: { column in
                let values = body.map { $0[column.source] }
                return column.type == .select && Set(values).count == values.count
            }) ?? found.indices.first else { return nil }
        titleName = found[title].name
        titleSource = found[title].source
        found.remove(at: title)
        columns = found
        rows = body
    }

    /// The rows with something in them, up to the first empty column: what's past it (a summary,
    /// notes) is another table.
    private static func mainTable(_ all: [[String]]) -> [[String]] {
        func isBlank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let filled = all.filter { !$0.allSatisfy(isBlank) }
        let width = filled.map(\.count).max() ?? 0
        let used = (0..<width).map { column in filled.contains { column < $0.count && !isBlank($0[column]) } }
        guard let left = used.firstIndex(of: true) else { return [] }
        let right = used[left...].firstIndex(of: false) ?? width
        // A lone column before the gap is a margin or a list of numbers: everything is kept.
        guard right - left > 1 else { return filled }
        return filled.map { Array($0.dropFirst(left).prefix(right - left)) }.filter { !$0.allSatisfy(isBlank) }
    }

    /// A sheet of a spreadsheet, with its formulas worked out.
    public init?(_ workbook: Workbook, sheet index: Int = 0, monthFirst: Bool = false, columnName: (Int) -> String = { "Column \($0 + 1)" }) {
        guard workbook.sheets.indices.contains(index) else { return nil }
        let calculator = SheetCalculator(workbook)
        let used = workbook.sheets[index].cells.filter { !$0.value.input.isEmpty }.keys.compactMap { CellAddress($0) }
        guard let right = used.map(\.column).max(), let bottom = used.map(\.row).max() else { return nil }
        let rows = (0...min(bottom, Self.maxRows)).map { row in
            (0...right).map { column -> String in
                let address = CellAddress(column: column, row: row)
                let value = calculator.value(sheet: index, address)
                guard case .number(let number) = value else {
                    if case .error = value { return "" }
                    return value.text
                }
                switch calculator.format(sheet: index, address) {
                case .percent: return SheetNumber.plain(number * 100) + "%"
                case .date: return SheetDate.iso(Int(number))
                case .currency:
                    let cell = workbook.sheets[index][address]
                    let code = cell.currency ?? SheetNumber.currency(in: cell.input) ?? "EUR"
                    return (["USD": "$", "GBP": "£"][code] ?? "") + SheetNumber.plain(number) + (["USD", "GBP"].contains(code) ? "" : "€")
                default: return SheetNumber.plain(number)
                }
            }
        }
        self.init(rows: rows, monthFirst: monthFirst, columnName: columnName)
    }

    /// What a column holds, from its values.
    static func column(_ name: String, _ values: [String], source: Int, monthFirst: Bool) -> Column {
        let filled = values.filter { !$0.isEmpty }
        let lower = JotCell.fold(name)
        // Phones and codes look like numbers and aren't: a leading zero or a plus would be lost.
        let isCode = filled.contains { $0.hasPrefix("+") || ($0.count > 1 && $0.hasPrefix("0") && $0.allSatisfy(\.isNumber)) }
            || ["telefono", "phone", "movil", "mobile", "tel", "cp", "codigo postal", "zip", "dni", "iban"].contains(lower)
        // Dates first: "21.12.2026" reads as a number too.
        if !filled.isEmpty, let format = dateFormat(for: filled, monthFirst: monthFirst) {
            return Column(name: name, type: .date, source: source, dateFormat: format)
        }
        if !filled.isEmpty, !isCode, filled.allSatisfy({ SheetNumber.parse($0) != nil }) {
            var look: NumberLook?
            if let code = filled.lazy.compactMap({ SheetNumber.currency(in: $0) }).first { look = NumberLook(.currency, currency: code) }
            else if filled.allSatisfy({ $0.hasSuffix("%") }) { look = NumberLook(.percent) }
            return Column(name: name, type: .number, number: look, source: source)
        }
        if isCode { return Column(name: name, type: .text, source: source) }
        // A column named after a kind of thing holds choices as soon as one comes twice.
        let distinct = Set(filled)
        if ["tipo", "type", "kind", "categoria", "category", "clase", "grupo", "group", "prioridad", "priority", "fase", "stage", "etapa", "area",
            "departamento", "department", "marca", "brand", "origen", "source", "pais", "country", "ciudad", "city", "metodo", "method"].contains(lower),
           distinct.count < filled.count, distinct.count <= 30, filled.allSatisfy({ $0.count <= 40 && !$0.contains(",") }) {
            return Column(name: name, type: .select, options: ColumnGuess.ordered(filled), source: source)
        }
        let guess = ColumnGuess.column(named: name, values: values)
        // Those two were settled above, with more formats than Notion's.
        let type: PropertyType = guess.type == .number || guess.type == .date ? .text : guess.type
        return Column(name: name, type: type, options: type == guess.type ? guess.options : [], source: source)
    }

    static func dateFormat(for values: [String], monthFirst: Bool) -> String? {
        let numeric = monthFirst ? ["MM/dd/yyyy", "M/d/yy", "dd/MM/yyyy"] : ["dd/MM/yyyy", "d/M/yy", "MM/dd/yyyy"]
        // Three of them tell most columns apart, before every value is read.
        let sample = Array(values.prefix(3))
        for format in numeric + ColumnGuess.dateFormats + ["dd-MM-yyyy", "dd.MM.yyyy"]
        where ColumnGuess.reads(sample, as: format) && ColumnGuess.reads(values, as: format) { return format }
        return nil
    }

    /// Words as a value of a type; `nil` format for dates tries them all.
    static func value(_ text: String, as type: PropertyType, number: NumberLook?, dateFormat: String?) -> CellValue {
        switch type {
        case .number:
            guard let read = SheetNumber.parse(text) else { return CellValue() }
            return CellValue(number: read.format == .percent ? (read.value * 100 * 1e9).rounded() / 1e9 : read.value)
        case .date:
            if let dateFormat { return CellValue(date: ColumnGuess.date(from: text, format: dateFormat)) }
            return CellValue(date: Self.dateFormat(for: [text], monthFirst: false).flatMap { ColumnGuess.date(from: text, format: $0) })
        case .checkbox: return CellValue(bool: ["yes", "true", "si", "x", "1", "✓", "verdadero", "hecho", "done"].contains(JotCell.fold(text)))
        case .select, .status: return CellValue(optionIDs: [text])
        case .multiSelect: return CellValue(optionIDs: ColumnGuess.split(text.replacingOccurrences(of: ",", with: ", ")))
        case .url: return CellValue(url: text)
        default: return CellValue(text: text)
        }
    }

    /// A value written before as one kind of property, read as another: what changing a
    /// column's type does to its cells. Choices are given by name.
    public static func converted(_ shown: String, to type: PropertyType) -> CellValue {
        let text = shown.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? CellValue() : value(text, as: type, number: nil, dateFormat: nil)
    }
}
