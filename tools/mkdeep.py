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
"""

import argparse
import itertools
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mkiso  # noqa: E402

ART = os.path.join(mkiso.ROOT, "assets", "iso_deep.txt")

# The glyphs a level's square can be, in the painter's order: its classes.
# (offmap, round the level, is rock.)
GLYPHS = [".", "#", "?", ">", "<", "C"]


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
    for glyph in "><CC":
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


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--check", type=int, default=0, metavar="N")
    ap.add_argument("--seed", type=int, default=1)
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


if __name__ == "__main__":
    main()
