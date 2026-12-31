import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftData
import SwiftUI

extension CodeRecipe {
    var name: LocalizedStringKey {
        switch self {
        case .groups: "Where It Goes"
        case .months: "Month by Month"
        case .forecast: "What's Coming"
        case .summary: "Key Figures"
        case .top: "Highest and Lowest"
        case .duplicates: "Find Duplicates"
        case .cross: "Cross Two Columns"
        case .loan: "Loan"
        case .savings: "Savings"
        case .price: "Selling Price"
        case .split: "Split Expenses"
        case .grade: "Grade You Need"
        }
    }

    var purpose: LocalizedStringKey {
        switch self {
        case .groups: "Adds up each group and draws it"
        case .months: "Totals for each month, in a chart"
        case .forecast: "Estimates the next months"
        case .summary: "Average, extremes and what's unusual"
        case .top: "The rows that stand out"
        case .duplicates: "What's written more than once"
        case .cross: "A table of totals, one against the other"
        case .loan: "The monthly payment and the interest"
        case .savings: "How they grow over the years"
        case .price: "From your cost and margin"
        case .split: "Who owes whom"
        case .grade: "To finish the course as you want"
        }
    }

    var glyph: Glyph {
        switch self {
        case .groups: .chartDonut
        case .months: .barChart
        case .forecast: .compass
        case .summary: .sigma
        case .top: .sort
        case .duplicates: .duplicate
        case .cross: .grid
        case .loan: .home
        case .savings: .gift
        case .price: .tag
        case .split: .users
        case .grade: .graduationCap
        }
    }

    var paint: OptionColor {
        switch self {
        case .groups, .price: .orange
        case .months, .loan: .blue
        case .forecast, .grade: .purple
        case .summary, .savings: .green
        case .top: .yellow
        case .duplicates: .pink
        case .cross: .brown
        case .split: .red
        }
    }
}

/// The ready-made functions, to add one to the page. Those over data start with the nearest:
/// that suits them: the page's own, else the latest changed.
struct RecipesSheet: View {
    let editor: PageEditor
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    section("With Your Data", CodeRecipe.allCases.filter(\.usesData), from: 0)
                    section("Calculators", CodeRecipe.allCases.filter { !$0.usesData }, from: 7)
                }
                .padding(Theme.Space.l)
            }
            .background(Theme.page)
            .navigationTitle("Ready-made Functions")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        #if os(macOS)
        .frame(width: 560, height: 620)
        #endif
    }

    private func section(_ title: LocalizedStringKey, _ recipes: [CodeRecipe], from start: Int) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text(title).font(.jfHeading3).foregroundStyle(Theme.ink)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 152), spacing: Theme.Space.m)], spacing: Theme.Space.m) {
                ForEach(Array(recipes.enumerated()), id: \.element) { index, recipe in
                    Button { add(recipe) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            RecipeMark(recipe: recipe, size: 50)
                            Spacer(minLength: 0)
                            Text(recipe.name).font(.system(.headline)).foregroundStyle(Theme.ink)
                            Text(recipe.purpose).font(.system(.footnote)).foregroundStyle(Theme.graphite).fixedSize(horizontal: false, vertical: true)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 128, maxHeight: .infinity, alignment: .topLeading)
                        .padding(14)
                        .jfCard(radius: Theme.Radius.panel)
                        .contentShape(.rect(cornerRadius: Theme.Radius.panel))
                    }
                    .buttonStyle(.pressableCard)
                    .jfArrival(start + index, rise: 10)
                }
            }
        }
    }

    private func add(_ recipe: CodeRecipe) {
        dismiss()
        withAnimation(.snappy) { editor.insertRecipe(recipe, source: CodeRunner.source(for: recipe, in: editor.page)) }
    }
}

