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

Each layout keeps the generator's shape (a walled town of six lots, the
gate south, the inn, a shop, maybe a third building and houses with a
villager in), with two rows of open ground outside the gate. Its ground is its own: grass, wood, swamp, shore or stones.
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
        "# model and since edited by hand. Named * (the game names them, and\n"
        "# their inns); people are an inn (ent N inn made *), shops and\n"
        "# villagers (ent N villager), and nobody who talks. Home's town is\n"
        "# one with an item shop, which there sells magic.\n")


def layout(seed, land, biome):
    """A layout of towns.txt: its rows and its ents' lines."""
    tiles, ents, start, _ = tr.build(seed, land, biome)
    grid = [[tr.GLYPH[tiles[y * tr.W + x]] for x in range(tr.W)]
            for y in range(tr.H)]
    lines = []
    for n, (x, y, kind, param) in enumerate(ents, 1):
        grid[y][x] = str(n)
        if kind == tr.ENT_INN:
            lines.append("ent %d inn made *" % n)
        elif kind == tr.ENT_SHOP:
            lines.append("ent %d shop %s" % (n, SHOP[param]))
        else:
            lines.append("ent %d villager" % n)
    grid[start[1]][start[0]] = "$"
    rows = ["".join(r) for r in grid]
    # Open ground south of the gate, a path out through it and a tree or
    # two: in the oblique view the wood round a town stands two levels,
    # and right against the wall it would hide it, gate and all.
    g = tr.W // 2
    r = tr.Rng(seed + 1, land)
    for k in range(2):
        row = ["t" if r.rnd() % 7 == 0 else "." for _ in range(tr.W)]
        row[g - 1:g + 2] = "___" if k == 0 else "._."
        rows.append("".join(row))
    return rows, lines, ents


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
            sig = tuple(sorted((x, y, k) for x, y, k, _ in ents))
            has_item = any(k == tr.ENT_SHOP and p == tr.SHOP_ITEM
                           for _, _, k, p in ents)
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
