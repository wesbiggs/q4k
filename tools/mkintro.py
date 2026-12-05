#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The intro's page: the story, laid out for src/ow/intro.s.

    tools/mkintro.py [--text assets/intro.txt] [--font assets/fonts/puyallup.cvt]
                     [--point 12] [--out build/intro] [--cols 27] [--leading 2]

The intro (owintro, src/owintro.c and src/ow/intro.s) scrolls the story up
the screen smoothly before the party is made, as vic2orious's scroll demo
does (its asm/scroll.s, which intro.s is made from). This writes what it
draws, as that demo's build does:

  - OUT/font.inc: the font, for v2t.inc. By default that is Puyallup, a
    GEOS font (assets/fonts/puyallup.cvt, Convert format; its 12-point size,
    --point), each glyph as wide as the font has it and its height the
    font's. --font src/lib/font_data.c takes the game's own letters instead,
    each glyph trimmed to its inked columns plus one (a space four wide):
    the same widths as assets/q4k-serif.cvt (tools/mkcvt.py), which the
    splash's text uses. Any height up to 32 fits intro.s (its VOFF).
  - OUT/intro.inc: the page. The text is wrapped by those widths into a
    column COLS cells wide in the middle of the screen, and each line is
    centred in it. A paragraph that starts with "# " is a title; one that
    starts with "~ " is the last line, dimmer (the key to press). Paragraphs
    are a blank line apart. The page starts just below the screen, and the
    scroll stops when the text sits in the middle of it (or, if it is taller
    than the screen, with its last line near the bottom).

