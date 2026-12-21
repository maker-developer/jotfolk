"""What Python in a note can call, in English and in Spanish, and how what it gives is told to Jotfolk."""
import ast, builtins, datetime, json, math, re, sys, unicodedata
from pyodide.code import eval_code_async, find_imports

FILE = "note.py"
MAX = 200


class Told(Exception):
    """A mistake explained in the person's own words."""


def _fold(s):
    return "".join(c for c in unicodedata.normalize("NFD", str(s)) if not unicodedata.combining(c)).lower().strip()


def _uses_frames(code):
    return re.search(r"\bdf\s*\(", code) is not None


def needs(text):
    code = json.loads(text)["code"]
    try:
        found = {n.split(".")[0] for n in find_imports(code)}
    except SyntaxError:
        found = set()
    out = [n for n in ("numpy", "pandas") if n in found]
    if _uses_frames(code) and "pandas" not in out:
        out.append("pandas")
    return [n for n in out if n not in sys.modules]


def prepare(text):
    """Imports the big ones before the clock starts."""
    code = json.loads(text)["code"]
    for name in ("numpy", "pandas"):
        if re.search(r"\b(import|from)\s+" + name, code) or (name == "pandas" and _uses_frames(code)):
            try:
                __import__(name)
            except ImportError:
                pass


class Rows(list):
    """The rows of some data, each a dict, with the names of its columns."""
    columns = ()


class _Out:
    encoding = "utf-8"

    def __init__(self, note):
        self.note = note

    def write(self, s):
        self.note.said.append(str(s))
        return len(s)

    def flush(self):
        pass

    def isatty(self):
        return False


