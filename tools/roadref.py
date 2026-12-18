#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A model of src/lib/ow_roads.s: the open world's roads on home.

After home is built, the bootstrap (src/openworld.c) loads the ow-roads
module (src/roads/roads.s), which works out home's levels (elev.s,
tools/elevref.py) and then lays one network of roads joining Millford, the
castle, home's own town and the four ports, and then makes each landing its
port's town. The roads are Prim's algorithm on the grid: a search from
everything already joined (Millford at first, then every road square and
every place joined so far) stops at the first place not yet joined that it
meets, which is therefore the nearest, and the way back to the network is
laid as road; then again, until every place is joined. A road is laid only
on grass, forest, sand and swamp -- never on a mountain or water, nor
through another place -- and four ways, never diagonally.

The search is Dial's: a step costs 1 on the level it is on and C (4) onto
another level, so a road keeps to one level where it can and goes up or
down where it must, which is roughly how a road follows the land. It keeps
NB (5) queues, one for each distance mod NB, each a ring of 256 squares, and
each square's distance mod M (15), plus one (0: not seen), which is all the
way back needs: a neighbour is on the way back when its number is the step's
cost less, round the cycle. On the way back it keeps going the way it was
going while it can, so a road turns as few times as it may. This is the
C64's algorithm step for step, so the same land gives the same roads.

  tools/roadref.py SEED            draw home with its roads
  tools/roadref.py --check N       every seed below N: all joined, no road on
                                   anything but grass, forest, sand or swamp,
                                   and no queue over its 256
  tools/roadref.py --machine SEED  the open world's bootstrap on an emulated
                                   C64 (dist/openworld.d81): its home, roads
                                   and all, read out of the RAM under the I/O
                                   area and held up against the model's, for
                                   the tests' quick start (seed 1) and then
                                   SEED (N in the engine)
"""

import os
import sys
import time

import isleref as ir

W = H = 64
T_ROAD = 0x96           # assets/overworld.txt's `code road`
ROADABLE = {ir.T_GRASS, ir.T_FOREST, ir.T_SHORE, ir.T_SWAMP}
# Millford, the castle and home's town, in home's places (isle.h's order).
PLACES = (0, 1, 4)
STEPS = ((0, -1), (1, 0), (0, 1), (-1, 0))     # N E S W


BLOCK, ROAD, GOAL = 0x80, 0x40, 0x20     # ow_roads.s's grid's bits
LEVEL = 0x30            # an open square's level, 1-3, in these two bits
DIST = 0x0F             # and its distance mod M, plus one (0: not seen)
JOINED = BLOCK | 1      # a place joined: a source, at distance 0
C = 4                   # a step to another level costs this many
M = 15                  # distances are kept mod this (more than 2C + 1)
NB = C + 1              # the queues: one for each distance in reach


def open_square(t):
    """The grid's byte for home's tile t, levelled (elevref.py): its level
    in LEVEL if a road may go there, else BLOCK."""
    if t >= 0xE0:
        t, lv = t - 0x80, 0x10
    elif t >= 0xA0:
        t, lv = t - 0x40, 0x20
    else:
        lv = 0x30
    return lv if t in ROADABLE else BLOCK


def lay(tiles, places, ports, stats=None):
    """The roads, laid into `tiles` (a list of 64 * 64 tile codes, levelled
    already). `places` are home's (x, y) in isle_fx's order, `ports` its
    four landings. The grid is a byte a square: BLOCK for what no road
    crosses, and GOAL on it for a place not yet joined; else ROAD, the
    square's level and the search's distance mod M, plus one.

    The search is Dijkstra's with a queue for each distance in reach (Dial's
    algorithm): a step costs one on one level and C onto another, so a road
    keeps to a level where going round is not much further. A square is put
    on a queue again when a cheaper way to it is found; a stale one is
    known, as it is taken off, by its number not being the distance's."""
    g = [open_square(t) for t in tiles]
    for x, y in [places[p] for p in PLACES[1:]] + list(ports):
        g[y * W + x] = BLOCK | GOAL
    x, y = places[PLACES[0]]
    g[y * W + x] = JOINED
    while True:
        q = [[] for _ in range(NB)]
        left = 0
        for i in range(W * H):
            v = g[i]
            if v & BLOCK:
                if v == JOINED:
                    q[0].append(i)
                elif v == BLOCK | GOAL:
                    left += 1
            else:
                v &= ROAD | LEVEL
                if v & ROAD:
                    v |= 1
                    q[0].append(i)
                g[i] = v
        assert len(q[0]) < 256, "too many squares to start from"
        if not left:
            break                       # every place joined
        head = [0] * NB
        cb = dm = empty = 0
        found = None
        while found is None:
            if head[cb] == len(q[cb]):
                empty += 1
                if empty == NB:
                    break
                cb = (cb + 1) % NB
                dm = (dm + 1) % M
                continue
            empty = 0
            i = q[cb][head[cb]]
            head[cb] += 1
            v = g[i]
            if v & DIST != dm + 1:
                continue                # stale: a cheaper way came since
            for dx, dy in STEPS:
                j = i + dy * W + dx
                u = g[j]
                if u & BLOCK:
                    if u & GOAL:
                        found = (i, j)
                        break
                    continue
                cost = 1 if v & BLOCK or not (u ^ v) & LEVEL else C
                s = u & DIST
                if s:
                    # Seen: on a queue still if it is up to C further, and
                    # worth putting there again only if this way is cheaper.
                    diff = (s - 1 - dm) % M
                    if diff > C or diff <= cost:
                        continue
                g[j] = (u & ~DIST) | ((dm + cost) % M + 1)
                b = (cb + cost) % NB
                q[b].append(j)
                live = len(q[b]) - head[b]
                assert live < 256, "a queue overflows"
                if stats is not None:
                    stats[0] = max(stats[0], live)
        if found is None:
            break
        # Joined, once the way back is laid: until then it is not one of
        # the squares the way back may end on.
        i, j = found
        g[j] = BLOCK
        trace(g, i)
        g[j] = JOINED
    for i in range(W * H):
        if not g[i] & BLOCK and g[i] & ROAD:
            tiles[i] = T_ROAD
    # Each landing is its port's town (game.h's TOWN_PORT), which the road
    # to it ends beside, as at any place.
    for x, y in ports:
        tiles[y * W + x] = ir.T_TOWN


