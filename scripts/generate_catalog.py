#!/usr/bin/env python3
"""Generates the full Glyphfolk catalog the app offers for a project's icon.

Glyphfolk's icons live in the Glyphfolk repository (maker-developer/arc, packages/icons/icons:
one SVG per icon plus meta.json with its category and tags in Spanish and English). Every icon is
flattened into the same drawing program as the bundled glyphs (see generate_glyphs.py) and
written, by family, to Packages/JotfolkKit/Sources/JotfolkDesign/Resources/GlyphfolkCatalog.json.

Brand logos and the animated icons are left out: a project's mark is a still line drawing.

Usage: python3 scripts/generate_catalog.py <path to arc>/packages/icons/icons
"""
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import generate_glyphs as glyphs  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'Packages/JotfolkKit/Sources/JotfolkDesign/Resources/GlyphfolkCatalog.json')

# The families in the order the picker shows them: what projects are about comes first.
ORDER = [
    'productividad', 'educación', 'negocio', 'archivos', 'texto', 'tiempo', 'personas',
    'comunicación', 'social', 'lugar', 'naturaleza', 'comida', 'salud', 'ciencia', 'matemáticas',
    'desarrollo', 'dispositivos', 'multimedia', 'juegos', 'comercio', 'interfaz', 'acciones',
    'estado', 'flechas',
]
LEFT_OUT = {'marcas', 'animados'}


def main():
    source = sys.argv[1] if len(sys.argv) > 1 else None
    if not source or not os.path.isdir(source):
        sys.exit(__doc__)
    meta = json.load(open(os.path.join(source, 'meta.json'), encoding='utf-8'))
    families = {name: [] for name in ORDER}
    skipped = []
    for name, info in meta.items():
        category = info.get('category')
        if category in LEFT_OUT:
            continue
        path = os.path.join(source, f'{name}.svg')
        if not os.path.exists(path):
            skipped.append((name, 'missing'))
            continue
        svg = open(path, encoding='utf-8').read().replace('\\n', '\n')
        inner = re.sub(r'^.*?<svg[^>]*>|</svg>\s*$', '', svg, flags=re.S)
        inner = re.sub(r'<style.*?</style>', '', inner, flags=re.S)
        try:
            program = glyphs.encode(glyphs.outline(inner))
        except ValueError as error:
            skipped.append((name, str(error)[:60]))
            continue
        tags = ' '.join(dict.fromkeys(t.lower() for t in info.get('tags', [])))
        families.setdefault(category, []).append([name, tags, program])
    catalog = [[family, icons] for family, icons in families.items() if icons]
    with open(OUT, 'w', encoding='utf-8') as f:
        json.dump(catalog, f, ensure_ascii=False, separators=(',', ':'))
        f.write('\n')
    count = sum(len(icons) for _, icons in catalog)
    print(f'{count} icons in {len(catalog)} families -> {os.path.relpath(OUT, ROOT)}')
    for name, why in skipped:
        print(f'  skipped {name}: {why}')


if __name__ == '__main__':
    main()
