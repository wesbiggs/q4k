#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Draw a town in the oblique (2.5D) view: the isotown experiment.

    mkiso.py [--town millford] [--out src/iso/iso_data.s] [--png FILE]
             [--png-open FILE] [--side 0-3] [--scale 1-2]

Reads assets/iso.txt (the art, and the geometry, in its head) and one
town of assets/towns.txt, and draws the whole town, padded with open grass
round it (the column offmap), into a picture at the C64's own resolution: multicolour pixels in
the pens . a b c, and an own colour for each character. The picture is then
cut into characters, and the distinct ones (pixels and own colour) are the
character set; the town is a character map of them, from the south, every
house roofed. Then each building is drawn open (its roof off, its walls cut
down to a level, the rest as it was), and the rectangle of characters that
changed is that building's patch, which the program lays over the map when
the hero steps in (only the roof of where you are comes off).
--side draws the town from another side (rotate()), as pictures only.

How it is drawn: the painter's way, the far rows of the map first (north),
and in a row west to east, each square's column -- ground, top, front, side
(the head of iso.txt) -- over what is there. Where two surfaces with
different own colours end up in one character, the one with more pixels of
its own colour keeps it, and the other's turn to its alt pen.

A house is its walls, and over them a ridged roof (roof()): polygons
that are not on the characters' diagonals, painted pixel by pixel, a
convex piece a square so that the painter's order still holds.

For each square it also works out which of a sprite's pixels what is
nearer the viewer covers there (mask_of()): a mask of 16 rows of 8. The
program draws the sprite in front of the town with those pixels cleared,
so the town's own pixels show through them: a head over a hedge, a body
through the gaps in a tree, a shoulder coming out from behind a wall. The
masks are a property of the square, roofed or with its building open; the
distinct ones are a table, and each square has its mask's number. Where a mask
leaves too little of the hero (HIDDEN), the square says so, and the
program shows a marker over him instead.

It also makes the text window's own character set (text_set()): the
engine's letters and the party's names in Puyallup.

