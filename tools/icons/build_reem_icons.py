"""Builds assets/fonts/ReemIcons.otf, the app's own glyphs.

The two marks are drawn on a 24-unit grid (the same grid as Material icons)
as SVG path data, unioned so overlapping strokes fill cleanly, and written as
a CFF font Flutter can address through `IconData`.

    pip install fonttools skia-pathops
    python3 tools/icons/build_reem_icons.py
"""

from pathlib import Path

import pathops
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.t2CharStringPen import T2CharStringPen
from fontTools.pens.transformPen import TransformPen
from fontTools.svgLib.path import parse_path

UPM = 1000
SCALE = UPM / 24
# Material icon fonts sit the 24-unit box between the ascender and descender.
ASCENT, DESCENT = UPM, 0


def circle(cx, cy, r):
    k = 0.5523 * r
    return (
        f"M{cx} {cy - r}C{cx + k} {cy - r} {cx + r} {cy - k} {cx + r} {cy}"
        f"C{cx + r} {cy + k} {cx + k} {cy + r} {cx} {cy + r}"
        f"C{cx - k} {cy + r} {cx - r} {cy + k} {cx - r} {cy}"
        f"C{cx - r} {cy - k} {cx - k} {cy - r} {cx} {cy - r}Z"
    )


GLYPHS = {
    # The decorative mark: a ribbon bow — two loops, two tails, a knot.
    "bow": (
        0xE001,
        [
            "M12 12C9 8.5 4.5 7 3.2 9.2C2 11.3 3.6 15 12 12Z",
            "M12 12C15 8.5 19.5 7 20.8 9.2C22 11.3 20.4 15 12 12Z",
            "M11 12.4L8.6 18.6L10.6 18L11.5 19.6L12 12.4Z",
            "M13 12.4L15.4 18.6L13.4 18L12.5 19.6L12 12.4Z",
            circle(12, 12, 1.7),
        ],
    ),
    # The AI / stylist mark: a lotus — one tall petal, two side petals, water.
    "lotus": (
        0xE002,
        [
            "M12 4C14.4 6.4 15 10 12 16C9 10 9.6 6.4 12 4Z",
            "M11.4 16.4C7 15.6 4.6 12.6 4.3 8.8C7.3 9.1 9.9 11 11.4 16.4Z",
            "M12.6 16.4C17 15.6 19.4 12.6 19.7 8.8C16.7 9.1 14.1 11 12.6 16.4Z",
            "M4.5 16.9C6.9 18.6 9.4 19.3 12 19.3C14.6 19.3 17.1 18.6 19.5 16.9"
            "L20 17.9C17.5 19.7 14.7 20.6 12 20.6C9.3 20.6 6.5 19.7 4 17.9Z",
        ],
    ),
}


def glyph_charstring(subpaths):
    union = pathops.Path()
    for d in subpaths:
        part = pathops.Path()
        parse_path(d, part.getPen())
        union = pathops.op(union, part, pathops.PathOp.UNION)
    pen = T2CharStringPen(UPM, None)
    # SVG is y-down on a 24 grid; fonts are y-up on the em.
    union.draw(TransformPen(pen, (SCALE, 0, 0, -SCALE, 0, ASCENT)))
    return pen.getCharString()


def build(out: Path):
    order = [".notdef"] + list(GLYPHS)
    fb = FontBuilder(UPM, isTTF=False)
    fb.setupGlyphOrder(order)
    fb.setupCharacterMap({code: name for name, (code, _) in GLYPHS.items()})
    empty = T2CharStringPen(UPM, None).getCharString()
    charstrings = {".notdef": empty}
    charstrings.update({n: glyph_charstring(p) for n, (_, p) in GLYPHS.items()})
    fb.setupCFF("ReemIcons", {"FullName": "ReemIcons"}, charstrings, {})
    fb.setupHorizontalMetrics({n: (UPM, 0) for n in order})
    fb.setupHorizontalHeader(ascent=ASCENT, descent=-DESCENT)
    fb.setupNameTable({"familyName": "ReemIcons", "styleName": "Regular"})
    fb.setupOS2(sTypoAscender=ASCENT, sTypoDescender=-DESCENT, usWinAscent=ASCENT, usWinDescent=DESCENT)
    fb.setupPost()
    fb.save(out)


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[2]
    build(root / "assets/fonts/ReemIcons.otf")
    print("wrote assets/fonts/ReemIcons.otf")
