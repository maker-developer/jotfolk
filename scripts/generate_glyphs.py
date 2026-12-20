#!/usr/bin/env python3
"""Generates the `Glyph` Swift enum and its vector outlines from brand/glyphfolk/subset.json.

The subset JSON maps icon names to the inner SVG markup published by Glyphfolk (24 x 24 grid,
outline style). Instead of shipping SVG assets (which depend on the system SVG renderer and fix
the stroke weight), every icon is flattened into a compact drawing program made of absolute
commands that `GlyphOutline.swift` turns into a SwiftUI `Path`:

    M x y            move to
    L x y            line to
    C x1 y1 x2 y2 x y  cubic curve to
    Z                close subpath
    E cx cy rx ry    ellipse
    R x y w h r      rounded rectangle

Arcs, smooth curves, relative and horizontal/vertical commands are all converted here, so the
Swift side stays tiny. The app then strokes the outline at any weight and size.

Usage: python3 scripts/generate_glyphs.py [--preview out.html]
"""
import json
import math
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SUBSET = os.path.join(ROOT, 'brand/glyphfolk/subset.json')
SWIFT = os.path.join(ROOT, 'Packages/JotfolkKit/Sources/JotfolkDesign/Glyph.swift')

# Icons offered in the page icon picker, in display order.
PAGE_ICONS = [
    'file-text', 'notebook-pen', 'book', 'graduation-cap', 'flashcards', 'calendar', 'calendar-check',
    'kanban', 'table', 'clipboard-list', 'list-todo', 'target', 'briefcase', 'meeting', 'users',
    'brain', 'sparkle', 'star', 'bookmark', 'folder', 'image', 'code', 'link', 'tag', 'bell-classic',
    'settings', 'cloud', 'pen-nib', 'highlighter', 'quote',
]

NUMBER = re.compile(r'[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?')


def case_name(name):
    parts = name.split('-')
    return parts[0] + ''.join(p[:1].upper() + p[1:] for p in parts[1:])


def fmt(v):
    v = round(v, 3)
    if v == 0:
        v = 0.0
    s = f'{v:.3f}'.rstrip('0').rstrip('.')
    return s if s not in ('-0', '') else '0'


def tokenize(d):
    """Yields command letters and numbers. Arc flags may be packed ("a2 2 0 012 2")."""
    i, n = 0, len(d)
    cmd = None
    arg_index = 0
    while i < n:
        c = d[i]
        if c.isalpha():
            cmd = c
            arg_index = 0
            yield c
            i += 1
        elif c in ' ,\t\n\r':
            i += 1
        else:
            if cmd in 'Aa' and arg_index % 7 in (3, 4) and c in '01':
                yield float(c)
                i += 1
            else:
                m = NUMBER.match(d, i)
                if not m:
                    raise ValueError(f'bad path data near {d[i:i + 12]!r}')
                yield float(m.group())
                i = m.end()
            arg_index += 1


def arc_to_cubics(x1, y1, rx, ry, phi_deg, large, sweep, x2, y2):
    """SVG endpoint arc to cubic Bézier segments (SVG 1.1 implementation notes, F.6.5)."""
    if (x1, y1) == (x2, y2):
        return []
    rx, ry = abs(rx), abs(ry)
    if rx == 0 or ry == 0:
        return [('L', x2, y2)]
    phi = math.radians(phi_deg)
    cos_p, sin_p = math.cos(phi), math.sin(phi)
    dx, dy = (x1 - x2) / 2, (y1 - y2) / 2
    x1p = cos_p * dx + sin_p * dy
    y1p = -sin_p * dx + cos_p * dy
    lam = x1p ** 2 / rx ** 2 + y1p ** 2 / ry ** 2
    if lam > 1:
        rx *= math.sqrt(lam)
        ry *= math.sqrt(lam)
    num = rx ** 2 * ry ** 2 - rx ** 2 * y1p ** 2 - ry ** 2 * x1p ** 2
    den = rx ** 2 * y1p ** 2 + ry ** 2 * x1p ** 2
    coef = math.sqrt(max(0.0, num / den)) if den else 0.0
    if large == sweep:
        coef = -coef
    cxp = coef * rx * y1p / ry
    cyp = -coef * ry * x1p / rx
    cx = cos_p * cxp - sin_p * cyp + (x1 + x2) / 2
    cy = sin_p * cxp + cos_p * cyp + (y1 + y2) / 2

    def angle(ux, uy, vx, vy):
        a = math.atan2(ux * vy - uy * vx, ux * vx + uy * vy)
        return a

    ux, uy = (x1p - cxp) / rx, (y1p - cyp) / ry
    vx, vy = (-x1p - cxp) / rx, (-y1p - cyp) / ry
    theta = angle(1, 0, ux, uy)
    delta = angle(ux, uy, vx, vy)
    if not sweep and delta > 0:
        delta -= 2 * math.pi
    elif sweep and delta < 0:
        delta += 2 * math.pi

    segments = max(1, math.ceil(abs(delta) / (math.pi / 2) - 1e-9))
    step = delta / segments
    t = 4 / 3 * math.tan(step / 4)

    def point(ex, ey):
        return (cx + rx * cos_p * ex - ry * sin_p * ey, cy + rx * sin_p * ex + ry * cos_p * ey)

    out = []
    a = theta
    for _ in range(segments):
        b = a + step
        ca, sa, cb, sb = math.cos(a), math.sin(a), math.cos(b), math.sin(b)
        p1 = point(ca - t * sa, sa + t * ca)
        p2 = point(cb + t * sb, sb - t * cb)
        p3 = point(cb, sb)
        out.append(('C', *p1, *p2, *p3))
        a = b
    # Land exactly on the endpoint.
    last = out[-1]
    out[-1] = last[:5] + (x2, y2)
    return out


