#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Build what the multicolour arena's fight loads (src/fight/).

    tools/mkfields.py                 the sprites that are part of the fight:
                                      src/fight/fight_data.s
    tools/mkfields.py DIR             ... and every file of the disk, in DIR:
                                      f.<field> and s.<monster>
    tools/mkfields.py --preview PNG   a picture of all of it, to look at

A field (assets/fields.txt) is seen in the oblique view, as owiso sees a
town (docs/isotown.md), and painted on the C64 (src/fight/paint.s), since
the fight scatters boulders, bushes and puddles on it afresh each time: as
owdeep paints a dungeon level (tools/mkdeep.py, whose machinery this uses),
nothing on it stands more than a level, so each character of the picture
is a function of the classes (what a square looks like) of three squares
near it, and a table gives it. Each field has its own classes (six at
most, the black beyond it one), characters, table and masks (which of a
sprite's pixels what stands in front of it hides), from
assets/iso_fields.txt; paint() here paints as paint.s does, and iso()
checks it against tools/mkiso.py's drawing of the field, plain and with
things scattered on it. One LOAD at $4000 puts all of it where the VIC and
the fight read it (include/q4k/fight.h has the addresses):

    $4000  the screen: black, with a row of solid black under the field and
           6 rows of spaces, the field's picture painted over the black
    $4400  the field's facts: FI_* in fight.h and here (what paint.s reads
           is laid out from FI_GRID on; its table, from FI_POOL on, becomes
           sprite blocks once the field is painted)
    $4800  its characters, 88 at most (character 0 is the solid one): the
           fight draws the party's names in the last 40 of the 128, $58-$7F
           (src/fight/names.s); the letters go after them, at $4C00, from
           the ROM

