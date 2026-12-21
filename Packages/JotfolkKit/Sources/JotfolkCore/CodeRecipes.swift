import Foundation

/// Ready-made functions: real code with its questions already worked out, so someone who
/// doesn't program chooses their data and sees the answer. The code is there to look at, change
/// and learn from.
public enum CodeRecipe: String, CaseIterable, Sendable, Identifiable {
    case groups, months, forecast, summary, top, duplicates, cross
    case loan, savings, price, split, grade

    public var id: String { rawValue }

    /// Whether it works over the person's own data.
    public var usesData: Bool {
        switch self {
        case .groups, .months, .forecast, .summary, .top, .duplicates, .cross: true
        default: false
        }
    }

    /// Whether a table has the columns it asks for, so what it's first shown over makes sense.
    public func fits(_ table: SheetTable) -> Bool {
        guard usesData, !table.rows.isEmpty else { return false }
        var numbers = 0, dates = 0
        for column in table.columns.indices {
            let cells = table.rows.compactMap { $0.indices.contains(column) && $0[column] != .empty ? $0[column] : nil }
            guard !cells.isEmpty else { continue }
            let most = Double(cells.count) * 0.6
            if Double(cells.count(where: { if case .number = $0 { true } else { false } })) > most {
                numbers += 1
            } else if Double(cells.count(where: { $0.text.wholeMatch(of: /\d{4}-\d{2}-\d{2}.*/) != nil })) > most {
                dates += 1
            }
        }
        switch self {
        case .months, .forecast: return numbers > 0 && dates > 0
        case .duplicates: return true
        default: return numbers > 0
        }
    }

    /// Its code, in the person's words.
    public func code(spanish: Bool) -> String {
        Self.written(template, spanish: spanish)
    }

    /// `{{English|Español}}` marks what changes with the language; the functions have a name
    /// in each.
    static func written(_ template: String, spanish: Bool) -> String {
        var code = template
        while let open = code.range(of: "{{"), let close = code.range(of: "}}", range: open.upperBound..<code.endIndex) {
            let pair = code[open.upperBound..<close.lowerBound].split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            code.replaceSubrange(open.lowerBound..<close.upperBound, with: String(spanish && pair.count > 1 ? pair[1] : pair[0]))
        }
        guard spanish else { return code }
        let names = ["data": "datos", "input": "entrada", "choice": "opcion", "column": "columna", "show": "mostrar", "metric": "cifra", "table": "tabla",
                     "chart": "grafico", "sum": "suma", "average": "media", "median": "mediana", "group": "agrupar", "month": "mes",
                     "nextMonth": "mesSiguiente", "monthName": "nombreMes", "round": "redondear"]
        for (english, spanish) in names {
            code = code.replacingOccurrences(of: "(?<![\\w.])\(english)\\(", with: "\(spanish)(", options: .regularExpression)
        }
        return code
    }