def flatten_path(d):
    """Converts SVG path data to absolute M/L/C/Z commands."""
    tokens = list(tokenize(d))
    out = []
    i = 0
    cx = cy = 0.0
    sx = sy = 0.0
    last_ctrl = None
    last_quad = None
    cmd = None

    def take(k):
        nonlocal i
        vals = tokens[i:i + k]
        if len(vals) < k or any(isinstance(v, str) for v in vals):
            raise ValueError(f'missing arguments for {cmd} in {d!r}')
        i += k
        return vals

    while i < len(tokens):
        tok = tokens[i]
        if isinstance(tok, str):
            cmd = tok
            i += 1
            if cmd in 'Zz':
                out.append(('Z',))
                cx, cy = sx, sy
                last_ctrl = None
                continue
        elif cmd is None:
            raise ValueError('path data must start with a command')
        rel = cmd.islower()
        c = cmd.upper()
        if c not in 'QT':
            last_quad = None
        ox, oy = (cx, cy) if rel else (0.0, 0.0)
        if c == 'M':
            x, y = take(2)
            cx, cy = ox + x, oy + y
            sx, sy = cx, cy
            out.append(('M', cx, cy))
            cmd = 'l' if rel else 'L'  # subsequent pairs are implicit line-tos
            last_ctrl = None
        elif c == 'L':
            x, y = take(2)
            cx, cy = ox + x, oy + y
            out.append(('L', cx, cy))
            last_ctrl = None
        elif c == 'H':
            (x,) = take(1)
            cx = ox + x
            out.append(('L', cx, cy))
            last_ctrl = None
        elif c == 'V':
            (y,) = take(1)
            cy = oy + y
            out.append(('L', cx, cy))
            last_ctrl = None
        elif c == 'C':
            x1, y1, x2, y2, x, y = take(6)
            p = (ox + x1, oy + y1, ox + x2, oy + y2, ox + x, oy + y)
            out.append(('C', *p))
            last_ctrl = (p[2], p[3])
            cx, cy = p[4], p[5]
        elif c == 'S':
            x2, y2, x, y = take(4)
            if last_ctrl:
                x1, y1 = 2 * cx - last_ctrl[0], 2 * cy - last_ctrl[1]
            else:
                x1, y1 = cx, cy
            p = (x1, y1, ox + x2, oy + y2, ox + x, oy + y)
            out.append(('C', *p))
            last_ctrl = (p[2], p[3])
            cx, cy = p[4], p[5]
        elif c == 'Q':
            qx, qy, x, y = take(4)
            qx, qy, ex, ey = ox + qx, oy + qy, ox + x, oy + y
            out.append(('C', cx + 2 / 3 * (qx - cx), cy + 2 / 3 * (qy - cy),
                        ex + 2 / 3 * (qx - ex), ey + 2 / 3 * (qy - ey), ex, ey))
            last_ctrl = None
            last_quad = (qx, qy)
            cx, cy = ex, ey
            continue
        elif c == 'T':
            x, y = take(2)
            qx, qy = (2 * cx - last_quad[0], 2 * cy - last_quad[1]) if last_quad else (cx, cy)
            ex, ey = ox + x, oy + y
            out.append(('C', cx + 2 / 3 * (qx - cx), cy + 2 / 3 * (qy - cy),
                        ex + 2 / 3 * (qx - ex), ey + 2 / 3 * (qy - ey), ex, ey))
            last_ctrl = None
            last_quad = (qx, qy)
            cx, cy = ex, ey
            continue
        elif c == 'A':
            rx, ry, phi, large, sweep, x, y = take(7)
            ex, ey = ox + x, oy + y
            out.extend(arc_to_cubics(cx, cy, rx, ry, phi, int(large), int(sweep), ex, ey))
            cx, cy = ex, ey
            last_ctrl = None
        else:
            raise ValueError(f'unsupported path command {cmd!r}')
    return out


