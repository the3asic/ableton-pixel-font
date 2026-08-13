#!/usr/bin/env python3
"""Map U+2044 FRACTION SLASH to the pixel font's existing U+002F glyph."""

from pathlib import Path

from fontTools.ttLib import TTFont


FONT_DIR = Path(__file__).resolve().parent.parent / "fonts"


def add_fraction_slash(path: Path) -> None:
    font = TTFont(path)
    changed = False

    for table in font["cmap"].tables:
        if not table.isUnicode() or 0x002F not in table.cmap:
            continue
        slash_glyph = table.cmap[0x002F]
        if table.cmap.get(0x2044) != slash_glyph:
            table.cmap[0x2044] = slash_glyph
            changed = True

    if not changed:
        print(f"ok (already mapped): {path.name}")
        return

    font.save(path, reorderTables=False)
    print(f"ok: {path.name}")


for font_path in sorted(FONT_DIR.glob("*.ttf")):
    add_fraction_slash(font_path)
