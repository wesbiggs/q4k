#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Draw a town in the oblique (2.5D) view: the isotown experiment.

    mkiso.py [--town millford] [--out src/iso/iso_data.s] [--png FILE]
             [--png-open FILE] [--side 0-3]

Reads assets/iso.txt (the art, and the geometry, in its head) and one
town of assets/towns.txt, and draws the whole town, padded with the wood
round it, into a picture at the C64's own resolution: multicolour pixels in
the pens . a b c, and an own colour for each character. The picture is then
cut into characters, and the distinct ones (pixels and own colour) are the
character set; the town is a character map of them, drawn once roofed
(from outside) and once open (from inside a building). And all that from
each of the town's four sides: the map is turned a quarter at a time and
drawn again (rotate()), with the same projection and the same art, and the
four sides share one character set.

How it is drawn: the painter's way, the far rows of the map first (north),
and in a row west to east, each square's column -- ground, top, front, side
(the head of iso.txt) -- over what is there. Where two surfaces with
different own colours end up in one character, the one with more pixels of
its own colour keeps it, and the other's turn to its alt pen.

For each square it also works out whether a sprite standing there should go
behind the town (the VIC's priority bit): if what is nearer the viewer,
drawn in pens b or c, covers half the sprite's box or more. That is a
property of the square, and of roofed or open, so the program only looks
it up.

Out: src/iso/iso_data.s (for src/isotown.c) and, with --png, a picture of
the whole map with its people, at double width.
"""

import argparse
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ART = os.path.join(ROOT, "assets", "iso.txt")
TOWNS = os.path.join(ROOT, "assets", "towns.txt")
MONSTERS = os.path.join(ROOT, "assets", "monsters.txt")
OVERWORLD = os.path.join(ROOT, "assets", "overworld.txt")

COLOURS = {
    "black": 0, "white": 1, "red": 2, "cyan": 3, "purple": 4, "green": 5,
    "blue": 6, "yellow": 7, "orange": 8, "brown": 9, "lightred": 10,
    "gray1": 11, "gray2": 12, "lightgreen": 13, "lightblue": 14, "gray3": 15,
}
PALETTE = [
    (0x00, 0x00, 0x00), (0xFF, 0xFF, 0xFF), (0x88, 0x00, 0x00),
    (0xAA, 0xFF, 0xEE), (0xCC, 0x44, 0xCC), (0x00, 0xCC, 0x55),
    (0x00, 0x00, 0xAA), (0xEE, 0xEE, 0x77), (0xDD, 0x88, 0x55),
    (0x66, 0x44, 0x00), (0xFF, 0x77, 0x77), (0x33, 0x33, 0x33),
    (0x77, 0x77, 0x77), (0xAA, 0xFF, 0x66), (0x00, 0x88, 0xFF),
    (0xBB, 0xBB, 0xBB),
]
PEN = {".": 0, "a": 1, "b": 2, "c": 3}
PAD = 3                  # squares of wood round the town
SOLID = "#+"             # what closes a building (town.c's flood)
ROBES = [3, 7, 4, 6, 8, 14, 1]   # town.c's robes
FULL, UL, LR = 0, 1, 2


def fail(msg):
    sys.exit("mkiso: " + msg)


# --- The art ----------------------------------------------------------------

class Surface:
    def __init__(self, name, colour, alt):
        self.name, self.colour, self.alt = name, colour, alt
        self.rows = []

    def pixel(self, phase, x, y):
        row = self.rows[y]
        if len(row) == 8:
            return row[phase * 4 + x]
        return row[x]


def read_art(path):
    palette, surfaces, columns = None, {}, {}
    cur = None
    for n, raw in enumerate(open(path), 1):
        # (a column's glyph may be #, so its line keeps it)
        line = raw.rstrip() if raw.startswith("column") \
            else raw.split("#")[0].rstrip()
        f = line.split()
        if cur is not None and len(cur.rows) < 8:
            if not f or len(f) != 1 or len(f[0]) not in (4, 8) \
                    or set(f[0]) - set(".abc-"):
                fail("%s:%d: surface %s wants 8 rows of 4 or 8 of .abc-"
                     % (path, n, cur.name))
            cur.rows.append(f[0])
            continue
        if not f:
            continue
        if f[0] == "palette":
            palette = [COLOURS[c] for c in f[1:4]]
        elif f[0] == "surface":
            colour = None if f[2] == "none" else COLOURS[f[2]]
            alt = "b"
            if len(f) > 4 and f[3] == "alt":
                alt = f[4]
            cur = surfaces[f[1]] = Surface(f[1], colour, alt)
        elif f[0] == "column":
            col = {"h": int(f[2]), "top": None, "front": [], "side": [],
                   "ground": None}
            for kv in f[3:]:
                k, v = kv.split("=")
                vals = [None if s == "-" else s for s in v.split(",")]
                for s in vals:
                    if s is not None and s not in surfaces:
                        fail("%s:%d: no surface %s" % (path, n, s))
                col[k] = vals if k in ("front", "side") else vals[0]
            columns[f[1]] = col
        else:
            fail("%s:%d: what is %s?" % (path, n, f[0]))
    return palette, surfaces, columns


def read_town(path, want):
    lines = open(path).read().split("\n")
    i = 0
    while i < len(lines):
        f = lines[i].split()
        if len(f) >= 2 and f[0] == "town" and f[1] == want:
            break
        i += 1
    else:
        fail("no town %s in %s" % (want, path))
    ents, rows = {}, []
    i += 1
    while lines[i].strip() != "map":
        f = lines[i].split()
        if f and f[0] == "ent":
            ents[f[1]] = f[2:]
        i += 1
    i += 1
    while i < len(lines) and lines[i].strip():
        rows.append(lines[i])
        i += 1
    return ents, rows


def read_sprite(path, name):
    """A sprite of the assets' format: 16 rows of 8 of . k s t."""
    lines = open(path).read().split("\n")
    for i, l in enumerate(lines):
        f = l.split()
        if len(f) >= 2 and f[0] == "sprite" and f[1] == name:
            return [lines[i + 1 + y].strip() for y in range(16)]
    fail("no sprite %s in %s" % (name, path))


def sprite_bytes(rows):
    """64 bytes of a multicolour sprite: k $D025 (01), t own (10), s $D026
    (11); 8 double-width pixels in the left two bytes of each row."""
    pen = {".": 0, "k": 1, "t": 2, "s": 3}
    out = []
    for y in range(21):
        row = rows[y] if y < 16 else "........"
        b0 = b1 = 0
        for x in range(4):
            b0 = (b0 << 2) | pen[row[x]]
            b1 = (b1 << 2) | pen[row[4 + x]]
        out += [b0, b1, 0]
    return out + [0]


# --- The town ---------------------------------------------------------------

def squares(rows, ents):
    """The padded map of glyphs, the hero's start, the people."""
    h, w = len(rows), len(rows[0])
    W, H = w + 2 * PAD, h + 2 * PAD
    grid = [["offmap"] * W for _ in range(H)]
    start, people = None, []
    for y, row in enumerate(rows):
        for x, g in enumerate(row):
            gx, gy = x + PAD, y + PAD
            if g == "$" or g.isdigit():
                near = [rows[yy][xx] for xx, yy in
                        ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1))
                        if 0 <= xx < w and 0 <= yy < h]
                g2 = "_" if "_" in near or "x" in near else "."
                if g == "$":
                    start = (gx, gy)
                else:
                    people.append((gx, gy, ents.get(g, ["?"])))
                g = g2
            grid[gy][gx] = g
    return grid, W, H, start, people