A monster's sprites (assets/monsters.txt) are a file too, 64 bytes a frame,
loaded at $5000: two frames, or eight for a body of four sprites (top left,
top right, bottom left, bottom right, twice).
"""

import os
import random
import sys

import figures
import mkdeep
import mkiso

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FIELDS = os.path.join(ROOT, "assets", "fields.txt")
ISO_ART = os.path.join(ROOT, "assets", "iso_fields.txt")
SPRITES = os.path.join(ROOT, "assets", "monsters.txt")
TILES = os.path.join(ROOT, "assets", "tiles.txt")
OUT_S = os.path.join(ROOT, "src", "fight", "fight_data.s")
OUT_ROAM = os.path.join(ROOT, "src", "ow", "roam_art.s")
OUT_DEEPFOES = os.path.join(ROOT, "src", "iso", "deep_foes.s")

# The monsters the dungeons show on the map (src/owiso.c's k_art, in this
# order): owdeep's, deep_foes.s.
FOE_ART = ["rat", "goblin", "wolf", "wasp", "bandit", "skeleton", "ogre",
           "wraith", "drake", "keeper"]
# And the overworld's (src/ow/roam.s): the dungeon's, then what comes up out
# of the deep sea, packed to two bytes a row (roam.s's sea_art: 10 on).
ROAM_ART = FOE_ART + ["serpent", "eagle", "seacrab", "kraken"]

# Each monster's sprites are a file on the disk, s.<n>: a number, so that a
# directory gives nothing away (include/q4k/fight.h's FIGHT_SPR_*, which
# check_sprite_nums() holds this to), FIGHT_SPR_BASE plus the place here.
# The glyph's monsters, T_RAT to T_DRAGONTL, by their glyph less T_RAT; then
# the wasp, the keeper, and the sea's, from FIGHT_SPR_SEA in
# src/lib/ow_fight.c's sea_sprites[] order.
SPRITE_NUM = ["rat", "goblin", "wolf", "bandit", "skeleton", "ogre",
              "wraith", "drake", "dragon", "wasp", "keeper",
              "serpent", "eagle", "seacrab", "kraken"]
GLYPH_SPRITES = [("T_RAT", "rat"), ("T_GOBLIN", "goblin"),
                 ("T_WOLF", "wolf"), ("T_BANDIT", "bandit"),
                 ("T_SKELETON", "skeleton"), ("T_OGRE", "ogre"),
                 ("T_WRAITH", "wraith"), ("T_DRAKE", "drake"),
                 ("T_DRAGONTL", "dragon")]
NUM_DEFINES = [("FIGHT_SPR_BASE", "rat"), ("FIGHT_SPR_WASP", "wasp"),
               ("FIGHT_SPR_KEEPER", "keeper"), ("FIGHT_SPR_SEA", "serpent")]

FW, FH = 15, 9
SCREEN, INFO, CHARS, MONSPR = 0x4000, 0x4400, 0x4800, 0x5000
MAXCHARS = 0x58         # the fight draws the party's names in $58-$7F
                        # (src/fight/names.s)
FONT_SPACE = 0xA0           # the ROM's space, where the fight puts the letters
# The facts, from INFO: fight.h's FI_*.
FI_PAL, FI_HX, FI_ROCK, FI_WALL, FI_NCHARS = 0, 3, 7, 8, 11
FI_SCAT, SCAT_MAX, FI_POOLB = 13, 3, 19
FI_COLOUR, FI_FLAGS, FI_GRID, FI_KEEP, FI_MASKS = 32, 120, 256, 465, 481
FI_MGG, FI_MG, FI_TA, FI_TB = 545, 551, 557, 563
FI_TAB0, FI_TAB1 = 592, 808     # src/fight/paint.s has these by heart
FI_POOL = 576           # from here on, sprite blocks once the field is painted
# The blocks paint.s cuts sprites into: $5700-$57FF (the module's), and the
# table's room once the field is painted (include/q4k/fight.h).
POOL = [0x5C, 0x5D, 0x5E, 0x5F] + [(INFO + FI_POOL - 0x4000) // 64 + k
                                   for k in range(7)]
# Which of a multicolour byte's bits a mask's nybble keeps (its top bit the
# byte's left pixel).
KEEP = [sum(3 << (6 - 2 * i) for i in range(4) if not n >> (3 - i) & 1)
        for n in range(16)]
assert FI_SCAT + 2 * SCAT_MAX <= FI_POOLB and FI_POOLB + len(POOL) <= FI_COLOUR
assert FI_COLOUR + MAXCHARS <= FI_FLAGS
assert FI_FLAGS + FW * FH <= FI_GRID and FI_GRID + (FW + 4) * (FH + 2) <= FI_KEEP
assert FI_KEEP + 16 <= FI_MASKS and FI_MASKS + 64 <= FI_MGG
assert FI_TB + 6 <= FI_POOL <= FI_TAB0 and FI_POOL % 64 == 0
assert FI_TAB0 + 216 <= FI_TAB1 and FI_TAB1 + 216 <= 0x400
DEEP_CH = '"'            # the deep sea, which assets/tiles.txt has no glyph for
MAST_CH = "0"           # the deck's mast and hatch
HATCH_CH = "8"
HULL_CH = {"7": "hullnw", "9": "hullne", "1": "hullsw", "3": "hullse"}
                        # the hull aslant, as a keypad points
FLAG = {"pass": 0, "enter": 0, "water": 1, "block": 2}
# What a step onto a square costs, past the 10 tenths of grass: bits 2-3 of
# its flag, a level of 5 tenths each (fight.h's FF_COST).
SLOW = {"shore": 1, "swamp": 2}     # (not the forest: it is no slower)
SLOW_LEVEL = {15: 1, 20: 2}

# The sprites linked into the fight, in the order of fight.h's SPR_*; each
# class has two frames. The arrow is one block, which the fight fills when
# one flies from fight_arrow[], eight pictures by DIR_* (down, up, left,
# right, down-left, down-right, up-left, up-right) made from three drawn
# ones: up (arrow), right (arrow_r) and up-right (arrow_ur), mirrored.
STATIC = figures.CLASSES
SHOTS = ["fire", "wave", "bolt", "cursor", "hit"]
ARROWS = ["arrow", "arrow_r", "arrow_ur"]


def die(msg):
    sys.exit("mkfields: " + msg)


def tile_table():
    """Map character -> (name, code, flag), from assets/tiles.txt."""
    out = {}
    for line in open(TILES):
        f = line.split()
        if len(f) >= 5 and f[0] == "tile":
            out[f[2]] = (f[1], int(f[3], 16), f[4])
    return out


def read_fields():
    fields = []
    lines = open(FIELDS).read().split("\n")
    i = 0
    while i < len(lines):
        f = lines[i].split("#")[0].split()
        i += 1
        if not f:
            continue
        if f[0] != "field" or len(f) < 4:
            die("%s:%d: what is %r?" % (FIELDS, i, " ".join(f)))
        rows = lines[i:i + FH]
        if len(rows) != FH or any(len(r) != FW for r in rows):
            die("%s:%d: %s: want %d rows of %d" % (FIELDS, i, f[1], FH, FW))
        i += FH
        # scatter=<overlay>[:<cost>],...: what the fight may put down
        # besides boulders: a block, or ground that costs 15 or 20 a step.
        scat = []
        for w in f:
            if w.startswith("scatter="):
                for item in w[8:].split(","):
                    n, _, c = item.partition(":")
                    if c and int(c) not in SLOW_LEVEL:
                        die("%s: %s: a cost of 15 or 20" % (f[1], n))
                    scat.append((n, int(c) if c else 0))
        if len(scat) > SCAT_MAX:
            die("%s: %d kinds of scatter at most" % (f[1], SCAT_MAX))
        if f[2] not in ("outdoors", "underground"):
            die("%s: %s: outdoors or underground, not %s" % (FIELDS, f[1], f[2]))
        fields.append({"name": f[1], "set": f[2], "ground": f[3],
                       "size": 2 if "size" in f else 1,
                       "shut": "shut" in f, "sea": "sea" in f,
                       "rows": rows, "scatter": scat})
    return fields


# The oblique view (assets/iso_fields.txt): what a square's glyph is, the
# painter's class.
SCATTER_GLYPH = {"oak": "t", "puddle": "~"}     # what the fight scatters,
ROCK_GLYPH = "o"                                # and the boulder
WALL_GLYPH = "#"                                # a placed fight's rock
SEA_GLYPH = '"'                 # the deep sea, under a monster at sea
RAIL_GLYPH = "r"                # the hull, aslant (fields.txt's 7 9 1 3)
OFF = "off"                     # beyond the field: black, class 0
MAXCLASS = 6                    # a field's classes, OFF one of them
# The picture: 10 rows of 39 characters (a row above the back squares for
# what stands up there), from screen row OY and column OX; the parts of it
# that are in no square's reach are character 0, solid black.
OY, OX = 4, 1
PROWS, PCOLS = FH + 1, 2 * (FW - 1) + (FH - 1) + 3
# The class grid, with a border of OFF: x from -2 to 16, y from -1 to 9 (the
# squares the painter reads; one further out it paints character 0).
GW, GH = FW + 4, FH + 2


def gi(x, y):
    """A square's place in the class grid (FI_GRID)."""
    return (y + 1) * GW + x + 2


