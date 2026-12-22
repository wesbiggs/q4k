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
drawn again (rotate()), with the same projection and the same art. Each
side has a character set of its own (up to 256: the four together would be
too many), which the program unpacks when it turns.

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
masks are a property of the square, and of roofed or open; the distinct
ones are a table, and each square has its mask's number. Where a mask
leaves too little of the hero (HIDDEN), the square says so, and the
program shows a marker over him instead.

Out: src/iso/iso_data.s (for src/isotown.c) and, with --png, a picture of
the whole map with its people, at double width. With --scene, a dungeon
or a fight of assets/iso_scenes.txt, as pictures only (scene()).
"""

import argparse
import os
import sys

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
PAD = 3                  # squares of wood round the town (1 at scale 2,
                         # where they cost four times as much)
SOLID = "#+"             # what closes a building (town.c's flood)
ROBES = [3, 7, 4, 6, 8, 14, 1]   # town.c's robes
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


def read_art(path, S):
    """The art at scale S: a surface named <name>:2 is <name> at scale 2,
    and nothing at scale 1."""
    palette, surfaces, columns = None, {}, {}
    own = set()                 # surfaces a :2 one has replaced
    cur = None
    for n, raw in enumerate(open(path), 1):
        # (a column's glyph may be #, so its line keeps it)
        line = raw.rstrip() if raw.startswith("column") \
            else raw.split("#")[0].rstrip()
        f = line.split()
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
        if f[0] == "palette":
            palette = [COLOURS[c] for c in f[1:4]]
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
    and of squares that are inside (where the roofs come off), and each roofed
square's building, as its rectangle (x0, x1, y0, y1), walls and all."""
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
    roofed, inside, box = set(), set(), {}
    for y in range(H):
        for x in range(W):
            r = region[y][x]
            if r > 1:
                x0, x1, y0, y1 = box.get(r, (x, x, y, y))
                box[r] = (min(x0, x), max(x1, x), min(y0, y), max(y1, y))
                roofed.add((x, y))
                inside.add((x, y))
                for dy in (-1, 0, 1):
                    for dx in (-1, 0, 1):
                        xx, yy = x + dx, y + dy
                        if grid[yy][xx] in SOLID:
                            roofed.add((xx, yy))
                            if grid[yy][xx] == "+":
                                inside.add((xx, yy))
    rect = {}
    for x0, x1, y0, y1 in box.values():
        for y in range(y0 - 1, y1 + 2):
            for x in range(x0 - 1, x1 + 2):
                rect[(x, y)] = (x0 - 1, x1 + 1, y0 - 1, y1 + 1)
    return roofed, inside, rect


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
    _, _, rect = buildings(grid, W, H, start)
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
         cap=None):
    """The whole town at scale S: square (x, y) is depth d = H-1-y rows
    from the front; its ground is S character rows, the lowest Y0-S*d, and
    its lowest row starts at column S*(2x+d). Each row up is a column
    further right, and a height is S rows."""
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
            h = col["h"] if cap is None else min(col["h"], cap)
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
                for y in range(8):      # never drawn: the wood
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