def buildings(grid, W, H, start):
    """town.c's flood: region 1 from the start through anything but walls
    and doors; every other region is a building's inside. Returns the set
    of squares under a roof (insides and the walls and doors round them)
    and of squares that are inside (where the roofs come off)."""
    region = [[0] * W for _ in range(H)]

    def fill(x0, y0, r):
        stack = [(x0, y0)]
        while stack:
            x, y = stack.pop()
            if not (0 <= x < W and 0 <= y < H) or region[y][x] \
                    or grid[y][x] in SOLID:
                continue
            region[y][x] = r
            stack += [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]
    fill(start[0], start[1], 1)
    nxt = 2
    for y in range(H):
        for x in range(W):
            if not region[y][x] and grid[y][x] not in SOLID:
                fill(x, y, nxt)
                nxt += 1
    roofed, inside = set(), set()
    for y in range(H):
        for x in range(W):
            if region[y][x] > 1:
                roofed.add((x, y))
                inside.add((x, y))
                for dy in (-1, 0, 1):
                    for dx in (-1, 0, 1):
                        xx, yy = x + dx, y + dy
                        if grid[yy][xx] in SOLID:
                            roofed.add((xx, yy))
                            if grid[yy][xx] == "+":
                                inside.add((xx, yy))
    return roofed, inside