def iso_art(fd):
    """The art for this field: its columns, the overrides for its tile set
    and then its name applied, and its palette."""
    mkiso.SCALE = 1
    palette, surfaces, columns = mkiso.read_art(ISO_ART, 1)
    cols = {k: v for k, v in columns.items()
            if "@" not in k and not k.startswith("palette")}
    for at in ("@" + fd["set"], "@" + fd["name"]):
        for k, v in columns.items():
            if k.endswith(at) and not k.startswith("palette"):
                cols[k[:-len(at)]] = v
        palette = columns.get("palette" + at, palette)
    cols["offmap"] = cols[OFF]
    return palette, surfaces, cols


def classes(fd, tiles):
    """The field's glyphs, by square, and its classes: OFF first, then as
    they come, then what may be scattered."""
    ground = {t[0]: ch for ch, t in tiles.items()}.get(fd["ground"])
    if ground is None:
        die("%s: no glyph for %s in %s" % (fd["name"], fd["ground"], TILES))
    grid = []
    for r in fd["rows"]:
        row = []
        for ch in r:
            if ch == "@":
                ch = ground
            elif ch == "m":
                ch = SEA_GLYPH if fd["sea"] else ground
            elif ch in HULL_CH:
                ch = RAIL_GLYPH
            row.append(ch)
        grid.append(row)
    gl = [OFF]
    for row in grid:
        for g in row:
            if g not in gl:
                gl.append(g)
    extra = [] if fd["sea"] else [ROCK_GLYPH]
    for n, _ in fd["scatter"]:
        if n not in SCATTER_GLYPH:
            die("%s: what does a %s look like? (SCATTER_GLYPH)" % (fd["name"], n))
        extra.append(SCATTER_GLYPH[n])
    for g in extra:
        if g not in gl:
            gl.append(g)
    if len(gl) > MAXCLASS:
        die("%s: %d kinds of square (%s), %d at most"
            % (fd["name"], len(gl), " ".join(gl), MAXCLASS))
    return grid, gl


def paint(cls, gl, tab0, tab1):
    """What src/fight/paint.s does, square for square: the picture's
    characters, by row, from the class grid (FI_GRID's layout)."""
    G = len(gl)
    out = []
    for r in range(PROWS):
        d = FH - r                      # the depth of the row's squares
        y = r - 1
        row = []
        for c in range(PCOLS):
            x, p = (c - d) >> 1, (c - d) & 1
            if not -1 <= x <= FW:
                row.append(0)
                continue
            if p:
                a, b, e = cls[gi(x, y)], cls[gi(x, y + 1)], cls[gi(x + 1, y + 1)]
            else:
                a, b, e = cls[gi(x - 1, y)], cls[gi(x, y)], cls[gi(x, y + 1)]
            row.append((tab1 if p else tab0)[(a * G + b) * G + e])
        out.append(row)
    return out


