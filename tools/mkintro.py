#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The intro's page: the story, laid out for src/ow/intro.s.

    tools/mkintro.py [--text assets/intro.txt] [--font assets/fonts/puyallup.cvt]
                     [--point 12] [--out build/intro] [--cols 27] [--leading 2]

The intro (owintro, src/owintro.c and src/ow/intro.s) scrolls the story up
the screen smoothly before the party is made, as vic2orious's scroll demo
does (its asm/scroll.s, which intro.s is made from). This writes the page
it draws, OUT/intro.inc, in the font tools/mkgeosfont.py makes its font.inc
from (--font and --point must be the ones that was made with: the Makefile
gives neither to either). Any height up to 32 fits intro.s (its VOFF).

  - OUT/intro.inc: the page. The text is wrapped by those widths into a
    column COLS cells wide in the middle of the screen, and each line is
    centred in it. A paragraph that starts with "# " is a title; one that
    starts with "~ " is the last line, dimmer (the key to press); one that
    is "@ FILE" is a picture (below). Paragraphs are a blank line apart. The page starts just below the screen, and the
    scroll stops when the text sits in the middle of it (or, if it is taller
    than the screen, with its last line near the bottom).

Pictures: "@ FILE", FILE relative to the text's folder, is a hires picture,
a .png or a vic2orious .v2i, centred across the screen (it may be wider
than the column, up to 40 cells) and on whole character rows of the page,
so it scrolls with the text as part of the page: intro.s copies a row of
it into a bitmap where it would draw a row of text. Each 8x8 cell has two
colours, as any hires bitmap's. A .png is cut into cells from its top left
(its size a multiple of 8 both ways); each pixel takes the nearest of the
C64's colours, and a cell may hold two of them (black is the background
where a cell has one). A .v2i's bitmap and screen colours are taken (its
cells, wherever it was placed); its sprite layer, which a kernel timed to
fixed raster lines shows, cannot scroll and is left out, with a warning.