def column_of(grid, x, y, roofs, roofed):
    g = grid[y][x]
    if roofs and (x, y) in roofed:
        if g == "+":
            if (x, y + 1) not in roofed:
                return "housedoor"
            if (x + 1, y) not in roofed:
                return "housedoorside"
        return "house"
    return g


# --- Drawing ----------------------------------------------------------------

class Picture:
    """The town at the C64's resolution: COLS by ROWS characters of 4 by 8
    multicolour pixels. Each pixel: its pen, the own colour it wants if c,
    the surface that drew it (for its alt pen) and how near the column that
    drew it is (for the sprites' priority; None for the ground)."""

    def __init__(self, cols, rows):
        self.cols, self.rows = cols, rows
        n = cols * 4 * rows * 8
        self.pen = [None] * n
        self.colour = [None] * n
        self.surf = [None] * n
        self.near = [None] * n

    def paint(self, r, c, part, surf, phase, near):
        if surf is None or not (0 <= r < self.rows and 0 <= c < self.cols):
            return
        for y in range(8):
            for x in range(4):
                lr = 2 * x + y >= 7
                if part == UL and lr or part == LR and not lr:
                    continue
                p = surf.pixel(phase, x, y)
                if p == "-":
                    continue
                i = (r * 8 + y) * self.cols * 4 + c * 4 + x
                self.pen[i] = PEN[p]
                self.colour[i] = surf.colour if p == "c" else None
                self.surf[i] = surf
                self.near[i] = near


def draw(grid, W, H, columns, surfaces, roofs, roofed, hmax):
    """The whole town: square (x, y) is depth d = H-1-y rows from the
    front; its ground is on character row Y0-d, from column 2x+d."""
    cols = 2 * (W - 1) + (H - 1) + 3
    rows = H + hmax
    y0 = H - 1 + hmax
    pic = Picture(cols, rows)
    for y in range(H):                      # far (north) first
        d = H - 1 - y
        for x in range(W):                  # west to east
            col = columns[column_of(grid, x, y, roofs, roofed)]
            c0, ry = 2 * x + d, y0 - d
            h = col["h"]
            near = d if h else None
            if col["ground"]:
                g = surfaces[col["ground"]]
                pic.paint(ry, c0, LR, g, 0, None)
                pic.paint(ry, c0 + 1, FULL, g, 1, None)
                pic.paint(ry, c0 + 2, UL, g, 0, None)
            r = ry - h
            top = surfaces.get(col["top"]) if col["top"] else None
            pic.paint(r, c0, LR, top, 0, near)
            pic.paint(r, c0 + 1, FULL, top, 1, near)
            pic.paint(r, c0 + 2, UL, top, 0, near)
            for k in range(1, h + 1):
                fl = col["front"]
                s = fl[min(k - 1, len(fl) - 1)] if fl else None
                s = surfaces[s] if s else None
                pic.paint(r + k, c0, FULL, s, 0, near)
                pic.paint(r + k, c0 + 1, FULL, s, 1, near)
            if h:
                sl = col["side"]
                for k in range(h + 1):
                    s = sl[min(k, len(sl) - 1)] if sl else None
                    s = surfaces[s] if s else None
                    part = LR if k == 0 else UL if k == h else FULL
                    pic.paint(r + k, c0 + 2, part, s, 0, near)
    return pic, y0