def iso(fd, tiles, scatters=8):
    """The oblique view's half of a field: its classes and grid, its
    characters (0 solid black), the table, the masks and the palette,
    checked against mkiso.py's drawing of the field and of the field with
    things scattered on it."""
    name = fd["name"]
    palette, surfaces, cols = iso_art(fd)
    grid, gl = classes(fd, tiles)
    for g in gl:
        if g not in cols:
            die("%s: no column %r in %s" % (name, g, ISO_ART))
    # What is drawn whole (a block) stands on the field's own ground, which
    # shows round it.
    under = next(cols[ch]["top"] for ch, t in tiles.items()
                 if t[0] == fd["ground"] and ch in cols)
    for g in gl:
        if cols[g]["front"] and cols[g]["front"][0].endswith("/front"):
            cols[g] = dict(cols[g], ground=under)
    mkdeep.GLYPHS = gl
    offs = mkdeep.neighbours(cols, surfaces)
    if offs != {0: [(-1, 0), (0, 0), (0, 1)], 1: [(0, 0), (0, 1), (1, 1)]}:
        die("%s: the painter (src/fight/paint.s) has the neighbourhoods by "
            "heart, and they have changed" % name)
    tab = mkdeep.table(offs, cols, surfaces, palette)
    solid = tab[(0, 0, 0, 0)]
    if solid != (tuple([0xFF] * 8), 0):
        die("%s: beyond the field is not solid black" % name)
    chars = [solid] + sorted(set(tab.values()) - {solid})
    if len(chars) > MAXCHARS:
        die("%s: %d characters, %d at most" % (name, len(chars), MAXCHARS))
    num = {k: i for i, k in enumerate(chars)}
    G = len(gl)
    tab0, tab1 = ([num[tab[(p, a, b, e)]] for a in range(G) for b in range(G)
                   for e in range(G)] for p in (0, 1))
    cls = [0] * (GW * GH)
    for y in range(FH):
        for x in range(FW):
            cls[gi(x, y)] = gl.index(grid[y][x])

    fill = surfaces[cols[OFF]["top"]]   # (where nothing is drawn: black)

    def check(g, what):
        # drawn with two squares of OFF round it, where the painter's
        # picture is from row 1 and column 5
        pad = [[OFF] * (FW + 4)] + [[OFF] * 2 + r + [OFF] * 2 for r in g] \
            + [[OFF] * (FW + 4)]
        pic, y0 = mkdeep.drawn(pad, cols, surfaces)
        c = [0] * (GW * GH)
        for y in range(FH):
            for x in range(FW):
                c[gi(x, y)] = gl.index(g[y][x])
        mine = paint(c, gl, tab0, tab1)
        for r in range(PROWS):
            for col in range(PCOLS):
                if not -1 <= (col - FH + r) >> 1 <= FW:
                    continue            # (in no square's reach: black)
                want = mkdeep.cell_key(pic, r + 1, col + 5, fill, palette[0])
                if chars[mine[r][col]] != want:
                    die("%s: %s: the painter's character at row %d, column "
                        "%d is not mkiso.py's" % (name, what, r, col))

    check(grid, "as it is")
    rng = random.Random(name)
    tall = [g for g in gl if cols[g]["h"] > 0]
    for k in range(scatters):
        g = [row[:] for row in grid]
        for _ in range(6):
            g[rng.randrange(FH)][rng.randrange(FW)] = rng.choice(gl[1:])
        check(g, "scattered (%d)" % k)

    # The masks: as mkdeep.py's, on this field's tall glyphs. (A boulder
    # beside a dungeon's rock hides as much as the rock does.)
    msk = mkdeep.masks(cols, surfaces, mixed=True) if tall else [(0,) * 16] * 4
    tallbits = sum(1 << i for i, g in enumerate(gl) if cols[g]["h"] > 0)
    return {"palette": palette, "gl": gl, "cls": cls, "chars": chars,
            "tab0": tab0, "tab1": tab1, "masks": msk, "tall": tallbits}


def flags_of(fd, tiles):
    """What can be walked on, square by square: FLAG and the cost (SLOW)."""
    kind = {ch: (t[0], t[2]) for ch, t in tiles.items()}
    ground = fd["ground"]
    out = []
    for r in fd["rows"]:
        row = []
        for ch in r:
            if ch == "@" or (ch == "m" and not fd["sea"]):
                n, k = ground, "pass"
            elif ch == "m" or ch == DEEP_CH:
                n, k = "deep", "water"
            elif ch == MAST_CH or ch in HULL_CH:
                n, k = "mast", "block"      # (the hull: half sea, half rail)
            elif ch == HATCH_CH:
                n, k = "hatch", "pass"
            elif ch in kind:
                n, k = kind[ch]
            else:
                die("%s: what is %r?" % (fd["name"], ch))
            row.append(FLAG.get(k, 2) | SLOW.get(n, 0) << 2)
        out.append(row)
    return out


