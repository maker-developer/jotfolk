#!/usr/bin/env python3
"""Writes Jotfolk's app icon as an Icon Composer document (Liquid Glass, iOS / iPadOS / macOS 26).

The icon is one idea: a sheet of dot-grid paper (the app's own "dots" paper, graphite at 45 %) and,
in the middle, the jot: the blue dot of the logo, as a bead of glass. Many dots and one of them yours:
jot and folk. Everything is symmetric about both axes.

Icon Composer documents are folders: icon.json and the layers in Assets/. The system draws the glass
(specular light, translucency, the shadow), so the layers here are flat shapes on a 1024 canvas.
Groups and layers in icon.json are listed from the front to the back, as Icon Composer saves them.

Usage: python3 scripts/generate_app_icon.py
Writes Jotfolk/Resources/AppIcon.icon and the two other directions in brand/icon/alternatives/.
Standard library only.
"""
import json
import math
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIZE = 1024
MID = SIZE / 2

# Colors (sRGB). The jot is the logo's blue; the dots are the canvas's graphite.
JOT_BLUE = '#2B3BFF'
JOT_BLUE_DARK = '#4D5BFF'
GRAPHITE = '#676A71'
GRAPHITE_DARK = '#B0B3B8'
PAPER_TOP, PAPER_BOTTOM = '#FFFFFF', '#ECEEF2'
INK_TOP, INK_BOTTOM = '#26282D', '#0E0E10'


def color(hex_color, alpha=1.0):
    """Icon Composer's color string: "srgb:r,g,b,a" with five decimals."""
    h = hex_color.lstrip('#')
    r, g, b = (int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return f'srgb:{r:.5f},{g:.5f},{b:.5f},{alpha:.5f}'


def gradient(top, bottom):
    return {'linear-gradient': [color(top), color(bottom)]}


def solid(hex_color):
    return {'solid': color(hex_color)}


def num(v):
    return f'{v:.2f}'.rstrip('0').rstrip('.')


def svg(body):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{SIZE}" height="{SIZE}" viewBox="0 0 {SIZE} {SIZE}">'
            f'{body}</svg>\n')


def circle(cx, cy, r, fill, opacity=1.0):
    op = '' if opacity >= 0.999 else f' opacity="{opacity:.3f}"'
    return f'<circle cx="{num(cx)}" cy="{num(cy)}" r="{num(r)}" fill="{fill}"{op}/>'


# ---------------------------------------------------------------------------------------------
# The paper's dots

def dot_grid(count=9, spacing=100.0, radius=11.0, clearing=184.0, fade=0.55, fade_start=0.45, shrink=0.25,
             center=(MID, MID)):
    """A square grid of dots, without the ones under and around the jot, fading toward the edge so the
    icon's corners never cut a dot. Returns (x, y, radius, opacity) for each dot."""
    dots = []
    half = (count - 1) / 2
    farthest = half * spacing * math.sqrt(2)
    for i in range(count):
        for j in range(count):
            dx, dy = (i - half) * spacing, (j - half) * spacing
            d = math.hypot(dx, dy)
            if d < clearing:
                continue
            t = max(0.0, (d / farthest - fade_start) / (1 - fade_start))
            dots.append((center[0] + dx, center[1] + dy, radius * (1 - shrink * min(1.0, t)), 1 - fade * min(1.0, t)))
    return dots


def dots_svg(dots, fill):
    return svg(''.join(circle(x, y, r, fill, a) for x, y, r, a in dots))


# ---------------------------------------------------------------------------------------------
# Icon Composer documents

def layer(name, image, fill=None, fill_dark=None, fill_tinted=None, opacity=None, opacity_dark=None, opacity_tinted=None,
          glass=True):
    entry = {}
    fills = [(None, fill), ('dark', fill_dark), ('tinted', fill_tinted)]
    if fill_dark or fill_tinted:
        entry['fill-specializations'] = [({'appearance': a, 'value': v} if a else {'value': v}) for a, v in fills if v]
    elif fill:
        entry['fill'] = fill
    entry['glass'] = glass
    entry['image-name'] = image
    entry['name'] = name
    opacities = [(None, opacity), ('dark', opacity_dark), ('tinted', opacity_tinted)]
    if opacity_dark is not None or opacity_tinted is not None:
        entry['opacity-specializations'] = [({'appearance': a, 'value': v} if a else {'value': v})
                                            for a, v in opacities if v is not None]
    elif opacity is not None:
        entry['opacity'] = opacity
    return entry


def group(name, layers, shadow='neutral', shadow_opacity=0.5, specular=True, translucency=None, individual=False):
    entry = {'layers': layers}
    if individual:
        entry['lighting'] = 'individual'
    entry['name'] = name
    entry['shadow'] = {'kind': shadow, 'opacity': shadow_opacity}
    entry['specular'] = specular
    entry['translucency'] = {'enabled': translucency is not None, 'value': translucency if translucency is not None else 0.5}
    return entry


