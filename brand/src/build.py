# Builds brand/identity.html and the brand SVGs from the template and the Glyphfolk icon subset.
# Usage: python3 brand/src/build.py
import json, re, sys

import os
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
icons = json.load(open(os.path.join(ROOT, 'brand/glyphfolk/subset.json')))
tpl = open(os.path.join(ROOT, 'brand/src/identity.tpl.html')).read()

ACC = '#2B3BFF'
# Jotfolk "j": straight stem (typed text), slightly irregular freehand hook (handwriting), filled dot (the jot).
J_PATH = 'M14.4 9.6V16.6c0 2.9-1.9 4.9-4.8 4.9-1.8 0-3.1-.8-4-2.1'
J_DOT = (14.4, 4.6, 2.6)


def jot(size=None, stroke='currentColor', dot='var(--acc)', sw=2.1, cls=''):
    wh = f' width="{size}" height="{size}"' if size else ''
    c = f' class="{cls}"' if cls else ''
    return (f'<svg viewBox="0 0 24 24" fill="none"{wh}{c} aria-hidden="true">'
            f'<path d="{J_PATH}" stroke="{stroke}" stroke-width="{sw}" stroke-linecap="round" stroke-linejoin="round"/>'
            f'<circle cx="{J_DOT[0]}" cy="{J_DOT[1]}" r="{J_DOT[2]}" fill="{dot}"/></svg>')


def gly(size=None, stroke='currentColor', dot='var(--acc)', cls=''):
    wh = f' width="{size}" height="{size}"' if size else ''
    c = f' class="{cls}"' if cls else ''
    return (f'<svg viewBox="0 0 24 24" fill="none"{wh}{c} aria-hidden="true"><g stroke="{stroke}" stroke-width="2.1">'
            '<rect x="2" y="2" width="8.6" height="8.6" rx="2.6"/><circle cx="17.7" cy="6.3" r="4.3"/>'
            '<rect x="2" y="13.4" width="8.6" height="8.6" rx="2.6"/></g>'
            f'<circle cx="17.7" cy="17.7" r="4.5" fill="{dot}"/></svg>')


def alt(size=64):
    return (f'<svg viewBox="0 0 24 24" fill="none" width="{size}" height="{size}" aria-hidden="true">'
            '<g stroke="var(--ink)" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">'
            '<rect x="2.5" y="2" width="13" height="20" rx="2.6"/><path d="M6.2 7.2h5.6M6.2 10.8h5.6"/>'
            '<path d="M6.2 15.6c.8-1.3 1.6-1.3 2.2 0s1.5 1.3 2.2 0 1.2-1 1.4-.4"/></g>'
            f'<circle cx="19.2" cy="18.7" r="3.2" fill="var(--acc)"/></svg>')


uid = [0]


def app(kind, size=None):
    uid[0] += 1
    g = f'g{uid[0]}'
    if kind == 'L':
        c1, c2, st, dot = '#FFFFFF', '#ECE9E2', '#0E0E0C', ACC
    elif kind == 'D':
        c1, c2, st, dot = '#232321', '#0E0E0C', '#F3F1EC', '#4D5BFF'
    else:
        c1, c2, st, dot = '#2A2A2A', '#161616', '#E6E6E6', '#9A9A9A'
    wh = f' width="{size}" height="{size}"' if size else ''
    return (f'<svg viewBox="0 0 100 100"{wh} aria-hidden="true"><defs><linearGradient id="{g}" x1="0" y1="0" x2="0" y2="1">'
            f'<stop offset="0" stop-color="{c1}"/><stop offset="1" stop-color="{c2}"/></linearGradient></defs>'
            f'<rect width="100" height="100" rx="22.4" fill="url(#{g})"/>'
            '<rect x=".5" y=".5" width="99" height="99" rx="21.9" fill="none" stroke="rgba(255,255,255,.18)"/>'
            f'<g transform="translate(14.5 16) scale(2.8333)" fill="none"><path d="{J_PATH}" stroke="{st}" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"/>'
            f'<circle cx="{J_DOT[0]}" cy="{J_DOT[1]}" r="{J_DOT[2]}" fill="{dot}"/></g></svg>')


def cons():
    lines = []
    for k in range(0, 25):
        w = '.09' if k % 4 == 0 else '.04'
        lines.append(f'<path d="M{k} 0V24M0 {k}H24" stroke="var(--mut)" stroke-opacity=".45" stroke-width="{w}"/>')
    return ('<svg viewBox="-2.5 -2.5 29 29" fill="none" aria-label="Construcción del símbolo sobre la retícula de 24">'
            + ''.join(lines) +
            '<rect x="2" y="2" width="20" height="20" rx="2.6" stroke="var(--acc)" stroke-width=".07" stroke-dasharray=".4 .3"/>'
            f'<path d="{J_PATH}" stroke="var(--ink)" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"/>'
            f'<path d="{J_PATH}" stroke="var(--page)" stroke-width=".08" stroke-linecap="round"/>'
            f'<circle cx="{J_DOT[0]}" cy="{J_DOT[1]}" r="{J_DOT[2]}" fill="var(--acc)"/>'
            '<path d="M15.6 12h4.4" stroke="var(--acc)" stroke-width=".07"/>'
            '<g font-family="Geist Mono, ui-monospace, monospace" font-size="1.05" fill="var(--mut)">'
            '<text x="20.3" y="12.35">trazo 2,1</text><text x="17.4" y="4.1">r 2,6</text>'
            '<text x="0" y="-.9">24 × 24</text><text x="2.2" y="23.9">recto</text><text x="7" y="23.9">a mano</text></g>'
            '<path d="M17.2 4.6h-.1" stroke="var(--mut)" stroke-width=".07"/></svg>')