def compose(fd, tiles):
    """One field: its file's bytes (without the load address), and the
    pieces a preview wants."""
    name = fd["name"]
    hx = hy = mx = my = None
    for y, r in enumerate(fd["rows"]):
        for x, ch in enumerate(r):
            if ch == "@":
                hx, hy = x, y
            elif ch == "m":
                mx, my = x, y
    if hx is None or mx is None:
        die("%s: wants an @ and an m" % name)
    flags = flags_of(fd, tiles)
    check(fd, flags, hx, hy, mx, my)
    v = iso(fd, tiles)
    gl = v["gl"]

    blob = bytearray(0x0C00)
    for i in range(19 * 40, 1000):
        blob[i] = FONT_SPACE
    info = INFO - SCREEN
    put = lambda at, data: blob.__setitem__(slice(info + at, info + at
                                                  + len(data)), bytes(data))
    put(FI_PAL, v["palette"])
    put(FI_HX, [hx, hy, mx, my])
    put(FI_ROCK, [0 if fd["sea"] else gl.index(ROCK_GLYPH)])
    # A placed fight's rock and floor (fight.h's FH_PLACED): the wall's
    # class, and the ground's under the leader.
    put(FI_WALL, [gl.index(WALL_GLYPH) if WALL_GLYPH in gl else 0,
                  v["cls"][gi(hx, hy)]])
    put(FI_NCHARS, [len(v["chars"]), len(fd["scatter"])])
    for k, (n, c) in enumerate(fd["scatter"]):
        put(FI_SCAT + 2 * k, [gl.index(SCATTER_GLYPH[n]),
                              FLAG["block"] if not c else SLOW_LEVEL[c] << 2])
    put(FI_COLOUR, [col & 7 | 8 for _, col in v["chars"]])
    put(FI_POOLB, POOL)
    put(FI_KEEP, KEEP)
    put(FI_FLAGS, [f for row in flags for f in row])
    put(FI_GRID, v["cls"])
    put(FI_MASKS, [b for m in v["masks"] for b in m])
    G = len(gl)
    put(FI_MGG, [a * G * G for a in range(MAXCLASS)])
    put(FI_MG, [a * G for a in range(MAXCLASS)])
    put(FI_TA, [2 * (v["tall"] >> c & 1) for c in range(MAXCLASS)])
    put(FI_TB, [v["tall"] >> c & 1 for c in range(MAXCLASS)])
    put(FI_TAB0, v["tab0"])
    put(FI_TAB1, v["tab1"])
    for i, (g, _) in enumerate(v["chars"]):
        blob[CHARS - SCREEN + i * 8:CHARS - SCREEN + i * 8 + 8] = bytes(g)
    # The picture as the fight paints it, for the preview.
    v["screen"] = paint(v["cls"], gl, v["tab0"], v["tab1"])
    v.update({"hx": hx, "hy": hy, "mx": mx, "my": my})
    return blob, v


def check(fd, flags, hx, hy, mx, my):
    """The way out is where the fight looks for it, and the monster can
    reach the party: its whole body, if it is two squares by two."""
    name, size = fd["name"], fd["size"]
    flags = [[f & 3 for f in row] for row in flags]    # the kind, not the cost
    mid = FH // 2
    for y in range(FH):
        for x in (0, FW - 1):
            if fd["shut"]:
                if y == mid and flags[y][x] == 0:
                    die("%s: shut, but row %d is open at the side"
                        % (name, mid + 1))
            elif (flags[y][x] == 0) != (y == mid):
                die("%s: the sides must be shut but for row %d, the way out"
                    % (name, mid + 1))

    if fd["sea"]:
        # At sea the monsters keep to the water and the party to the deck
        # (src/fight/fight.c's SEA_FIGHT): no way round to look for.
        if flags[my][mx] != FLAG["water"] or flags[hy][hx]:
            die("%s: the monster starts in the water, the party on deck"
                % name)
        return

    def fits(x, y):
        return all(0 <= x + i < FW and 0 <= y + j < FH
                   and flags[y + j][x + i] == 0
                   for i in range(size) for j in range(size))

    if not fits(mx, my) or flags[hy][hx]:
        die("%s: something stands on blocked ground" % name)
    seen, todo = {(mx, my)}, [(mx, my)]
    while todo:
        x, y = todo.pop()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            p = (x + dx, y + dy)
            if p not in seen and fits(*p):
                seen.add(p)
                todo.append(p)
    if not any(abs(x + i - hx) + abs(y + j - hy) == 1 for x, y in seen
               for i in range(size) for j in range(size)):
        die("%s: the monster cannot reach the party" % name)


# --- sprites -----------------------------------------------------------------

def read_sprites():
    """name -> (size, [frames]), a frame being 16 * size rows (with its
    bob, tools/figures.py, if drawn once)."""
    return figures.read(SPRITES)


block = figures.block


def blocks(size, frame):
    """A frame's sprites: one, or the four quarters of a big body."""
    if size == 1:
        return [block(frame)]
    return [block([r[qx * 8:qx * 8 + 8] for r in frame[qy * 16:qy * 16 + 16]])
            for qy in range(2) for qx in range(2)]


def static_blocks(sprites):
    out = []
    for n in STATIC:
        for fr in sprites[n][1]:
            out.append((n, block(figures.bare(fr))))
    out.append(("the arrow, filled from fight_arrow", bytes(64)))
    for n in SHOTS:
        rows = sprites[n][1][0]
        if n == "cursor":
            # A row down, for the fight puts it a line higher than whom it
            # marks: mux.s sorts it first, onto a lower-numbered sprite,
            # which the VIC draws in front.
            rows = ["." * 8] + rows
        out.append((n, block(rows)))
    return out