Tables (as vic2orious's scroll.inc, plus each line's x): SCR_N lines, SCR_VMAX
(the page line at the top of the screen when it stops), scr_tlo/thi (each
line's text), scr_xlo/xhi (its pixel x), scr_clr (its colour), scr_ylo (its
page y, low byte), and per character row of the page scr_first/scr_cnt (the
lines that touch it) and scr_rc (its colour: the last line's that touches it).
"""

import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mkcvt  # noqa: E402  (read_image, screen_code)

SPACE = 4               # a charset's space
BLOCK = 254             # Convert: a disk block's data
SCREEN_LINES = 192      # 24-row mode: what the screen shows of the page
VOFF = 4                # intro.s: a line may start 32 pixels above its row
BLACK = 0
TITLE = (7 << 4) | BLACK        # yellow, as the party screen's heading
BODY = (13 << 4) | BLACK        # light green, as its story was
LAST = (12 << 4) | BLACK        # mid grey: "press a key"


def charset_glyphs(image):
    """A charset (font_data.c), ASCII 32-127: [(advance, byte columns or None,
    blank columns at the right)], and the height."""
    out = []
    for a in range(32, 128):
        g = image[mkcvt.screen_code(a) * 8:][:8]
        ink = 0
        for r in g:
            ink |= r
        if not ink:
            out.append((SPACE, None, 0))
            continue
        left = max(b for b in range(8) if ink & (1 << b))   # bit 7: leftmost
        right = min(b for b in range(8) if ink & (1 << b))
        out.append((left - right + 2, [[(r << (7 - left)) & 0xFF for r in g]], 1))
    return out, 8


def geos_record(path, point):
    """The point-size record `point` of a GEOS font in Convert format."""
    d = open(path, "rb").read()
    if d[30:58] != b"PRG formatted GEOS file V1.0" or d[21] != 1:
        raise SystemExit("mkintro: %s is not a VLIR GEOS file in Convert format" % path)
    table, pos = d[2 * BLOCK:3 * BLOCK], 3 * BLOCK
    for r in range(127):
        n, last = table[2 * r], table[2 * r + 1]
        if n == 0 and last == 0:
            break
        if n == 0:
            continue
        if r == point:
            return d[pos:pos + (n - 1) * BLOCK + last - 1]
        pos += n * BLOCK
    raise SystemExit("mkintro: %s has no %d-point size" % (path, point))


def geos_glyphs(rec):
    """A GEOS point-size record, ASCII 32-127: as charset_glyphs. A glyph is
    its cell of the bitstream, as wide as the font says (its spacing too)."""
    bpr, h = rec[1] | rec[2] << 8, rec[3]
    idx, data = rec[4] | rec[5] << 8, rec[6] | rec[7] << 8
    offs = [rec[idx + 2 * i] | rec[idx + 2 * i + 1] << 8 for i in range(97)]
    rows = [int.from_bytes(rec[data + y * bpr:data + (y + 1) * bpr], "big") for y in range(h)]

    def bit(y, x):
        return rows[y] >> (8 * bpr - 1 - x) & 1

    out = []
    for i in range(96):
        o, w = offs[i], offs[i + 1] - offs[i]
        ink = [x for x in range(w) if any(bit(y, o + x) for y in range(h))]
        if not ink:
            out.append((w, None, 0))
            continue
        cols = []
        for k in range((ink[-1] + 8) // 8):
            cols.append([sum(0x80 >> b for b in range(8)
                             if 8 * k + b < w and bit(y, o + 8 * k + b)) for y in range(h)])
        out.append((w, cols, w - 1 - ink[-1]))
    return out, h


def font_inc(gl, h, src):
    hang = max(t for _, c, t in gl if c)
    out = ["; generated by tools/mkintro.py from %s: do not edit." % src,
           "; The font, proportional, in byte columns (v2t.inc's font.inc).",
           "V2T_FONT_H = %d" % h, "V2T_FONT_HANG = %d" % hang,
           "        .pushseg", "        .segment \"RODATA\""]

    def table(label, vals):
        out.append(label + ":")
        for i in range(0, len(vals), 8):
            out.append("        .byte " + ",".join(vals[i:i + 8]))

    offs, data = [], []
    for _, cols, _ in gl:
        offs.append(len(data))
        for c in cols or []:
            data += c
    table("v2t_font_w", [str(w) for w, _, _ in gl])
    table("v2t_font_nb", [str(len(c or [])) for _, c, _ in gl])
    table("v2t_font_lo", ["<(v2t_font_data+%d)" % o for o in offs])
    table("v2t_font_hi", [">(v2t_font_data+%d)" % o for o in offs])
    table("v2t_font_data", ["$%02x" % b for b in data])
    out.append("        .popseg")
    return "\n".join(out) + "\n"


def width(gl, text):
    """Pixels of text, without the last glyph's blank columns (its hang)."""
    return sum(gl[ord(c) - 32][0] for c in text) - gl[ord(text[-1]) - 32][2]


def wrap(gl, text, px):
    lines, cur = [], ""
    for w in text.split():
        t = w if not cur else cur + " " + w
        if cur and width(gl, t) > px:
            lines.append(cur)
            cur = w
        else:
            cur = t
    if cur:
        lines.append(cur)
    return lines


def layout(gl, h, text, cols, leading):
    """[(colour, text, x, page y)], the page's height and SCR_VMAX."""
    px = cols * 8
    left = (320 - px) // 2
    pitch = h + leading
    rows = []
    for para in [p for p in text.replace("\r", "").split("\n\n") if p.strip()]:
        para = " ".join(para.split())
        clr = BODY
        if para.startswith("# "):
            clr, para = TITLE, para[2:]
        elif para.startswith("~ "):
            clr, para = LAST, para[2:]
        if rows:
            rows.append(None)
        for ln in wrap(gl, para, px):
            if width(gl, ln) > px:
                raise SystemExit("mkintro: %r is wider than %d cells" % (ln, cols))
            rows.append((clr, ln, left + (px - width(gl, ln)) // 2))
    top = SCREEN_LINES                      # just below the screen
    lines = [(c, t, x, top + i * pitch) for i, r in enumerate(rows) if r
             for (c, t, x) in [r]]
    tall = len(rows) * pitch - leading
    # stop with the text in the middle of the screen, or, taller than it,
    # with its last line 8 lines above the bottom
    vmax = top + max((tall - SCREEN_LINES) // 2, tall - SCREEN_LINES + 8)
    height = vmax + SCREEN_LINES + 8
    return lines, height, vmax


def intro_inc(lines, h, vmax):
    if len(lines) > 255:
        raise SystemExit("mkintro: %d lines, 255 at most" % len(lines))
    nrows = vmax // 8 + 27              # rows a buffer can show: base <= vmax + 8
    first, cnt, colour = [], [], []
    for j in range(nrows):
        hit = [i for i, (_, _, _, y) in enumerate(lines) if y < 8 * j + 8 and y + h > 8 * j]
        first.append(hit[0] if hit else 0)
        cnt.append(len(hit))
        colour.append(lines[hit[-1]][0] if hit else BODY)

    out = ["; generated by tools/mkintro.py from assets/intro.txt: do not edit.",
           "SCR_N = %d" % len(lines), "SCR_VMAX = %d" % vmax, "        .rodata"]

    def table(label, values):
        out.append(label + ":")
        for i in range(0, len(values), 16):
            out.append("        .byte " + ",".join(values[i:i + 16]))

    n = range(len(lines))
    table("scr_tlo", ["<scr_t%d" % i for i in n])
    table("scr_thi", [">scr_t%d" % i for i in n])
    table("scr_xlo", ["%d" % (lines[i][2] & 0xFF) for i in n])
    table("scr_xhi", ["%d" % (lines[i][2] >> 8) for i in n])
    table("scr_clr", ["$%02x" % lines[i][0] for i in n])
    table("scr_ylo", ["%d" % (lines[i][3] & 0xFF) for i in n])
    table("scr_first", ["%d" % v for v in first])
    table("scr_cnt", ["%d" % v for v in cnt])
    table("scr_rc", ["$%02x" % v for v in colour])
    for i, (_, text, _, _) in enumerate(lines):
        out.append("scr_t%d: .byte %s,0" % (i, ",".join("%d" % ord(c) for c in text)))
    return "\n".join(out) + "\n"


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--text", default="assets/intro.txt")
    ap.add_argument("--font", default="assets/fonts/puyallup.cvt",
                    help="a GEOS font in Convert format (.cvt), or a charset (.c)")
    ap.add_argument("--point", type=int, default=12, help="the .cvt's point size")
    ap.add_argument("--out", default="build/intro")
    ap.add_argument("--cols", type=int, default=27)
    ap.add_argument("--leading", type=int, default=2)
    a = ap.parse_args()
    if not 4 <= a.cols <= 38:
        ap.error("--cols: 4 to 38")
    if a.font.endswith(".cvt"):
        gl, h = geos_glyphs(geos_record(a.font, a.point))
    else:
        gl, h = charset_glyphs(mkcvt.read_image(a.font))
    if not 1 <= h <= 8 * VOFF:
        raise SystemExit("mkintro: the font is %d high, 1 to %d fit intro.s" % (h, 8 * VOFF))
    with open(a.text) as f:
        text = f.read()
    for ch in text:
        if ch not in "\n\r" and not 32 <= ord(ch) < 127:
            raise SystemExit("mkintro: %r is not in the font" % ch)
    lines, height, vmax = layout(gl, h, text, a.cols, a.leading)
    for _, t, _, _ in lines:
        for ch in t:
            if ch != " " and not gl[ord(ch) - 32][1]:
                raise SystemExit("mkintro: the font has no %r" % ch)
    os.makedirs(a.out, exist_ok=True)
    with open(os.path.join(a.out, "font.inc"), "w") as f:
        f.write(font_inc(gl, h, a.font))
    with open(os.path.join(a.out, "intro.inc"), "w") as f:
        f.write(intro_inc(lines, h, vmax))
    print("mkintro: %d lines, %d cells wide, stops at page line %d" % (len(lines), a.cols, vmax))


if __name__ == "__main__":
    main()
