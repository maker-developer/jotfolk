import Foundation

/// A function formulas can call: its names, what goes in its brackets and what it's for, in
/// English and Spanish.
public struct SheetFunction: Hashable, Sendable, Identifiable {
    public enum Category: String, CaseIterable, Sendable { case everyday, conditions, lookup, maths, text, dates, money }

    public let name: String
    public let spanish: String
    public let category: Category
    let values: (english: String, spanish: String)
    let use: (english: String, spanish: String)

    public var id: String { name }
    public func title(spanish isSpanish: Bool) -> String { isSpanish ? spanish : name }
    /// "price; count", as a person would fill them in.
    public func arguments(spanish isSpanish: Bool) -> String { isSpanish ? values.spanish : values.english }
    public func purpose(spanish isSpanish: Bool) -> String { isSpanish ? use.spanish : use.english }

    public static func == (a: Self, b: Self) -> Bool { a.name == b.name }
    public func hash(into hasher: inout Hasher) { hasher.combine(name) }
}

public enum SheetFunctionGuide {
    /// Functions whose name starts with what's typed, in either language, the person's first.
    public static func matching(_ start: String, spanish: Bool) -> [SheetFunction] {
        let start = fold(start)
        guard !start.isEmpty else { return [] }
        let own = all.filter { fold($0.title(spanish: spanish)).hasPrefix(start) }
        return own + all.filter { fold($0.title(spanish: !spanish)).hasPrefix(start) && !own.contains($0) }
    }

    public static func search(_ text: String, spanish: Bool) -> [SheetFunction] {
        let text = fold(text.trimmingCharacters(in: .whitespaces))
        guard !text.isEmpty else { return all }
        return all.filter { fold("\($0.name) \($0.spanish) \($0.purpose(spanish: spanish))").contains(text) }
    }

    public static func function(named name: String) -> SheetFunction? {
        let name = SheetFunctions.known(name.uppercased())
        return all.first { $0.name == name }
    }

