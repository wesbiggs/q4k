#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The open world's saved game as the disk comes with it: dist/ow-save.prg.

    tools/mkowsave.py OUT.prg [SEED] [--town ID [--at X,Y] | --dungeon D]
                      [--party N]

A save is the open world's game block (OwGame, include/q4k/owgame.h) as it
is in memory, loaded back to $CE35. The game writes its own over this one
(F1); until then the disk has the world of SEED (7) with a lone warrior,
Alaric, at the castle's gate, the keys to every dungeon and the three
stones in hand (as the tests' quick start has it). The castle is found with
the model of the land generator, so this stays right when the generator
changes.

--town puts him inside a town instead, for play-testing its map (`make
playtown`): an id from assets/towns.txt, or `gen` for the town the game makes
on home (whichever of the made towns' layouts owiso deals it for the seed),
or `madeN` for that layout of the pool: an island's town, chosen so that
owiso's deal() gives it that one. He stands where the map's `$` is, or at
--at's square. Leaving puts him on home outside that town (Millford's
square, for a town that is on a continent across the sea, and home's made
town's for an island's: this is a test, not a game).

--dungeon puts him at the top of a dungeon's first level instead (`make
playdeep`): crown, stair or pit (the Hollow Crown, the Drowned Stair,
Blackpit), or 0-2. The save says he is in it but at no square of it, so
the engine goes in afresh as from the world (and hands it to owdeep).
Leaving puts him on home outside its dungeon, whichever it was.
"""
import argparse
import os
import struct
import sys

import isleref
import mktiles
import mktowns

ADDR = 0xCE35           # OWG_ADDR
MAGIC = 0x4C            # OWG_MAGIC
HOME_X, HOME_Y = 128, 64
CASTLE = 1              # home's places: Millford, the castle, ...
ACTOR = 21              # sizeof(Actor), include/q4k/actor.h
LOOTED = 5              # LOOTED_BYTES
OWG_SIZE = 203          # include/q4k/owgame.h
MAPS = 4                # OWG_MAPS: treasure maps carried
Q_HEART = 9             # q4k/game.h
KEYS = 0xBF             # IT_SIGIL ... IT_HEART and IT_SHIP: as the quick start
AREA_HOME, AREA_TOWN, AREA_CASTLE, ISLE_HOME, GATE = 0, 1, 2, 4, 0xFF
MILLFORD, HOME_TOWN = 0, 4  # home's places (isleref.HOME_PLACES' order)
HOME_DUNGEON = 2
AREA_DUNGEON = 3
DUNGEONS = ["crown", "stair", "pit"]    # dungeon_names' order (dungeon.c)
CALM = 4                # OWG_CALM: nothing wanders out (a test fixture)
FOES = 4 * 6            # MAX_DEEP * OWG_FOES: the dungeons' monsters
FOOD = 20               # OWG_FOOD_START


def petscii(s):
    """As cc65 encodes a string literal: a-z to $41-$5A, A-Z to $C1-$DA."""
    out = bytearray()
    for c in s:
        if "a" <= c <= "z":
            out.append(ord(c) - 0x20)
        elif "A" <= c <= "Z":
            out.append(ord(c) + 0x80)
        else:
            out.append(ord(c))
    return bytes(out)


PRON_THEY, PRON_HE, PRON_SHE = 0, 1, 2   # actor.h's PRON_*, in the top
                                         # bits of `known`
CL_WARRIOR, CL_ARCHER, CL_WIZARD = 0, 1, 2
# --party N: the first N of these (Alaric alone by default).
MEMBERS = [("Alaric", 22, PRON_HE, CL_WARRIOR), ("Mira", 18, PRON_SHE, CL_ARCHER),
           ("Zed", 16, PRON_THEY, CL_WIZARD), ("Bryn", 20, PRON_HE, CL_WARRIOR)]


def actor(name, hp, pron, cls=CL_WARRIOR):
    a = struct.pack("<BBBB", 0, 0, hp, hp)
    a += petscii(name).ljust(9, b"\0")
    a += bytes([cls, 0, 0, 0, 0, 0])       # no arms, no magic
    a += bytes([pron << 6, 0])             # no spells known; the pronouns
    assert len(a) == ACTOR
    return a


def tunic(name):
    """A member's colours from their name: src/lib/ow_party.c's tunic(),
    the skin in the high four bits (light red or brown) and the clothes in
    the low, never the same."""
    h = 0
    for c in petscii(name):
        h = ((h << 1) | (h >> 7)) & 255 ^ c
    dress = 2 + h % 14
    skin = 9 if h & 0x10 else 10
    if dress == skin:
        dress += 1
    return skin << 4 | dress


def homes():
    """The made towns' layouts home's town may be (isotowns.h's ISO_HOMES,
    which tools/mkiso.py writes)."""
    for line in open("include/q4k/isotowns.h"):
        f = line.split(None, 2)
        if len(f) == 3 and f[:2] == ["#define", "ISO_HOMES"]:
            return [int(v) for v in f[2].strip(" {}\n").split(",")]
    sys.exit("mkowsave: no ISO_HOMES in include/q4k/isotowns.h")


def where(seed, town, at):
    """The game block's "where": area, land, place, depth, x, y, then the
    world square (wx, wy) you are on, or went into the place from."""
    places = isleref.build(seed, isleref.HOME).places
    if town is None:
        x, y = places[CASTLE]
        return [AREA_HOME, ISLE_HOME, 0, 0, GATE, 0], HOME_X + x, HOME_Y + y
    tiles = mktiles.parse("assets/tiles.txt")
    alltowns = mktowns.parse({t.mapchar: t for t in tiles}, made=True)
    made = [t for t in alltowns if t.id.startswith("made")]
    towns = [t for t in alltowns if t not in made]
    ids = [t.id for t in towns]
    proc = len(towns)                   # TOWN_PROC: the game makes them on
    if town == "gen":                   # home's: owiso's deal()
        k = homes()[seed % len(homes())]
        index, home_place, w, h = proc, HOME_TOWN, made[k].w, made[k].h
        print("mkowsave: home's made town is made%d" % k)
    elif town in [t.id for t in made]:  # an island's (TOWN_PROC + 1 on),
        n = int(town[4:])               # whose layout is (seed + 5 * it)
        r = (n - seed) * 13 % 16        # % 16 (13 * 5 = 1, mod 16)
        index = proc + 1 + (r - proc - 1) % 16
        assert (seed + 5 * index) % 16 == n
        home_place, w, h = HOME_TOWN, made[n].w, made[n].h
    elif town in ids:
        index = ids.index(town)
        w, h = towns[index].w, towns[index].h
        home_place = {"millford": MILLFORD, "castle": CASTLE}.get(town,
                                                                  MILLFORD)
    else:
        sys.exit("mkowsave: no town %r; there are %s, made0-made%d and gen"
                 % (town, ", ".join(ids), len(made) - 1))
    x, y = GATE, 0
    if at:
        x, y = (int(v) for v in at.split(","))
        if not (0 <= x < w and 0 <= y < h):
            sys.exit("mkowsave: %d,%d is off %s's %dx%d map" % (x, y, town,
                                                               w, h))
    area = AREA_CASTLE if town == "castle" else AREA_TOWN
    px, py = places[home_place]
    return [area, ISLE_HOME, index, 0, x, y], HOME_X + px, HOME_Y + py


def dungeon(seed, which):
    """The game block's "where" in dungeon `which`, at its top (OWG_GATE:
    no square), and home's dungeon's square on the world."""
    if which in DUNGEONS:
        index = DUNGEONS.index(which)
    elif which.isdigit() and int(which) < len(DUNGEONS):
        index = int(which)
    else:
        sys.exit("mkowsave: no dungeon %r; there are %s (or 0-%d)"
                 % (which, ", ".join(DUNGEONS), len(DUNGEONS) - 1))
    px, py = isleref.build(seed, isleref.HOME).places[HOME_DUNGEON]
    return [AREA_DUNGEON, ISLE_HOME, index, 1, GATE, 0], HOME_X + px, HOME_Y + py


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("seed", nargs="?", type=int, default=7)
    ap.add_argument("--town", help="start in this town (assets/towns.txt's "
                    "id, madeN, or gen)")
    ap.add_argument("--at", help="X,Y: the square in the town to start on "
                    "(default: the map's $)")
    ap.add_argument("--dungeon", help="start at the top of this dungeon: "
                    "crown, stair, pit, or 0-2")
    ap.add_argument("--world", help="X,Y: start on foot on this square of "
                    "the world, on the overworld (the tests': an island)")
    ap.add_argument("--party", type=int, default=1, choices=range(1, 5),
                    help="how many: Alaric, then Mira, Zed and Bryn")
    ap.add_argument("--quest", type=lambda v: tuple(int(x, 0) for x in
                                                    v.split(",")),
                    default=(Q_HEART, KEYS), metavar="STAGE,ITEMS",
                    help="the quest's stage and the items held (default: "
                    "%d,0x%02X, as the quick start)" % (Q_HEART, KEYS))
    args = ap.parse_args()
    out = os.path.abspath(args.out)
    os.chdir(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    seed = args.seed
    if args.dungeon is not None:
        if args.town is not None or args.at:
            sys.exit("mkowsave: --dungeon, or --town (and --at)")
        place, wx, wy = dungeon(seed, args.dungeon)
    else:
        place, wx, wy = where(seed, args.town, args.at)
    if args.world:
        wx, wy = (int(v) for v in args.world.split(","))
    party = MEMBERS[:args.party]
    b = b"".join(actor(*m) for m in party) + bytes(ACTOR * (4 - len(party)))
    b += bytes([MAGIC, seed, len(party), 1])        # the party, level 1
    b += struct.pack("<HHH", 0, 9, 1)               # xp, gold, turn (not 0: a new game)
    b += bytes([1, 0, *args.quest]) + bytes(LOOTED)
    b += bytes(place)
    b += struct.pack("<HB", wx, wy)
    b += bytes([0, 0]) + bytes(16 + 8)  # no boat, ships moored
    b += bytes([CALM])                   # music and effects on, no monsters
    b += bytes([tunic(m[0]) for m in party] + [0] * (4 - len(party)))
    b += bytes(1 + 2 * FOES)             # no dungeon's monsters placed
    b += bytes([0])                      # none fled from
    b += bytes(2 * MAPS)                 # no treasure maps
    b += bytes([FOOD, 0])                # a new game's food, no meal due
    assert len(b) == OWG_SIZE
    with open(out, "wb") as f:
        f.write(struct.pack("<H", ADDR))
        f.write(b)


if __name__ == "__main__":
    main()