Out: src/iso/iso_data.s (for src/isotown.c) and, with --png, a picture of
the whole map with its people, at double width. With --scene, a dungeon
or a fight of assets/iso_scenes.txt, as pictures only (scene()).
"""

import argparse
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import figures                          # noqa: E402 (the second frames)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ART = os.path.join(ROOT, "assets", "iso.txt")
TOWNS = os.path.join(ROOT, "assets", "towns.txt")
MONSTERS = os.path.join(ROOT, "assets", "monsters.txt")
OVERWORLD = os.path.join(ROOT, "assets", "overworld.txt")
SCENES = os.path.join(ROOT, "assets", "iso_scenes.txt")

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
PAD = 3                  # squares of grass round the town (1 at scale 2,
                         # where they cost four times as much)
SOLID = "#+"             # what closes a building (buildings())
ROBES = [3, 7, 4, 6, 8, 14, 1]   # owiso.c's robes
CLASSES = ["warrior", "archer", "wizard"]   # actor.h's, as figures
FIGS = os.path.join(ROOT, "assets", "isofigs.txt")  # them from behind
                                                    # and the side
CORNERS = os.path.join(ROOT, "src", "iso", "corners.s")
TEXT_FONT = 0x60         # the text window's set: the engine's 96 letters
NAME_CH = 0x60           # (mkowfont.py's), then the names' characters
NAME_SLOT = 9            # columns a member (stname.s's SLOT)
NAME_H = 12              # lines (its PF_H): row 23 and four of row 24
FULL, UL, LR = 0, 1, 2
SCALE = 1                # --scale (main() sets it)
WALL = 2                 # a house's walls, in levels, under its roof
RIDGE = "d"              # its ridge: across the view (x), along it (d),
                         # or along the building's longer side (long)
PITCH = 1.0              # its roof's rise, levels a square
OVERHANG = 0.25          # how far its roof stands out, in squares
THICK = 1.0              # and how thick its edge is, in levels at scale 1
                         # (a character row at either scale: roof() /S)
HIDDEN = 0.4             # less of the hero than this shows: the marker
MARKER = ["........", "........", "........",       # it, pointing down
          "kkkkkkkk", "kttttttk", "kttttttk", ".kttttk.", ".kttttk.",
          "..kttk..", "..kttk..", "...kk...",
          "........", "........", "........", "........", "........"]


def fail(msg):
    sys.exit("mkiso: " + msg)


# --- The art ----------------------------------------------------------------

class Surface:
    def __init__(self, name, colour, alt):
        self.name, self.colour, self.alt = name, colour, alt
        self.rows = []

    def pixel(self, px, py, x, y):
        """Pixel (x, y) of the character px across and py down a face:
        the art is tiled over the face, 8 or 16 rows by 4, 8 or 16."""
        row = self.rows[(py * 8 + y) % len(self.rows)]
        return row[(px * 4 + x) % len(row)]


def faces(name, colour, alt, rows):
    """A block's picture (assets/iso.txt), 12 by 16, as the three faces of
    a column a level high: <name> its top, <name>/front and <name>/side. A
    pixel outside all three (the picture's top left and bottom right
    corners, cut off by the diagonals) cannot be drawn: it must be a -."""
    top, front, side = (Surface(name + s, colour, alt)
                        for s in ("", "/front", "/side"))
    for y in range(8):
        a, b = rows[y], rows[y + 8]
        lr = [2 * x + y >= 7 for x in range(4)]
        for x in range(4):
            if not lr[x] and a[x] != "-" or lr[x] and b[8 + x] != "-":
                fail("block %s: row %d reaches past its corner"
                     % (name, y if not lr[x] and a[x] != "-" else y + 8))
        # the top's right end is its left character's other half, and the
        # side's bottom end its top one's
        top.rows.append("".join(a[x] if lr[x] else a[8 + x]
                                for x in range(4)) + a[4:8])
        front.rows.append(b[:8])
        side.rows.append("".join(a[8 + x] if lr[x] else b[8 + x]
                                 for x in range(4)))
    return top, front, side


def read_art(path, S):
    """The art at scale S: a surface named <name>:2 is <name> at scale 2,
    and nothing at scale 1."""
    palette, surfaces, columns = None, {}, {}
    own = set()                 # surfaces a :2 one has replaced
    cur = whole = None
    for n, raw in enumerate(open(path), 1):
        # (a column's glyph may be #, so its line keeps it)
        line = raw.rstrip() if raw.startswith("column") \
            else raw.split("#")[0].rstrip()
        f = line.split()
        if whole is not None:           # a block's rows, 16 of 12
            if len(f) != 1 or len(f[0]) != 12 or set(f[0]) - set(".abc-"):
                fail("%s:%d: block %s wants 16 rows of 12 of .abc-"
                     % (path, n, whole[0]))
            whole[3].append(f[0])
            if len(whole[3]) == 16:
                for s in faces(*whole):
                    surfaces[s.name] = s
                whole = None
            continue
        if cur is not None:             # a surface's rows, 8 or 16
            if len(f) == 1 and len(f[0]) in (4, 8, 16) \
                    and not set(f[0]) - set(".abc-") and len(cur.rows) < 16:
                cur.rows.append(f[0])
                continue
            if len(cur.rows) not in (8, 16):
                fail("%s:%d: surface %s wants 8 or 16 rows of 4, 8 or 16 "
                     "of .abc-" % (path, n, cur.name))
            cur = None
        if not f:
            continue
        if f[0] == "palette" and f[1].startswith("@"):
            columns["palette" + f[1]] = [COLOURS[c] for c in f[2:5]]
        elif f[0] == "palette":
            palette = [COLOURS[c] for c in f[1:4]]
        elif f[0] == "block":
            whole = (f[1], COLOURS.get(f[2]), f[4] if len(f) > 4 else "b", [])
        elif f[0] == "surface":
            colour = None if f[2] == "none" else COLOURS[f[2]]
            alt = "b"
            if len(f) > 4 and f[3] == "alt":
                alt = f[4]
            name, _, at = f[1].partition(":")
            cur = Surface(name, colour, alt)
            if at:
                if int(at) == S:
                    surfaces[name] = cur
                    own.add(name)
            elif name not in own:
                surfaces[name] = cur
        elif f[0] == "column":
            town = ""
            if f[2].startswith("@"):        # for one town only
                town = f[2]
                del f[2]
            col = {"h": int(f[2]), "top": None, "front": [], "side": [],
                   "ground": None}
            for kv in f[3:]:
                k, v = kv.split("=")
                if k == "block":
                    col.update(top=v, front=[v + "/front"],
                               side=[v + "/side"])
                    if v not in surfaces:
                        fail("%s:%d: no block %s" % (path, n, v))
                    continue
                vals = [None if s == "-" else s for s in v.split(",")]
                for s in vals:
                    if s is not None and s not in surfaces:
                        fail("%s:%d: no surface %s" % (path, n, s))
                col[k] = vals if k in ("front", "side") else vals[0]
            columns[f[1] + town] = col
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
    """A flood: region 1 from the start through anything but walls
    and doors; every other region is a building's inside. Returns the set
    of squares under a roof (insides and the walls and doors round them)
    and of squares that are inside (where the roofs come off), each roofed
    square's building, as its rectangle (x0, x1, y0, y1), walls and all, and
    each inside square's own building (home: a door's, the one it opens
    into), as its rectangle too."""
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
    roofed, inside, box, home = set(), set(), {}, {}
    for y in range(H):
        for x in range(W):
            r = region[y][x]
            if r > 1:
                x0, x1, y0, y1 = box.get(r, (x, x, y, y))
                box[r] = (min(x0, x), max(x1, x), min(y0, y), max(y1, y))
                roofed.add((x, y))
                inside.add((x, y))
                home[(x, y)] = r
                for dy in (-1, 0, 1):
                    for dx in (-1, 0, 1):
                        xx, yy = x + dx, y + dy
                        if grid[yy][xx] in SOLID:
                            roofed.add((xx, yy))
                            if grid[yy][xx] == "+":
                                inside.add((xx, yy))
                                home.setdefault((xx, yy), r)
    rect = {}
    for x0, x1, y0, y1 in box.values():
        for y in range(y0 - 1, y1 + 2):
            for x in range(x0 - 1, x1 + 2):
                rect[(x, y)] = (x0 - 1, x1 + 1, y0 - 1, y1 + 1)
    for sq, r in home.items():
        x0, x1, y0, y1 = box[r]
        home[sq] = (x0 - 1, x1 + 1, y0 - 1, y1 + 1)
    return roofed, inside, rect, home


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

    def paint(self, r, c, part, surf, px, py, near):
        if surf is None or not (0 <= r < self.rows and 0 <= c < self.cols):
            return
        for y in range(8):
            for x in range(4):
                lr = 2 * x + y >= 7
                if part == UL and lr or part == LR and not lr:
                    continue
                p = surf.pixel(px, py, x, y)
                if p == "-":
                    continue
                i = (r * 8 + y) * self.cols * 4 + c * 4 + x
                self.pen[i] = PEN[p]
                self.colour[i] = surf.colour if p == "c" else None
                self.surf[i] = surf
                self.near[i] = near


    def poly(self, pts, surf, near, anchor):
        """A convex polygon, its corners in multicolour pixels across and
        rows down: every pixel whose middle is inside, the art tiled over
        the screen from anchor, a corner of the face."""
        if surf is None:
            return
        n = len(pts)
        area = sum(pts[i][0] * pts[(i + 1) % n][1]
                   - pts[(i + 1) % n][0] * pts[i][1] for i in range(n))
        if abs(area) < 1e-9:
            return
        sign = 1 if area > 0 else -1
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        ax, ay = int(round(anchor[0])), int(round(anchor[1]))
        for y in range(max(0, int(min(ys)) - 1),
                       min(self.rows * 8, int(max(ys)) + 1)):
            for x in range(max(0, int(min(xs)) - 1),
                           min(self.cols * 4, int(max(xs)) + 1)):
                cx, cy = x + 0.5, y + 0.5
                for i in range(n):
                    (x1, y1), (x2, y2) = pts[i], pts[(i + 1) % n]
                    if sign * ((x2 - x1) * (cy - y1)
                               - (y2 - y1) * (cx - x1)) < -1e-9:
                        break
                else:
                    row = surf.rows[(y - ay) % len(surf.rows)]
                    p = row[(x - ax) % len(row)]
                    if p == "-":
                        continue
                    i = y * self.cols * 4 + x
                    self.pen[i] = PEN[p]
                    self.colour[i] = surf.colour if p == "c" else None
                    self.surf[i] = surf
                    self.near[i] = near


def roof_rise(w, d):
    """A building's roof (w by d squares, walls and all): its ridge along
    its longer side (along x if it is no deeper than wide), rising PITCH
    levels a square from the eaves to the ridge, over the middle."""
    along_x = w >= d if RIDGE == "long" else RIDGE == "x"
    return along_x, PITCH * (d if along_x else w) / 2


def roof_top(columns, grid, start):
    """How high the highest roof is, in levels, for the picture's room
    above the back row."""
    H, W = len(grid), len(grid[0])
    _, _, rect, _ = buildings(grid, W, H, start)
    top = 0
    for x0, x1, y0, y1 in set(rect.values()):
        _, r = roof_rise(x1 - x0 + 1, y1 - y0 + 1)
        top = max(top, WALL + THICK / SCALE + r)
    return int(top + 0.999)


def roof(pic, x, y, H, rect, surfaces, y0, S):
    """Square (x, y)'s piece of its building's roof: the roof over the
    square (and its overhang, at the building's edges), a slab THICK deep
    under its slopes, and under it the gable wall on the building's east
    or south end. A piece is convex, and its building's walls are boxes
    below it, so the painter's order of squares still holds. A face shows
    if it faces the viewer: the view is along (east 1, south 2, up 2)."""
    bx0, bx1, by0, by1 = rect
    d = H - 1 - y
    Xlo, Xhi = bx0, bx1 + 1                  # the walls' outside faces
    Dlo, Dhi = H - 1 - by1, H - by0
    along_x, rise = roof_rise(Xhi - Xlo, Dhi - Dlo)
    o = OVERHANG
    X0 = x - o if x == bx0 else x
    X1 = x + 1 + o if x == bx1 else x + 1
    D0 = d - o if d == Dlo else d
    D1 = d + 1 + o if d == Dhi - 1 else d + 1
    th = THICK / S
    if along_x:
        mid, half = (Dlo + Dhi) / 2, (Dhi - Dlo) / 2
    else:
        mid, half = (Xlo + Xhi) / 2, (Xhi - Xlo) / 2

    def z(u):                       # the roof's height at u: its edge
        return WALL + th + PITCH * (half - abs(u - mid))    # on the walls

    def at(X, D, Z):
        return (4 * S * (2 * X + D), 8 * (y0 + 1) - 8 * S * (D + Z))

    def face(pts, normal, surf):
        if normal[0] - 2 * normal[1] + 2 * normal[2] <= 1e-9:
            return
        scr = [at(*p) for p in pts]
        anchor = at(Xlo, Dlo, WALL) if surf.startswith("gable") else (0, 0)
        pic.poly(scr, surfaces[surf], d, anchor)

    def cuts(a, b):                             # a..b, split at the ridge
        return [(a, mid), (mid, b)] if a < mid < b else [(a, b)]

    if along_x:
        if x == bx1:                            # the east gable, its verge
            for a, b in cuts(max(D0, Dlo), min(D1, Dhi)):
                face([(Xhi, a, WALL), (Xhi, b, WALL), (Xhi, b, z(b) - th),
                      (Xhi, a, z(a) - th)], (1, 0, 0), "gableside")
            for a, b in cuts(D0, D1):
                face([(X1, a, z(a) - th), (X1, b, z(b) - th), (X1, b, z(b)),
                      (X1, a, z(a))], (1, 0, 0), "verge")
        if d == Dlo:                            # the eaves
            face([(X0, D0, z(D0) - th), (X1, D0, z(D0) - th),
                  (X1, D0, z(D0)), (X0, D0, z(D0))], (0, -1, 0), "verge")
        for a, b in cuts(D0, D1):
            up = 1 if b <= mid else -1
            face([(X0, a, z(a)), (X1, a, z(a)), (X1, b, z(b)), (X0, b, z(b))],
                 (0, -PITCH * up, 1), "slope" if up > 0 else "slopeside")
    else:
        if d == Dlo:                            # the south gable, its verge
            for a, b in cuts(max(X0, Xlo), min(X1, Xhi)):
                face([(a, Dlo, WALL), (b, Dlo, WALL), (b, Dlo, z(b) - th),
                      (a, Dlo, z(a) - th)], (0, -1, 0), "gable")
            for a, b in cuts(X0, X1):
                face([(a, D0, z(a) - th), (b, D0, z(b) - th), (b, D0, z(b)),
                      (a, D0, z(a))], (0, -1, 0), "verge")
        if x == bx1:                            # the eaves
            face([(X1, D0, z(X1) - th), (X1, D1, z(X1) - th),
                  (X1, D1, z(X1)), (X1, D0, z(X1))], (1, 0, 0), "verge")
        for a, b in cuts(X0, X1):
            up = 1 if b <= mid else -1
            face([(a, D0, z(a)), (b, D0, z(b)), (b, D1, z(b)), (a, D1, z(a))],
                 (-PITCH * up, 0, 1), "slope" if up > 0 else "slopeside")


def draw(grid, W, H, columns, surfaces, roofs, roofed, rect, hmax, S,
         cap=None, capped=None):
    """The whole town at scale S: square (x, y) is depth d = H-1-y rows
    from the front; its ground is S character rows, the lowest Y0-S*d, and
    its lowest row starts at column S*(2x+d). Each row up is a column
    further right, and a height is S rows. With cap, columns are cut down
    to that height: all of them, or those of the squares in capped."""
    cols = S * (2 * (W - 1) + (H - 1) + 3)
    rows = S * (H + hmax)
    y0 = rows - 1
    pic = Picture(cols, rows)

    def parallelogram(base, c0, surf, near):
        """A top or the ground: S rows up from row base, each 2S+1
        characters from c0 (half ones at the ends), each a column right."""
        for j in range(S):
            r, c = base - j, c0 + j
            for o in range(2 * S + 1):
                part = LR if o == 0 else UL if o == 2 * S else FULL
                pic.paint(r, c + o, part, surf, o, S - 1 - j, near)

    for y in range(H):                      # the ground first: under all
        d = H - 1 - y
        for x in range(W):
            col = columns[column_of(grid, x, y, roofs, roofed)]
            c0, ry = S * (2 * x + d), y0 - S * d
            if col["ground"]:
                parallelogram(ry, c0, surfaces[col["ground"]], None)
            if not col["h"]:
                parallelogram(ry, c0, surfaces.get(col["top"]), None)
    for y in range(H):                      # then far (north) first
        d = H - 1 - y
        for x in range(W):                  # west to east
            g = column_of(grid, x, y, roofs, roofed)
            col = columns[g]
            c0, ry = S * (2 * x + d), y0 - S * d
            h = col["h"]
            if cap is not None and (capped is None or (x, y) in capped):
                h = min(h, cap)
            if not h:
                continue
            near = d
            r = ry - S * h                  # the top's lowest row
            top = surfaces.get(col["top"]) if col["top"] else None
            parallelogram(r, c0, top, near)
            fl = col["front"]
            for k in range(S * h):          # the front, its rows top down
                s = fl[min(k // S, len(fl) - 1)] if fl else None
                s = surfaces[s] if s else None
                for o in range(2 * S):
                    pic.paint(r + 1 + k, c0 + o, FULL, s, o, k % S, near)
            if h:
                sl = col["side"]
                for j in range(S):          # the side, a column at a time
                    for kk in range(S * h + 1):
                        s = sl[min(kk // S, len(sl) - 1)] if sl else None
                        s = surfaces[s] if s else None
                        part = LR if kk == 0 else UL if kk == S * h else FULL
                        pic.paint(r - j + kk, c0 + 2 * S + j, part, s, j, kk,
                                  near)
            if g.startswith("house"):
                roof(pic, x, y, H, rect[(x, y)], surfaces, y0, S)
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
                for y in range(8):      # never drawn: the border's
                    for x in range(4):
                        i = idx[y * 4 + x]
                        p = fill.pixel(c, r, x, y)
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


def mask_of(pic, x, y, H, y0):
    """Which of a sprite's pixels (16 rows of 8, multicolour) a nearer
    column covers on square (x, y), whatever its pens: 16 bytes, a row's
    leftmost pixel its top bit. At scale 2 a sprite's pixel is two of the
    screen's each way (the VIC doubles it), covered if half of them are."""
    S = SCALE
    d = H - 1 - y
    px, py = sprite_xy(x, y, H, y0)
    out = []
    for r in range(16):
        byte = 0
        for c in range(8):
            covered = 0
            for yy in range(py + r * S, py + (r + 1) * S):
                for xx in range(px // 2 + c * S, px // 2 + (c + 1) * S):
                    if not (0 <= yy < pic.rows * 8
                            and 0 <= xx < pic.cols * 4):
                        continue
                    i = yy * pic.cols * 4 + xx
                    if pic.near[i] is not None and pic.near[i] < d:
                        covered += 1
            byte = byte << 1 | (covered * 2 >= S * S)
        out.append(byte)
    return tuple(out)


def seen(rows, mask):
    """How much of a sprite (read_sprite()'s rows) a mask leaves: the
    share of its pixels."""
    n = left = 0
    for r in range(16):
        for c in range(8):
            if rows[r][c] != ".":
                n += 1
                left += not (mask[r] >> (7 - c) & 1)
    return left / n


def sprite_xy(x, y, H, y0):
    """The sprite's top left in the map's pixels (hires x): 16S wide (the
    VIC doubles it at scale 2), its middle on the parallelogram's, and 16S
    high, its feet on the middle of its ground's rows. isotown.inc's
    place() does the same sums."""
    S = SCALE
    d = H - 1 - y
    c0, ry = S * (2 * x + d), y0 - S * d
    return c0 * 8 + 4 * S, ry * 8 - 6 - 4 * S - 16 * (S - 1)


# --- Out --------------------------------------------------------------------

def lz_pack(data):
    """isodraw.s's iso_unpack()'s format: a byte under $80 is that many
    bytes plus one, as they are; one from $80 is a copy of its low seven
    bits plus three bytes from as many back as the two bytes after it say
    (low first), which may overlap what it writes. A map's rows are mostly
    the rows above them, shifted, so the copies are long."""
    out, lit, chains, i, n = [], [], {}, 0, len(data)

    def flush():
        while lit:
            run = lit[:128]
            del lit[:128]
            out.append(len(run) - 1)
            out.extend(run)
    while i < n:
        best, off = 0, 0
        key = tuple(data[i:i + 3])
        for p in reversed(chains.get(key, [])[-64:]):
            l = 0
            while i + l < n and data[p + l] == data[i + l] and l < 130:
                l += 1
            if l > best:
                best, off = l, i - p
        step = best if best >= 4 else 1
        for q in range(i, i + step):
            chains.setdefault(tuple(data[q:q + 3]), []).append(q)
        if best >= 4:
            flush()
            out += [0x80 | (best - 3), off & 0xFF, off >> 8]
        else:
            lit.append(data[i])
        i += step
    flush()
    if lz_unpack(out, n) != list(data):
        fail("lz_pack: the round trip failed")
    return out


def lz_unpack(packed, n):
    out, i = [], 0
    while len(out) < n:
        t = packed[i]
        if t < 0x80:
            out += packed[i + 1:i + 2 + t]
            i += 2 + t
        else:
            off = packed[i + 1] | packed[i + 2] << 8
            for _ in range((t & 0x7F) + 3):
                out.append(out[-off])
            i += 3
    return out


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
    for (x, y, colour, rows, hide) in [(hero[0], hero[1], 1, hero[3],
                                        hero[2])] + \
            [(p[0], p[1], p[2], sprites[1], p[3]) for p in people]:
        sx, sy = sprite_xy(x, y, H, y0)
        S = SCALE
        cols = {"k": PALETTE[0], "s": PALETTE[10], "t": PALETTE[colour]}
        for yy in range(16 * S):
            for xx in range(8 * S):
                ch = rows[yy // S][xx // S]
                if ch == "." or hide[yy // S] >> (7 - xx // S) & 1:
                    continue
                X, Y = sx + 2 * xx, sy + yy
                if not (0 <= X < pic.cols * 8 and 0 <= Y < pic.rows * 8):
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


def text_set():
    """The text window's own character set (owiso.c's TEXTCH): the
    engine's 96 letters, as mkowfont.py makes them (screen codes $00-$5F,
    the apple, coin, draught and arrow at $5C-$5F). The party's names come
    after them, from NAME_CH, drawn on the C64 as the engine draws them
    (src/ow/stname.s), from the game's names."""
    import mkowfont
    data = mkowfont.read_font(os.path.join(ROOT, "src/lib/font_data.c"))
    for code, rows in mkowfont.GLYPHS.items():
        for y, row in enumerate(rows):
            data[code * 8 + y] = int(row.replace("#", "1").replace(".", "0"),
                                     2)
    return data[:8 * TEXT_FONT]


def game_town(name):
    """The town as the game has it (tools/mktowns.py): its size, its tiles
    and its people as TownEnt's bytes, for owiso, which keeps no tables of
    its own for them."""
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import mktiles
    import mktowns
    here = os.getcwd()
    os.chdir(ROOT)
    try:
        by_char = {t.mapchar: t for t in mktiles.parse("assets/tiles.txt")}
        towns = mktowns.parse(by_char, made=True)
        mktowns.resolve(towns, by_char)
        _, _, per = mktowns.people(towns)
    finally:
        os.chdir(here)
    for t, ents in zip(towns, per):
        if t.id == name:
            return {"w": t.w, "h": t.h, "tiles": t.codes,
                    "ents": [b for e in ents for b in mktowns.codes(e)],
                    "n": len(ents)}
    fail("no town %s in towns.txt" % name)


def blob(w, label, data, what):
    """A packed blob, labelled; its packed size."""
    p = lz_pack(data)
    w("; %s; %d bytes packed in %d" % (what[0].upper() + what[1:],
                                     len(data), len(p)))
    w("%s:" % label)
    for i in range(0, len(p), 24):
        w("        .byte " + ", ".join("$%02X" % b for b in p[i:i + 24]))
    return len(p)


MAX_BLD = 15                    # a square has four bits for its building


def emit_town(path, name, palette, town, masks):
    """A town's file (owiso.c's IsoTown, at ISO_AT): a header of fixed
    layout, then what it points at. Its own link (cfg/iso-town.cfg) puts
    it at ISO_AT, so the pointers are where it loads."""
    o = []
    w = o.append
    patches = town["patches"]
    w("; Generated by tools/mkiso.py from assets/iso.txt and the town")
    w("; %s of assets/towns.txt: do not edit." % name)
    w("")
    w('        .segment "TADDR"')
    w("        .addr $8000                ; (ISO_AT)")
    w('        .segment "ISOTOWN"')
    w("        .byte %d, %d, %d             ; the palette" % tuple(palette))
    w("        .byte %d, %d               ; where you arrive (iso squares)"
      % town["start"])
    w("; The character map's size, the squares', the character row of the")
    w("; front row's ground, the buildings")
    game = town["game"]
    w("        .byte %d, %d, %d, %d, %d, %d, %d"
      % (town["mapw"], town["maph"], town["w"], town["h"], town["y0"],
         len(patches), game["n"]))
    w("        .addr map, sq, mr, mo, chars, ccols, masks")
    w("; Each building's patch: where it goes on the map (column, row), how")
    w("; big it is (columns, rows), and the patch; building n is entry n-1")
    for k in range(4):
        v = [p[k] for p in patches] + [0] * (MAX_BLD - len(patches))
        w("        .byte " + ", ".join(str(x) for x in v))
    w("        .addr " + ", ".join(
        ["patch%d" % (i + 1) for i in range(len(patches))]
        + ["0"] * (MAX_BLD - len(patches))))
    w("; The town as the game has it: its size, its tiles (packed) and its")
    w("; people (TownEnt: x, y, kind, param), as town_data.c's")
    w("        .byte %d, %d" % (game["w"], game["h"]))
    w("        .addr tiles, ents")
    w("; Each chest open (taken): its square (iso), its building (0 none),")
    w("; where its patch goes on the map, how big, and the patch")
    w("        .byte %d" % len(town["chests"]))
    w("        .addr chests")
    w("chests:")
    for c in town["chests"]:
        w("        .byte " + ", ".join(str(v) for v in c))
    w("ents:   .byte " + ", ".join(str(b) for b in game["ents"]))
    charset = town["charset"]
    blobs = [
        ("map", town["map"], "the town roofed, %d rows of %d"
         % (town["maph"], town["mapw"])),
        ("sq", [f for row in town["flags"] for f in row],
         "each square: 1 walkable, 2 inside a building, 4 the hero is hidden "
         "there roofed, 8 with its building open, and its building's number "
         "in the top four bits"),
        ("mr", [v for row in town["mr"] for v in row],
         "each square's mask, roofed"),
        ("mo", [v for row in town["mo"] for v in row],
         "and with its building open"),
        ("chars", [b for bits, _ in charset for b in bits]
         + [0] * (8 * (256 - len(charset))),
         "the character set, %d characters (and blanks to 256)"
         % len(charset)),
        ("ccols", [(c & 7) | 8 for _, c in charset]
         + [8] * (256 - len(charset)),
         "each character's own colour, multicolour on"),
        ("tiles", game["tiles"], "the game's map, %d rows of %d"
         % (game["h"], game["w"]))]
    for i, p in enumerate(patches):
        blobs.append(("patch%d" % (i + 1), p[4],
                      "building %d open, %d rows of %d" % (i + 1, p[3], p[2])))
    packed = sum(blob(w, *b) for b in blobs)
    w("; The masks (mask_of()), 16 bytes each, the first none")
    w("masks:")
    for m in masks:
        w("        .byte " + ", ".join("$%02X" % b for b in m))
    open(path, "w").write("\n".join(o) + "\n")
    return packed


def emit_which(names):
    """include/q4k/isotowns.h: the made towns' pool (towns.txt's madeN,
    its files w.N), which owiso deals every town the game makes from, and
    which of them home's town may be (those with an item shop, which there
    sells magic)."""
    order = [l.split()[1] for l in open(TOWNS) if l.startswith("town ")
             and l.split()[2:] != ["*"]]
    made = sorted(int(n[4:]) for n in names if n.startswith("made"))
    if made != list(range(len(made))):
        fail("the made towns drawn must be made0 on, all of them")
    drawn = [n for n in names if not n.startswith("made")]
    if set(drawn) != set(order):        # (nothing else shows a town)
        fail("every town of towns.txt must be drawn: %s" % ", ".join(order))
    homes = []
    for k in made:
        e = game_town("made%d" % k)["ents"]
        if (1, 2) in zip(e[2::4], e[3::4]):     # ENT_SHOP, SHOP_ITEM
            homes.append(k)
    if made and not homes:
        fail("no made town has an item shop, for home's")
    open(os.path.join(ROOT, "include", "q4k", "isotowns.h"), "w").write(
        """/* Generated by tools/mkiso.py: do not edit. The towns drawn in the
   oblique view, which owiso (src/owiso.c) shows: %s, and the ones the
   game makes (TOWN_PROC on). ISO_MADE: the made towns' pool, files w.0 on;
   ISO_HOMES those home's town may be. */

#ifndef Q4K_ISOTOWNS_H
#define Q4K_ISOTOWNS_H

#define ISO_MADE %d
#define ISO_NHOMES %d
#define ISO_HOMES { %s }

#endif
""" % (", ".join(drawn), len(made),
       len(homes), ", ".join(str(k) for k in homes) or "0"))


# The party's figures facing each way, in owiso.c's ISO_FACE_* order: the
# front (monsters.txt's, walking south: down and left on the screen), the
# back (north: up and right), and the side facing right (east) and left
# (west, the right mirrored); two frames each, the second the first sunk a
# row (the front and back) or striding (the sides). Lit after mirroring,
# so that the light is from the top left both ways.
FACES = ["front", "back", "right", "left"]


def party_figures():
    """The classes' figures, eight each (FACES' two frames), as sprites."""
    out = []
    mirror = lambda rows: [r[::-1] for r in rows]
    for name in CLASSES:
        front = read_sprite(MONSTERS, name)
        back = read_sprite(FIGS, name + "_back")
        side = read_sprite(FIGS, name + "_side")
        stride = read_sprite(FIGS, name + "_stride")
        for f in (front, figures.bob(front), back, figures.bob(back),
                  side, stride, mirror(side), mirror(stride)):
            out += sprite_bytes(figures.lit(f))
    return out


def corner_blocks():
    """The map's four rounded corners (isomux.s's, as the fight once had
    them: src/iso/corners.s, whose W0-W20 are the quarter circle's rows) as
    sprites: top left, top right, bottom left, bottom right, hi-res, the
    first W of each row's 24 pixels set (from the right for the right
    ones, the rows upside down for the bottom ones)."""
    w = {}
    for line in open(CORNERS):
        f = line.split()
        if len(f) == 3 and f[1] == "=" and re.fullmatch(r"W\d+", f[0]):
            w[int(f[0][1:])] = int(f[2])
    if sorted(w) != list(range(21)):
        fail("corners.s: want W0-W20")
    out = []
    for right, bottom in ((0, 0), (1, 0), (0, 1), (1, 1)):
        for r in range(21):
            n = w[20 - r if bottom else r]
            bits = (1 << n) - 1
            if not right:
                bits <<= 24 - n
            out += [bits >> 16 & 255, bits >> 8 & 255, bits & 255]
        out.append(0)
    return out


def emit_common(path, sprites, figs, sizes):
    """What every town shares (src/iso/iso_data.s and .h): the figures, the
    text window's letters, and how big the buffers must be for the largest
    town. The letters and the party's figures are packed, in ISOONCE: owiso
    unpacks them as it starts, and what follows them (its sprite blocks and
    character set) may then be written over them."""
    o = []
    w = o.append
    w("; Generated by tools/mkiso.py from assets/iso.txt and isofigs.txt: "
      "do not edit.")
    w("")
    w("        .export _iso_spr, _iso_text, _iso_figs")
    w("")
    w('        .segment "ISOONCE"')
    blob(w, "_iso_text", text_set(), "the text window's letters, 96")
    blob(w, "_iso_figs", figs, "the party's figures, %d sprites (%s, "
         "%s each), and the map's four corners"
         % (len(figs) // 64 - 4, ", ".join(CLASSES), ", ".join(FACES)))
    w("")
    w('        .segment "RODATA"')
    w("; The villager and the hero's marker, as sprites; then the "
      "villager's second frame")
    w("_iso_spr:")
    for s in sprites:
        for i in range(0, 64, 16):
            w("        .byte " + ", ".join("$%02X" % b for b in s[i:i + 16]))
    open(path, "w").write("\n".join(o) + "\n")
    h = os.path.splitext(path)[0] + ".h"
    open(h, "w").write("""/* Generated by tools/mkiso.py: do not edit. The oblique towns' data
   at scale %d: what every town shares (%s), and a town's own file,
   loaded at ISO_AT (src/iso/t_*.s): its map, squares, character set and
   patches packed (isodraw.s's iso_unpack()), into buffers this big, for
   the largest town. */

#ifndef ISO_DATA_H
#define ISO_DATA_H

#define ISO_S      %d   /* the scale: a square 2S characters wide, S deep,
                           a height S rows */
#define ISO_PAD    %d   /* squares of grass round a town (towns.txt's square
                           x, y is x + ISO_PAD, y + ISO_PAD) */
#define ISO_MAPBUF %d   /* the map */
#define ISO_SQBUF  %d   /* the squares */
#define ISO_PATCHBUF %d /* the largest patch */
#define ISO_MAXBLD %d   /* buildings a town, at most */
#define ISO_WALK   1    /* a square's bits */
#define ISO_INSIDE 2
#define ISO_HID_ROOFED 4  /* too little of the hero would show */
#define ISO_HID_OPEN   8
#define ISO_BLD(f) ((f) >> 4)   /* the square's building, 0 none */

/* A town's file, at ISO_AT. */
#define ISO_AT     0x8000
typedef struct {
    unsigned char pal[3];               /* the background's three pens */
    unsigned char start_x, start_y;     /* where you arrive */
    unsigned char mapw, maph;           /* the character map */
    unsigned char w, h;                 /* the squares, padded */
    unsigned char y0;                   /* the front row's ground's row */
    unsigned char nbld, nents;          /* buildings; people (ents) */
    /* packed: the map, the squares, their masks (roofed and with the
       building open: masks[16 * n], which of a sprite's pixels what is
       nearer hides, a row a byte, its left pixel the top bit), the
       character set and its own colours, 256 */
    const unsigned char *map, *sq, *mr, *mo, *chars, *ccols, *masks;
    /* building n open: a patch of pw[n-1] by ph[n-1] characters at column
       pc[n-1], row pr[n-1] of the map (packed) */
    unsigned char pc[ISO_MAXBLD], pr[ISO_MAXBLD];
    unsigned char pw[ISO_MAXBLD], ph[ISO_MAXBLD];
    const unsigned char *patch[ISO_MAXBLD];
    /* the town as the game has it: tw by th tiles (packed) and its
       people, as town_data.c's */
    unsigned char tw, th;
    const unsigned char *tiles;
    const TownEnt *ents;
    /* each chest open (taken): x, y (squares), its building, then a patch
       for the map: column, row, columns, rows, its characters (not packed) */
    unsigned char nchests;
    const unsigned char *chests;
} IsoTown;
#define IT ((const IsoTown *)ISO_AT)

/* the sprites, 64 bytes each: these */
extern const unsigned char iso_spr[];
#define ISO_VILLAGER %d
#define ISO_MARKER   %d
#define ISO_BOB      %d   /* + a shape: its second frame (sunk a row, the
                           feet where they were), to idle between */
/* the party's figures (packed, ISO_FIGLEN): a class's eight sprites from
   64 * ISO_FIGS * cls, facing each way (ISO_FACE_*: from 128 * face), the
   first frame and the second; then the map's four corners (isomux.s's) */
extern const unsigned char iso_figs[];
#define ISO_FIGS     8
#define ISO_FIGLEN   %d
#define ISO_FACE_FRONT 0
#define ISO_FACE_BACK  1
#define ISO_FACE_RIGHT 2
#define ISO_FACE_LEFT  3
/* the text window's letters (packed), 96; the names after them */
extern const unsigned char iso_text[];
#define ISO_TEXTLEN  %d
#define ISO_NAME_CH  %d
#define ISO_NAME_SLOT %d

#endif
""" % (SCALE, os.path.relpath(path, ROOT), SCALE, PAD, sizes[0], sizes[1],
       sizes[2], MAX_BLD, 0, 1, 2, len(figs), 8 * TEXT_FONT,
       NAME_CH, NAME_SLOT))


def read_scene(path, want):
    """A scene of assets/iso_scenes.txt: its art file, the glyph under its
    people, its people ({glyph: (sprite, colour)}) and its map's rows."""
    lines = open(path).read().split("\n")
    for i, l in enumerate(lines):
        f = l.split()
        if len(f) == 3 and f[0] == "scene" and f[1] == want:
            break
    else:
        fail("no scene %s in %s" % (want, path))
    art, ground, people, rows = f[2], ".", {}, []
    i += 1
    while lines[i].strip() != "map":
        f = lines[i].split()
        if f and f[0] == "ground":
            ground = f[1]
        elif f and f[0] == "person":
            people[f[1]] = (f[2], COLOURS[f[3]])
        i += 1
    i += 1
    while i < len(lines) and lines[i].strip():
        rows.append(lines[i].rstrip())
        i += 1
    return art, ground, people, rows


def scene(args, S):
    """--scene: a dungeon or a fight in the oblique view, as pictures: the
    whole of it, and the 40 by 25 screen round its hero, its walls standing
    (roofed) and cut down to a level (open), its people masked as the
    town's are (mask_of()), the hero's marker where too little of him
    shows."""
    from PIL import Image
    art, ground, cast, rows = read_scene(SCENES, args.scene)
    palette, surfaces, columns = read_art(
        os.path.join(ROOT, "assets", art + ".txt"), S)
    pad = 1 if "offmap" in columns and art != "iso" else 0
    W, H = len(rows[0]) + 2 * pad, len(rows) + 2 * pad
    grid = [["offmap"] * W for _ in range(H)]
    people, hero = [], None
    for y, row in enumerate(rows):
        for x, g in enumerate(row):
            if g in cast:
                sprite, colour = cast[g]
                p = (x + pad, y + pad,
                     read_sprite(MONSTERS, sprite), colour)
                if g == "@":
                    hero = p
                else:
                    people.append(p)
                g = ground
            if g not in columns:
                fail("no column for %r in %s" % (g, art))
            grid[y + pad][x + pad] = g
    hmax = max(c["h"] for c in columns.values())
    charset, index = [], {}
    for name, cap in (("roofed", None), ("open", 1)):
        pic, y0 = draw(grid, W, H, columns, surfaces, True, set(), {},
                       hmax, S, cap)
        fill = columns["offmap"]["top"] if "offmap" in columns \
            else columns[ground]["top"]
        cmap, fights = cut(pic, surfaces[fill], charset, index, palette[0])
        img = Image.new("RGB", (pic.cols * 8, pic.rows * 8))
        px = img.load()
        bg, m1, m2 = (PALETTE[c] for c in palette)
        for yy in range(pic.rows * 8):
            for xx in range(pic.cols * 4):
                i = yy * pic.cols * 4 + xx
                rgb = (bg, m1, m2, PALETTE[(pic.colour[i] or 0) & 7])[
                    pic.pen[i]]
                px[2 * xx, yy] = px[2 * xx + 1, yy] = rgb
        for p in people + [hero]:
            x, y, srows, colour = p
            m = mask_of(pic, x, y, H, y0)
            if p is hero and seen(srows, m) < HIDDEN:
                srows, m = MARKER, (0,) * 16
            sx, sy = sprite_xy(x, y, H, y0)
            cols = {"k": PALETTE[0], "s": PALETTE[10], "t": PALETTE[colour]}
            for yy in range(16 * S):
                for xx in range(8 * S):
                    ch = srows[yy // S][xx // S]
                    if ch == "." or m[yy // S] >> (7 - xx // S) & 1:
                        continue
                    X, Y = sx + 2 * xx, sy + yy
                    if 0 <= X < pic.cols * 8 and 0 <= Y < pic.rows * 8:
                        px[X, Y] = px[X + 1, Y] = cols[ch]
        d = H - 1 - hero[1]
        c = max(0, min(pic.cols - 40, S * (2 * hero[0] + d) + 3 * S // 2
                       - 20))
        r = max(0, min(pic.rows - 25, y0 - S * d - 14))
        base = os.path.splitext(args.png)[0]
        img.save("%s-%s-all.png" % (base, name))
        img.crop((c * 8, r * 8, c * 8 + 320, r * 8 + 200)).save(
            "%s-%s.png" % (base, name))
        print("mkiso: scene %s, %s: %dx%d characters, own colours fought "
              "in %d" % (args.scene, name, pic.cols, pic.rows, fights))
    print("mkiso: scene %s at scale %d: %d characters, both drawings"
          % (args.scene, S, len(charset)))


def main():
    global SCALE, PAD, RIDGE, PITCH, OVERHANG, THICK
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("towns", nargs="*", default=["millford"],
                    help="the towns of towns.txt to draw (the pictures are "
                    "of the first)")
    ap.add_argument("--out", default=os.path.join(ROOT, "src", "iso",
                                                  "iso_data.s"))
    ap.add_argument("--png", help="the roofed town, as a picture")
    ap.add_argument("--png-open", help="the open town, as a picture")
    ap.add_argument("--scale", type=int, choices=(1, 2), default=1,
                    help="2: every square twice the size, each way")
    ap.add_argument("--side", type=int, default=0,
                    help="which side the pictures are from (0-3)")
    ap.add_argument("--ridge", choices=("long", "x", "d"), default=RIDGE,
                    help="the roofs' ridges: along the long side, or all "
                    "east-west (x) or north-south (d)")
    ap.add_argument("--pitch", type=float, default=PITCH)
    ap.add_argument("--overhang", type=float, default=OVERHANG)
    ap.add_argument("--thick", type=float, default=THICK)
    ap.add_argument("--scene", help="a scene of assets/iso_scenes.txt, "
                    "drawn as pictures (--png FILE: FILE-roofed.png and so "
                    "on) and not as data")
    args = ap.parse_args()

    RIDGE, PITCH = args.ridge, args.pitch
    OVERHANG, THICK = args.overhang, args.thick
    S = SCALE = args.scale
    if S == 2:
        PAD = 1
    if args.scene:
        if not args.png:
            fail("--scene wants --png")
        scene(args, S)
        return
    palette, surfaces, columns = read_art(ART, S)
    hero_rows = read_sprite(MONSTERS, "warrior")
    villager = read_sprite(OVERWORLD, "villager")
    sprites = [sprite_bytes(villager), sprite_bytes(MARKER),
               sprite_bytes(figures.bob(villager))]
    sizes = [1, 1, 1]
    for name in args.towns:
        t = one_town(args, name, palette, surfaces, columns, hero_rows)
        if t is None:
            return                      # (pictures only)
        sizes = [max(sizes[0], t["mapw"] * t["maph"]),
                 max(sizes[1], t["w"] * t["h"]),
                 max([sizes[2]] + [p[2] * p[3] for p in t["patches"]])]
    emit_common(args.out, sprites, party_figures() + corner_blocks(), sizes)
    emit_which(args.towns)


def one_town(args, name, palette, surfaces, columns, hero_rows):
    """A town drawn, and its file written (or, too big, its pictures)."""
    S = SCALE
    # The columns, and palette, given for this town alone (@name) in place
    # of everyone's
    columns = dict(columns)
    surfaces = dict(surfaces)
    for k in list(surfaces):
        if k.endswith("@" + name):
            surfaces[k[:-len(name) - 1]] = surfaces[k]
    for k in list(columns):
        if k.endswith("@" + name):
            if k.startswith("palette@"):
                palette = columns[k]
            else:
                columns[k[:-len(name) - 1]] = columns[k]
    ents, rows = read_town(TOWNS, name)
    grid, W, H, start, people = squares(rows, ents)
    used = {grid[y][x] for y in range(H) for x in range(W)}
    for g in used:
        if g not in columns:
            fail("no column for map glyph %r" % g)
    hmax = max(c["h"] for c in columns.values())
    hmax = max(hmax, roof_top(columns, grid, start))
    villager_rows = read_sprite(OVERWORLD, "villager")
    colours = [ROBES[i % len(ROBES)] for i in range(len(people))]
    masks, mindex = [(0,) * 16], {(0,) * 16: 0}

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

    for _ in range(args.side % 4):      # (pictures only from another side)
        grid, people, start = rotate(grid, people, start)
    H, W = len(grid), len(grid[0])
    roofed, inside, rect, home = buildings(grid, W, H, start)
    charset, index = [], {}

    def mask(pic, x, y):
        m = mask_of(pic, x, y, H, y0)
        if m not in mindex:
            mindex[m] = len(masks)
            masks.append(m)
        return mindex[m], seen(hero_rows, m) < HIDDEN

    pic, y0 = draw(grid, W, H, columns, surfaces, True, roofed, rect, hmax, S)
    tmap, fights = cut(pic, surfaces[columns["offmap"]["top"]], charset, index, palette[0])
    mapw, maph = pic.cols, pic.rows
    if mapw > 255:
        fail("the map is %d characters wide: isodraw.s takes 255" % mapw)
    flags = [[0] * W for _ in range(H)]
    mr = [[0] * W for _ in range(H)]
    for y in range(H):
        for x in range(W):
            f = 0
            if walkable(grid, people, x, y):
                f |= 1
            if (x, y) in inside:
                f |= 2
            mr[y][x], hid = mask(pic, x, y)
            if hid:
                f |= 4
            flags[y][x] = f
    mo = [row[:] for row in mr]

    # Each building open, the rest roofed: its roof off and its walls cut
    # down, and what that changes on the map as a patch, the rectangle of
    # characters that differ.
    blds = sorted(set(home.values()), key=lambda b: (b[2], b[0]))
    if len(blds) > MAX_BLD:
        fail("%d buildings: a square has four bits for its own" % len(blds))
    patches, ofights = [], 0
    for n, b in enumerate(blds, 1):
        bset = {(x, y) for x in range(b[0], b[1] + 1)
                for y in range(b[2], b[3] + 1)}
        pb, _ = draw(grid, W, H, columns, surfaces, True, roofed - bset, rect,
                     hmax, S, cap=1, capped=bset)
        bmap, f = cut(pb, surfaces[columns["offmap"]["top"]], charset, index, palette[0])
        ofights += f
        diff = [i for i in range(len(tmap)) if bmap[i] != tmap[i]]
        r0, r1 = min(i // mapw for i in diff), max(i // mapw for i in diff)
        c0, c1 = min(i % mapw for i in diff), max(i % mapw for i in diff)
        patches.append((c0, r0, c1 - c0 + 1, r1 - r0 + 1,
                        [bmap[r * mapw + c] for r in range(r0, r1 + 1)
                         for c in range(c0, c1 + 1)]))
        for (x, y), hb in home.items():
            if hb == b:
                flags[y][x] |= n << 4
                mo[y][x], hid = mask(pb, x, y)
                if hid:
                    flags[y][x] |= 8

    # Each chest open (taken), as a patch of the map as it shows the chest:
    # roofed, or with its building open (whose roof hides it otherwise)
    chests = []
    for y in range(H):
        for x in range(W):
            if grid[y][x] != "*":
                continue
            n, base, rf, cap, capped = 0, tmap, roofed, None, None
            if (x, y) in home:
                n = blds.index(home[(x, y)]) + 1
                b = home[(x, y)]
                capped = {(bx, by) for bx in range(b[0], b[1] + 1)
                          for by in range(b[2], b[3] + 1)}
                rf, cap = roofed - capped, 1
            opened = [row[:] for row in grid]
            opened[y][x] = "chestopen"
            if n:
                pb, _ = draw(grid, W, H, columns, surfaces, True, rf, rect,
                             hmax, S, cap=cap, capped=capped)
                base, _ = cut(pb, surfaces[columns["offmap"]["top"]], charset, index,
                              palette[0])
            pc, _ = draw(opened, W, H, columns, surfaces, True, rf, rect,
                         hmax, S, cap=cap, capped=capped)
            cmap, _ = cut(pc, surfaces[columns["offmap"]["top"]], charset, index, palette[0])
            diff = [i for i in range(len(tmap)) if cmap[i] != base[i]]
            if not diff:
                continue
            r0, r1 = min(i // mapw for i in diff), max(i // mapw for i in diff)
            c0, c1 = min(i % mapw for i in diff), max(i % mapw for i in diff)
            chests.append([x, y, n, c0, r0, c1 - c0 + 1, r1 - r0 + 1]
                          + [cmap[r * mapw + c] for r in range(r0, r1 + 1)
                             for c in range(c0, c1 + 1)])

    for which, path in (("roofed", args.png), ("open", args.png_open)):
        if not path:
            continue
        if which == "open":              # every building open at once
            pic, _ = draw(grid, W, H, columns, surfaces, False, roofed, rect,
                          hmax, S, cap=1)
            cut(pic, surfaces[columns["offmap"]["top"]], [], {}, palette[0])
            v, bit = [[mask(pic, x, y)[0] for x in range(W)]
                      for y in range(H)], 8
        else:
            v, bit = mr, 4
        hid = flags[start[1]][start[0]] & bit
        hero = (start[0], start[1],
                (0,) * 16 if hid else masks[v[start[1]][start[0]]],
                MARKER if hid else hero_rows)
        ppl = [(x, y, c, masks[v[y][x]])
               for (x, y, _), c in zip(people, colours)]
        render(path, pic, ppl, hero, palette, [hero_rows, villager_rows], H,
               y0, None)
    if len(charset) > 256:
        if args.png or args.png_open:
            print("mkiso: %d characters, too many: pictures only"
                  % len(charset))
            return None
        fail("%d characters: a character set has 256" % len(charset))
    if len(masks) > 256:
        fail("%d masks: a square has a byte for its mask" % len(masks))

    out = os.path.join(os.path.dirname(args.out), "t_%s.s" % name)
    game = game_town(name)
    town = {"game": game, "start": start, "people": people, "w": W, "h": H, "y0": y0,
            "mapw": mapw, "maph": maph, "map": tmap, "flags": flags,
            "mr": mr, "mo": mo, "charset": charset, "patches": patches,
            "chests": chests}
    packed = emit_town(out, name, palette, town, masks)
    print("mkiso: %s at scale %d: a map of %dx%d characters, %d buildings' "
          "patches of %d characters (all packed with the squares and the "
          "character set: %d bytes), %d characters, own colours fought in %d "
          "(roofed) and %d (the patches), %d masks"
          % (name, S, mapw, maph, len(patches),
             sum(p[2] * p[3] for p in patches), packed, len(charset), fights,
             ofights, len(masks)))
    return town


if __name__ == "__main__":
    main()
