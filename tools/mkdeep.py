#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Quest for the King -- the oblique view's dungeon painter, its offline half.

A dungeon level is generated on the C64 (src/lib/dungeon.c), so it cannot
be drawn offline as a town is (tools/mkiso.py): the C64 has to paint it,
and repaint it square by square as the fog lifts. This makes what the
painter needs and checks it against mkiso.py's drawing.

The level is drawn as mkiso.py --scene draws the dungeon
(assets/iso_deep.txt), at scale 1 and cut down: nothing stands more than a
level, so nothing hides a row of floor. At that size every character of the
drawing is painted by a few squares near it, and each face's art is tiled
from the face, not from the screen: so a character is a function of the
glyphs of those squares alone. Which squares, relative to the one whose
ground the character's row is, depends only on the character's parity
(neighbours()); for each parity the table (table()) gives, for every
combination of their glyphs, the character. painted() paints a level that
way and check() compares it with mkiso.py's draw() and cut() of the whole,
on random levels.

    tools/mkdeep.py [--check N] [--seed S]

prints the neighbourhoods, the table's size and the characters it needs,
and with --check paints N random levels both ways and fails on a
difference.

The masks (which of a sprite's pixels what is nearer hides, mkiso.py's
mask_of()) come the same way: a sprite on a square is covered only by the
two squares in front of it, (0, 1) and (1, 1), and only by whether each
stands up (masks()). --emit writes what owdeep (src/owiso.c built with
ISO_DEEP) paints with: src/iso/deep_data.s, deep_data.h and (for
src/iso/deep.s) deep_data.inc.
"""

import argparse
import functools
import itertools
import operator
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mkiso  # noqa: E402

ART = os.path.join(mkiso.ROOT, "assets", "iso_deep.txt")

# The glyphs a level's square can be, in the painter's order: its classes.
# (offmap, round the level, is rock.)
GLYPHS = [".", "#", "?", ">", "<", "C", "c"]     # (c: a chest taken)


def load():
    mkiso.SCALE = 1
    palette, surfaces, columns = mkiso.read_art(ART, 1)
    columns["offmap"] = columns["#"]
    return palette, surfaces, columns


def drawn(grid, columns, surfaces):
    """mkiso.py's drawing of a grid (rows of glyphs), cut down to a level:
    the picture and the row of its front."""
    H, W = len(grid), len(grid[0])
    return mkiso.draw(grid, W, H, columns, surfaces, False, set(), {}, 1, 1,
                      cap=1)


def touched(grid, columns, surfaces):
    """For each character cell of the drawing, the squares that painted a
    pixel of it: drawn once per square, that square alone something other
    than floor, against a picture of all floor."""
    H, W = len(grid), len(grid[0])
    plain = [["."] * W for _ in range(H)]
    base, _ = drawn(plain, columns, surfaces)
    who = {}
    for y in range(H):
        for x in range(W):
            for g in ("#", "?"):        # a block, and a block of no colour
                one = [r[:] for r in plain]
                one[y][x] = g
                pic, _ = drawn(one, columns, surfaces)
                for r in range(pic.rows):
                    for c in range(pic.cols):
                        for yy in range(8):
                            i0 = (r * 8 + yy) * pic.cols * 4 + c * 4
                            if pic.pen[i0:i0 + 4] != base.pen[i0:i0 + 4] or \
                                    pic.colour[i0:i0 + 4] != \
                                    base.colour[i0:i0 + 4]:
                                who.setdefault((r, c), set()).add((x, y))
                                break
    return who, base


def reference(r, c, H, y0):
    """The square whose ground row a character is on, and the parity: the
    square at depth d = y0 - r whose lowest row starts at column 2x + d."""
    d = y0 - r
    y = H - 1 - d
    p = (c - d) & 1
    x = (c - d) >> 1
    return x, y, p


def neighbours(columns, surfaces):
    """The squares that paint a character, relative to its reference square,
    for each parity: found on a level of floor with each square in turn
    made a block (only blocks reach past their own ground)."""
    W, H = 7, 7
    grid = [["."] * W for _ in range(H)]
    who, base = touched(grid, columns, surfaces)
    y0 = base.rows - 1
    offs = {0: set(), 1: set()}
    for (r, c), sqs in who.items():
        x, y, p = reference(r, c, H, y0)
        if not (2 <= x < W - 2 and 2 <= y < H - 2):
            continue                    # (the edges see fewer)
        for (sx, sy) in sqs:
            offs[p].add((sx - x, sy - y))
    for p in offs:          # the reference square paints its own ground
        offs[p].add((0, 0))
    return {p: sorted(offs[p]) for p in offs}


def cell_key(pic, r, c, fill, own_bg):
    """One character of a picture, as mkiso.py's cut() makes it: its bits
    and its own colour."""
    charset, index = [], {}
    sub = mkiso.Picture(1, 1)
    for yy in range(8):
        for xx in range(4):
            i = (r * 8 + yy) * pic.cols * 4 + c * 4 + xx
            j = yy * 4 + xx
            sub.pen[j], sub.colour[j] = pic.pen[i], pic.colour[i]
            sub.surf[j], sub.near[j] = pic.surf[i], pic.near[i]
    mkiso.cut(sub, fill, charset, index, own_bg)
    return charset[0]


def table(offs, columns, surfaces, palette):
    """For each parity, every combination of glyphs on its neighbours: the
    character (bits, own colour), drawn on a small level with the
    reference square in its middle."""
    fill = surfaces[columns["#"]["top"]]
    span = 3
    W = H = 2 * span + 1
    out = {}
    for p, nb in offs.items():
        # a character of parity p whose reference square is the middle
        for combo in itertools.product(range(len(GLYPHS)), repeat=len(nb)):
            grid = [["."] * W for _ in range(H)]
            for (dx, dy), g in zip(nb, combo):
                grid[span + dy][span + dx] = GLYPHS[g]
            pic, y0 = drawn(grid, columns, surfaces)
            d = H - 1 - span
            r = y0 - d
            c = 2 * span + d + p
            out[(p,) + combo] = cell_key(pic, r, c, fill, palette[0])
    return out


def painted(grid, offs, tab):
    """A level painted by the table: the character map, as keys, for the
    cells whose reference square and neighbours are all on the level."""
    H, W = len(grid), len(grid[0])
    cols = 2 * (W - 1) + (H - 1) + 3
    rows = H + 1
    y0 = rows - 1
    gi = {g: i for i, g in enumerate(GLYPHS)}
    out = {}
    for r in range(rows):
        for c in range(cols):
            x, y, p = reference(r, c, H, y0)
            combo = []
            for dx, dy in offs[p]:
                xx, yy = x + dx, y + dy
                if not (0 <= xx < W and 0 <= yy < H):
                    break
                combo.append(gi[grid[yy][xx]])
            else:
                out[(r, c)] = tab[(p,) + tuple(combo)]
    return out


def random_level(W, H, rng):
    """Rock with rooms and corridors cut out of it, the way down and up,
    chests, and fog over some of it: like enough to the generator's for
    the painter, which only sees neighbourhoods."""
    g = [["#"] * W for _ in range(H)]
    for _ in range(rng.randint(3, 7)):
        w, h = rng.randint(2, min(8, W - 3)), rng.randint(2, min(6, H - 3))
        x, y = rng.randint(1, W - w - 1), rng.randint(1, H - h - 1)
        for yy in range(y, y + h):
            for xx in range(x, x + w):
                g[yy][xx] = "."
    for _ in range(rng.randint(2, 6)):
        if rng.random() < 0.5:
            y, x0, x1 = rng.randint(1, H - 2), *sorted(rng.sample(
                range(1, W - 1), 2))
            for xx in range(x0, x1 + 1):
                g[y][xx] = "."
        else:
            x, y0, y1 = rng.randint(1, W - 2), *sorted(rng.sample(
                range(1, H - 1), 2))
            for yy in range(y0, y1 + 1):
                g[yy][x] = "."
    for glyph in "><CCc":
        y, x = rng.randint(1, H - 2), rng.randint(1, W - 2)
        g[y][x] = glyph
    for _ in range(rng.randint(0, 4)):          # fog, in blots
        x, y = rng.randint(0, W - 1), rng.randint(0, H - 1)
        for yy in range(max(0, y - 2), min(H, y + 3)):
            for xx in range(max(0, x - 3), min(W, x + 4)):
                g[yy][xx] = "?"
    return g


def check(n, seed, offs, tab, columns, surfaces, palette):
    rng = random.Random(seed)
    fill = surfaces[columns["#"]["top"]]
    for k in range(n):
        W, H = rng.randint(8, 20), rng.randint(6, 14)
        grid = random_level(W, H, rng)
        pic, y0 = drawn(grid, columns, surfaces)
        whole = {}
        for (r, c) in painted(grid, offs, tab):
            whole[(r, c)] = cell_key(pic, r, c, fill, palette[0])
        mine = painted(grid, offs, tab)
        bad = [rc for rc in mine if mine[rc] != whole[rc]]
        if bad:
            sys.exit("mkdeep: level %d (%dx%d): %d characters differ, "
                     "the first at %s\n%s" % (k, W, H, len(bad), bad[0],
                                              "\n".join("".join(r)
                                                        for r in grid)))
    print("mkdeep: %d random levels painted as mkiso.py draws them" % n)


def tall(columns, g):
    """Whether a glyph stands up off the ground (a level, cut down)."""
    return columns[g]["h"] > 0


def masks(columns, surfaces, mixed=False):
    """The squares in front of a sprite's that can hide part of it, and
    for each combination of them standing up or not (bit 1 the first,
    bit 0 the second), its mask: checked on a level of floor with every
    other glyph on every other square in turn, and with each tall glyph
    on those two. All the tall glyphs must hide the same, or, mixed, a mask
    is all that any of them hides."""
    W = H = 9
    plain = [["."] * W for _ in range(H)]
    pic, y0 = drawn(plain, columns, surfaces)
    none = mkiso.mask_of(pic, 4, 4, H, y0)
    near = set()
    for y in range(H):
        for x in range(W):
            if (x, y) == (4, 4):
                continue
            for g in GLYPHS:
                grid = [r[:] for r in plain]
                grid[y][x] = g
                p, _ = drawn(grid, columns, surfaces)
                if mkiso.mask_of(p, 4, 4, H, y0) != none:
                    near.add((x - 4, y - 4))
    near = sorted(near)
    if near != [(0, 1), (1, 1)]:
        sys.exit("mkdeep: a sprite is hidden by %s, not (0, 1) and (1, 1)"
                 % near)
    talls = [g for g in GLYPHS if tall(columns, g)]
    out = []
    for k in range(4):
        seen = set()
        for ga in (talls if k & 2 else ["."]):
            for gb in (talls if k & 1 else ["."]):
                grid = [r[:] for r in plain]
                grid[5][4], grid[5][5] = ga, gb
                p, _ = drawn(grid, columns, surfaces)
                seen.add(mkiso.mask_of(p, 4, 4, H, y0))
        if mixed:
            seen = {tuple(functools.reduce(operator.or_, b)
                          for b in zip(*seen))}
        if len(seen) != 1:
            sys.exit("mkdeep: the tall glyphs hide a sprite differently")
        out.append(seen.pop())
    return out


def emit(offs, tab, chars, msk, palette, columns):
    """src/iso/deep_data.s and deep_data.h: the characters and their own
    colours, the table (by parity, then the three squares' glyphs as a
    number in base len(GLYPHS), in neighbours()' order) and the masks."""
    if offs != {0: [(-1, 0), (0, 0), (0, 1)], 1: [(0, 0), (0, 1), (1, 1)]}:
        sys.exit("mkdeep: the painter (owiso.c's paint_row()) has the "
                 "neighbourhoods by heart, and they have changed")
    num = {k: i for i, k in enumerate(chars)}
    n = len(GLYPHS)
    o = []
    w = o.append
    w("; Generated by tools/mkdeep.py from assets/iso_deep.txt: do not edit.")
    w("; What owdeep paints a dungeon level with (src/owiso.c, ISO_DEEP).")
    w("")
    w("        .export _deep_chars, _deep_ccol, _deep_tab, _deep_masks")
    w('        .segment "DEEPCHR"     ; (MAIN: copied out as owdeep starts)')
    w("; The characters, %d" % len(chars))
    w("_deep_chars:")
    for bits, _ in chars:
        w("        .byte " + ", ".join("$%02X" % b for b in bits))
    w("; Each one's own colour, multicolour on")
    w("_deep_ccol:")
    cc = [(c & 7) | 8 for _, c in chars]
    for i in range(0, len(cc), 16):
        w("        .byte " + ", ".join(str(v) for v in cc[i:i + 16]))
    w('        .segment "RODATA"')
    w("; The table: parity 0, then 1, each %d entries by the glyphs of its" % n ** 3)
    w("; three squares, %da + %db + c" % (n * n, n))
    w("_deep_tab:")
    for p in (0, 1):
        v = [num[tab[(p, a, b, c)]] for a in range(n) for b in range(n)
             for c in range(n)]
        for i in range(0, len(v), 18):
            w("        .byte " + ", ".join(str(x) for x in v[i:i + 18]))
    w("; The masks, 16 bytes each: by whether the squares in front, (0, 1)")
    w("; and (1, 1), stand up (2 and 1)")
    w("_deep_masks:")
    for m in msk:
        w("        .byte " + ", ".join("$%02X" % b for b in m))
    open(os.path.join(mkiso.ROOT, "src", "iso", "deep_data.s"), "w").write(
        "\n".join(o) + "\n")
    tl = "".join("1" if tall(columns, g) else "0" for g in GLYPHS)
    h = """/* Generated by tools/mkdeep.py from assets/iso_deep.txt: do not edit.
   What owdeep paints a dungeon level with (src/iso/deep_data.s). */

#ifndef DEEP_DATA_H
#define DEEP_DATA_H

#define DEEP_NCHARS %d
#define DEEP_PAL0 %d    /* the background's three pens */
#define DEEP_PAL1 %d
#define DEEP_PAL2 %d
/* A square's glyph, the painter's class: */
#define DG_FLOOR  0
#define DG_ROCK   1
#define DG_UNSEEN 2
#define DG_DOWN   3
#define DG_UP     4
#define DG_CHEST  5
#define DG_OPEN   6     /* a chest taken */
#define DG_N      %d
/* which glyphs stand up (a bit each, DG_FLOOR the lowest): they hide
   what is behind them (the masks) */
#define DG_TALL   0x%02X

extern const unsigned char deep_chars[DEEP_NCHARS * 8];
extern const unsigned char deep_ccol[DEEP_NCHARS];
extern const unsigned char deep_tab[2 * DG_N * DG_N * DG_N];
extern const unsigned char deep_masks[4 * 16];

#endif
""" % (len(chars), palette[0], palette[1], palette[2], n,
       sum(1 << i for i, g in enumerate(GLYPHS) if tall(columns, g)))
    open(os.path.join(mkiso.ROOT, "src", "iso", "deep_data.h"), "w").write(h)
    inc = ["; Generated by tools/mkdeep.py from assets/iso_deep.txt: do not edit.",
           "; A square's glyph, the painter's class (deep_data.h's, for deep.s).",
           ""]
    for i, name in enumerate(["FLOOR", "ROCK", "UNSEEN", "DOWN", "UP",
                              "CHEST", "OPEN"]):
        inc.append("DG_%-7s = %d" % (name, i))
    inc.append("DG_N       = %d" % n)
    inc.append("DG_TALL    = $%02X" % sum(1 << i for i, g in enumerate(GLYPHS)
                                          if tall(columns, g)))
    open(os.path.join(mkiso.ROOT, "src", "iso", "deep_data.inc"), "w").write(
        "\n".join(inc) + "\n")
    print("mkdeep: wrote src/iso/deep_data.s, deep_data.h, deep_data.inc")


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--check", type=int, default=0, metavar="N")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--emit", action="store_true")
    args = ap.parse_args()
    palette, surfaces, columns = load()
    offs = neighbours(columns, surfaces)
    for p in sorted(offs):
        print("mkdeep: parity %d: %d squares %s" % (p, len(offs[p]),
                                                    offs[p]))
    tab = table(offs, columns, surfaces, palette)
    chars = sorted(set(tab.values()))
    print("mkdeep: table %d entries, %d characters" % (len(tab), len(chars)))
    if args.check:
        check(args.check, args.seed, offs, tab, columns, surfaces, palette)
    if args.emit:
        emit(offs, tab, chars, masks(columns, surfaces), palette, columns)


if __name__ == "__main__":
    main()