def attr(tag, name, default=None):
    m = re.search(rf'\s{name}="([^"]*)"', tag)
    return float(m.group(1)) if m else default


def outline(inner):
    """Returns the drawing program for one icon's inner SVG markup."""
    program = []
    for m in re.finditer(r'<(path|circle|ellipse|rect)\b([^>]*)/?>', inner):
        kind, tag = m.group(1), m.group(2)
        if kind == 'path':
            d = re.search(r'\sd="([^"]*)"', tag).group(1)
            program.extend(flatten_path(d))
        elif kind == 'circle':
            r = attr(tag, 'r')
            program.append(('E', attr(tag, 'cx', 0), attr(tag, 'cy', 0), r, r))
        elif kind == 'ellipse':
            program.append(('E', attr(tag, 'cx', 0), attr(tag, 'cy', 0), attr(tag, 'rx'), attr(tag, 'ry')))
        elif kind == 'rect':
            program.append(('R', attr(tag, 'x', 0), attr(tag, 'y', 0), attr(tag, 'width'), attr(tag, 'height'),
                            attr(tag, 'rx', 0)))
    leftover = re.sub(r'</?(g|path|circle|ellipse|rect)\b[^>]*>', '', inner).strip()
    if leftover:
        raise ValueError(f'unsupported markup: {leftover[:60]!r}')
    return program


def encode(program):
    return ' '.join(op[0] + (' ' + ' '.join(fmt(v) for v in op[1:]) if len(op) > 1 else '') for op in program)


def to_svg(program):
    """Renders a drawing program back to SVG, for the visual comparison preview."""
    parts, d = [], []
    for op in program:
        k = op[0]
        if k in 'MLC':
            d.append(k + ' '.join(fmt(v) for v in op[1:]))
        elif k == 'Z':
            d.append('Z')
        elif k == 'E':
            parts.append(f'<ellipse cx="{op[1]}" cy="{op[2]}" rx="{op[3]}" ry="{op[4]}"/>')
        elif k == 'R':
            parts.append(f'<rect x="{op[1]}" y="{op[2]}" width="{op[3]}" height="{op[4]}" rx="{op[5]}"/>')
    if d:
        parts.insert(0, f'<path d="{" ".join(d)}"/>')
    return ''.join(parts)


def main():
    icons = json.load(open(SUBSET))
    programs = {name: outline(inner) for name, inner in sorted(icons.items())}

    missing = [n for n in PAGE_ICONS if n not in icons]
    if missing:
        raise SystemExit(f'page icons missing from subset: {missing}')

    cases = '\n'.join(f'    case {case_name(n)} = "{n}"' for n in sorted(icons))
    page_icons = ',\n'.join(f'        .{case_name(n)}' for n in PAGE_ICONS)
    outlines = '\n'.join(f'        case .{case_name(n)}: "{encode(p)}"' for n, p in programs.items())
    swift = f'''// Generated by scripts/generate_glyphs.py from brand/glyphfolk/subset.json. Do not edit.

/// Glyphfolk icons bundled with the app (outline style, drawn on a 24 x 24 grid).
public enum Glyph: String, CaseIterable, Sendable {{
{cases}

    /// Icons offered in the page icon picker.
    public static let pageIcons: [Glyph] = [
{page_icons},
    ]

    /// The icon's outline as a drawing program on the 24 x 24 grid. See `GlyphOutline`.
    var program: String {{
        switch self {{
{outlines}
        }}
    }}
}}
'''
    open(SWIFT, 'w').write(swift)
    print(f'{len(icons)} glyphs')

    if '--preview' in sys.argv:
        path = sys.argv[sys.argv.index('--preview') + 1]
        cells = []
        for name, inner in sorted(icons.items()):
            style = 'fill="none" stroke="#111" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"'
            original = f'<svg viewBox="0 0 24 24" width="48" height="48" {style}>{inner}</svg>'
            rebuilt = f'<svg viewBox="0 0 24 24" width="48" height="48" {style}>{to_svg(programs[name])}</svg>'
            cells.append(f'<div class="c">{original}{rebuilt}<span>{name}</span></div>')
        open(path, 'w').write(
            '<!DOCTYPE html><style>body{font:11px sans-serif;display:flex;flex-wrap:wrap;gap:8px;margin:12px}'
            '.c{display:grid;grid-template-columns:48px 48px;gap:4px;width:104px}.c span{grid-column:1/3}</style>'
            + ''.join(cells))


if __name__ == '__main__':
    main()