def cut(pic, fill, charset, index, bg):
    """The picture as characters: the map of codes, with the set grown by
    whatever is new. Returns the map and the number of characters where own
    colours fought."""
    fights = 0
    out = []
    for r in range(pic.rows):
        for c in range(pic.cols):
            idx = [(r * 8 + y) * pic.cols * 4 + c * 4 + x
                   for y in range(8) for x in range(4)]
            if all(pic.pen[i] is None for i in idx):
                for y in range(8):      # never drawn: the wood
                    for x in range(4):
                        i = idx[y * 4 + x]
                        p = fill.pixel(c & 1, x, y)
                        pic.pen[i] = PEN[p]
                        pic.colour[i] = fill.colour if p == "c" else None
                        pic.surf[i] = fill
            votes = {}
            for i in idx:
                if pic.pen[i] is None:   # a hole: the ground colour
                    pic.pen[i] = 0
                if pic.pen[i] == 3:
                    votes[pic.colour[i]] = votes.get(pic.colour[i], 0) + 1
            own = 0
            if votes:
                own = max(sorted(votes), key=lambda k: votes[k])
                if len(votes) > 1:
                    fights += 1
            bits = []
            for y in range(8):
                byte = 0
                for x in range(4):
                    i = idx[y * 4 + x]
                    p = pic.pen[i]
                    if p == 3 and pic.colour[i] != own:
                        p = PEN[pic.surf[i].alt]
                        pic.pen[i] = p
                    byte = (byte << 2) | p
                bits.append(byte)
            for i in idx:
                if pic.pen[i] == 3:
                    pic.colour[i] = own
            key = (tuple(bits), own)
            if key not in index:
                index[key] = len(charset)
                charset.append(key)
            out.append(index[key])
    return out, fights