Tables (as vic2orious's scroll.inc, plus each line's x): SCR_N lines, SCR_VMAX
(the page line at the top of the screen when it stops), scr_tlo/thi (each
line's text), scr_xlo/xhi (its pixel x), scr_clr (its colour), scr_ylo (its
page y, low byte), and per character row of the page scr_first/scr_cnt (the
lines that touch it) and scr_rc (its colour: the last line's that touches it);
and for pictures, per character row of the page scr_pr (0, or the number of
the picture row it holds), and per picture row (numbered from 1) pr_bl/bh
(its bitmap bytes, 8 a cell), pr_cl/ch (its colours, one a cell, less
pr_c0: indexed by the screen column), pr_c0 (its first column), pr_w (its
cells) and pr_nlo/nhi (8 * pr_w).

Where the pictures go: 9 bytes a cell, the first LOW bytes of them (whole
pictures, in order) in RODATA, with the program below $4000, and every one
after in the segment PICS, $4400-$5FFF, which the scroll's bitmaps leave free
(cfg/c64-owintro.cfg). The file holds everything up to the last byte used, so
PICS costs about 1K of loading besides what is in it.
"""

import argparse
import os
import struct
import sys
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mkgeosfont  # noqa: E402

SCREEN_LINES = 192      # 24-row mode: what the screen shows of the page
VOFF = 4                # intro.s: a line may start 32 pixels above its row
LOW = 2800              # bytes of pictures kept with the program (see PICS above)
BLACK = 0
WHITE = 1
LIGHT_BLUE = 3
GREEN = 5
YELLOW = 7
LIGHT_GREEN = 13
MID_GREY = 12
BODY =    (LIGHT_GREEN << 4)       | BLACK # main body text, no prefix
HEADING = (YELLOW << 4) | BLACK # text prefixed with '#'
SUBHEAD = (GREEN << 4)       | BLACK # text prefixed with '##'
NOTE =    (MID_GREY << 4)    | BLACK # text prefixed with '~'


# The C64's colours (Pepto's palette, as vic2orious draws them), for a .png.
PALETTE = [(0, 0, 0), (255, 255, 255), (104, 55, 43), (112, 164, 178),
           (111, 61, 134), (88, 141, 67), (53, 40, 121), (184, 199, 111),
           (111, 79, 37), (67, 57, 0), (154, 103, 89), (68, 68, 68),
           (108, 108, 108), (154, 210, 132), (108, 94, 181), (149, 149, 149)]


class Picture:
    """A hires picture in cells: bitmap[row] (8 bytes a cell) and
    colours[row] (one a cell, ink << 4 | paper)."""

    def __init__(self, name, cols, bitmap, colours):
        self.name, self.cols, self.rows = name, cols, len(bitmap)
        self.bitmap, self.colours = bitmap, colours


def png_pixels(path):
    """(width, height, [(r, g, b)...]) of a non-interlaced 8-bit (or
    paletted 1-8 bit) .png, rows from the top."""
    d = open(path, "rb").read()
    if d[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit("mkintro: %s is not a .png" % path)
    i, idat, plte = 8, b"", None
    while i < len(d):
        n, t = struct.unpack_from(">I4s", d, i)
        body = d[i + 8:i + 8 + n]
        if t == b"IHDR":
            w, h, depth, ctype, _, _, lace = struct.unpack(">IIBBBBB", body)
        elif t == b"PLTE":
            plte = [tuple(body[j:j + 3]) for j in range(0, n, 3)]
        elif t == b"IDAT":
            idat += body
        i += 12 + n
    chans = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}.get(ctype)
    if lace or chans is None or (ctype != 3 and depth != 8) or (ctype == 3 and not plte):
        raise SystemExit("mkintro: %s: only 8-bit or paletted, non-interlaced .png" % path)
    bits = depth * chans
    stride = (w * bits + 7) // 8
    bpp = max(1, bits // 8)
    raw = zlib.decompress(idat)
    rows, prev = [], bytearray(stride)
    for y in range(h):
        f, line = raw[y * (stride + 1)], bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if f == 1:
                line[x] = (line[x] + a) & 255
            elif f == 2:
                line[x] = (line[x] + b) & 255
            elif f == 3:
                line[x] = (line[x] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(line)
        prev = line
    px = []
    for line in rows:
        for x in range(w):
            if ctype == 3:
                v = (line[x * depth // 8] >> (8 - depth - (x * depth) % 8)) & ((1 << depth) - 1)
                px.append(plte[v])
            elif ctype in (0, 4):
                v = line[x * chans]
                px.append((v, v, v))
            else:
                px.append(tuple(line[x * chans:x * chans + 3]))
    return w, h, px


def nearest(rgb):
    return min(range(16), key=lambda k: sum((a - b) ** 2 for a, b in zip(rgb, PALETTE[k])))


def load_png(path):
    w, h, px = png_pixels(path)
    if w % 8 or h % 8 or w > 320:
        raise SystemExit("mkintro: %s is %dx%d: whole cells (multiples of 8), "
                         "320 wide at most" % (path, w, h))
    idx = [nearest(p) for p in px]
    cols, bitmap, colours = w // 8, [], []
    for cy in range(h // 8):
        brow, crow = [], []
        for cx in range(cols):
            cell = [idx[(cy * 8 + y) * w + cx * 8 + x] for y in range(8) for x in range(8)]
            used = sorted(set(cell), key=lambda k: (k != 0, k))     # black first
            if len(used) > 2:
                raise SystemExit("mkintro: %s: the cell at column %d, row %d has %d colours "
                                 "(%s); hires has two a cell"
                                 % (path, cx, cy, len(used), ", ".join(map(str, used))))
            paper = used[0] if len(used) == 2 else 0
            ink = used[-1]
            for y in range(8):
                byte = 0
                for x in range(8):
                    if cell[y * 8 + x] == ink and ink != paper:
                        byte |= 0x80 >> x
                brow.append(byte)
            crow.append(ink << 4 | paper)
        bitmap.append(brow)
        colours.append(crow)
    return Picture(path, cols, bitmap, colours)


def unrle(src, dst, at):
    """vic2orious's zero-run-length streams: $00,n is n bytes left as they
    are (zero), $00,$00 ends."""
    i = 0
    while True:
        if src[i]:
            dst[at] = src[i]
            at, i = at + 1, i + 1
        elif src[i + 1]:
            at, i = at + src[i + 1], i + 2
        else:
            return


def load_v2i(path):
    d = open(path, "rb").read()[2:]
    if d[:3] != b"V2I" or d[3] != 6:
        raise SystemExit("mkintro: %s is not a version 6 .v2i" % path)
    cols, rows, col, row = d[4:8]
    klen, blen, slen, plen, bdst, sdst = struct.unpack_from("<6H", d, 8)
    flags = d[25]
    if flags & 2:
        raise SystemExit("mkintro: %s is multicolour: the intro scrolls hires" % path)
    at = 26
    if flags & 4:
        at += 4 + 64 * d[at + 3]
    if flags & 1:
        at += 2 + struct.unpack_from("<H", d, at)[0]
    at += klen
    bank = bytearray(0x4000)
    unrle(d[at:at + blen], bank, bdst)
    at += blen
    unrle(d[at:at + slen], bank, sdst)
    at += slen
    if any(d[at:at + plen][:-2]):
        print("mkintro: %s: its sprites are left out (only its bitmap scrolls)" % path)
    bitmap = [list(bank[0x2000 + (row + r) * 320 + col * 8:0x2000 + (row + r) * 320 + (col + cols) * 8])
              for r in range(rows)]
    colours = [list(bank[(row + r) * 40 + col:(row + r) * 40 + col + cols]) for r in range(rows)]
    return Picture(path, cols, bitmap, colours)


def load_picture(path):
    if path.lower().endswith(".v2i"):
        return load_v2i(path)
    if path.lower().endswith(".png"):
        return load_png(path)
    raise SystemExit("mkintro: %s: a picture is a .png or a .v2i" % path)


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


def layout(gl, h, text, cols, leading, folder="."):
    """[(colour, text, x, page y)], the pictures [(Picture, page y)], the
    page's height and SCR_VMAX."""
    px = cols * 8
    left = (320 - px) // 2
    pitch = h + leading
    top = SCREEN_LINES                      # just below the screen
    y, lines, pics, bottom = top, [], [], top
    for para in [p for p in text.replace("\r", "").split("\n\n") if p.strip()]:
        para = " ".join(para.split())
        if bottom > top:
            y += pitch                      # a blank line between paragraphs
        if para.startswith("@ "):
            pic = load_picture(os.path.join(folder, para[2:].strip()))
            if pic.cols > 40:
                raise SystemExit("mkintro: %s is %d cells wide, 40 at most" % (pic.name, pic.cols))
            y = (y + 7) // 8 * 8            # on whole character rows
            pics.append((pic, y))
            y += 8 * pic.rows
            bottom = y
            continue
        clr = BODY
        if para.startswith("# "):
            clr, para = HEADING, para[2:]
        elif para.startswith("## "):
            clr, para = SUBHEAD, para[2:]
        elif para.startswith("~ "):
            clr, para = NOTE, para[2:]
        for ln in wrap(gl, para, px):
            if width(gl, ln) > px:
                raise SystemExit("mkintro: %r is wider than %d cells" % (ln, cols))
            lines.append((clr, ln, left + (px - width(gl, ln)) // 2, y))
            bottom = y + h
            y += pitch
    tall = bottom - top
    # stop with the text in the middle of the screen, or, taller than it,
    # with its last line 8 lines above the bottom
    vmax = top + max((tall - SCREEN_LINES) // 2, tall - SCREEN_LINES + 8)
    height = vmax + SCREEN_LINES + 8
    return lines, pics, height, vmax


def intro_inc(lines, pics, h, vmax):
    if len(lines) > 255:
        raise SystemExit("mkintro: %d lines, 255 at most" % len(lines))
    nrows = vmax // 8 + 27              # rows a buffer can show: base <= vmax + 8
    first, cnt, colour, prow = [], [], [], [0] * nrows
    for j in range(nrows):
        hit = [i for i, (_, _, _, y) in enumerate(lines) if y < 8 * j + 8 and y + h > 8 * j]
        first.append(hit[0] if hit else 0)
        cnt.append(len(hit))
        colour.append(lines[hit[-1]][0] if hit else BODY)
    prs = []                            # picture rows: (picture number, its row, column)
    for k, (pic, y) in enumerate(pics):
        c0 = (40 - pic.cols) // 2
        for r in range(pic.rows):
            j = y // 8 + r
            if j < nrows:
                if cnt[j]:
                    raise SystemExit("mkintro: %s shares a row with text" % pic.name)
                prs.append((k, r, c0))
                prow[j] = len(prs)
    if len(prs) > 255:
        raise SystemExit("mkintro: %d rows of pictures, 255 at most" % len(prs))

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
    table("scr_pr", ["%d" % v for v in prow])
    rec = [(None, 0, 0)] + prs          # pr_* are numbered from 1
    table("pr_bl", ["<pic%d_b%d" % (k, r) if k is not None else "0" for k, r, _ in rec])
    table("pr_bh", [">pic%d_b%d" % (k, r) if k is not None else "0" for k, r, _ in rec])
    table("pr_cl", ["<(pic%d_c%d-%d)" % (k, r, c) if k is not None else "0" for k, r, c in rec])
    table("pr_ch", [">(pic%d_c%d-%d)" % (k, r, c) if k is not None else "0" for k, r, c in rec])
    table("pr_c0", ["%d" % c for _, _, c in rec])
    w = [pics[k][0].cols if k is not None else 0 for k, _, _ in rec]
    table("pr_w", ["%d" % v for v in w])
    table("pr_nlo", ["%d" % (8 * v & 255) for v in w])
    table("pr_nhi", ["%d" % (8 * v >> 8) for v in w])
    low, high = LOW, False
    for k, (pic, _) in enumerate(pics):
        low -= 9 * pic.cols * pic.rows
        if low < 0 and not high:
            high = True
            out.append('        .segment "PICS"')
        out.append("; %s, %dx%d cells" % (os.path.basename(pic.name), pic.cols, pic.rows))
        for r in range(pic.rows):
            for lab, data in (("b", pic.bitmap[r]), ("c", pic.colours[r])):
                out.append("pic%d_%s%d:" % (k, lab, r))
                for i in range(0, len(data), 16):
                    out.append("        .byte " + ",".join("$%02x" % v for v in data[i:i + 16]))
    out.append("        .rodata")
    for i, (_, text, _, _) in enumerate(lines):
        out.append("scr_t%d: .byte %s,0" % (i, ",".join("%d" % ord(c) for c in text)))
    return "\n".join(out) + "\n"


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--text", default="assets/intro.txt")
    ap.add_argument("--font", default=mkgeosfont.FONT,
                    help="a GEOS font in Convert format (.cvt), or a charset (.c)")
    ap.add_argument("--point", type=int, default=mkgeosfont.POINT, help="the .cvt's point size")
    ap.add_argument("--out", default="build/intro")
    ap.add_argument("--cols", type=int, default=27)
    ap.add_argument("--leading", type=int, default=2)
    a = ap.parse_args()
    if not 4 <= a.cols <= 38:
        ap.error("--cols: 4 to 38")
    gl, h = mkgeosfont.load(a.font, a.point)
    if not 1 <= h <= 8 * VOFF:
        raise SystemExit("mkintro: the font is %d high, 1 to %d fit intro.s" % (h, 8 * VOFF))
    with open(a.text) as f:
        text = f.read()
    for ch in text:
        if ch not in "\n\r" and not 32 <= ord(ch) < 127:
            raise SystemExit("mkintro: %r is not in the font" % ch)
    lines, pics, height, vmax = layout(gl, h, text, a.cols, a.leading,
                                       os.path.dirname(a.text) or ".")
    for _, t, _, _ in lines:
        for ch in t:
            if ch != " " and not gl[ord(ch) - 32][1]:
                raise SystemExit("mkintro: the font has no %r" % ch)
    os.makedirs(a.out, exist_ok=True)
    with open(os.path.join(a.out, "intro.inc"), "w") as f:
        f.write(intro_inc(lines, pics, h, vmax))
    cells = sum(p.cols * p.rows for p, _ in pics)
    print("mkintro: %d lines, %d picture%s (%d bytes), %d cells wide, stops at page line %d"
          % (len(lines), len(pics), "" if len(pics) == 1 else "s", 9 * cells, a.cols, vmax))


if __name__ == "__main__":
    main()