def document(groups, fill, fill_dark=None):
    doc = {}
    if fill_dark:
        doc['fill-specializations'] = [{'value': fill}, {'appearance': 'dark', 'value': fill_dark}]
    else:
        doc['fill'] = fill
    doc['groups'] = groups
    doc['supported-platforms'] = {'squares': 'shared'}
    return doc


def write_icon(path, doc, assets):
    os.makedirs(os.path.join(path, 'Assets'), exist_ok=True)
    for old in os.listdir(os.path.join(path, 'Assets')):
        if old not in assets:
            os.remove(os.path.join(path, 'Assets', old))
    for name, body in assets.items():
        with open(os.path.join(path, 'Assets', name), 'w') as f:
            f.write(body)
    # Icon Composer's own layout: two spaces, " : ", keys in order.
    text = json.dumps(doc, indent=2, sort_keys=True, ensure_ascii=False).replace('": ', '" : ')
    with open(os.path.join(path, 'icon.json'), 'w') as f:
        f.write(text + '\n')
    print('wrote', os.path.relpath(path, ROOT))


# ---------------------------------------------------------------------------------------------
# The app's icon: the jot on dot-grid paper

JOT_RADIUS = 150


def app_icon():
    dots = dot_grid()
    jot = svg(circle(MID, MID, JOT_RADIUS, JOT_BLUE))
    paper = dots_svg(dots, GRAPHITE)
    doc = document(
        [
            group('Jot', [layer('Jot', 'jot.svg', fill=solid(JOT_BLUE), fill_dark=solid(JOT_BLUE_DARK),
                                fill_tinted=solid('#FFFFFF'))],
                  shadow='layer-color', shadow_opacity=0.5, specular=True, translucency=0.2),
            group('Paper', [layer('Dots', 'paper.svg', fill=solid(GRAPHITE), fill_dark=solid(GRAPHITE_DARK),
                                  fill_tinted=solid('#FFFFFF'), opacity=0.55, opacity_dark=0.5, opacity_tinted=0.4,
                                  glass=False)],
                  shadow='none', shadow_opacity=0.5, specular=False, translucency=None, individual=True),
        ],
        gradient(PAPER_TOP, PAPER_BOTTOM), gradient(INK_TOP, INK_BOTTOM))
    write_icon(os.path.join(ROOT, 'Jotfolk/Resources/AppIcon.icon'), doc, {'jot.svg': jot, 'paper.svg': paper})


# ---------------------------------------------------------------------------------------------
# Two other directions, for comparison (not in the app)

def rounded_square(x, y, w, h, r, fill):
    return f'<rect x="{num(x)}" y="{num(y)}" width="{num(w)}" height="{num(h)}" rx="{num(r)}" fill="{fill}"/>'


def sheet_icon():
    """The same idea as an object: a sheet of glass with dot-grid paper, on the app's blue."""
    side, radius = 600, 116
    sheet = svg(rounded_square(MID - side / 2, MID - side / 2, side, side, radius, '#FFFFFF'))
    dots = dot_grid(count=5, spacing=100, radius=10, clearing=126, fade=0.2, fade_start=0.7, shrink=0.0)
    jot = svg(circle(MID, MID, 96, JOT_BLUE))
    doc = document(
        [
            group('Jot', [layer('Jot', 'jot.svg', fill=solid(JOT_BLUE), fill_dark=solid(JOT_BLUE_DARK))],
                  shadow='layer-color', shadow_opacity=0.5, specular=True, translucency=0.2),
            group('Dots', [layer('Dots', 'dots.svg', fill=solid(GRAPHITE), opacity=0.55, glass=False)],
                  shadow='none', specular=False, translucency=None, individual=True),
            group('Sheet', [layer('Sheet', 'sheet.svg', fill=solid('#FFFFFF'))],
                  shadow='neutral', shadow_opacity=0.5, specular=True, translucency=0.4),
        ],
        gradient('#5C9DFF', '#2B5FD3'), gradient('#2D5BB8', '#132E6B'))
    write_icon(os.path.join(ROOT, 'brand/icon/alternatives/Sheet.icon'), doc,
               {'jot.svg': jot, 'dots.svg': dots_svg(dots, GRAPHITE), 'sheet.svg': sheet})


