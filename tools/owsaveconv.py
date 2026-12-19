#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Bring an open world's saved game (ow-save) up to this version.

The bootstrap (src/openworld.c) takes only a save of OWG_MAGIC's version;
an older one is mended here instead, where there is room for it:

  $47  before the party's pronouns: everyone they/them (as it stands);
       and as $48
  $48  before the treasure maps: the block 8 bytes short (193), and none
       carried; and as $49
  $49  the world of 6 by 4 cells, before it was 4 by 4 (src/ow/world.c):
       home and the continents north and south are where they were,
       those east and west a cell nearer, so a party there is moved with
       them; anywhere else (at sea, in a ship, on the old islands or in
       one of their places) starts again at Millford's gate. The ship is
       back at its port. What was seen of the lands is kept, where the
       party had been on the old islands is not (they are other islands);
       and as $4A
  $4A  before the dungeon below the castle (q4k/game.h's Q_SENT and
       Q_FOUND): every quest stage from the king's quest on is two
       later, and a party holding the Iron Sigil has the castle's chest
       (DUN_CASTLE_BIT) already taken; and as $4B
  $4B  before food: the block 2 bytes short (201), and a new game's food
       given (20 rations, no meal due)

  tools/owsaveconv.py IN OUT      IN a PRG as the game saved it (copy it
                                  off the disk with c1541's -read)
"""

import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import isleref          # noqa: E402

ADDR = 0xCE35           # OWG_ADDR
OWG_SIZE = 203
OLD_SIZE = 201          # $49's to $4B's block
MAGIC = 0x4C            # OWG_MAGIC
V1, V2, V3, V4, V5 = 0x47, 0x48, 0x49, 0x4A, 0x4B
FOOD = 20                       # OWG_FOOD_START
WFOG_SIZE = 512 + 4 * 248       # OWG_WFOG_SIZE: the lands' bits
ISL_CELLS = 16                  # q4k/isles.h: ISL_STATE's bytes, after them

# The block's offsets (include/q4k/owgame.h's OwGame).
O_MAGIC, O_SEED = 84, 85
O_STAGE, O_ITEMS, O_LOOTED = 96, 97, 98
IT_SIGIL, Q_SENT, CASTLE_BIT = 0x01, 2, 23
O_AREA, O_LAND, O_PLACE, O_DEPTH, O_X, O_Y = 103, 104, 105, 106, 107, 108
O_WX, O_WY, O_BOAT, O_SHIPS = 109, 111, 112, 113
AREA_HOME, ISLE_HOME, GATE, MILLFORD = 0, 4, 0xFF, 0


def stage_up(g):
    """$4A to $4B in place: the castle's two stages ahead of the quest."""
    if g[O_STAGE] >= Q_SENT:
        g[O_STAGE] += 2
    if g[O_ITEMS] & IT_SIGIL:
        g[O_LOOTED + (CASTLE_BIT >> 3)] |= 1 << (CASTLE_BIT & 7)


def convert(data):
    """The save (without its load address) brought up to MAGIC."""
    if len(data) <= O_MAGIC:
        sys.exit("owsaveconv: too short for a save (%d bytes)" % len(data))
    magic = data[O_MAGIC]
    if magic == MAGIC:
        need = OWG_SIZE
    elif magic in (V1, V2):
        need = OLD_SIZE - 8
    elif magic in (V3, V4, V5):
        need = OLD_SIZE
    else:
        sys.exit("owsaveconv: not a save of a version this knows ($%02X)"
                 % magic)
    if len(data) < need:
        sys.exit("owsaveconv: too short for a $%02X save (%d bytes, not %d)"
                 % (magic, len(data), need))
    if magic == MAGIC:
        return data, "already this version"
    if magic == V4:
        g = bytearray(data[:OLD_SIZE])
        bits = data[OLD_SIZE:]
        stage_up(g)
        what = "where it was, at quest stage %d" % g[O_STAGE]
    elif magic == V5:
        g = bytearray(data[:OLD_SIZE])
        bits = data[OLD_SIZE:]
        what = "where it was"
    else:
        g, bits, what = mend_world(data, magic)
    g += bytes([FOOD, 0])       # $4B: a new game's food, no meal due
    g[O_MAGIC] = MAGIC
    return bytes(g) + bits, "from $%02X, the party %s, with %d rations" % (
        magic, what, FOOD)


def mend_world(data, magic):
    """$47-$49 up to $4B: the block (201 bytes), the bits, what was done."""
    if magic in (V1, V2):
        g = bytearray(data[:OLD_SIZE - 8]) + bytes(8)   # no maps
        bits = data[OLD_SIZE - 8:]
    else:
        g = bytearray(data[:OLD_SIZE])
        bits = data[OLD_SIZE:]
    wx, = struct.unpack_from("<H", g, O_WX)
    wy = g[O_WY]
    c, r = wx >> 6, wy >> 6
    if not g[O_BOAT] and (c, r) in ((2, 0), (2, 1), (2, 2)):
        what = "left where it was"
    elif not g[O_BOAT] and (c, r) in ((0, 1), (4, 1)):
        wx += 64 if c == 0 else -64
        what = "moved with its continent to %d,%d" % (wx, wy)
    else:
        fx, fy = isleref.build(g[O_SEED], isleref.HOME).places[MILLFORD]
        wx, wy = 128 + fx, 64 + fy
        g[O_AREA:O_Y + 1] = bytes([AREA_HOME, ISLE_HOME, 0, 0, GATE, 0])
        g[O_BOAT] = 0
        what = "back at Millford's gate"
    struct.pack_into("<HB", g, O_WX, wx, wy)
    g[O_SHIPS] = 0
    stage_up(g)
    if len(bits) >= WFOG_SIZE:
        bits = bits[:WFOG_SIZE] + bytes(ISL_CELLS)
    else:
        bits = b""              # (none seen, as such a save always was)
    return g, bits, what


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    with open(sys.argv[1], "rb") as f:
        data = f.read()
    out, said = convert(data[2:])
    with open(sys.argv[2], "wb") as f:
        f.write(struct.pack("<H", ADDR) + out)
    print("owsaveconv: %s" % said)


if __name__ == "__main__":
    main()