#if DEBUG
/// Screenshots: pages with code already in them.
enum CodeDemo {
    static func open(_ list: String, in context: ModelContext, appModel: AppModel) {
        let repository = PageRepository(context: context)
        let page = repository.createPage(title: "Mis cuentas", icon: Glyph.barChart.rawValue)
        var last: Block?
        for name in list.split(separator: ",").map(String.init) {
            if name == "sheet" {
                let block = repository.insertSheet(in: page, after: last)
                repository.setWorkbook(block, Workbook(sheets: [SheetStarter.expenses.sheet()]))
                last = block
                continue
            }
            let text: String
            var state = CodeRunState(source: list.contains("sheet") ? page.title : String(localized: "Example"))
            switch name {
            case "code": text = "// Reparte el sueldo en tres partes\nconst sueldo = entrada(\"Sueldo\", 1500)\nconst ocio = entrada(\"Ocio %\", 30, { min: 0, max: 60 })\n\ncifra(\"Ocio\", sueldo * ocio / 100)\ngrafico(\"rosquilla\", { Vivir: 50, Ocio: ocio, Ahorro: 50 - ocio })"
            case "bad": text = "const total = 5\nmostrar(totl)"
            case "syntax": text = "const a = 1\nconst b = = 2"
            case "loop": text = "while (true) {}"
            case "net": text = "const w = []; try { fetch('https://example.com') } catch (e) { w.push('fetch: ' + e.message) }\nw.push(typeof XMLHttpRequest); w"
            case "sql": text = "SELECT Tipo, SUM(Importe) AS Total\nFROM datos GROUP BY Tipo ORDER BY Total DESC"
            case "py": text = "# Reparte el sueldo\nsueldo = entrada(\"Sueldo\", 1500)\nocio = entrada(\"Ocio %\", 30, min=0, max=60)\n\ncifra(\"Ocio\", sueldo * ocio / 100)\ngrafico(\"rosquilla\", {\"Vivir\": 50, \"Ocio\": ocio, \"Ahorro\": 50 - ocio})\nfor i in range(3):\n    print(\"Mes\", i + 1, sueldo * (i + 1))"
            case "pydf": text = "import pandas as pd\n\ngastos = df()\ntotales = gastos.groupby(\"Tipo\")[\"Importe\"].sum().sort_values(ascending=False)\ngrafico(\"barras\", totales)\ntotales"
            case "pynp": text = "import numpy as np\nx = np.linspace(0, 6.28, 40)\ngrafico(\"linea\", {\"x\": list(x), \"seno\": list(np.sin(x)), \"coseno\": list(np.cos(x))})\ncifra(\"Media\", np.mean(x))"
            case "pybad": text = "total = 5\nprint(\"antes\")\nmostrar(totl)"
            case "pysyn": text = "a = 1\nif a == 1\n    print(a)"
            case "pyloop": text = "while True:\n    pass"
            case "pynet": text = "import js, asyncio\nseen = js.eval(\"self.seen=[]; self.addEventListener('securitypolicyviolation', e => self.seen.push(e.violatedDirective)); self.seen\")\nr = []\nfor name, code in {\"fetch\": \"fetch('http://127.0.0.1:8799/f')\", \"xhr\": \"new Promise((y,n)=>{const x=new XMLHttpRequest(); x.onload=()=>y(1); x.onerror=()=>n('no'); x.open('GET','http://127.0.0.1:8799/x'); x.send()})\", \"ws\": \"new Promise((y,n)=>{const w=new WebSocket('ws://127.0.0.1:8799/w'); w.onopen=()=>y(1); w.onerror=()=>n('no')})\", \"import\": \"import('http://127.0.0.1:8799/i.mjs')\"}.items():\n    try:\n        await asyncio.wait_for(js.eval(code), 2)\n        r.append(name + \" SALE\")\n    except BaseException as e:\n        r.append(name + \" cerrado \" + type(e).__name__)\nprint(r, list(seen))"
            case "empty": text = ""
            case "pyoff": text = "import js\nawait js.fetch(\"https://example.com\")"
            case "pymod": text = "import requests"
            default:
                guard let recipe = CodeRecipe(rawValue: name) else { continue }
                text = recipe.code(spanish: SheetWords.isSpanish)
                state.recipe = name
            }
            let block = repository.insertBlock(in: page, after: last, type: .code, text: text)
            repository.setCodeLanguage(block, name == "sql" ? .sql : name.hasPrefix("py") ? .python : .javascript)
            repository.setCodeRun(block, state)
            last = block
        }
        repository.insertBlock(in: page, after: last)
        appModel.open(page)
    }
}
#endif