def jot_face_icon():
    """Jot, the app's first agent, as a face: its happy eyes from AgentCursor.swift (a stroke of a fat
    brush from (-5.4, 3.2) bending at (0, -10) to (5.4, 3.2), 8.6 wide, 24 apart) on its blue."""
    unit = 11.5
    cx, cy = MID, MID - 10
    paths = []
    for side in (-1, 1):
        ex = cx + side * 12 * unit
        a = (ex - 5.4 * unit, cy + 3.2 * unit)
        bend = (ex, cy - 10 * unit)
        b = (ex + 5.4 * unit, cy + 3.2 * unit)
        paths.append(f'M{num(a[0])} {num(a[1])} Q{num(bend[0])} {num(bend[1])} {num(b[0])} {num(b[1])}')
    eyes = svg(f'<path d="{" ".join(paths)}" fill="none" stroke="#FFFBF2" stroke-width="{num(8.6 * unit)}" '
               'stroke-linecap="round" stroke-linejoin="round"/>')
    doc = document(
        [group('Eyes', [layer('Eyes', 'eyes.svg', fill=solid('#FFFBF2'))],
               shadow='neutral', shadow_opacity=0.5, specular=True, translucency=0.2)],
        gradient('#9AD8FF', '#2F7FD0'), gradient('#3E86C8', '#163E73'))
    write_icon(os.path.join(ROOT, 'brand/icon/alternatives/Jot.icon'), doc, {'eyes.svg': eyes})


def jot_eyes(cx, cy, radius, size=0.04, spread=0.40, rise=-0.07):
    """Jot's happy eyes from AgentCursor.swift, sized to a bead: each a stroke of a fat brush from
    (-5.4, 3.2), bending at (0, -10), to (5.4, 3.2). Returns the path and its width."""
    u = size * radius
    paths = []
    for side in (-1, 1):
        ex, ey = cx + side * spread * radius, cy + rise * radius
        paths.append(f'M{num(ex - 5.4 * u)} {num(ey + 3.2 * u)} Q{num(ex)} {num(ey - 10 * u)} {num(ex + 5.4 * u)} {num(ey + 3.2 * u)}')
    return ' '.join(paths), 8.6 * u


def jot_on_paper_icon(name, blue, blue_dark, gradient_fill=False, radius=170, thickness=0.85, floating=False):
    """The dot of the logo comes alive: Jot, the app's first agent, on the dot paper. The bead has
    Jot's cream eyes; with floating, the eyes are glass of their own, over the bead."""
    eye_path, width = jot_eyes(MID, MID, radius)
    eyes = svg(f'<path d="{eye_path}" fill="none" stroke="#FFFBF2" stroke-width="{num(width * thickness)}" '
               'stroke-linecap="round" stroke-linejoin="round"/>')
    bead_fill = {'automatic-gradient': color(blue)} if gradient_fill else solid(blue)
    bead_dark = {'automatic-gradient': color(blue_dark)} if gradient_fill else solid(blue_dark)
    eyes_layer = layer('Eyes', 'eyes.svg', fill=solid('#FFFBF2'), glass=floating)
    bead_layer = layer('Jot', 'jot.svg', fill=bead_fill, fill_dark=bead_dark, fill_tinted=solid('#FFFFFF'))
    paper = group('Paper', [layer('Dots', 'paper.svg', fill=solid(GRAPHITE), fill_dark=solid(GRAPHITE_DARK),
                                  fill_tinted=solid('#FFFFFF'), opacity=0.55, opacity_dark=0.5, opacity_tinted=0.4,
                                  glass=False)],
                  shadow='none', specular=False, translucency=None, individual=True)
    if floating:
        groups = [group('Eyes', [eyes_layer], shadow='neutral', shadow_opacity=0.35, specular=True),
                  group('Jot', [bead_layer], shadow='layer-color', shadow_opacity=0.5, specular=True, translucency=0.2),
                  paper]
    else:
        groups = [group('Jot', [eyes_layer, bead_layer], shadow='layer-color', shadow_opacity=0.5, specular=True,
                        translucency=0.2),
                  paper]
    doc = document(groups, gradient(PAPER_TOP, PAPER_BOTTOM), gradient(INK_TOP, INK_BOTTOM))
    write_icon(os.path.join(ROOT, f'brand/icon/alternatives/{name}.icon'), doc,
               {'eyes.svg': eyes, 'jot.svg': svg(circle(MID, MID, radius, blue)),
                'paper.svg': dots_svg(dot_grid(clearing=radius + 34), GRAPHITE)})


if __name__ == '__main__':
    app_icon()
    sheet_icon()
    jot_face_icon()
    # Jot in its own colors (AgentCursor.swift: light BFEBFF, body 55AEEA, deep 2F7FD0) and in the logo's blue.
    jot_on_paper_icon('JotOnPaper', '#55AEEA', '#4AA3E6', gradient_fill=True)
    jot_on_paper_icon('JotOnPaperFloating', '#55AEEA', '#4AA3E6', gradient_fill=True, floating=True)
    jot_on_paper_icon('JotOnPaperInk', JOT_BLUE, JOT_BLUE_DARK)