def emit(path, args, palette, sides, colours, sprites, masks):
    o = []
    w = o.append
    n = len(colours)
    w("; Generated by tools/mkiso.py from assets/iso.txt and the town")
    w("; %s of assets/towns.txt: do not edit." % args.town)
    w("")
    w("        .export _iso_chars, _iso_ccols, _iso_pal")
    w("        .export _iso_roofed, _iso_open, _iso_sq, _iso_spr")
    w("        .export _iso_mr, _iso_mo, _iso_masks")
    w("        .export _iso_mapw, _iso_maph, _iso_w, _iso_h, _iso_y0")
    w("        .export _iso_npc_n, _iso_npc_x, _iso_npc_y, _iso_npc_col")
    w("        .export _iso_start_x, _iso_start_y")
    w("")
    w('        .segment "RODATA"')
    w("_iso_pal: .byte %d, %d, %d" % tuple(palette))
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
    w("; Each side's maps and squares, packed (lz_pack())")
    for name in ("roofed", "open", "sq", "mr", "mo", "chars", "ccols"):
        w("_iso_%s: .addr %s" % (name, ", ".join(
            "%s%d" % (name, k) for k in range(len(sides)))))
    packed = 0
    for k, sd in enumerate(sides):
        sq = [f for row in sd["flags"] for f in row]
        for name, data, what in (
                ("roofed", sd["roofed"], "%d rows of %d" % (sd["maph"],
                                                            sd["mapw"])),
                ("open", sd["open"], "%d rows of %d" % (sd["maph"],
                                                        sd["mapw"])),
                ("sq", sq, "1 walkable, 2 inside a building, 4 the hero "
                 "is hidden there roofed, 8 open"),
                ("mr", [v for row in sd["mask"]["roofed"] for v in row],
                 "each square's mask, roofed"),
                ("mo", [v for row in sd["mask"]["open"] for v in row],
                 "and open"),
                ("chars", [b for bits, _ in sd["charset"] for b in bits]
                 + [0] * (8 * (256 - len(sd["charset"]))),
                 "its character set, %d characters (and blanks to 256)"
                 % len(sd["charset"])),
                ("ccols", [(c & 7) | 8 for _, c in sd["charset"]]
                 + [8] * (256 - len(sd["charset"])),
                 "each character's own colour, multicolour on")):
            p = lz_pack(data)
            packed += len(p)
            w("; Side %d, %s: %s; %d bytes packed in %d"
              % (k, name, what, len(data), len(p)))
            w("%s%d:" % (name, k))
            for i in range(0, len(p), 24):
                w("        .byte " + ", ".join("$%02X" % b
                                               for b in p[i:i + 24]))
    w("; The masks (mask_of()), 16 bytes each, the first none")
    w("_iso_masks:")
    for m in masks:
        w("        .byte " + ", ".join("$%02X" % b for b in m))
    w("; The hero (the warrior), the villager and the hero's marker, as "
      "sprites")
    w("_iso_spr:")
    for s in sprites:
        for i in range(0, 64, 16):
            w("        .byte " + ", ".join("$%02X" % b for b in s[i:i + 16]))
    open(path, "w").write("\n".join(o) + "\n")
    mapbuf = max(sd["mapw"] * sd["maph"] for sd in sides)
    sqbuf = max(sd["w"] * sd["h"] for sd in sides)
    h = os.path.splitext(path)[0] + ".h"
    open(h, "w").write("""/* Generated by tools/mkiso.py: do not edit. The town (%s) in the
   oblique view at scale %d, from each of its four sides: %s.
   Side k is the map turned k quarters clockwise; each array of four is
   indexed by side. The maps and the squares are packed (isodraw.s's
   iso_unpack()), to be unpacked into buffers this big. */

#ifndef ISO_DATA_H
#define ISO_DATA_H

#define ISO_S      %d   /* the scale: a square 2S characters wide, S deep,
                           a height S rows */
#define ISO_MAPBUF %d   /* the largest side's map */
#define ISO_SQBUF  %d   /* and its squares */
#define ISO_SIDES  4
#define ISO_WALK   1    /* iso_sq[side]'s bits */
#define ISO_INSIDE 2
#define ISO_HID_ROOFED 4  /* too little of the hero would show */
#define ISO_HID_OPEN   8

extern const unsigned char iso_pal[3], iso_spr[];
/* each side's character set, 8 bytes a character, and their own colours,
   256 of them (packed) */
extern const unsigned char *const iso_chars[4], *const iso_ccols[4];
/* the character map, columns and rows; the squares, padded with the wood;
   the character row of the front row's ground */
extern const unsigned char iso_mapw[4], iso_maph[4], iso_w[4], iso_h[4];
extern const unsigned char iso_y0[4];
extern const unsigned char *const iso_roofed[4], *const iso_open[4];
extern const unsigned char *const iso_sq[4];        /* (packed) */
/* each square's mask, roofed and open: which of a sprite's pixels what is
   nearer hides there, iso_masks[16 * n], a row a byte, its left pixel the
   top bit */
extern const unsigned char *const iso_mr[4], *const iso_mo[4];  /* (packed) */
extern const unsigned char iso_masks[];
/* the people: their squares side by side (iso_npc_x[side * n + i]) */
extern const unsigned char iso_npc_n, iso_npc_x[], iso_npc_y[], iso_npc_col[];
extern const unsigned char iso_start_x, iso_start_y;    /* on side 0 */

#endif
""" % (args.town, SCALE, os.path.relpath(path, ROOT), SCALE, mapbuf, sqbuf))
    return packed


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
    ap.add_argument("--town", default="millford")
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
    ents, rows = read_town(TOWNS, args.town)
    grid, W, H, start, people = squares(rows, ents)
    used = {grid[y][x] for y in range(H) for x in range(W)}
    for g in used:
        if g not in columns:
            fail("no column for map glyph %r" % g)
    hmax = max(c["h"] for c in columns.values())
    hmax = max(hmax, roof_top(columns, grid, start))
    colours = [ROBES[i % len(ROBES)] for i in range(len(people))]
    hero_rows = read_sprite(MONSTERS, "warrior")
    villager_rows = read_sprite(OVERWORLD, "villager")
    sprites = [sprite_bytes(hero_rows), sprite_bytes(villager_rows),
               sprite_bytes(MARKER)]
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

    sides, fights = [], {"roofed": 0, "open": 0}
    for k in range(4):
        charset, index = [], {}             # a set a side
        H, W = len(grid), len(grid[0])
        roofed, inside, rect = buildings(grid, W, H, start)
        sd = {"start": start, "people": people, "w": W, "h": H}
        pics = {}
        for name, roofs in (("roofed", True), ("open", False)):
            pic, y0 = draw(grid, W, H, columns, surfaces, roofs, roofed, rect,
                           hmax,
                           S)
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
                flags[y][x] = f
        sd["flags"] = flags
        sd["mask"] = {}
        for name, bit in (("roofed", 4), ("open", 8)):
            ix = []
            for y in range(H):
                row = []
                for x in range(W):
                    m = mask_of(pics[name], x, y, H, y0)
                    if m not in mindex:
                        mindex[m] = len(masks)
                        masks.append(m)
                    row.append(mindex[m])
                    if seen(hero_rows, m) < HIDDEN:
                        flags[y][x] |= bit
                ix.append(row)
            sd["mask"][name] = ix
        sd["charset"] = charset
        sides.append(sd)
        if k == args.side:
            for name, path in (("roofed", args.png), ("open", args.png_open)):
                if path:
                    v = sd["mask"][name]
                    bit = 4 if name == "roofed" else 8
                    hid = flags[start[1]][start[0]] & bit
                    hero = (start[0], start[1],
                            (0,) * 16 if hid
                            else masks[v[start[1]][start[0]]],
                            MARKER if hid else hero_rows)
                    ppl = [(x, y, c, masks[v[y][x]])
                           for (x, y, _), c in zip(people, colours)]
                    render(path, pics[name], ppl, hero, palette,
                           [hero_rows, villager_rows], H, y0, None)
        grid, people, start = rotate(grid, people, start)
    most = max(len(sd["charset"]) for sd in sides)
    if most > 256:
        if args.png or args.png_open:
            print("mkiso: %d characters on a side, too many: pictures only"
                  % most)
            return
        fail("%d characters on a side: a character set has 256" % most)

    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    if len(masks) > 256:
        fail("%d masks: a square has a byte for its mask" % len(masks))
    packed = emit(args.out, args, palette, sides, colours, sprites, masks)
    print("mkiso: %s at scale %d, from four sides: maps of %s characters "
          "(%d bytes, roofed and open, the squares and the character sets: %d "
          "packed), %s characters a side, own colours fought in %d (roofed) and %d (open)"
          % (args.town, S, ", ".join("%dx%d" % (sd["mapw"], sd["maph"])
                                     for sd in sides),
             sum(2 * sd["mapw"] * sd["maph"] for sd in sides), packed,
             "/".join(str(len(sd["charset"])) for sd in sides),
             fights["roofed"], fights["open"]))
    print("mkiso: %d masks (%d bytes)" % (len(masks), 16 * len(masks)))


if __name__ == "__main__":
    main()
