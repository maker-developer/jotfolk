import Foundation

/// What JavaScript in a note can call, in English and in Spanish: `data`, `input`, `column`,
/// `choice`, `show`, `metric`, `table`, `chart` and a few helpers. `__run(job)` runs a `CodeJob`
/// (as JSON) and answers a `CodeResult` without its date (as JSON).
public enum CodePrelude {
    public static let script = #"""
    var __run = (function () {
      'use strict';
      var G = globalThis;
      var read = G.importScripts ? G.importScripts.bind(G) : null, URL = G.URL, Blob = G.Blob;
      // Nothing gets out: the page that holds this has no network either.
      ['fetch', 'XMLHttpRequest', 'WebSocket', 'EventSource', 'WebTransport', 'importScripts', 'BroadcastChannel', 'indexedDB', 'caches', 'Worker'].forEach(function (k) {
        try { Object.defineProperty(G, k, { value: undefined, configurable: false }); } catch (e) { try { G[k] = undefined; } catch (e2) {} }
      });
      var stringify = JSON.stringify, parse = JSON.parse, geval = G.eval;

      return function (text, done) {
        var job = parse(text), outputs = [], inputs = [], T = function (en, es) { return job.spanish ? es : en; };
        var MAX = 200;
        function put(o) { if (outputs.length < 40) outputs.push(o); }
        function fold(s) { return String(s).normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().trim(); }
        function plain(v) {
          if (v === null || v === undefined) return null;
          if (typeof v === 'number') return isFinite(v) ? v : null;
          if (typeof v === 'string') return v.slice(0, 2000);
          if (typeof v === 'boolean') return v;
          if (v instanceof Date) return isNaN(v) ? null : v.getFullYear() + '-' + two(v.getMonth() + 1) + '-' + two(v.getDate());
          return words(v).slice(0, 2000);
        }
        function two(n) { return (n < 10 ? '0' : '') + n; }
        function words(v) {
          if (typeof v === 'string') return v;
          if (v instanceof Error) return v.message;
          if (typeof v === 'object' && v !== null && !(v instanceof Date)) { try { return stringify(v, null, 1).replace(/\n\s*/g, ' '); } catch (e) { return String(v); } }
          if (v instanceof Date) return plain(v) || '';
          return String(v);
        }
        function fail(en, es) { var e = new Error(T(en, es)); e.told = true; throw e; }

        // ---- Data
        var made = {};
        function data(name) {
          if (name === undefined || name === null || name === '') {
            name = job.source;
            if (!name) fail('Choose the data to use, above.', 'Elige arriba los datos que quieres usar.');
          }
          var key = Object.keys(job.tables).find(function (k) { return fold(k) === fold(name); });
          if (!key) {
            var known = job.names.slice(0, 8).join(', ');
            fail('There’s no data called “' + name + '”.' + (known ? ' You have: ' + known : ''), 'No hay datos que se llamen «' + name + '».' + (known ? ' Tienes: ' + known : ''));
          }
          if (made[key]) return made[key];
          var t = job.tables[key];
          var rows = t.rows.map(function (r) { var o = {}; t.columns.forEach(function (c, i) { o[c] = r[i] === undefined ? null : r[i]; }); return o; });
          Object.defineProperty(rows, 'columns', { value: t.columns.slice() });
          return (made[key] = rows);
        }
        function columnsOf(rows) {
          if (rows.columns) return rows.columns;
          var seen = [];
          rows.slice(0, 200).forEach(function (r) { Object.keys(r || {}).forEach(function (k) { if (seen.indexOf(k) < 0) seen.push(k); }); });
          return seen;
        }
        function kindOf(rows, c) {
          var n = 0, d = 0, all = 0;
          rows.forEach(function (r) { var v = r[c]; if (v === null || v === undefined || v === '') return; all++; if (typeof v === 'number') n++; else if (/^\d{4}-\d{2}-\d{2}/.test(v)) d++; });
          return !all ? 'empty' : n / all > 0.6 ? 'number' : d / all > 0.6 ? 'date' : 'text';
        }

        // ---- What it asks for
        function ask(i, valid) {
          var old = inputs.find(function (x) { return x.name === i.name; });
          if (old) return old.value;
          var given = job.inputs[i.name];
          if (given !== undefined && given !== null && valid(given)) i.value = given;
          inputs.push(i);
          return i.value;
        }
        function input(name, value, o) {
          o = o || {}; name = String(name);
          if (typeof value === 'number') {
            var v = ask({ name: name, kind: 'number', value: value, min: o.min, max: o.max, step: o.step || o.paso }, function (g) { return typeof g === 'number'; });
            if (typeof o.min === 'number' && v < o.min) v = o.min;
            if (typeof o.max === 'number' && v > o.max) v = o.max;
            return v;
          }
          if (typeof value === 'boolean') return ask({ name: name, kind: 'toggle', value: value }, function (g) { return typeof g === 'boolean'; });
          return ask({ name: name, kind: 'text', value: value === undefined ? '' : String(value) }, function (g) { return typeof g === 'string'; });
        }
        function choice(name, options, value) {
          options = options.map(String);
          if (!options.length) fail('“' + name + '” has nothing to choose from.', '«' + name + '» no tiene nada entre lo que elegir.');
          return ask({ name: String(name), kind: 'choice', value: value !== undefined && options.indexOf(String(value)) >= 0 ? String(value) : options[0], options: options.slice(0, 60) }, function (g) { return options.indexOf(g) >= 0; });
        }
        var kinds = { number: 'number', numero: 'number', date: 'date', fecha: 'date', text: 'text', texto: 'text' };
        var likely = { number: /precio|importe|total|coste|costo|cantidad|valor|gasto|price|amount|cost|value|spent/, text: /tipo|categor|clase|estado|kind|type|status|group|grupo/, date: /fecha|dia|date|day/ };
        function column(name, kind, rows) {
          rows = rows || data();
          kind = kinds[fold(kind || 'text')] || 'text';
          var fits = columnsOf(rows).filter(function (c) { return kindOf(rows, c) === kind; });
          if (!fits.length && kind === 'text') fits = columnsOf(rows).slice();
          if (!fits.length) kind === 'date'
            ? fail('This data has no column of dates.', 'Estos datos no tienen ninguna columna de fechas.')
            : fail('This data has no column of numbers.', 'Estos datos no tienen ninguna columna de números.');
          var best = fits.find(function (c) { return likely[kind].test(fold(c)); });
          if (!best && kind === 'text') {
            // The one whose values repeat most makes the best groups.
            var few = fits.map(function (c) { return [c, new Set(rows.map(function (r) { return r[c]; })).size]; }).filter(function (p) { return p[1] > 1; }).sort(function (a, b) { return a[1] - b[1]; });
            best = few.length ? few[0][0] : fits[0];
          }
          return choice(name, fits, best || fits[fits.length - 1]);
        }

        // ---- What it shows
        function show() {
          var args = Array.prototype.slice.call(arguments);
          if (args.length === 1 && Array.isArray(args[0]) && args[0].length && typeof args[0][0] === 'object' && args[0][0] !== null) return table(args[0]);
          put({ kind: 'text', text: args.map(words).join(' ').slice(0, 4000) });
        }
        function metric(name, value) { put({ kind: 'metric', title: String(name), value: plain(value) }); }
        function table(rows, title) {
          if (rows && !Array.isArray(rows) && typeof rows === 'object') rows = Object.keys(rows).map(function (k) { return [k, rows[k]]; });
          if (!Array.isArray(rows)) return show(rows);
          var columns, body;
          if (Array.isArray(rows[0])) { columns = rows[0].map(function (_, i) { return i ? T('Value', 'Valor') + (i > 1 ? ' ' + i : '') : T('Name', 'Nombre'); }); body = rows; }
          else { columns = columnsOf(rows); body = null; }
          columns = columns.slice(0, 20);
          var out = rows.slice(0, MAX).map(function (r) { return columns.map(function (c, i) { return plain(body ? r[i] : (r === null || typeof r !== 'object') ? (i ? null : r) : r[c]); }); });
          put({ kind: 'table', title: title ? String(title) : undefined, columns: columns.map(String), rows: out, more: rows.length > MAX ? rows.length - MAX : undefined });
        }
        var charts = { bars: 'bars', barras: 'bars', bar: 'bars', line: 'line', linea: 'line', area: 'area', donut: 'donut', rosquilla: 'donut', pie: 'donut', tarta: 'donut' };
        function chart(kind, values, title) {
          var k = charts[fold(kind)];
          if (!k) fail('A chart is bars, line, area or donut.', 'Un gráfico es barras, linea, area o rosquilla.');
          var labels = [], series = [];
          function number(v) { return typeof v === 'number' && isFinite(v) ? v : null; }
          if (Array.isArray(values)) {
            if (values.length && typeof values[0] === 'object' && !Array.isArray(values[0]) && values[0] !== null) {
              var cs = columnsOf(values), names = cs.filter(function (c) { return kindOf(values, c) === 'number'; }), word = cs.find(function (c) { return names.indexOf(c) < 0; });
              labels = values.map(function (r, i) { return word ? words(r[word]) : String(i + 1); });
              series = names.map(function (c) { return { name: String(c), values: values.map(function (r) { return number(r[c]); }) }; });
            } else if (Array.isArray(values[0])) {
              labels = values.map(function (p) { return words(p[0]); });
              for (var i = 1; i < values[0].length; i++) (function (i) { series.push({ name: '', values: values.map(function (p) { return number(p[i]); }) }); })(i);
            } else { labels = values.map(function (_, i) { return String(i + 1); }); series = [{ name: '', values: values.map(number) }]; }
          } else if (values && values.labels) {
            labels = values.labels.map(words);
            series = Object.keys(values.series || {}).map(function (n) { return { name: n, values: values.series[n].map(number) }; });
          } else { labels = Object.keys(values || {}); series = [{ name: '', values: labels.map(function (l) { return number(values[l]); }) }]; }
          put({ kind: 'chart', chart: k, title: title ? String(title) : undefined, labels: labels.slice(0, MAX), series: series.slice(0, 8).map(function (s) { return { name: s.name, values: s.values.slice(0, MAX) }; }) });
        }

        // ---- Helpers
        function numbers(list, c) { return list.map(function (x) { return c === undefined ? x : x[c]; }).filter(function (x) { return typeof x === 'number' && isFinite(x); }); }
        function sum(list, c) { return numbers(list, c).reduce(function (a, b) { return a + b; }, 0); }
        function average(list, c) { var n = numbers(list, c); return n.length ? sum(n) / n.length : null; }
        function median(list, c) { var n = numbers(list, c).sort(function (a, b) { return a - b; }), m = n.length >> 1; return !n.length ? null : n.length % 2 ? n[m] : (n[m - 1] + n[m]) / 2; }
        function group(rows, by) { var out = new Map(); rows.forEach(function (r) { var k = typeof by === 'function' ? by(r) : r[by]; k = k === null || k === undefined || k === '' ? T('Blank', 'Sin rellenar') : String(k); if (!out.has(k)) out.set(k, []); out.get(k).push(r); }); return out; }
        function month(v) { return typeof v === 'string' && /^\d{4}-\d{2}/.test(v) ? v.slice(0, 7) : null; }
        function nextMonth(m, by) { var y = +m.slice(0, 4), n = +m.slice(5, 7) - 1 + (by === undefined ? 1 : by); y += Math.floor(n / 12); n = ((n % 12) + 12) % 12; return y + '-' + two(n + 1); }
        var short = job.spanish ? ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'] : ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
        function monthName(m) { return short[+m.slice(5, 7) - 1] + ' ' + m.slice(2, 4); }
        function round(v, places) { var f = Math.pow(10, places === undefined ? 2 : places); return Math.round((v + Number.EPSILON) * f) / f; }

        var all = { data: data, datos: data, input: input, entrada: input, choice: choice, opcion: choice, column: column, columna: column,
          show: show, mostrar: show, metric: metric, cifra: metric, table: table, tabla: table, chart: chart, grafico: chart,
          sum: sum, suma: sum, average: average, media: average, median: median, mediana: median, group: group, agrupar: group,
          month: month, mes: month, nextMonth: nextMonth, mesSiguiente: nextMonth, monthName: monthName, nombreMes: monthName, round: round, redondear: round,
          today: job.today, hoy: job.today };
        Object.keys(all).forEach(function (k) { G[k] = all[k]; });
        G['gráfico'] = chart; G['opción'] = choice;
        G.console = { log: show, info: show, warn: show, error: show, debug: show, table: table };

        function finish() { done(stringify({ outputs: outputs, inputs: inputs })); }
        function broke(e) {
          var m = e && e.message ? e.message : String(e);
          var missing = /Can't find variable: (.+)/.exec(m);
          if (missing) m = T('I don’t know what “' + missing[1] + '” is.', 'No sé qué es «' + missing[1] + '».');
          // Where it happened in the note. An error of these functions has none, and one in how it's
          // written only says where when it's read as a file.
          var line = e && !e.told && typeof e.line === 'number' && !/^blob:/.test(e.sourceURL || '') ? e.line : undefined;
          if (e instanceof SyntaxError) {
            m = T('This isn’t written right. Check its brackets, commas and signs.', 'Esto no está bien escrito. Revisa paréntesis, comas y signos.') + ' (' + m + ')';
            line = undefined;
            if (read) try { read(URL.createObjectURL(new Blob([job.code], { type: 'text/javascript' }))); } catch (e2) { if (typeof e2.line === 'number') line = e2.line; }
          }
          if (line > job.code.split('\n').length) line = undefined;
          outputs = outputs.slice(0, 39);
          put({ kind: 'error', text: String(m).slice(0, 1000), line: line });
          finish();
        }
        function last(v) { if (!outputs.length && v !== undefined && typeof v !== 'function') show(v); finish(); }
        try {
          var v = geval(job.code + '\n//# sourceURL=note.js');
          if (v && typeof v.then === 'function') v.then(last, broke); else last(v);
        } catch (e) { broke(e); }
      };
    })();
    """#

    /// The page the code runs behind, in a worker that can be stopped. It has no network.
    public static var page: String {
        let source = (try? JSONEncoder().encode(script + "\nonmessage = function (m) { __run(m.data, function (r) { postMessage(r); }); };"))
            .map { String(decoding: $0, as: UTF8.self).replacingOccurrences(of: "</", with: "<\\/") } ?? "\"\""
        return """
        <!DOCTYPE html><html><head><meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval' blob:; worker-src blob:"></head><body><script>
        var __source = URL.createObjectURL(new Blob([\(source)], { type: 'text/javascript' }));
        function runJob(job, wait) {
          return new Promise(function (resolve) {
            var worker = new Worker(__source);
            var clock = setTimeout(function () { worker.terminate(); resolve('timeout'); }, wait);
            function end(r) { clearTimeout(clock); worker.terminate(); resolve(r); }
            worker.onmessage = function (m) { end(String(m.data)); };
            worker.onerror = function (e) { e.preventDefault(); end('error:' + (e.message || '')); };
            worker.postMessage(job);
          });
        }
        </script></body></html>
        """
    }
}
