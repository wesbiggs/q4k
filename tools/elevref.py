#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A model of src/lib/elev.s: the overworld land's three levels.

Once a land is built (home by the engine the first time it starts after the
bootstrap built it; a continent in the engine's build thread), grass,
forest, sand and swamp each get one of three levels, kept in the tile code's
top two bits:

    level 3, the highest: the code as it is ($60-$9F)
    level 2:              the code + $40
    level 1, the lowest:  the code + $80

Everything else -- water, the sea, bridges, roads, mountains, the places --
keeps its code, so it reads as the highest to its neighbours and never makes
a rise. The engine draws a rise on a square of grass or forest wherever a
neighbour's code is a lower level's (src/ow/smooth.s), and masks the bits
off wherever a tile is compared (engine.c's tile_at and the like).

The levels come from the distance to water, the sea and the lakes alike, and
to swamps, which are all of the lowest level: peeled off a ring at a time,
two rings for the lowest level (the coast, and the shore of every lake and
swamp, which so lie in hollows), three more for the middle, and the rest the
highest. The rings alternate eight ways and four, so they round off; with
two and three of them the highest never meets the lowest. Then land of the
lowest level beside a mountain goes up one (the foothills), but a swamp.

This is the C64's algorithm, to the same bytes, so that tools/roadref.py
--machine can hold home up against it.

  tools/elevref.py SEED    home's levels, as a map (1, 2, 3; . water;
                           ^ mountain; * anything else that keeps its code)
"""

import sys

W = 64
WATERISH = {0x04, 0x0A, 0x34, 0x35}     # water, bridge, dark, deep
LEVELLED = {0x00, 0x01, 0x05, 0x06}     # grass, forest, sand, swamp
SWAMP = 0x06
MOUNTAIN = 0x02
PEELS = [0, 0, 1, 1, 1]                 # the k each ring becomes

N8 = [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)]
N4 = [(0, -1), (-1, 0), (1, 0), (0, 1)]


def levels(tiles, h):
    """tiles: W * h tile codes, changed in place (and returned). The edge
    rows and columns are left alone (they are always sea)."""
    idx = [(t + 0xA0) & 0x3F for t in tiles]
    # k: 1 water, 0 swamp, 2 the rest of the land, not yet reached.
    k = [1 if i in WATERISH else 0 if i == SWAMP else 2 for i in idx]
    inner = [y * W + x for y in range(1, h - 1) for x in range(1, W - 1)]

    def low(j):                         # what the C64 reads as k 0 or 1:
        if j % W in (0, W - 1) or j // W in (0, h - 1):
            return tiles[j] < 0x80      # the edge, as its code
        return k[j] < 2

    for n, target in enumerate(PEELS):
        ways = N8 if n % 2 == 0 else N4
        marked = [i for i in inner
                  if k[i] == 2 and any(low(i + dy * W + dx) for dx, dy in ways)]
        for i in marked:                # (the C64 marks k 3 in place, and
            k[i] = target               # sets a row once past the next)

    for i in inner:
        if idx[i] not in LEVELLED:
            tiles[i] = idx[i] + 0x60
            continue
        kk = k[i]
        if kk == 0 and idx[i] != SWAMP and any(
                idx[i + dy * W + dx] == MOUNTAIN for dx, dy in N8):
            kk = 1                      # the foothills
        tiles[i] = (idx[i] + 0xE0 - (kk << 6)) & 0xFF
    return tiles


def level(t):
    """A code's level: 1-3, or None for one that keeps its code."""
    if t >= 0xE0:
        return 1
    if t >= 0xA0:
        return 2
    return 3 if (t - 0x60) & 0x3F in LEVELLED else None


def main():
    import roadref as rr
    _, tiles = rr.build(int(sys.argv[1], 0))
    tiles = levels(list(tiles), 64)
    for y in range(64):
        line = ""
        for t in tiles[y * W:y * W + W]:
            lv = level(t)
            idx = (t - 0x60) & 0x3F
            line += (str(lv) if lv else "." if idx in WATERISH
                     else "^" if idx == MOUNTAIN else "*")
        print(line)


if __name__ == "__main__":
    main()