def skin_blocks(sprites):
    """SPR_SKIN: the party's skins, a frame each, which the fight copies to
    $5200, past the biggest monster's eight blocks ($5400-$57FF is full)."""
    return [(n + " skin", figures.skin(sprites[n][1][0], multicolour=True))
            for n in STATIC]


def arrows(sprites):
    """The eight arrows by DIR_*, as rows of strings: each pointing the way
    it flies on the screen, where a field is seen aslant -- a step down the
    field is a step down and left on the screen, a step down and left is
    mostly left, and so on (fight.h; fight.c's dir_px)."""
    up = sprites["arrow"][1][0]
    right = sprites["arrow_r"][1][0]
    ur = sprites["arrow_ur"][1][0]
    flip = lambda rows: [r[::-1] for r in rows]   # left for right
    return [("down", flip(ur[::-1])), ("up", ur),
            ("left", flip(right)), ("right", right),
            ("down-left", flip(right)), ("down-right", ur[::-1]),
            ("up-left", flip(ur)), ("up-right", right)]


def monsters(sprites, order):
    skip = set(STATIC + SHOTS + ARROWS)
    return [n for n in order if n not in skip]


def defines(path):
    out = {}
    for line in open(os.path.join(ROOT, "include", "q4k", path)):
        f = line.split()
        if len(f) >= 3 and f[0] == "#define":
            try:
                out[f[1]] = int(f[2], 0)
            except ValueError:
                pass
    return out


def check_sprite_nums(sprites, order):
    """SPRITE_NUM against the C's numbers, and every monster numbered."""
    tiles, fight = defines("tiles.h"), defines("fight.h")
    for t, n in GLYPH_SPRITES:
        if tiles[t] - tiles["T_RAT"] != SPRITE_NUM.index(n):
            die("SPRITE_NUM has %s at %d, but %s is T_RAT + %d"
                % (n, SPRITE_NUM.index(n), t, tiles[t] - tiles["T_RAT"]))
    for d, n in NUM_DEFINES:
        if fight[d] != fight["FIGHT_SPR_BASE"] + SPRITE_NUM.index(n):
            die("SPRITE_NUM has %s at %d, but fight.h's %s is "
                "FIGHT_SPR_BASE + %d" % (n, SPRITE_NUM.index(n), d,
                                         fight[d] - fight["FIGHT_SPR_BASE"]))
    if fight["FIGHT_SPR_BASE"] + len(SPRITE_NUM) > 256:
        die("fight.h's FIGHT_SPR_* must stay under 256 (a byte)")
    have = monsters(sprites, order)
    for n in have:
        if n not in SPRITE_NUM:
            die("%s has a monster %r that SPRITE_NUM does not number"
                % (SPRITES, n))
    for n in SPRITE_NUM:
        if n not in have:
            die("SPRITE_NUM numbers %r, which %s does not draw" % (n, SPRITES))


def sprite_file(name):
    return "s.%d" % (defines("fight.h")["FIGHT_SPR_BASE"]
                     + SPRITE_NUM.index(name))


def write_static(sprites):
    out = ["; GENERATED from assets/monsters.txt by tools/mkfields.py -- do "
           "not edit.",
           "",
           "; The sprites that are part of the fight: the party's three "
           "classes, two",
           "; frames each, the shots, the cursor and a blow landing, 64 "
           "bytes a",
           "; block from $5400 (cfg/c64-fight.cfg; SPR_* in "
           "include/q4k/fight.h).",
           "",
           '        .segment "FIGHTSPR"',
           ""]
    for name, b in static_blocks(sprites):
        out.append("        .byte " + ",".join("$%02X" % x for x in b)
                   + "   ; " + name)
    out += ["",
            "; The party's skins (SPR_SKIN), which party_start() copies to "
            "$5200.",
            "",
            "        .export _fight_skins",
            '        .segment "RODATA"',
            "_fight_skins:"]
    for name, b in skin_blocks(sprites):
        out.append("        .byte " + ",".join("$%02X" % x for x in b)
                   + "   ; " + name)
    out += ["",
            "; The arrow's eight pictures, by DIR_*: two bytes for each of "
            "sixteen",
            "; rows (the third byte of a sprite's row is always 0).",
            "",
            "        .export _fight_arrow",
            '        .segment "RODATA"',
            "_fight_arrow:"]
    for name, rows in arrows(sprites):
        b = block(rows)
        two = [b[i] for i in range(48) if i % 3 != 2]
        out.append("        .byte " + ",".join("$%02X" % x for x in two)
                   + "   ; " + name)
    out.append("")
    open(OUT_S, "w").write("\n".join(out))


