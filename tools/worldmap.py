#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Draw the whole open world for a seed, to scale: the 4 by 4 torus of
64-square cells (src/ow/world.c's grid), Keldmarch with its roads, the
four continents, and the open sea's islands (src/lib/ow_isles.c and
src/isl/isl_draw.s, modelled here), as tile colours, a square a block of
pixels. The world's last column and row are open sea; the picture is
moved 32 squares on both ways so that they make a border all round.

  tools/worldmap.py SEED OUT.png [--scale N]   also lists the islands'
                                                places, by world square

The land is isleref.py's and roadref.py's; the islands are modelled from
the C64's code but not checked against it.
"""

import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import isleref as ir        # noqa: E402
import roadref as rr        # noqa: E402

from PIL import Image, ImageDraw   # noqa: E402

CW = CH = 64
GW, GH = 4, 4
GRID = [[0, 0, 1, 0],           # world.c's: continent d + 1, home 5
        [0, 4, 5, 2],
        [0, 0, 3, 0],
        [0, 0, 0, 0]]
# Where the picture starts in the world: halfway into the last column
# (the first, round the wrap) and the last row, so that they make a border.
SX, SY = 32, 256 - 32
ISLE_TOP = 16

# ow_isles.c
NO_ISLES = [0x05, 0x0F, 0x05, 0x0F]
GROUND = [ir.T_GRASS, ir.T_FOREST, ir.T_SHORE, ir.T_SWAMP,
          ir.T_GRASS, ir.T_FOREST, ir.T_GRASS, ir.T_SHORE]
SECOND = [ir.T_FOREST, ir.T_MOUNTAIN, ir.T_GRASS, ir.T_SHORE,
          ir.T_SWAMP, ir.T_FOREST, ir.T_GRASS, ir.T_MOUNTAIN]

COL = {ir.T_DEEP: (0x35, 0x28, 0x79), ir.T_WATER: (0x6C, 0x5E, 0xB5),
       ir.T_GRASS: (0x58, 0x8D, 0x43), ir.T_FOREST: (0x2E, 0x5A, 0x22),
       ir.T_SHORE: (0xD8, 0xC6, 0x7A), ir.T_SWAMP: (0x5E, 0x6B, 0x3A),
       ir.T_MOUNTAIN: (0x95, 0x95, 0x95), rr.T_ROAD: (0x8B, 0x5A, 0x2B),
       ir.T_TOWN: (0xFF, 0xFF, 0xFF), ir.T_CASTLE: (0xFF, 0xD7, 0x00),
       ir.T_DUNGEON: (0xFF, 0x30, 0x30), ir.T_LAIR: (0xFF, 0x00, 0xFF)}


class Lfsr:
    def __init__(self, s):
        self.s = s & 0xFFFF

    def rnd(self):
        return ir.Isle.rnd(self)


def slot_of(seed, d):
    p, v = [0, 1, 2, 3], seed & 0xFF
    for i in (3, 2, 1):
        v = (v * 5 + 3) & 0xFF
        j = (v >> 5) % (i + 1)
        p[i], p[j] = p[j], p[i]
    return p[d]


def isles_make(seed):
    """Each cell's islands: (place tile, place x, [(block, mlo, mhi, base,
    alt, alo, ahi)])."""
    out = []
    for c in range(GW * GH):
        if NO_ISLES[c >> 2] & (1 << (c & 3)):
            out.append(None)
            continue
        g = Lfsr((seed << 8) + c * 41 + 1)
        g.rnd()
        g.rnd()

        def one_to_six():
            while True:
                v = g.rnd() & 7
                if v <= 5:
                    return v + 1
        n = 3 + (g.rnd() & 3)
        isl, ptile, px = [], None, None
        for i in range(n):
            while True:
                b = one_to_six() * 8 + one_to_six()
                if b not in [e[0] for e in isl]:
                    break
            while True:
                t = g.rnd() & 15
                if t:
                    break
            x, y = g.rnd() & 3, 0
            if i == 0:
                ptile = ir.T_TOWN if g.rnd() & 1 else ir.T_DUNGEON
                px = x
            m = 1 << x
            k, steps = 1, 0
            while k < t and steps < 200:
                d = g.rnd() & 3
                if d == 0:
                    x = min(x + 1, 3)
                elif d == 1:
                    x = max(x - 1, 0)
                elif d == 2:
                    y = min(y + 1, 3)
                else:
                    y = max(y - 1, 0)
                q = 1 << (y * 4 + x)
                if not m & q:
                    m |= q
                    k += 1
                steps += 1
            base = GROUND[g.rnd() & 7]
            alt = SECOND[g.rnd() & 7]
            alo = g.rnd() & g.rnd()
            ahi = g.rnd() & g.rnd()
            isl.append((b, m, base, alt, alo | ahi << 8))
        out.append((ptile, px, isl))
    return out


def draw_isles(world, cells):
    places = []
    for c, e in enumerate(cells):
        if not e:
            continue
        ptile, px, isl = e
        ox, oy = (c % GW) * CW, (c // GW) * CH
        for i, (b, m, base, alt, amask) in enumerate(isl):
            bx, by = (b & 7) * 8, (b >> 3) * 8

            def has(x, y):
                return 0 <= x < 4 and 0 <= y < 4 and m >> (y * 4 + x) & 1
            for my in range(-2, 6):
                for mx in range(-2, 6):
                    wx, wy = ox + bx + mx + 2, oy + by + my + 2
                    if has(mx, my):
                        k = my * 4 + mx
                        if i == 0 and k == px:
                            t = ptile
                            places.append((c, "town" if t == ir.T_TOWN
                                           else "cave", wx, wy))
                        else:
                            t = alt if amask >> k & 1 else base
                    elif any(has(mx + dx, my + dy)
                             for dy in (-1, 0, 1) for dx in (-1, 0, 1)):
                        t = ir.T_WATER
                    else:
                        continue
                    world[wy][wx] = t
    return places


def build_world(seed):
    world = [[ir.T_DEEP] * (CW * GW) for _ in range(CH * GH)]
    for gy in range(GH):
        for gx in range(GW):
            k = GRID[gy][gx]
            if k == 5:
                tiles = [rr.plain(t) for t in rr.build(seed)[1]]
                h, top = ir.HOME_H, 0
            elif k:
                d = k - 1
                story = ir.G_DUNGEON if slot_of(seed, d) & 1 else ir.G_TOWN
                tiles = ir.build(seed, d, story).tiles
                h, top = ir.H, ISLE_TOP
            else:
                continue
            for y in range(h):
                for x in range(CW):
                    world[gy * CH + top + y][gx * CW + x] = tiles[y * CW + x]
    return world, draw_isles(world, isles_make(seed))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("seed", type=lambda s: int(s, 0))
    ap.add_argument("out")
    ap.add_argument("--scale", type=int, default=3)
    a = ap.parse_args()
    world, places = build_world(a.seed)
    s = a.scale
    w, h = CW * GW, CH * GH
    img = Image.new("RGB", (w * s, h * s))
    px = img.load()
    for y in range(h):
        for x in range(w):
            c = COL[world[(y + SY) % h][(x + SX) % w]]
            for dy in range(s):
                for dx in range(s):
                    px[x * s + dx, y * s + dy] = c
    d = ImageDraw.Draw(img)
    for g in range(GW):
        z = (g * CW - SX) % w * s
        d.line([(z, 0), (z, h * s)], fill=(90, 80, 150))
        z = (g * CH - SY) % h * s
        d.line([(0, z), (w * s, z)], fill=(90, 80, 150))
    # What one screen shows (20 by 11 squares), in the sea south-east of
    # home.
    x0, y0 = (3 * CW + 4 - SX) * s, (2 * CH + 4 - SY) % h * s
    d.rectangle([x0, y0, x0 + 20 * s - 1, y0 + 11 * s - 1],
                outline=(255, 255, 255))
    img.save(a.out)
    flat = [t for row in world for t in row]
    n = len(flat)
    deep = flat.count(ir.T_DEEP)
    shal = flat.count(ir.T_WATER)
    print("seed %d: %d by %d squares; deep sea %.1f%%, shallows %.1f%%, "
          "land %.1f%%" % (a.seed, w, h, 100 * deep / n, 100 * shal / n,
                           100 * (n - deep - shal) / n))
    for c, kind, x, y in places:
        print("cell %d: a %s at %d,%d" % (c, kind, x, y))


if __name__ == "__main__":
    main()