    static func fold(_ text: String) -> String { text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).uppercased() }

    /// name | Spanish name | values | Spanish values | use | Spanish use
    public static let all: [SheetFunction] = SheetFunction.Category.allCases.flatMap { category in
        lines(category).split(separator: "\n").map { line in
            let part = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            return SheetFunction(name: part[0], spanish: part[1], category: category, values: (part[2], part[3]), use: (part[4], part[5]))
        }
    }

    private static func lines(_ category: SheetFunction.Category) -> String {
        switch category {
        case .everyday: """
            SUM|SUMA|numbers|números|Adds everything up|Lo suma todo
            AVERAGE|PROMEDIO|numbers|números|The average|La media
            COUNT|CONTAR|cells|celdas|How many are numbers|Cuántas son números
            COUNTA|CONTARA|cells|celdas|How many have something|Cuántas tienen algo
            COUNTBLANK|CONTAR.BLANCO|cells|celdas|How many are empty|Cuántas están vacías
            MIN|MIN|numbers|números|The lowest|El más bajo
            MAX|MAX|numbers|números|The highest|El más alto
            MEDIAN|MEDIANA|numbers|números|The one in the middle|El que queda en el centro
            ROUND|REDONDEAR|number; decimals|número; decimales|Rounds to the nearest|Redondea al más cercano
            """
        case .conditions: """
            IF|SI|condition; if true; if not|condición; si se cumple; si no|One thing or another|Una cosa u otra
            IFS|SI.CONJUNTO|condition; result; …|condición; resultado; …|The first that holds|La primera que se cumple
            IFERROR|SI.ERROR|value; if it fails|valor; si falla|Something else instead of an error|Otra cosa en vez de un error
            AND|Y|conditions|condiciones|Whether all hold|Si se cumplen todas
            OR|O|conditions|condiciones|Whether any holds|Si se cumple alguna
            NOT|NO|condition|condición|The opposite|Lo contrario
            SUMIF|SUMAR.SI|cells; condition; to add|celdas; condición; a sumar|Adds the ones that match|Suma las que cumplen
            SUMIFS|SUMAR.SI.CONJUNTO|to add; cells; condition; …|a sumar; celdas; condición; …|Adds with several conditions|Suma con varias condiciones
            COUNTIF|CONTAR.SI|cells; condition|celdas; condición|Counts the ones that match|Cuenta las que cumplen
            COUNTIFS|CONTAR.SI.CONJUNTO|cells; condition; …|celdas; condición; …|Counts with several conditions|Cuenta con varias condiciones
            AVERAGEIF|PROMEDIO.SI|cells; condition; to average|celdas; condición; a promediar|Averages the ones that match|Media de las que cumplen
            AVERAGEIFS|PROMEDIO.SI.CONJUNTO|to average; cells; condition; …|a promediar; celdas; condición; …|Averages with several conditions|Media con varias condiciones
            ISBLANK|ESBLANCO|cell|celda|Whether it's empty|Si está vacía
            ISNUMBER|ESNUMERO|cell|celda|Whether it's a number|Si es un número
            ISTEXT|ESTEXTO|cell|celda|Whether it's words|Si es texto
            ISERROR|ESERROR|cell|celda|Whether it went wrong|Si dio error
            """
        case .lookup: """
            XLOOKUP|BUSCARX|value; where; bring; if missing|valor; dónde; qué traer; si no está|Finds a value and brings its pair|Busca un valor y trae su pareja
            VLOOKUP|BUSCARV|value; table; column number|valor; tabla; número de columna|Looks down the first column|Busca en la primera columna
            HLOOKUP|BUSCARH|value; table; row number|valor; tabla; número de fila|Looks along the first row|Busca en la primera fila
            INDEX|INDICE|table; row; column|tabla; fila; columna|What's at that place|Lo que hay en ese lugar
            MATCH|COINCIDIR|value; cells|valor; celdas|In which place it is|En qué lugar está
            LARGE|K.ESIMO.MAYOR|numbers; place|números; puesto|The 2nd highest, the 3rd…|El 2.º más alto, el 3.º…
            SMALL|K.ESIMO.MENOR|numbers; place|números; puesto|The 2nd lowest, the 3rd…|El 2.º más bajo, el 3.º…
            DATABASE|BASE|database; column|base de datos; columna|Reads one of your databases|Lee una de tus bases de datos
            RANK|JERARQUIA|number; numbers|número; números|Its place, highest first|Su puesto, del más alto
            """
        case .maths: """
            PRODUCT|PRODUCTO|numbers|números|Multiplies everything|Lo multiplica todo
            SUMPRODUCT|SUMAPRODUCTO|cells; cells|celdas; celdas|Multiplies in pairs and adds|Multiplica por parejas y suma
            ROUNDUP|REDONDEAR.MAS|number; decimals|número; decimales|Rounds up|Redondea hacia arriba
            ROUNDDOWN|REDONDEAR.MENOS|number; decimals|número; decimales|Rounds down|Redondea hacia abajo
            INT|ENTERO|number|número|Without its decimals|Sin decimales
            ABS|ABS|number|número|Without its sign|Sin el signo
            SIGN|SIGNO|number|número|1, 0 or -1|1, 0 o -1
            MOD|RESIDUO|number; divisor|número; divisor|What's left after dividing|Lo que sobra al dividir
            POWER|POTENCIA|number; power|número; potencia|Raises to a power|Eleva a una potencia
            SQRT|RAIZ|number|número|Square root|Raíz cuadrada
            EXP|EXP|number|número|e to that power|e elevado a ese número
            LN|LN|number|número|Natural logarithm|Logaritmo natural
            LOG|LOG|number; base|número; base|Logarithm|Logaritmo
            PI|PI|||3.14159…|3,14159…
            STDEV|DESVEST|numbers|números|How spread out they are|Cuánto se dispersan
            VAR|VAR|numbers|números|Variance|Varianza
            """
        case .text: """
            CONCAT|CONCATENAR|texts|textos|Joins words|Junta textos
            TEXTJOIN|UNIRCADENAS|between; skip empty; texts|separador; saltar vacías; textos|Joins with something between|Junta con un separador
            UPPER|MAYUSC|text|texto|IN CAPITALS|EN MAYÚSCULAS
            LOWER|MINUSC|text|texto|in small letters|en minúsculas
            PROPER|NOMPROPIO|text|texto|Capital On Each Word|Mayúscula En Cada Palabra
            TRIM|ESPACIOS|text|texto|Without spare spaces|Sin espacios de más
            LEN|LARGO|text|texto|How many letters|Cuántas letras
            LEFT|IZQUIERDA|text; how many|texto; cuántas|The first letters|Las primeras letras
            RIGHT|DERECHA|text; how many|texto; cuántas|The last letters|Las últimas letras
            MID|EXTRAE|text; from; how many|texto; desde; cuántas|Letters from the middle|Letras del medio
            SUBSTITUTE|SUSTITUIR|text; old; new|texto; lo viejo; lo nuevo|Swaps some words for others|Cambia unas palabras por otras
            SEARCH|HALLAR|words; text|palabras; texto|Where it starts|Dónde empieza
            REPT|REPETIR|text; times|texto; veces|Repeats: a bar of ★|Repite: una barra de ★
            VALUE|VALOR|text|texto|Words into a number|De texto a número
            """
        case .dates: """
            TODAY|HOY|||Today's date|La fecha de hoy
            DATE|FECHA|year; month; day|año; mes; día|Makes a date|Forma una fecha
            YEAR|AÑO|date|fecha|Its year|Su año
            MONTH|MES|date|fecha|Its month|Su mes
            DAY|DIA|date|fecha|Its day|Su día
            WEEKDAY|DIASEM|date|fecha|Day of the week, 1 is Monday|Día de la semana, 1 es lunes
            DAYS|DIAS|end; start|fin; inicio|Days between two dates|Días entre dos fechas
            EDATE|FECHA.MES|date; months|fecha; meses|Some months later|Unos meses después
            EOMONTH|FIN.MES|date; months|fecha; meses|The last day of the month|El último día del mes
            """
        case .money: """
            PMT|PAGO|rate; payments; loan|interés; cuotas; préstamo|What each payment of a loan is|La cuota de un préstamo
            FV|VF|rate; payments; payment|interés; cuotas; aporte|What savings will grow to|A cuánto llega un ahorro
            PV|VA|rate; payments; payment|interés; cuotas; aporte|What future payments are worth today|Cuánto valen hoy unos pagos
            """
        }
    }
}