def write_roam(sprites):
    out = ["; GENERATED from assets/monsters.txt by tools/mkfields.py -- do "
           "not edit.",
           "",
           "; The monsters that roam the overworld (src/ow/roam.s): a picture "
           "each, the",
           "; first frame, two bytes for each of sixteen rows (the third byte "
           "of a",
           "; sprite's row is 0, and so are its last five rows): roam.s "
           "unpacks one into",
           "; a sprite block the overworld does not use when a monster turns "
           "up.",
           "",
           "        .export roam_art",
           '        .segment "ROAMHI"',
           "roam_art:"]
    for name in ROAM_ART:
        size, frames = sprites[name]
        if size != 1:
            die("%s: a roaming monster is one square" % name)
        b = block(frames[0])
        if any(b[48:]):
            die("%s: a roaming monster is sixteen rows" % name)
        two = [b[i] for i in range(48) if i % 3 != 2]
        if any(b[i] for i in range(2, 48, 3)):
            die("%s: a roaming monster is eight pixels wide" % name)
        out.append("        .byte " + ",".join("$%02X" % x for x in two)
                   + "   ; " + name)
    out.append("")
    open(OUT_ROAM, "w").write("\n".join(out))


def write_deep_foes(sprites):
    """owdeep's copy (src/owiso.c's dress()): the same pictures, sixteen
    rows of three bytes, as isodraw.s's iso_mask() reads a person's."""
    out = ["; GENERATED from assets/monsters.txt by tools/mkfields.py -- do "
           "not edit.",
           "",
           "; The monsters on owdeep's map (src/owiso.c, ISO_DEEP), in "
           "FOE_ART's order:",
           "; sixteen rows each, as iso_mask() takes a person's sprite "
           "(48 bytes), in LOW.",
           "",
           "        .export _deep_foe_art",
           '        .segment "DEEPDATA"',
           "_deep_foe_art:"]
    for name in FOE_ART:
        size, frames = sprites[name]
        if size != 1:
            die("%s: a dungeon's monster is one square" % name)
        b = block(frames[0])
        if any(b[48:]):
            die("%s: a dungeon's monster is sixteen rows" % name)
        out.append("        .byte " + ",".join("$%02X" % x for x in b[:48])
                   + "   ; " + name)
    out.append("")
    open(OUT_DEEPFOES, "w").write("\n".join(out))


# --- a picture ---------------------------------------------------------------

RGB = [(0, 0, 0), (255, 255, 255), (136, 57, 50), (103, 182, 189),
       (139, 63, 150), (85, 160, 73), (64, 49, 141), (191, 206, 114),
       (139, 84, 41), (87, 66, 0), (184, 105, 98), (80, 80, 80),
       (120, 120, 120), (148, 224, 137), (120, 105, 196), (159, 159, 159)]
MONCOL = {"rat": 8, "goblin": 3, "wolf": 15, "wasp": 7, "bandit": 10,
          "skeleton": 1, "ogre": 14, "wraith": 4, "drake": 2, "keeper": 10,
          "dragon": 2, "warrior": 6, "archer": 5, "wizard": 4, "fire": 8,
          "wave": 14, "bolt": 1, "cursor": 7, "hit": 1, "arrow": 7,
          "arrow_r": 7, "arrow_ur": 7}


def sprite_at(x, y):
    """Where a sprite on square (x, y) is, in the picture's pixels (hires
    x): its feet on the middle of the square's ground (mkiso.py's
    sprite_xy()). src/fight/fight.c's v_put() adds the picture's place on
    the screen and the VIC's offsets."""
    d = FH - 1 - y
    return 16 * x + 8 * d + 4, 8 * (PROWS - 1 - d) - 10


def mask_at(v, x, y):
    """The mask for a sprite on (x, y): by whether the two squares in front
    of it stand up (src/fight/paint.s's)."""
    cls = v["cls"]
    k = (v["tall"] >> cls[gi(x, y + 1)] & 1) << 1 \
        | (v["tall"] >> cls[gi(x + 1, y + 1)] & 1)
    return v["masks"][k]