def icon(name, mod=None):
    src = icons[name]
    style = ''
    cls = 'i'
    if mod:
        if mod.isdigit():
            style = f' style="width:{mod}px;height:{mod}px"'
        else:
            cls += ' ' + mod
    return f'<svg class="{cls}" viewBox="0 0 24 24"{style} aria-hidden="true">{src}</svg>'


WIFI = ('<svg width="16" height="12" viewBox="0 0 16 12" aria-hidden="true" fill="currentColor">'
        '<path d="M8 2.2c2.4 0 4.6.9 6.3 2.5l1.1-1.2C13.4 1.6 10.8.5 8 .5S2.6 1.6.6 3.5l1.1 1.2C3.4 3.1 5.6 2.2 8 2.2zm0 3.4c1.5 0 2.9.6 3.9 1.5l1.1-1.2C11.7 4.7 9.9 3.9 8 3.9s-3.7.8-5 2l1.1 1.2c1-1 2.4-1.5 3.9-1.5zm0 3.3c.7 0 1.3.3 1.7.7L8 11.5 6.3 9.6c.4-.4 1-.7 1.7-.7z"/></svg>')
BATT = ('<svg width="25" height="12" viewBox="0 0 25 12" aria-hidden="true"><rect x=".5" y=".5" width="21" height="11" rx="3.2" fill="none" stroke="currentColor" opacity=".4"/>'
        '<rect x="2" y="2" width="16" height="8" rx="1.8" fill="currentColor"/><path d="M23 4v4c.8-.3 1.3-1.1 1.3-2S23.8 4.3 23 4z" fill="currentColor" opacity=".45"/></svg>')

grid = [('file-text', 'Página'), ('pen-nib', 'Lienzo'), ('table', 'Tabla'), ('kanban', 'Tablero'), ('calendar', 'Calendario'),
        ('grid', 'Galería'), ('flashcards', 'Tarjetas'), ('book', 'Asignatura'), ('notebook-pen', 'Apuntes'), ('users', 'Reunión'),
        ('graduation-cap', 'Examen'), ('highlighter', 'Marcador'), ('eraser', 'Borrador'), ('lasso', 'Lazo'),
        ('list-todo', 'Tareas'), ('heading-1', 'Título'), ('code', 'Código'), 
        ('file', 'PDF'), ('tag', 'Etiqueta'), ('link', 'Relación'), ('search-soft', 'Buscar'),
        ('star', 'Favorito'), ('cloud', 'iCloud'), ('trash', 'Papelera')]
ICONGRID = ''.join(f'<div{" class=\"on\"" if n == "pen-nib" else ""}>{icon(n)}{l}</div>' for n, l in grid)

tokens = {
    'JOT': lambda m: jot(m and int(m)),
    'JOTS': lambda m: jot(),
    'GLY': lambda m: gly(),
    'GLYBIG': lambda m: gly(cls='big', stroke='#F3F1EC', dot=ACC),
    'GLYW': lambda m: gly(stroke='#F3F1EC', dot=ACC),
    'JOTBIG': lambda m: jot(cls='big', stroke='#0E0E0C', dot=ACC),
    'JOTW': lambda m: jot(stroke='#0E0E0C', dot=ACC),
    'APP_L': lambda m: app('L', m and int(m)),
    'APP_D': lambda m: app('D'),
    'APP_T': lambda m: app('T'),
    'CONS': lambda m: cons(),
    'ALT': lambda m: alt(),
    'WIFI': lambda m: WIFI,
    'BATT': lambda m: BATT,
    'ICONGRID': lambda m: ICONGRID,
    'ICB': lambda m: f'<span class="ic">{icon(m)}</span>',
}


def sub(mo):
    key, mod = mo.group(1), mo.group(2)
    if key in tokens:
        return tokens[key](mod)
    if key in icons:
        return icon(key, mod)
    sys.exit(f'unknown token {key}')


out = re.sub(r'\{\{([A-Za-z0-9_-]+)(?::([A-Za-z0-9_-]+))?\}\}', sub, tpl)
open(os.path.join(ROOT, 'brand/identity.html'), 'w').write(out)

# Standalone brand files
open(os.path.join(ROOT, 'brand/jotfolk-mark.svg'), 'w').write(
    jot(stroke='#0E0E0C', dot=ACC).replace('<svg ', '<svg xmlns="http://www.w3.org/2000/svg" ').replace(' aria-hidden="true"', ''))
for k, n in [('L', 'light'), ('D', 'dark'), ('T', 'tinted')]:
    open(os.path.join(ROOT, f'brand/jotfolk-app-icon-{n}.svg'), 'w').write(
        app(k, 1024).replace('<svg ', '<svg xmlns="http://www.w3.org/2000/svg" ').replace(' aria-hidden="true"', ''))
print('ok', len(out))