extension SheetFunctions {
    /// The functions past the everyday ones.
    static func more(_ name: String, _ args: [SheetCalculator.Operand], calculator: SheetCalculator) throws -> SheetCalculator.Operand {
        func need(_ range: ClosedRange<Int>) throws {
            guard range.contains(args.count) else { throw SheetError.value }
        }
        func single(_ index: Int) throws -> SheetValue {
            let value = args[index].single
            if case .error(let error) = value { throw error }
            return value
        }
        func number(_ index: Int, or fallback: Double? = nil) throws -> Double {
            if index >= args.count, let fallback { return fallback }
            guard index < args.count, let number = try single(index).number else { throw SheetError.value }
            return number
        }
        func whole(_ index: Int, or fallback: Double? = nil) throws -> Int {
            let value = try number(index, or: fallback)
            guard abs(value) < 1e9 else { throw SheetError.value }
            return Int(value)
        }
        func text(_ index: Int) throws -> String { try single(index).text }
        func day(_ index: Int) throws -> Int {
            let value = try single(index)
            if let day = SheetDate.day(value) { return day }
            guard case .number(let number) = value, abs(number) < 3_000_000 else { throw SheetError.value }
            return Int(number)
        }
        func grid(_ index: Int) -> [[SheetValue]] {
            switch args[index] {
            case .range(let rows): rows
            case .value(let value): [[value]]
            }
        }
        func numbers(_ values: [SheetValue]) throws -> [Double] {
            try values.compactMap { value in
                if case .error(let error) = value { throw error }
                if case .number(let number) = value { return number }
                return nil
            }
        }
        func result(_ value: Double) -> SheetCalculator.Operand { .value(value.isFinite ? .number(value) : .error(.value)) }
        func said(_ text: String) -> SheetCalculator.Operand { .value(.text(text)) }
        func isTrue(_ value: SheetValue) throws -> Bool {
            if case .error(let error) = value { throw error }
            if case .text(let text) = value { return ["TRUE", "VERDADERO"].contains(text.uppercased()) }
            return (value.number ?? 0) != 0
        }
        /// The same value, whatever its capitals; not a pattern.
        func same(_ a: SheetValue, _ b: SheetValue) -> Bool {
            if let x = numeric(a), let y = numeric(b) { return x == y }
            if let x = SheetDate.day(a), let y = SheetDate.day(b) { return x == y }
            return a != .empty && a.text.compare(b.text, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        /// Where `value` is: the very one, or the last not above it in cells that go up.
        func place(of value: SheetValue, in cells: [SheetValue], near: Bool) -> Int? {
            if let exact = cells.firstIndex(where: { same($0, value) }) { return exact }
            guard near, let target = numeric(value) else { return nil }
            return cells.lastIndex { cell in if case .number(let number) = cell { number <= target } else { false } }
        }
        /// Which places meet every pair of cells and condition from `start` on.
        func meeting(from start: Int) throws -> [Int] {
            guard args.count > start, (args.count - start) % 2 == 0 else { throw SheetError.value }
            let pairs = stride(from: start, to: args.count, by: 2).map { (args[$0].flat, args[$0 + 1].single) }
            let count = pairs[0].0.count
            guard pairs.allSatisfy({ $0.0.count == count }) else { throw SheetError.value }
            return (0..<count).filter { place in pairs.allSatisfy { matches($0.0[place], $0.1) } }
        }

        switch name {
        case "COUNTBLANK":
            return result(Double(args.flatMap(\.flat).count { $0 == .empty || $0 == .text("") }))
        case "IFS":
            guard args.count >= 2, args.count % 2 == 0 else { throw SheetError.value }
            for index in stride(from: 0, to: args.count, by: 2) where try isTrue(args[index].single) { return args[index + 1] }
            throw SheetError.notAvailable
        case "SUMIFS", "AVERAGEIFS":
            guard args.count >= 3 else { throw SheetError.value }
            let cells = args[0].flat
            let values = try meeting(from: 1).compactMap { $0 < cells.count ? numeric(cells[$0]) : nil }
            if name == "SUMIFS" { return result(values.reduce(0, +)) }
            guard !values.isEmpty else { throw SheetError.divide }
            return result(values.reduce(0, +) / Double(values.count))
        case "COUNTIFS": return result(Double(try meeting(from: 0).count))
        case "ISBLANK": try need(1...1); return .value(.bool(args[0].single == .empty))
        case "ISNUMBER": try need(1...1); if case .number = args[0].single { return .value(.bool(true)) }; return .value(.bool(false))
        case "ISTEXT": try need(1...1); if case .text = args[0].single { return .value(.bool(true)) }; return .value(.bool(false))
        case "ISERROR": try need(1...1); return .value(.bool(args[0].single.isError))

        case "DATABASE":
            // BASE("Clientes") is the whole table, BASE("Clientes"; "Precio") one column of it.
            try need(1...2)
            guard let table = SheetTables.source?(try text(0)), !table.columns.isEmpty else { throw SheetError.reference }
            guard args.count == 2 else { return .range([table.columns.map(SheetValue.text)] + table.rows) }
            let wanted = SheetFunctionGuide.fold(try text(1))
            guard let column = table.columns.firstIndex(where: { SheetFunctionGuide.fold($0) == wanted }) else { throw SheetError.reference }
            return .range(table.rows.isEmpty ? [[.empty]] : table.rows.map { [$0[column]] })

        case "VLOOKUP", "HLOOKUP":
            try need(3...4)
            let table = grid(1), offset = try whole(2) - 1
            let isDown = name == "VLOOKUP"
            let keys = isDown ? table.map { $0[0] } : table[0]
            let near = args.count == 4 ? try isTrue(args[3].single) : false
            guard let found = place(of: try single(0), in: keys, near: near) else { throw SheetError.notAvailable }
            guard offset >= 0, offset < (isDown ? table[0].count : table.count) else { throw SheetError.reference }
            return .value(isDown ? table[found][offset] : table[offset][found])
        case "XLOOKUP":
            try need(3...4)
            let bring = args[2].flat
            guard let found = place(of: try single(0), in: args[1].flat, near: false) else {
                if args.count == 4 { return args[3] }
                throw SheetError.notAvailable
            }
            guard found < bring.count else { throw SheetError.reference }
            return .value(bring[found])
        case "MATCH":
            try need(2...3)
            let near = args.count == 3 ? try number(2) != 0 : false
            guard let found = place(of: try single(0), in: args[1].flat, near: near) else { throw SheetError.notAvailable }
            return result(Double(found + 1))
        case "INDEX":
            try need(2...3)
            let table = grid(0)
            var row = try whole(1) - 1, column = try whole(2, or: 1) - 1
            if args.count == 2, table.count == 1 { (row, column) = (0, row) }
            guard table.indices.contains(row), table[row].indices.contains(column) else { throw SheetError.reference }
            return .value(table[row][column])
        case "LARGE", "SMALL":
            try need(2...2)
            let sorted = try numbers(args[0].flat).sorted(by: name == "LARGE" ? { $0 > $1 } : { $0 < $1 })
            let place = try whole(1) - 1
            guard sorted.indices.contains(place) else { throw SheetError.value }
            return result(sorted[place])
        case "RANK":
            try need(2...3)
            let value = try number(0), all = try numbers(args[1].flat)
            guard all.contains(value) else { throw SheetError.notAvailable }
            let rising = try number(2, or: 0) != 0
            return result(Double(all.count { rising ? $0 < value : $0 > value } + 1))

        case "SUMPRODUCT":
            let lists = args.map(\.flat)
            guard let count = lists.first?.count, lists.allSatisfy({ $0.count == count }) else { throw SheetError.value }
            var sum = 0.0
            for index in 0..<count {
                sum += try lists.reduce(1.0) { product, list in
                    if case .error(let error) = list[index] { throw error }
                    if case .number(let number) = list[index] { return product * number }
                    return 0
                }
            }
            return result(sum)
        case "ROUNDUP", "ROUNDDOWN":
            try need(1...2)
            let scale = pow(10, Double(try whole(1, or: 0)))
            // 1.1 * 10 is 11.000000000000002: without this, rounding up would give 1.2.
            let scaled = ((try number(0)) * scale * 1e6).rounded() / 1e6
            return result(scaled.rounded(name == "ROUNDUP" ? .awayFromZero : .towardZero) / scale)
        case "SIGN": try need(1...1); let value = try number(0); return result(value > 0 ? 1 : value < 0 ? -1 : 0)
        case "EXP": try need(1...1); return result(exp(try number(0)))
        case "LN": try need(1...1); return result(log(try number(0)))
        case "LOG10": try need(1...1); return result(log10(try number(0)))
        case "LOG": try need(1...2); return result(args.count == 1 ? log10(try number(0)) : log(try number(0)) / log(try number(1)))
        case "PI": try need(0...0); return result(.pi)
        case "STDEV", "VAR":
            let values = try numbers(args.flatMap(\.flat))
            guard values.count > 1 else { throw SheetError.divide }
            let mean = values.reduce(0, +) / Double(values.count)
            let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count - 1)
            return result(name == "VAR" ? variance : variance.squareRoot())

        case "TEXTJOIN":
            guard args.count >= 3 else { throw SheetError.value }
            let skips = try isTrue(args[1].single)
            let words = try args.dropFirst(2).flatMap(\.flat).map { value -> String in
                if case .error(let error) = value { throw error }
                return value.text
            }
            return said(words.filter { !skips || !$0.isEmpty }.joined(separator: try text(0)))
        case "PROPER": try need(1...1); return said(try text(0).capitalized)
        case "MID":
            try need(3...3)
            let start = try whole(1), count = try whole(2)
            guard start >= 1, count >= 0 else { throw SheetError.value }
            return said(String(try text(0).dropFirst(start - 1).prefix(count)))
        case "SUBSTITUTE":
            try need(3...3)
            let old = try text(1)
            return said(old.isEmpty ? try text(0) : try text(0).replacingOccurrences(of: old, with: try text(2)))
        case "SEARCH", "FIND":
            try need(2...2)
            let words = try text(1)
            guard let found = words.range(of: try text(0), options: name == "FIND" ? [] : [.caseInsensitive]) else { throw SheetError.value }
            return result(Double(words.distance(from: words.startIndex, to: found.lowerBound) + 1))
        case "REPT":
            try need(2...2)
            let words = try text(0), times = try whole(1)
            guard times >= 0, times * words.count <= 10_000 else { throw SheetError.value }
            return said(String(repeating: words, count: times))
        case "VALUE": try need(1...1); return result(try number(0))

        case "DATE":
            try need(3...3)
            let year = try whole(0), month = try whole(1) - 1, day = try whole(2)
            let years = year + Int((Double(month) / 12).rounded(.down))
            guard let first = SheetDate.serial(year: years, month: ((month % 12) + 12) % 12 + 1, day: 1) else { throw SheetError.value }
            return said(SheetDate.iso(first + day - 1))
        case "YEAR": try need(1...1); return result(Double(SheetDate.parts(try day(0)).year))
        case "MONTH": try need(1...1); return result(Double(SheetDate.parts(try day(0)).month))
        case "DAY": try need(1...1); return result(Double(SheetDate.parts(try day(0)).day))
        case "WEEKDAY": try need(1...2); return result(Double((((try day(0) - 2) % 7) + 7) % 7 + 1))
        case "DAYS": try need(2...2); return result(Double(try day(0) - day(1)))
        case "EDATE", "EOMONTH":
            try need(2...2)
            let start = SheetDate.parts(try day(0))
            let month = start.year * 12 + start.month - 1 + (try whole(1))
            guard let first = SheetDate.serial(year: month / 12, month: month % 12 + 1, day: 1),
                  let after = SheetDate.serial(year: (month + 1) / 12, month: (month + 1) % 12 + 1, day: 1) else { throw SheetError.value }
            return said(SheetDate.iso(name == "EOMONTH" ? after - 1 : min(first + start.day - 1, after - 1)))

        case "PMT", "FV", "PV":
            try need(3...4)
            let rate = try number(0), count = try number(1), amount = try number(2), extra = try number(3, or: 0)
            let growth = pow(1 + rate, count)
            switch name {
            case "PMT": return result(rate == 0 ? -(amount + extra) / count : -(amount * growth + extra) * rate / (growth - 1))
            case "FV": return result(rate == 0 ? -(extra + amount * count) : -(extra * growth + amount * (growth - 1) / rate))
            default: return result(rate == 0 ? -(extra + amount * count) : -(extra + amount * (growth - 1) / rate) / growth)
            }
        default:
            throw SheetError.name
        }
    }
}

/// A database as formulas read it: the names of its columns, and its rows.
public struct SheetTable: Equatable, Sendable {
    public var columns: [String]
    public var rows: [[SheetValue]]

    public init(columns: [String], rows: [[SheetValue]]) {
        self.columns = columns
        self.rows = rows
    }
}

/// Where formulas find the person's databases by name. The app sets it once, as it opens.
public enum SheetTables {
    nonisolated(unsafe) public static var source: ((String) -> SheetTable?)?
}