class Note:
    def __init__(self, job):
        self.job, self.outputs, self.inputs, self.said, self.made = job, [], [], [], {}

    def t(self, en, es):
        return es if self.job["spanish"] else en

    def fail(self, en, es):
        raise Told(self.t(en, es))

    # ---- What it shows

    def put(self, **o):
        self.speak()
        if len(self.outputs) < 40:
            self.outputs.append({k: v for k, v in o.items() if v is not None})

    def speak(self):
        text, self.said = "".join(self.said).rstrip("\n"), []
        if text and len(self.outputs) < 40:
            self.outputs.append({"kind": "text", "text": text[:4000]})

    def plain(self, v):
        if v is None or isinstance(v, (bool, str)):
            return v[:2000] if isinstance(v, str) else v
        if hasattr(v, "item") and not isinstance(v, (list, dict)) and getattr(v, "ndim", 0) == 0:
            try:
                v = v.item()
            except Exception:
                pass
        if isinstance(v, bool):
            return v
        if isinstance(v, (int, float)):
            try:
                v = float(v) if isinstance(v, float) or abs(v) > 2 ** 53 else v
                return v if math.isfinite(v) else None
            except OverflowError:
                return str(v)[:2000]
        if isinstance(v, datetime.datetime):
            if v != v:
                return None
            return v.strftime("%Y-%m-%d") if (v.hour, v.minute, v.second) == (0, 0, 0) else v.strftime("%Y-%m-%d %H:%M")
        if isinstance(v, datetime.date):
            return v.isoformat()
        text = str(v)
        return None if text in ("NaT", "<NA>", "nan") else text[:2000]

    def rows(self, v):
        """Columns and rows of anything table-like, or None."""
        kind = type(v).__module__.split(".")[0]
        if kind == "pandas":
            if type(v).__name__ in ("Series", "Index"):
                v = v.to_frame(name=str(v.name) if v.name is not None else self.t("Value", "Valor"))
            if type(v).__name__ != "DataFrame":
                return None
            import pandas as pd
            if not (isinstance(v.index, pd.RangeIndex) or (v.index.name is None and v.index.dtype.kind in "iu")):
                names = [str(n) if n is not None else self.t("Name", "Nombre") for n in v.index.names]
                v = v.copy()
                v.columns = [" ".join(map(str, c)) if isinstance(c, tuple) else str(c) for c in v.columns]
                index = v.index.to_frame(index=False)
                index.columns = names
                v = pd.concat([index, v.reset_index(drop=True)], axis=1)
            columns = [" ".join(map(str, c)) if isinstance(c, tuple) else str(c) for c in v.columns]
            return columns, [list(r) for r in v.head(MAX).itertuples(index=False, name=None)], len(v)
        if kind == "numpy" and getattr(v, "ndim", 0) in (1, 2):
            v = v.tolist()
        if isinstance(v, dict):
            v = [[k, x] for k, x in v.items()]
            return [self.t("Name", "Nombre"), self.t("Value", "Valor")], v[:MAX], len(v)
        if not isinstance(v, (list, tuple)) or not v:
            return None
        if all(isinstance(r, dict) for r in v):
            columns = list(getattr(v, "columns", ())) or list(dict.fromkeys(k for r in v[:MAX] for k in r))
            return [str(c) for c in columns], [[r.get(c) for c in columns] for r in v[:MAX]], len(v)
        if all(isinstance(r, (list, tuple)) for r in v):
            wide = max(len(r) for r in v)
            if not wide:
                return None
            columns = [self.t("Name", "Nombre")] + [self.t("Value", "Valor") + (f" {i}" if i > 1 else "") for i in range(1, wide)]
            return columns, [list(r) + [None] * (wide - len(r)) for r in v[:MAX]], len(v)
        return [self.t("Value", "Valor")], [[r] for r in v[:MAX]], len(v)

    def table(self, rows, title=None):
        found = self.rows(rows)
        if not found:
            return self.show(rows)
        columns, body, count = found
        self.put(kind="table", title=title and str(title), columns=columns[:20],
                 rows=[[self.plain(x) for x in r[:20]] for r in body], more=count - MAX if count > MAX else None)

    def show(self, *args):
        if len(args) == 1:
            v = args[0]
            kind = type(v).__module__.split(".")[0]
            if (kind == "pandas" and type(v).__name__ in ("DataFrame", "Series")) or (isinstance(v, (list, tuple)) and v and all(isinstance(r, dict) for r in v)):
                return self.table(v)
        self.put(kind="text", text=" ".join(a if isinstance(a, str) else str(a) for a in args)[:4000])

    def metric(self, name, value):
        self.put(kind="metric", title=str(name), value=self.plain(value))

    charts = {"bars": "bars", "barras": "bars", "bar": "bars", "line": "line", "linea": "line", "area": "area",
              "donut": "donut", "rosquilla": "donut", "pie": "donut", "tarta": "donut"}

    def chart(self, kind, values, title=None):
        k = self.charts.get(_fold(kind))
        if not k:
            self.fail("A chart is bars, line, area or donut.", "Un gráfico es barras, linea, area o rosquilla.")

        def number(v):
            v = self.plain(v)
            return v if isinstance(v, (int, float)) and not isinstance(v, bool) else None

        def word(v):
            v = self.plain(v)
            return "" if v is None else format(v, ".4g") if isinstance(v, float) and abs(v) < 1e4 else str(v)
        if isinstance(values, dict) and values and all(isinstance(v, (list, tuple)) for v in values.values()):
            columns = [str(c) for c in values]
            count = max(len(v) for v in values.values())
            body = [[v[i] if i < len(v) else None for v in values.values()] for i in range(min(count, MAX))]
        else:
            found = self.rows(values)
            if not found:
                self.fail("There’s nothing to draw.", "No hay nada que dibujar.")
            columns, body, _ = found
        numeric = [i for i in range(len(columns)) if any(number(r[i]) is not None for r in body) and not any(isinstance(self.plain(r[i]), str) for r in body)]
        words = [i for i in range(len(columns)) if i not in numeric]
        # Years or steps first, then what's measured.
        if not words and len(numeric) > 1:
            words, numeric = numeric[:1], numeric[1:]
        if not numeric:
            self.fail("A chart needs numbers.", "Un gráfico necesita números.")
        labels = [word(r[words[0]]) if words else str(i + 1) for i, r in enumerate(body)]
        self.put(kind="chart", chart=k, title=title and str(title), labels=labels,
                 series=[{"name": columns[i] if len(numeric) > 1 else "", "values": [number(r[i]) for r in body]} for i in numeric[:8]])

    # ---- Data

    def data(self, name=None):
        tables = self.job["tables"]
        if not name:
            name = self.job.get("source")
            if not name:
                self.fail("Choose the data to use, above.", "Elige arriba los datos que quieres usar.")
        key = next((k for k in tables if _fold(k) == _fold(name)), None)
        if key is None:
            known = ", ".join(self.job["names"][:8])
            self.fail(f"There’s no data called “{name}”." + (f" You have: {known}" if known else ""),
                      f"No hay datos que se llamen «{name}»." + (f" Tienes: {known}" if known else ""))
        if key not in self.made:
            t = tables[key]
            rows = Rows(dict(zip(t["columns"], list(r) + [None] * (len(t["columns"]) - len(r)))) for r in t["rows"])
            rows.columns = list(t["columns"])
            self.made[key] = rows
        return self.made[key]

    def df(self, name=None):
        import pandas as pd
        rows = self.data(name)
        frame = pd.DataFrame(list(rows), columns=list(rows.columns))
        for c in frame.columns:
            if self.kind(rows, c) == "date":
                frame[c] = pd.to_datetime(frame[c], errors="coerce")
        return frame

    def kind(self, rows, c):
        values = [r.get(c) for r in rows if r.get(c) not in (None, "")]
        if not values:
            return "empty"
        n = sum(1 for v in values if isinstance(v, (int, float)) and not isinstance(v, bool))
        d = sum(1 for v in values if isinstance(v, str) and re.match(r"\d{4}-\d{2}-\d{2}", v))
        return "number" if n / len(values) > 0.6 else "date" if d / len(values) > 0.6 else "text"

    # ---- What it asks for

    def ask(self, i, valid):
        for old in self.inputs:
            if old["name"] == i["name"]:
                return old["value"]
        given = self.job["inputs"].get(i["name"])
        if given is not None and valid(given):
            i["value"] = given
        self.inputs.append({k: v for k, v in i.items() if v is not None})
        return i["value"]

    def input(self, name="", value=None, min=None, max=None, step=None):
        name = str(name).strip().rstrip(":").strip() or self.t("Value", "Valor")
        if isinstance(value, bool):
            return self.ask({"name": name, "kind": "toggle", "value": value}, lambda g: isinstance(g, bool))
        if isinstance(value, (int, float)):
            v = self.ask({"name": name, "kind": "number", "value": value, "min": min, "max": max, "step": step}, lambda g: isinstance(g, (int, float)) and not isinstance(g, bool))
            v = v if min is None or v >= min else min
            v = v if max is None or v <= max else max
            return int(v) if isinstance(value, int) and float(v).is_integer() else v
        v = self.ask({"name": name, "kind": "text", "value": "" if value is None else str(value)}, lambda g: isinstance(g, str))
        # Python's own input() waits for an answer; here it's written above and it runs again.
        if value is None and not v.strip():
            self.fail(f"Write “{name}” above to go on.", f"Escribe «{name}» arriba para seguir.")
        return v

    def choice(self, name, options, value=None):
        options = [str(o) for o in options]
        if not options:
            self.fail(f"“{name}” has nothing to choose from.", f"«{name}» no tiene nada entre lo que elegir.")
        first = str(value) if value is not None and str(value) in options else options[0]
        return self.ask({"name": str(name), "kind": "choice", "value": first, "options": options[:60]}, lambda g: g in options)

    likely = {"number": r"precio|importe|total|coste|costo|cantidad|valor|gasto|price|amount|cost|value|spent",
              "text": r"tipo|categor|clase|estado|kind|type|status|group|grupo", "date": r"fecha|dia|date|day"}

    def column(self, name, kind="text", rows=None):
        rows = self.data() if rows is None else rows
        kind = {"number": "number", "numero": "number", "date": "date", "fecha": "date"}.get(_fold(kind), "text")
        columns = list(getattr(rows, "columns", ())) or list(rows[0] if rows else ())
        fits = [c for c in columns if self.kind(rows, c) == kind] or (columns if kind == "text" else [])
        if not fits and kind == "date":
            self.fail("This data has no column of dates.", "Estos datos no tienen ninguna columna de fechas.")
        if not fits:
            self.fail("This data has no column of numbers.", "Estos datos no tienen ninguna columna de números.")
        best = next((c for c in fits if re.search(self.likely[kind], _fold(c))), fits[-1] if kind != "text" else fits[0])
        return self.choice(name, fits, best)

    # ---- Helpers

    def numbers(self, values, c=None):
        out = [self.plain(v if c is None else v.get(c)) for v in values]
        return [v for v in out if isinstance(v, (int, float)) and not isinstance(v, bool)]

    def sum(self, values, c=0):
        if isinstance(c, str):
            return builtins.sum(self.numbers(values, c))
        return builtins.sum(values, c)

    def average(self, values, c=None):
        n = self.numbers(values, c)
        return builtins.sum(n) / len(n) if n else None

    def median(self, values, c=None):
        n = sorted(self.numbers(values, c))
        m = len(n) // 2
        return None if not n else n[m] if len(n) % 2 else (n[m - 1] + n[m]) / 2

    def group(self, rows, by):
        out = {}
        for r in rows:
            k = by(r) if callable(by) else r.get(by)
            out.setdefault(self.t("Blank", "Sin rellenar") if k in (None, "") else str(k), []).append(r)
        return out

    @staticmethod
    def month(v):
        v = v if isinstance(v, str) else v.isoformat() if hasattr(v, "isoformat") else ""
        return v[:7] if re.match(r"\d{4}-\d{2}", v) else None

    def names(self):
        today = datetime.date.fromisoformat(self.job["today"])
        return {"data": self.data, "datos": self.data, "df": self.df, "input": self.input, "entrada": self.input,
                "choice": self.choice, "opcion": self.choice, "opción": self.choice, "column": self.column, "columna": self.column,
                "show": self.show, "mostrar": self.show, "metric": self.metric, "cifra": self.metric, "table": self.table, "tabla": self.table,
                "chart": self.chart, "grafico": self.chart, "gráfico": self.chart, "sum": self.sum, "suma": self.sum,
                "average": self.average, "media": self.average, "median": self.median, "mediana": self.median,
                "group": self.group, "agrupar": self.group, "month": self.month, "mes": self.month, "redondear": round,
                "today": today, "hoy": today}

    # ---- What went wrong, in plain words

    def explain(self, e):
        line, at = None, e.__traceback__
        while at:
            if at.tb_frame.f_code.co_filename == FILE:
                line = at.tb_lineno
            at = at.tb_next
        said = str(e)
        if isinstance(e, Told):
            return said, line
        if isinstance(e, (IndentationError, TabError)):
            return self.t("The spaces at the start of this line don’t match. ", "Los espacios al empezar esta línea no cuadran. ") + f"({e.msg})", e.lineno
        if isinstance(e, SyntaxError):
            return self.t("This isn’t written right. Check its brackets, colons and quotes. ", "Esto no está bien escrito. Revisa paréntesis, dos puntos y comillas. ") + f"({e.msg})", e.lineno
        if isinstance(e, NameError) and getattr(e, "name", None):
            return self.t(f"I don’t know what “{e.name}” is.", f"No sé qué es «{e.name}»."), line
        if isinstance(e, ModuleNotFoundError):
            return self.t(f"“{e.name}” isn’t in Jotfolk. You can use numpy, pandas and what comes with Python.", f"«{e.name}» no está en Jotfolk. Puedes usar numpy, pandas y lo que trae Python."), line
        if "jotfolk-offline" in said:
            return self.t("Code in Jotfolk doesn’t go on the internet.", "El código de Jotfolk no sale a internet."), line
        if isinstance(e, KeyError):
            return self.t(f"There’s nothing called {said} here.", f"Aquí no hay nada que se llame {said}."), line
        if isinstance(e, ZeroDivisionError):
            return self.t("Something is divided by zero.", "Algo se está dividiendo entre cero."), line
        if isinstance(e, RecursionError):
            return self.t("A function calls itself without end.", "Una función se llama a sí misma sin fin."), line
        return f"{type(e).__name__}: {said}" if said else type(e).__name__, line


async def run(text):
    note = Note(json.loads(text))
    code = note.job["code"]
    out, sys.stdout, sys.stderr = (sys.stdout, sys.stderr), _Out(note), _Out(note)
    try:
        space = {"__name__": "__main__", **note.names()}
        value = await eval_code_async(code, space, filename=FILE)
        note.speak()
        # The last line answers, as in a notebook.
        if value is not None and not callable(value):
            note.table(value) if note.rows(value) else note.show(value)
    except SystemExit:
        note.speak()
    except BaseException as e:
        note.speak()
        words, line = note.explain(e)
        note.outputs = note.outputs[:39]
        if line is not None and not 0 < line <= code.count("\n") + 1:
            line = None
        note.put(kind="error", text=words[:1000], line=line)
    finally:
        sys.stdout, sys.stderr = out
    return json.dumps({"outputs": note.outputs, "inputs": note.inputs}, allow_nan=False)