def preview(path, fields, tiles, sprites, order):
    from PIL import Image
    PH = PROWS * 8 + 8
    img = Image.new("RGB", (320, len(fields) * PH + 80), (0, 0, 0))
    px = img.load()

    def sprite(rows, x0, y0, own, hide=(0,) * 16):
        for y, r in enumerate(rows):
            for x, ch in enumerate(r):
                if ch != "." and not (y < 16 and hide[y] >> (7 - x) & 1):
                    c = RGB[{"k": 0, "s": 10, "t": own}[ch]]
                    if 0 <= x0 + x * 2 < 319 and 0 <= y0 + y < img.height:
                        px[x0 + x * 2, y0 + y] = px[x0 + x * 2 + 1, y0 + y] = c

    for n, fd in enumerate(fields):
        blob, v = compose(fd, tiles)
        pal = v["palette"]
        top = n * PH
        for cy in range(PROWS):
            for cx in range(PCOLS):
                g, col = v["chars"][v["screen"][cy][cx]]
                for r in range(8):
                    for k in range(4):
                        q = (g[r] >> (6 - 2 * k)) & 3
                        c = RGB[[pal[0], pal[1], pal[2], col & 7][q]]
                        x, y = (OX + cx) * 8 + k * 2, top + cy * 8 + r
                        px[x, y] = px[x + 1, y] = c
        mon = [m for m in monsters(sprites, order)
               if (sprites[m][0] == 2) == (fd["size"] == 2)][0]
        if fd["size"] == 2:
            for q in range(4):
                x, y = v["mx"] + (q & 1), v["my"] + 1
                sx, sy = sprite_at(x, y)
                fr = sprites[mon][1][0]
                sprite([r[(q & 1) * 8:(q & 1) * 8 + 8]
                        for r in fr[(q >> 1) * 16:(q >> 1) * 16 + 16]],
                       OX * 8 + sx,
                       top + sy - 16 * (q < 2), MONCOL.get(mon, 1),
                       mask_at(v, x, y) if q >= 2 else (0,) * 16)
        else:
            sx, sy = sprite_at(v["mx"], v["my"])
            sprite(sprites[mon][1][0], OX * 8 + sx, top + sy,
                   MONCOL.get(mon, 1), mask_at(v, v["mx"], v["my"]))
        for k, cname in enumerate(STATIC[:4]):
            x, y = v["hx"] - 1 + k, v["hy"]
            sx, sy = sprite_at(x, y)
            sprite(sprites[cname][1][0], OX * 8 + sx, top + sy,
                   MONCOL[cname], mask_at(v, x, y))
    y0 = len(fields) * PH + 8
    for k, name in enumerate(order):
        size, frames = sprites[name]
        for f in range(2):
            if size == 1:
                sprite(frames[f], 4 + (k % 9) * 34 + f * 16,
                       y0 + (k // 9) * 20, MONCOL.get(name, 1))
    img = img.resize((img.width * 2, img.height * 2), Image.NEAREST)
    img.save(path)


# A field is 3K at SCREEN, mostly runs of the same few bytes, and the open
# world's disk is full: the files are packed, PackBits-style (a byte n < 128
# and n + 1 bytes as they are; n >= 128 and the next byte n - 125 times),
# loaded to PACKED and unpacked by the module (src/fight/fight.c's
# unpack()), about a third of the size.
PACKED = 0xC000
FIELD_SIZE = 0x0C00


def pack(d):
    out = bytearray()
    lit = bytearray()

    def flush():
        nonlocal lit
        while lit:
            out.append(len(lit[:128]) - 1)
            out.extend(lit[:128])
            lit = lit[128:]

    i = 0
    while i < len(d):
        j = i
        while j < len(d) and d[j] == d[i] and j - i < 130:
            j += 1
        if j - i >= 3:
            flush()
            out += bytes([0x80 + j - i - 3, d[i]])
            i = j
        else:
            lit.append(d[i])
            i += 1
    flush()
    return bytes(out)


def unpack(p, size):
    out = bytearray()
    i = 0
    while len(out) < size:
        n = p[i]
        if n < 128:
            out += p[i + 1:i + 2 + n]
            i += 2 + n
        else:
            out += bytes([p[i + 1]]) * (n - 125)
            i += 2
    return bytes(out)


def main():
    tiles = tile_table()
    fields = read_fields()
    sprites, order = read_sprites()
    for n in STATIC + SHOTS + ARROWS:
        if n not in sprites or sprites[n][0] != 1:
            die("%s wants a sprite %r, one square" % (SPRITES, n))

    args = sys.argv[1:]
    if args and args[0] == "--preview":
        preview(args[1], fields, tiles, sprites, order)
        return
    check_sprite_nums(sprites, order)
    write_static(sprites)
    write_deep_foes(sprites)
    write_roam(sprites)
    if not args:
        return
    out = args[0]
    os.makedirs(out, exist_ok=True)
    for old in os.listdir(out):
        if old[:2] in ("f.", "s."):
            os.remove(os.path.join(out, old))
    for fd in fields:
        blob, p = compose(fd, tiles)
        blob = bytes(blob).ljust(FIELD_SIZE, b"\0")
        if len(blob) != FIELD_SIZE:
            die("field %s is %d bytes, not %d" % (fd["name"], len(blob),
                                                  FIELD_SIZE))
        packed = pack(blob)
        assert unpack(packed, FIELD_SIZE) == blob
        open(os.path.join(out, "f." + fd["name"]), "wb").write(
            bytes([PACKED & 255, PACKED >> 8]) + packed)
        print("mkfields: f.%-9s %3d characters, %d kinds of square"
              % (fd["name"], len(p["chars"]), len(p["gl"])))
    for name in monsters(sprites, order):
        size, frames = sprites[name]
        data = b"".join(b for fr in frames for b in blocks(size, fr))
        open(os.path.join(out, sprite_file(name)), "wb").write(
            bytes([MONSPR & 255, MONSPR >> 8]) + data)
    print("mkfields: %d monsters' sprites, %s-%s"
          % (len(monsters(sprites, order)), sprite_file(SPRITE_NUM[0]),
             sprite_file(SPRITE_NUM[-1])))


if __name__ == "__main__":
    main()
