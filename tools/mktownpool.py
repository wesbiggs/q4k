#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Write the pool of made towns into assets/towns.txt, once.

The towns the game makes rather than draws (one to a land, the islands',
home's ports: game.h's TOWN_PROC on) come from a pool of layouts in
towns.txt, after the drawn towns: `town madeN *`, the name * meaning the
game names it (and its inn, `ent N inn made *`), as it always has. This
tool makes the first pool with the generator's own model, tools/townref.py,
over a spread of seeds, lands and grounds, and appends it. From then on the
pool is towns.txt's like any town, to edit by hand: the tool refuses to
write a second time (--force does, replacing it).

Each layout has the generator's buildings (the inn, a shop, maybe a
third building and houses with a villager in) and ground (grass, wood,
swamp, shore or stones), but laid out for the oblique view, as
tools/isoreport.py --check wants it (layout(), below): doors on the
south and east walls, streets four squares wide, no alley narrower,
with two rows of open ground outside the gate.
Home's town is dealt one with an item shop, which the game makes its
magic shop, as the generator did.

  tools/mktownpool.py [--count N] [--force]
"""

import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import townref as tr

SRC = "assets/towns.txt"
SHOP = {tr.SHOP_WEAPON: "weapon", tr.SHOP_ARMOUR: "armour",
        tr.SHOP_ITEM: "item", tr.SHOP_BOW: "bow", tr.SHOP_MAGIC: "magic"}
HEAD = ("# The towns the game makes: a pool it deals from at random each game\n"
        "# (src/owiso.c), written by tools/mktownpool.py from the generator's\n"
        "# model and since edited by hand, held to the view's rules\n"
        "# (tools/isoreport.py --check). Named * (the game names them, and\n"
        "# their inns); people are an inn (ent N inn made *), shops and\n"
        "# villagers (ent N villager), and nobody who talks. Home's town is\n"
        "# one with an item shop, which there sells magic.\n")


W, H = 21, 19                           # the walled town; two rows outside
GAP = 4                                 # the rules' least gap but none
STOCK = {"inn": "B", "weapon": "/", "armour": ")", "item": "!",
         "bow": "}", "magic": "j"}
SIGN = {"inn": "i", "weapon": "X", "armour": "a", "item": "p",
        "bow": "y", "magic": "e"}


def buildings(seed, land, biome):
    """What the generator would build (tools/townref.py), as a list of
    (kind, villager) in its order: kind "inn", a shop's or None for a house,
    villager whether someone is at home; and its ground and scenery."""
    tiles, ents, _, _ = tr.build(seed, land, biome)
    at = {(x, y + 2): (k, p) for x, y, k, p in ents}
    out = []
    for y in range(tr.H):
        for x in range(tr.W):
            if tiles[y * tr.W + x] != tr.T_DOOR:
                continue
            k, p = at.get((x, y), (None, 0))
            if k == tr.ENT_INN:
                out.append(("inn", False))
            elif k == tr.ENT_SHOP:
                out.append((SHOP[p], False))
            else:
                out.append((None, k == tr.ENT_VILLAGER))
    order = {"inn": 0, None: 2}
    out.sort(key=lambda b: (order.get(b[0], 1), not b[1]))
    return (out, tr.GLYPH[tr.BIOME_GROUND[biome]],
            tr.GLYPH.get(tr.BIOME_SCENERY[biome]))


def row_plan(r, widths):
    """Where along a row (x 1 to W - 2) buildings of these widths stand:
    side by side, each run of them against a wall or another, with the
    ground between runs, and at the ends, either none or GAP at least.
    Returns their x0s."""
    free = W - 2 - sum(widths)
    slots = len(widths) + 1             # before each, and after the last
    most = min(free // GAP, slots)
    gaps = 1 + r.rnd() % most if most else 0
    if not widths:
        return []
    where = list(range(slots))
    for i in range(slots - 1, 0, -1):
        j = r.rnd() % (i + 1)
        where[i], where[j] = where[j], where[i]
    where = sorted(where[:gaps])
    size = {g: GAP for g in where}
    left = free - GAP * gaps
    while left:                         # the rest, a square at a time
        size[where[r.rnd() % gaps]] += 1
        left -= 1
    x, out = 1, []
    for i, w in enumerate(widths):
        x += size.get(i, 0)
        out.append(x)
        x += w
    return out


def layout(seed, land, biome):
    """A layout of towns.txt that keeps the view's rules (tools/isoreport.py
    --check): its rows, its ents' lines and its people.

    The town is two rows of buildings, the back one against the north
    wall and the front one GAP or more above the south wall, each
    building's door in its south wall (or its east, if the ground there
    is open), streets GAP wide or more between them, a building a wall's
    neighbour or GAP from it."""
    want, ground, scenery = buildings(seed, land, biome)
    r = tr.Rng(seed + 2, land)
    grid = [["#"] * W for _ in range(H)]
    for y in range(1, H - 1):
        for x in range(1, W - 1):
            grid[y][x] = "_"
    # the rows: the back one 4 or 5 tall, the front one 4, the streets
    # what is left, GAP each at least
    hb = 4 + r.rnd() % 2
    yb = 1                              # the back row's top
    yf = yb + hb + GAP + (5 - hb)       # the front row's
    hf = 4
    # who goes in which row: the inn and shops spread over both
    n = len(want)
    back = (n + 1) // 2 if r.rnd() & 1 else n // 2
    rows = [want[:back], want[back:]] if r.rnd() & 1 else \
        [want[n - back:], want[:n - back]]
    ents, signs = [], []
    for row, (y0, h) in zip(rows, ((yb, hb), (yf, hf))):
        for i in range(len(row) - 1, 0, -1):
            j = r.rnd() % (i + 1)
            row[i], row[j] = row[j], row[i]
        widths = []
        for kind, _ in row:
            widths.append(5 + r.rnd() % 2 if kind else 4 + r.rnd() % 3)
        while sum(widths) > W - 2 - GAP:
            widths[widths.index(max(widths))] -= 1
        xs = row_plan(r, widths)
        y1 = y0 + h - 1
        for y in range(y0, y1 + 1):     # the row's open ground
            for x in range(1, W - 1):
                grid[y][x] = ground
        for x in range(1, W - 1):       # scenery against the north wall,
            if y0 == 1 and scenery and r.rnd() % 3 == 0:
                grid[1][x] = scenery    # where it hides nothing
        nxt = xs[1:] + [W - 1]          # where the next wall east is
        for (kind, home), x0, w, xn in zip(row, xs, widths, nxt):
            x1 = x0 + w - 1
            for y in range(y0, y1 + 1):
                for x in range(x0, x1 + 1):
                    edge = y in (y0, y1) or x in (x0, x1)
                    grid[y][x] = "#" if edge else "_"
            if xn - x1 > GAP and r.rnd() % 4 == 0:
                top = 2 if kind in STOCK else 1     # (the stock's row)
                dy = y0 + top + r.rnd() % (h - 1 - top)
                grid[dy][x1] = "+"      # the east wall's door
                kx, ky = x1 - 2, dy     # the keeper, beyond the way in
                sx, sy = x1 + 1, dy + 1
            else:
                inner = list(range(x0 + 2, x1 - 1)) or [x0 + 1]
                dx = inner[r.rnd() % len(inner)]
                grid[y1][dx] = "+"
                kx, ky = dx, y1 - 2
                sx, sy = dx - 1, y1 + 1
            if kind in STOCK:
                grid[y0 + 1][x0 + 1] = grid[y0 + 1][x1 - 1] = STOCK[kind]
                if (kx, ky) in ((x0 + 1, y0 + 1), (x1 - 1, y0 + 1)):
                    ky += 1             # (not on the stock)
                signs.append((sx, sy, SIGN[kind]))
            if kind or home:
                ents.append((kx, ky, kind))
        if y0 > 1:                      # a paved way through each gap
            x = 1
            while x < W - 1:
                if grid[y0][x] == "#":
                    x += 1
                    continue
                e = x
                while e < W - 1 and grid[y0][e] != "#":
                    e += 1
                for y in range(y0, y1 + 1):
                    grid[y][(x + e - 1) // 2] = "_"
                x = e
    for x, y, g in signs:
        grid[y][x] = g
    ent_lines = []
    for k, (x, y, kind) in enumerate(ents, 1):
        grid[y][x] = str(k)
        if kind == "inn":
            ent_lines.append("ent %d inn made *" % k)
        elif kind:
            ent_lines.append("ent %d shop %s" % (k, kind))
        else:
            ent_lines.append("ent %d villager" % k)
    g = W // 2
    grid[H - 1][g] = "x"
    grid[H - 2][g] = "$"
    out = ["".join(row) for row in grid]
    # Open ground south of the gate, a path out through it and a tree or
    # two: in the oblique view the wood round a town stands two levels,
    # and right against the wall it would hide it, gate and all.
    r2 = tr.Rng(seed + 1, land)
    for k in range(2):
        row = ["t" if r2.rnd() % 7 == 0 else "." for _ in range(W)]
        row[g - 1:g + 2] = "___" if k == 0 else "._."
        out.append("".join(row))
    return out, ent_lines, ents


def pool(count):
    """count layouts unlike each other: no two with the same buildings in
    the same lots, the grounds in turn, and a third of them (at least)
    with an item shop, for home."""
    biomes = [0, 1, 4, 0, 2, 1, 3, 0]
    out, seen, items = [], set(), 0
    seed = 0
    while len(out) < count:
        for land in range(4):
            biome = biomes[len(out) % len(biomes)]
            rows, lines, ents = layout(seed, land, biome)
            sig = tuple(sorted((x, y, str(k)) for x, y, k in ents))
            has_item = any(k == "item" for _, _, k in ents)
            left = count - len(out)
            if sig in seen:
                continue
            if not has_item and left <= (count + 2) // 3 - items:
                continue
            seen.add(sig)
            items += has_item
            out.append((rows, lines))
            if len(out) == count:
                break
        seed += 37
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--count", type=int, default=16)
    ap.add_argument("--force", action="store_true")
    args = ap.parse_args()

    text = open(SRC).read()
    at = text.find(HEAD.split("\n")[0])
    if at < 0 and "\ntown made" in text:
        sys.exit("%s: made towns but no pool heading: edit by hand" % SRC)
    if at >= 0:
        if not args.force:
            sys.exit("%s has its pool already (edited by hand, maybe): "
                     "--force replaces it" % SRC)
        text = text[:at]
    text = text.rstrip("\n") + "\n\n" + HEAD
    for n, (rows, lines) in enumerate(pool(args.count)):
        text += "\ntown made%d *\n" % n
        text += "".join(l + "\n" for l in lines)
        text += "map\n" + "".join(r + "\n" for r in rows)
    open(SRC, "w").write(text)
    print("%s: %d made towns" % (SRC, args.count))


if __name__ == "__main__":
    main()