def behind(pic, x, y, H, y0):
    """Whether a sprite on square (x, y) goes behind the town: whether
    nearer columns' pixels in b and c cover at least half its box
    (sprite_xy()'s). The VIC's priority is one bit a sprite, so behind
    means behind everything in b and c, the far side of it too: for a low
    wall in front, covering less, the sprite stays in front of it."""
    d = H - 1 - y
    px, py = sprite_xy(x, y, H, y0)
    covered = 0
    for yy in range(py, py + 16):
        if not 0 <= yy < pic.rows * 8:
            continue
        for xx in range(px // 2, px // 2 + 8):
            if not 0 <= xx < pic.cols * 4:
                continue
            i = yy * pic.cols * 4 + xx
            if pic.near[i] is not None and pic.near[i] < d \
                    and pic.pen[i] in (2, 3):
                covered += 1
    return covered * 2 >= 8 * 16


def sprite_xy(x, y, H, y0):
    """The sprite's top left in the map's pixels (hires x): its feet a few
    pixels into its square's row, its middle on the parallelogram's."""
    d = H - 1 - y
    c0, ry = 2 * x + d, y0 - d
    return c0 * 8 + 4, ry * 8 + 6 - 16


# --- Out --------------------------------------------------------------------

def render(path, pic, people, hero, palette, sprites, H, y0, flags_key):
    from PIL import Image
    bg, m1, m2 = (PALETTE[c] for c in palette)
    img = Image.new("RGB", (pic.cols * 8, pic.rows * 8))
    px = img.load()
    for yy in range(pic.rows * 8):
        for xx in range(pic.cols * 4):
            i = yy * pic.cols * 4 + xx
            p = pic.pen[i]
            rgb = (bg, m1, m2, PALETTE[(pic.colour[i] or 0) & 7])[p]
            px[2 * xx, yy] = px[2 * xx + 1, yy] = rgb
    under = pic.pen
    for (x, y, colour, rows, hide) in [(hero[0], hero[1], 1, sprites[0],
                                        hero[2])] + \
            [(p[0], p[1], p[2], sprites[1], p[3]) for p in people]:
        sx, sy = sprite_xy(x, y, H, y0)
        cols = {"k": PALETTE[0], "s": PALETTE[10], "t": PALETTE[colour]}
        for yy in range(16):
            for xx in range(8):
                ch = rows[yy][xx]
                if ch == ".":
                    continue
                X, Y = sx + 2 * xx, sy + yy
                if not (0 <= X < pic.cols * 8 and 0 <= Y < pic.rows * 8):
                    continue
                i = Y * pic.cols * 4 + X // 2
                if hide and under[i] in (2, 3):
                    continue
                px[X, Y] = px[X + 1, Y] = cols[ch]
    img = img.resize((img.width * 2, img.height * 2), Image.NEAREST)
    img.save(path)


def rotate(grid, people, start):
    """The map turned a quarter clockwise, so that it is seen from the next
    side round: square (x, y) goes to (H-1-y, x). isotown.c turns the
    hero's square the same way."""
    H, W = len(grid), len(grid[0])
    g = [[grid[H - 1 - y][x] for y in range(H)] for x in range(W)]
    return (g, [(H - 1 - y, x, e) for x, y, e in people],
            (H - 1 - start[1], start[0]))


def emit(path, args, palette, charset, sides, colours, sprites):
    o = []
    w = o.append
    n = len(colours)
    w("; Generated by tools/mkiso.py from assets/iso.txt and the town")
    w("; %s of assets/towns.txt: do not edit." % args.town)
    w("")
    w("        .export _iso_chars, _iso_nchars, _iso_ccol, _iso_pal")
    w("        .export _iso_roofed, _iso_open, _iso_sq, _iso_spr")
    w("        .export _iso_mapw, _iso_maph, _iso_w, _iso_h, _iso_y0")
    w("        .export _iso_npc_n, _iso_npc_x, _iso_npc_y, _iso_npc_col")
    w("        .export _iso_start_x, _iso_start_y")
    w("")
    w('        .segment "RODATA"')
    w("_iso_pal: .byte %d, %d, %d" % tuple(palette))
    w("_iso_nchars: .byte %d" % len(charset))
    w("_iso_start_x: .byte %d" % sides[0]["start"][0])
    w("_iso_start_y: .byte %d" % sides[0]["start"][1])
    w("; Each side's sizes: its character map, its squares, and the")
    w("; character row of its front row's ground")
    for name in ("mapw", "maph", "w", "h", "y0"):
        w("_iso_%s: .byte %s" % (name, ", ".join(
            str(sd[name]) for sd in sides)))
    w("_iso_npc_n: .byte %d" % n)
    w("_iso_npc_col: .byte %s" % (", ".join(str(c) for c in colours) or "0"))
    w("; The people's squares, side by side")
    for name, k in (("x", 0), ("y", 1)):
        w("_iso_npc_%s:" % name)
        for sd in sides:
            w("        .byte %s" % (", ".join(
                str(p[k]) for p in sd["people"]) or "0"))
    for name in ("roofed", "open", "sq"):
        w("_iso_%s: .addr %s" % (name, ", ".join(
            "%s%d" % (name, k) for k in range(len(sides)))))
    w("; The character set: %d characters" % len(charset))
    w("_iso_chars:")
    for bits, _ in charset:
        w("        .byte " + ", ".join("$%02X" % b for b in bits))
    w("; Each character's own colour, multicolour on")
    w("_iso_ccol:")
    for i in range(0, len(charset), 16):
        w("        .byte " + ", ".join(
            "$%02X" % ((c[1] & 7) | 8) for c in charset[i:i + 16]))
    for k, sd in enumerate(sides):
        mapw, maph = sd["mapw"], sd["maph"]
        for name in ("roofed", "open"):
            w("; Side %d, %s: %d rows of %d" % (k, name, maph, mapw))
            w("%s%d:" % (name, k))
            m = sd[name]
            for r in range(maph):
                row = m[r * mapw:(r + 1) * mapw]
                for i in range(0, mapw, 24):
                    w("        .byte " + ", ".join(
                        "$%02X" % b for b in row[i:i + 24]))
        w("; Side %d's squares: 1 walkable, 2 inside a building, 4 a sprite"
          % k)
        w("; there is behind the roofed town, 8 behind the open one")
        w("sq%d:" % k)
        for row in sd["flags"]:
            w("        .byte " + ", ".join(str(f) for f in row))
    w("; The hero (the warrior) and the villager, as sprites")
    w("_iso_spr:")
    for s in sprites:
        for i in range(0, 64, 16):
            w("        .byte " + ", ".join("$%02X" % b for b in s[i:i + 16]))
    open(path, "w").write("\n".join(o) + "\n")
    h = os.path.splitext(path)[0] + ".h"
    open(h, "w").write("""/* Generated by tools/mkiso.py: do not edit. The town (%s) in the
   oblique view, from each of its four sides: src/iso/iso_data.s. Side k
   is the map turned k quarters clockwise; each array of four is indexed
   by side. */

#ifndef ISO_DATA_H
#define ISO_DATA_H

#define ISO_SIDES  4
#define ISO_WALK   1    /* iso_sq[side]'s bits */
#define ISO_INSIDE 2
#define ISO_HIDE_ROOFED 4
#define ISO_HIDE_OPEN   8

extern const unsigned char iso_pal[3], iso_nchars;
extern const unsigned char iso_chars[], iso_ccol[], iso_spr[];
/* the character map, columns and rows; the squares, padded with the wood;
   the character row of the front row's ground */
extern const unsigned char iso_mapw[4], iso_maph[4], iso_w[4], iso_h[4];
extern const unsigned char iso_y0[4];
extern const unsigned char *const iso_roofed[4], *const iso_open[4];
extern const unsigned char *const iso_sq[4];
/* the people: their squares side by side (iso_npc_x[side * n + i]) */
extern const unsigned char iso_npc_n, iso_npc_x[], iso_npc_y[], iso_npc_col[];
extern const unsigned char iso_start_x, iso_start_y;    /* on side 0 */

#endif
""" % args.town)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--town", default="millford")
    ap.add_argument("--out", default=os.path.join(ROOT, "src", "iso",
                                                  "iso_data.s"))
    ap.add_argument("--png", help="the roofed town, as a picture")
    ap.add_argument("--png-open", help="the open town, as a picture")
    ap.add_argument("--side", type=int, default=0,
                    help="which side the pictures are from (0-3)")
    args = ap.parse_args()

    palette, surfaces, columns = read_art(ART)
    ents, rows = read_town(TOWNS, args.town)
    grid, W, H, start, people = squares(rows, ents)
    used = {grid[y][x] for y in range(H) for x in range(W)}
    for g in used:
        if g not in columns:
            fail("no column for map glyph %r" % g)
    hmax = max(c["h"] for c in columns.values())
    colours = [ROBES[i % len(ROBES)] for i in range(len(people))]
    hero_rows = read_sprite(MONSTERS, "warrior")
    villager_rows = read_sprite(OVERWORLD, "villager")
    sprites = [sprite_bytes(hero_rows), sprite_bytes(villager_rows)]

    tiles = {}
    for l in open(os.path.join(ROOT, "assets", "tiles.txt")):
        f = l.split()
        if len(f) >= 5 and f[0] == "tile":
            tiles[f[2]] = f[4]

    def walkable(grid, people, x, y):
        g = grid[y][x]
        if g == "offmap":
            return False
        if any(p[0] == x and p[1] == y for p in people):
            return False
        if g in "$":
            return True
        return tiles.get(g, "block") in ("pass", "enter")

    charset, index = [], {}
    sides, fights = [], {"roofed": 0, "open": 0}
    for k in range(4):
        H, W = len(grid), len(grid[0])
        roofed, inside = buildings(grid, W, H, start)
        sd = {"start": start, "people": people, "w": W, "h": H}
        pics = {}
        for name, roofs in (("roofed", True), ("open", False)):
            pic, y0 = draw(grid, W, H, columns, surfaces, roofs, roofed, hmax)
            sd[name], f = cut(pic, surfaces["offmap"], charset, index,
                              palette[0])
            fights[name] += f
            pics[name] = pic
        sd["mapw"], sd["maph"], sd["y0"] = pic.cols, pic.rows, y0
        if pic.cols > 255:
            fail("side %d is %d characters wide: isodraw.s takes 255"
                 % (k, pic.cols))
        flags = [[0] * W for _ in range(H)]
        for y in range(H):
            for x in range(W):
                f = 0
                if walkable(grid, people, x, y):
                    f |= 1
                if (x, y) in inside:
                    f |= 2
                if behind(pics["roofed"], x, y, H, y0):
                    f |= 4
                if behind(pics["open"], x, y, H, y0):
                    f |= 8
                flags[y][x] = f
        sd["flags"] = flags
        sides.append(sd)
        if k == args.side:
            for name, path in (("roofed", args.png), ("open", args.png_open)):
                if path:
                    bit = 4 if name == "roofed" else 8
                    hero = (start[0], start[1],
                            bool(flags[start[1]][start[0]] & bit))
                    ppl = [(x, y, c, bool(flags[y][x] & bit))
                           for (x, y, _), c in zip(people, colours)]
                    render(path, pics[name], ppl, hero, palette,
                           [hero_rows, villager_rows], H, y0, None)
        grid, people, start = rotate(grid, people, start)
    if len(charset) > 256:
        fail("%d characters: more than a set holds" % len(charset))

    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    emit(args.out, args, palette, charset, sides, colours, sprites)
    print("mkiso: %s, from four sides: maps of %s characters (%d bytes, "
          "roofed and open), %d characters, own colours fought in %d "
          "(roofed) and %d (open)"
          % (args.town, ", ".join("%dx%d" % (sd["mapw"], sd["maph"])
                                  for sd in sides),
             sum(2 * sd["mapw"] * sd["maph"] for sd in sides),
             len(charset), fights["roofed"], fights["open"]))


if __name__ == "__main__":
    main()