def trace(g, i):
    """From square i back to distance 0 (a road or a place joined), laying
    road on the way: each step to a neighbour that is as much nearer as the
    step costs, the way the last one went if it can, else the first of
    north, east, south and west."""
    d = 0
    while not g[i] & (ROAD | BLOCK):
        g[i] |= ROAD
        v = g[i]
        s = v & DIST
        for k in [d] + [k for k in range(4) if k != d]:
            dx, dy = STEPS[k]
            j = i + dy * W + dx
            u = g[j]
            if u & BLOCK:
                ok = u == JOINED and s == 2
            else:
                cost = 1 if not (u ^ v) & LEVEL else C
                ok = u & DIST == (s - 1 - cost) % M + 1
            if ok:
                d = k
                i = j
                break
        else:
            raise AssertionError("no way back from %d" % i)


def build(seed, stats=None):
    """Home as the bootstrap leaves it: built, levelled, then its roads."""
    import elevref
    land = ir.build(seed, ir.HOME)
    tiles = elevref.levels(list(land.tiles), H)
    lay(tiles, land.places, land.docks, stats)
    return land, tiles


def plain(t):
    """A tile's code without its level (elevref.py)."""
    return t if t < 0xA0 else (t & 0x1F) | 0x60


def check(tiles, land):
    """The places wanted that roads do not join to Millford: roads and those
    places, four ways, are one piece. (Roads on nothing but open ground is
    main()'s to check.)"""
    want = [land.places[p] for p in PLACES] + list(land.docks)
    net = set(want) | {(i % W, i // W) for i, t in enumerate(tiles)
                       if t == T_ROAD}
    seen, todo = {want[0]}, [want[0]]
    while todo:
        x, y = todo.pop()
        for dx, dy in STEPS:
            n = (x + dx, y + dy)
            if n in net and n not in seen:
                seen.add(n)
                todo.append(n)
    return [p for p in want if p not in seen]


GLYPH = dict(ir.GLYPH)
GLYPH[T_ROAD] = "#"


def machine(seed):
    """The C64's home against the model's, for seed 1 and then `seed`: 0 if
    they are the same, square for square."""
    import screendump as sd
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    prg = os.path.join(root, "dist", "openworld.prg")
    port = sd.free_port()
    vice = sd.launch(prg, port, disk=os.path.join(root, "dist",
                                                  "openworld.d81"),
                     fastdisk=True)
    bad = 0
    try:
        mon = sd.Monitor(sd.connect(port))
        mon.resume()
        sd.press_splash(mon, "quick", 120)
        sd.wait_for_stage(mon, 1, 180)
        # VICE's bank 1 of the C64's is its RAM, whatever $01 shows.
        ram_bank = 1
        for n, want in enumerate((1, seed)):
            if n:
                # The next world is seed + 1 (the engine's N).
                syms = sd.load_symbols(prg, os.path.join(root, "build",
                                                         "ow-cpu.lbl"))
                sd.apply_pokes(mon, syms, ["seed=%d" % ((want - 1) & 255)])
                mon.resume()
                mon.type_keys("n")
            land, tiles = build(want)
            tiles = bytes(tiles)
            deadline = time.time() + 120
            while True:
                mon.resume()
                time.sleep(2)
                home = mon.mem_get(0xD000, 0xDFFF, bank=ram_bank)
                diff = [i for i in range(W * H) if home[i] != tiles[i]]
                if not diff or time.time() > deadline:
                    break
            print("seed %d: %d roads on the C64, %d in the model, %d squares "
                  "differ" % (want, home.count(T_ROAD), tiles.count(T_ROAD),
                              len(diff)))
            for i in diff[:8]:
                print("  %d,%d: C64 $%02X, model $%02X"
                      % (i % W, i // W, home[i], tiles[i]))
            bad += bool(diff)
        mon.quit()
    finally:
        vice.kill()
    return bad


def main():
    if sys.argv[1] == "--machine":
        sys.exit(1 if machine(int(sys.argv[2], 0)) else 0)
    if sys.argv[1] == "--check":
        bad = 0
        stats = [0]
        for seed in range(int(sys.argv[2])):
            land, tiles = build(seed, stats)
            missing = check(tiles, land)
            for i, (a, b) in enumerate(zip(land.tiles, tiles)):
                if b == T_ROAD and a not in ROADABLE:
                    print("seed %d: road on %02x at %d,%d" % (seed, a, i % W, i // W))
                    bad += 1
            if missing:
                print("seed %d: not joined: %s" % (seed, missing))
                bad += 1
        print("%d bad; at most %d on a queue at once" % (bad, stats[0]))
        sys.exit(1 if bad else 0)
    land, tiles = build(int(sys.argv[1], 0))
    for y in range(H):
        print("".join(GLYPH[plain(t)] for t in tiles[y * W:(y + 1) * W]))
    print("roads: %d squares" % tiles.count(T_ROAD))


if __name__ == "__main__":
    main()