    private var template: String {
        switch self {
        case .groups: """
        // {{Adds up a column for each group.|Suma una columna por cada grupo.}}
        const rows = data()
        const by = column("{{Group by|Agrupar por}}", "{{text|texto}}")
        const what = column("{{Add up|Sumar}}", "{{number|numero}}")

        const totals = [...group(rows, by)]
          .map(([name, items]) => ({ [by]: name, Total: round(sum(items, what)) }))
          .sort((a, b) => b.Total - a.Total)

        metric("Total", sum(rows, what))
        chart("{{donut|rosquilla}}", totals.map(t => [t[by], t.Total]), what)
        table(totals)
        """
        case .months: """
        // {{How much there is each month.|Cuánto hay cada mes.}}
        const day = column("{{Date|Fecha}}", "{{date|fecha}}")
        const what = column("{{Add up|Sumar}}", "{{number|numero}}")
        const rows = data().filter(r => month(r[day]))

        const byMonth = group(rows, r => month(r[day]))
        const known = [...byMonth.keys()].sort()
        const months = []
        for (let m = known[0]; m <= known[known.length - 1]; m = nextMonth(m)) {
          months.push([monthName(m), round(sum(byMonth.get(m) || [], what))])
        }

        metric("Total", sum(rows, what))
        metric("{{Monthly average|Media al mes}}", sum(rows, what) / months.length)
        chart("{{bars|barras}}", months, what)
        table(months.map(([m, t]) => ({ {{Month|Mes}}: m, Total: t })))
        """
        case .forecast: """
        // {{Follows the line of past months to guess the next ones.|Sigue la línea de los meses pasados para estimar los próximos.}}
        const day = column("{{Date|Fecha}}", "{{date|fecha}}")
        const what = column("{{Look at|Mirar}}", "{{number|numero}}")
        const ahead = input("{{Months ahead|Meses por delante}}", 3, { min: 1, max: 12, step: 1 })

        const byMonth = group(data().filter(r => month(r[day])), r => month(r[day]))
        let known = [...byMonth.keys()].sort()
        // {{This month isn't over: it would pull the line down.|Este mes no ha terminado: bajaría la línea.}}
        if (known.length > 3) known = known.filter(m => m < month({{today|hoy}}))

        if (known.length < 3) {
          show("{{Three months of data or more are needed.|Hacen falta al menos tres meses de datos.}}")
        } else {
          const months = []
          for (let m = known[0]; m <= known[known.length - 1]; m = nextMonth(m)) months.push(m)
          const y = months.map(m => sum(byMonth.get(m) || [], what))
          const n = y.length, mx = (n - 1) / 2, my = average(y)
          const slope = sum(y.map((v, i) => (i - mx) * (v - my))) / sum(y.map((v, i) => (i - mx) ** 2))
          const at = i => round(Math.max(my + slope * (i - mx), Math.min(0, ...y)))

          const names = months.map(monthName), next = []
          for (let i = 0; i < ahead; i++) {
            names.push(monthName(nextMonth(months[n - 1], i + 1)))
            next.push(at(n + i))
          }
          metric("{{Next month, about|El mes que viene, unos}}", round(next[0], 0))
          metric("{{Change each month|Cambio al mes}}", round(slope, 0))
          chart("{{line|linea}}", { labels: names, series: {
            "{{So far|Hasta ahora}}": [...y.map(v => round(v)), ...next.map(() => null)],
            "{{Estimate|Estimación}}": [...y.map((v, i) => i === n - 1 ? round(v) : null), ...next],
          } }, what)
          show("{{An estimate from the trend so far, not a promise.|Es una estimación según la tendencia, no una promesa.}}")
        }
        """
        case .summary: """
        // {{The main figures of a column.|Las cifras principales de una columna.}}
        const rows = data()
        const what = column("{{Column|Columna}}", "{{number|numero}}")
        const values = rows.map(r => r[what]).filter(v => typeof v === "number")

        const mean = average(values)
        const spread = Math.sqrt(average(values.map(v => (v - mean) ** 2)))

        metric("Total", sum(values))
        metric("{{Average|Media}}", mean)
        metric("{{Middle value|Mediana}}", median(values))
        metric("{{Lowest|Mínimo}}", values.reduce((a, b) => Math.min(a, b)))
        metric("{{Highest|Máximo}}", values.reduce((a, b) => Math.max(a, b)))
        metric("{{Usual spread|Variación típica}}", spread)

        const odd = rows.filter(r => typeof r[what] === "number" && Math.abs(r[what] - mean) > 2 * spread)
        if (odd.length) table(odd, "{{Out of the ordinary|Fuera de lo normal}}")
        else show("{{Nothing stands out: all of it is within the usual.|Nada llama la atención: todo entra en lo normal.}}")
        """
        case .top: """
        // {{The rows with the highest or lowest value.|Las filas con el valor más alto o más bajo.}}
        const what = column("{{Look at|Mirar}}", "{{number|numero}}")
        const order = choice("{{Show the|Ver las}}", ["{{Highest|Más altas}}", "{{Lowest|Más bajas}}"])
        const many = input("{{How many|Cuántas}}", 5, { min: 1, max: 50, step: 1 })

        const sign = order === "{{Highest|Más altas}}" ? -1 : 1
        const rows = data().filter(r => typeof r[what] === "number").sort((a, b) => sign * (a[what] - b[what]))
        table(rows.slice(0, many))
        """
        case .duplicates: """
        // {{Finds what is written more than once, whatever its capitals, accents or spaces.|Encuentra lo que está repetido, sin importar mayúsculas, tildes ni espacios.}}
        const rows = data()
        const by = choice("{{Compare|Comparar}}", ["{{The whole row|La fila entera}}", ...Object.keys(rows[0] || {})])
        const clean = v => String(v ?? "").normalize("NFD").replace(/[\\u0300-\\u036f]/g, "").toLowerCase().replace(/\\s+/g, " ").trim()

        const key = r => by === "{{The whole row|La fila entera}}" ? Object.values(r).map(clean).join(" | ") : clean(r[by])
        const repeated = [...group(rows.filter(r => key(r)), key).values()].filter(items => items.length > 1)

        metric("{{Rows|Filas}}", rows.length)
        metric("{{Extra copies|Copias de más}}", repeated.reduce((n, items) => n + items.length - 1, 0))
        if (repeated.length) table(repeated.flat(), "{{Repeated|Repetidas}}")
        else show("{{Nothing is repeated.|No hay nada repetido.}}")
        """
        case .cross: """
        // {{Crosses two columns and adds up a third.|Cruza dos columnas y suma una tercera.}}
        const rows = data()
        const down = column("{{Rows|Filas}}", "{{text|texto}}")
        const others = Object.keys(rows[0] || {}).filter(c => c !== down)
        const dates = others.filter(c => rows.some(r => month(r[c])))
        const across = choice("{{Columns|Columnas}}", others, dates[0])
        const what = column("{{Add up|Sumar}}", "{{number|numero}}")

        const side = r => month(r[across]) || String(r[across] ?? "–")
        const heads = [...new Set(rows.map(side))].sort().slice(-12)
        table([...group(rows, down)].map(([name, items]) => {
          const line = { [down]: name }
          for (const h of heads) line[month(h) === h ? monthName(h) : h] = round(sum(items.filter(r => side(r) === h), what))
          line.Total = round(sum(items, what))
          return line
        }))
        """
        case .loan: """
        // {{What a loan costs, with the same payment every month.|Lo que cuesta un préstamo, con la misma cuota cada mes.}}
        const amount = input("{{Amount|Importe}}", 150000, { min: 0, step: 1000 })
        const interest = input("{{Yearly interest %|Interés anual %}}", 3, { min: 0, max: 30, step: 0.1 })
        const years = input("{{Years|Años}}", 25, { min: 1, max: 50, step: 1 })

        const n = Math.round(years * 12), i = interest / 100 / 12
        const pay = i ? amount * i / (1 - (1 + i) ** -n) : amount / n

        metric("{{Each month|Cada mes}}", pay)
        metric("{{Interest in all|Intereses en total}}", pay * n - amount)
        metric("{{Paid in all|Pagado en total}}", pay * n)

        const left = []
        let debt = amount
        for (let m = 1; m <= n; m++) {
          debt = debt * (1 + i) - pay
          if (m % 12 === 0 || m === n) left.push(["{{Year|Año}} " + Math.ceil(m / 12), round(Math.max(debt, 0))])
        }
        chart("area", left, "{{Still owed|Lo que queda por pagar}}")
        """
        case .savings: """
        // {{How savings grow, putting something in every month.|Cómo crecen tus ahorros aportando algo cada mes.}}
        const start = input("{{You have|Tienes}}", 1000, { min: 0, step: 100 })
        const monthly = input("{{You add each month|Pones cada mes}}", 150, { min: 0, step: 10 })
        const yearly = input("{{Yearly return %|Rendimiento anual %}}", 3, { min: -20, max: 30, step: 0.1 })
        const years = input("{{Years|Años}}", 10, { min: 1, max: 60, step: 1 })

        const i = (1 + yearly / 100) ** (1 / 12) - 1
        const names = [], put = [], grown = []
        let total = start
        for (let m = 1; m <= years * 12; m++) {
          total = total * (1 + i) + monthly
          if (m % 12 === 0) { names.push("{{Year|Año}} " + m / 12); put.push(start + monthly * m); grown.push(round(total)) }
        }
        metric("{{You would have|Tendrías}}", total)
        metric("{{You put in|Habrías puesto}}", start + monthly * years * 12)
        metric("{{It earned|Habría ganado}}", total - start - monthly * years * 12)
        chart("area", { labels: names, series: { "{{With the return|Con el rendimiento}}": grown, "{{What you put in|Lo que pones}}": put } })
        show("{{Always at the same return, before taxes. Real life goes up and down.|Siempre con el mismo rendimiento y sin impuestos. En la vida real sube y baja.}}")
        """
        case .price: """
        // {{The price to sell at, from the cost and the margin.|El precio de venta, a partir del coste y el margen.}}
        const cost = input("{{It costs you|Te cuesta}}", 12, { min: 0, step: 0.5 })
        const margin = input("{{Margin on the price %|Margen sobre el precio %}}", 40, { min: 0, max: 95, step: 1 })
        const tax = input("{{Sales tax %|IVA %}}", 21, { min: 0, max: 50, step: 1 })
        const units = input("{{Units a month|Unidades al mes}}", 50, { min: 0, step: 1 })

        const price = cost / (1 - margin / 100)
        metric("{{Final price|Precio final}}", price * (1 + tax / 100))
        metric("{{Before tax|Sin IVA}}", price)
        metric("{{You earn on each|Ganas por unidad}}", price - cost)
        metric("{{You earn a month|Ganas al mes}}", (price - cost) * units)
        """
        case .split: """
        // {{Splits a bill so everyone pays the same: who owes whom.|Reparte los gastos para que todos paguen lo mismo: quién debe a quién.}}
        const names = input("{{People|Personas}}", "Ana, Luis, Marta").split(",").map(n => n.trim()).filter(Boolean)
        const paid = names.map(n => input(n + "{{ paid| ha pagado}}", 0, { min: 0, step: 1 }))

        const each = sum(paid) / names.length
        metric("Total", sum(paid))
        metric("{{Each one|Cada persona}}", each)

        const balance = names.map((name, k) => ({ name, left: round(paid[k] - each) }))
        const owes = balance.filter(b => b.left < 0), gets = balance.filter(b => b.left > 0), moves = []
        for (const o of owes) for (const g of gets) {
          const x = Math.min(-o.left, g.left)
          if (x > 0.009) { moves.push({ "{{Pays|Paga}}": o.name, "{{To|A}}": g.name, "{{Amount|Importe}}": round(x) }); o.left += x; g.left -= x }
        }
        if (moves.length) table(moves)
        else show("{{You’re even.|Estáis en paz.}}")
        """
        case .grade: """
        // {{The mark you need in what's left of a course.|La nota que necesitas en lo que queda de curso.}}
        const now = input("{{Your average so far|Tu media hasta ahora}}", 6, { min: 0, max: 100, step: 0.1 })
        const done = input("{{How much of the course counts so far %|Cuánto del curso llevas evaluado %}}", 60, { min: 0, max: 99, step: 1 })
        const goal = input("{{You want to finish with|Quieres acabar con}}", 7, { min: 0, max: 100, step: 0.1 })
        const top = input("{{Highest possible mark|Nota máxima}}", 10, { min: 1, max: 100, step: 1 })

        const need = (goal - now * done / 100) / (1 - done / 100)
        metric("{{You need|Necesitas}}", Math.max(need, 0))
        if (need > top) show("{{It can't be reached any more. The most you can finish with is|Ya no se puede alcanzar. Lo máximo con lo que puedes acabar es}} " + round(now * done / 100 + top * (1 - done / 100)))
        else if (need <= 0) show("{{You already have it.|Ya lo tienes.}}")
        else show("{{Out of|Sobre}} " + top + ".")
        """
        }
    }
}
