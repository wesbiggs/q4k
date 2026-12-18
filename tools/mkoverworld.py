#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Build the smooth-scrolling prototype's tile sets.

Each set is an asset file -- assets/overworld.txt (which has the format, and
the hero's sprite), and the places' sets, assets/town_tiles.txt,
castle_tiles.txt and dungeon_tiles.txt -- and comes out in src/lib/ow_data.s
as one blob, a file of its own on the disk (`--sets DIR` writes them:
t.overworld, t.town, t.castle, t.dungeon), which the engine loads into SHORE
($A000, the file's address) and unpacks (src/ow/smooth.s, sm_tileset) into
its tables when you go somewhere that uses it: the multicolour character set, a
colour for each character, the metatiles, their edges, and the water
characters it animates. Identical characters (same pixels, same colour) are
stored once in a set.

A set's file can `include` another, for art two sets share.
"""

import os
import random
import sys

import figures

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "overworld.txt")
TILES = os.path.join(ROOT, "assets", "tiles.txt")
# The sets, in the order the engine numbers them (openworld.c's TS_*).
SETS = ["overworld", "town", "castle", "dungeon"]
FONT = 0xA0             # smooth.s's: the text window's characters
SET_FILE = {"overworld": "overworld.txt", "town": "town_tiles.txt",
            "castle": "castle_tiles.txt", "dungeon": "dungeon_tiles.txt"}
OUT = os.path.join(ROOT, "src", "lib", "ow_data.s")
OUT_FIGS = os.path.join(ROOT, "src", "lib", "ow_figs.s")
OUT_TOWN = os.path.join(ROOT, "src", "ow", "town_art.s")

COLOURS = {
    "black": 0, "white": 1, "red": 2, "cyan": 3, "purple": 4, "green": 5,
    "blue": 6, "yellow": 7, "orange": 8, "brown": 9, "lightred": 10,
    "gray1": 11, "gray2": 12, "lightgreen": 13, "lightblue": 14, "gray3": 15,
}
TILE_BASE = 0x60
TILE_SLOTS = 64          # tile codes $60-$9F, indexed (code - $60) & 63
PIX = {".": 0, "a": 1, "b": 2, "c": 3}
WATER_MAX = 8            # water character pairs a set can animate


def fail(lineno, msg):
    sys.exit("%s:%d: %s" % (SRC, lineno, msg))


def read_lines(path, seen=()):
    """The file's lines, with each `include <file>` replaced by that file's,
    as (text, where) pairs so errors can say where."""
    out = []
    for n, text in enumerate(open(path).read().split("\n")):
        f = text.split("#")[0].split()
        if f and f[0] == "include":
            inc = os.path.join(os.path.dirname(path), f[1])
            if inc in seen:
                sys.exit("%s:%d: %s includes itself" % (path, n + 1, f[1]))
            out += read_lines(inc, seen + (path,))
        else:
            out.append((text, "%s:%d" % (os.path.relpath(path, ROOT), n + 1)))
    return out


def tile_codes():
    codes = {}
    for line in open(TILES):
        f = line.split()
        if len(f) >= 4 and f[0] == "tile":
            codes[f[1]] = int(f[3], 16)
    return codes


def colour(name, lineno, ram=False):
    if name not in COLOURS:
        fail(lineno, "unknown colour %r" % name)
    c = COLOURS[name]
    if ram and c > 7:
        fail(lineno, "%s cannot be a character's own colour in "
                     "multicolour: 0-7 only" % name)
    return c


def parse(path):
    global SRC, GROUND
    GROUND = None
    tagged = read_lines(path)
    lines = [t for t, _ in tagged]
    palette = sprcols = shore = None
    opens, fringes, drawn, also, joins = [], {}, {}, {}, {}
    shades, drops, receives = {}, {}, {}
    own_codes, own_pass, uncoded = {}, set(), set()
    tiles, sprites = [], []
    offmap = fallback = None
    rise, single = None, set()
    i = 0
    while i < len(lines):
        f = lines[i].split("#")[0].split()
        SRC, lineno = tagged[i][1].rsplit(":", 1)
        lineno = int(lineno)
        i += 1
        if not f:
            continue
        if f[0] == "palette":
            palette = [colour(n, lineno) for n in f[1:4]]
        elif f[0] == "code":
            # code <name> <hex> [pass]: a tile of this set's own, which the
            # game does not have (a roof): a code from $92-$9F, which none
            # uses; with pass, one the hero walks on (a road).
            n = int(f[2], 16)
            if not 0x92 <= n <= 0x9F:
                fail(lineno, "code: $92-$9F only")
            own_codes[f[1]] = n
            if f[3:] == ["pass"]:
                own_pass.add(n)
            elif f[3:]:
                fail(lineno, "code <name> <hex> [pass]")
        elif f[0] == "uncode":
            # uncode <name>: a tile of the set's own (code, above) that an
            # included set has and this one does not want, its code free for
            # another: its art, its joins and edges and its being open go
            # too (the fields drop the road and the clouds for the deck's
            # mast and hatch).
            # A tile of assets/tiles.txt's that the set never draws can be
            # uncoded too, to give its code to one of the set's own.
            n = own_codes.pop(f[1], None)
            if n is None and f[1] not in tile_codes():
                fail(lineno, "uncode: %s is no tile" % f[1])
            own_pass.discard(n)
            joins.pop(f[1], None)
            drawn.pop(f[1], None)
            shades.pop(f[1], None)
            drops.pop(f[1], None)
            receives.pop(f[1], None)
            uncoded.add(f[1])
        elif f[0] == "ground":
            # ground, then 16 rows of 8 in . a b: what every background
            # pixel of the set shows instead, by where it is in its square
            # (so it lines up across tiles, edges and beaches). A shared
            # colour, since the pixel may be in anyone's character.
            rows = lines[i:i + 16]
            i += 16
            for n, r in enumerate(rows):
                if len(r) != 8 or set(r) - set(".ab"):
                    fail(lineno + 1 + n, "want 8 of '.ab', got %r" % r)
            GROUND = rows
        elif f[0] == "offmap":
            offmap = f[1]               # what lies beyond the map's edges
        elif f[0] == "fallback":
            fallback = f[1]             # what a tile with no art is drawn as
        elif f[0] == "spritecolors":
            sprcols = [colour(n, lineno) for n in f[1:3]]
        elif f[0] == "shore":
            rows = [r.split() for r in lines[i:i + 8]]
            i += 8
            for n, r in enumerate(rows):
                if len(r) != 5 or any(len(q) != 4 or set(q) - set(".abc")
                                      for q in r):
                    fail(lineno + 1 + n, "want five of 4 of '.abc', got %r"
                         % " ".join(r))
            # Five variants, each 8 rows of 4: beside, above, both, diagonal,
            # and the grass headland.
            v = [[r[k] for r in rows] for k in range(5)]
            seams(v, lineno, "shore")
            # shore <colour> [<headland colour>] [against <tile>...]: the
            # beaches' own colour, the headland's if it differs, and what
            # land makes a beach (anything not water, if not said).
            against = None
            if "against" in f:
                against = f[f.index("against") + 1:]
                f = f[:f.index("against")]
            water_col = colour(f[1], lineno, ram=True)
            head_col = colour(f[2], lineno, ram=True) if len(f) > 2 else water_col
            shore = (water_col, v, head_col, against)
        elif f[0] == "edges":
            # edges <terrain>... [colour=<colour>]: their edges drawn, not
            # cut: beside, above, both, diagonal, then beside and above for
            # its second variant; eight rows for the top left quarter and
            # eight for the bottom left, since what is drawn has a top and
            # must not be turned over. With a colour, the edges' characters
            # have it as their own, not the terrain's (the deep sea's edge
            # toward the shallows has their cyan in it).
            ecol = None
            for w in f[1:]:
                if w.startswith("colour="):
                    ecol = colour(w[7:], lineno, ram=True)
            f = [w for w in f if not w.startswith("colour=")]
            rows = [r.split() for r in lines[i:i + 16]]
            i += 16
            for n, r in enumerate(rows):
                if len(r) != 6 or any(len(q) != 4 or set(q) - set(".abc")
                                      for q in r):
                    fail(lineno + 1 + n, "want six of 4 of '.abc', got %r"
                         % " ".join(r))
            # drawn[name][variant][top or bottom][edge] = 8 rows of 4
            half = [[[r[k] for r in rows[h * 8:h * 8 + 8]] for k in range(6)]
                    for h in range(2)]
            for n in f[1:]:
                drawn[n] = [[h[:4] for h in half],
                            [h[4:6] + h[2:4] for h in half], ecol]
        elif f[0] == "single":
            # single <terrain>...: their drawn edges in the first variant
            # only, for both of their tiles (the characters are wanted for
            # something else); `single` alone, none.
            single = set(f[1:])
        elif f[0] == "rise":
            # rise <colour>: the face of a step down to lower land (the
            # overworld's levels, src/lib/elev.s), drawn on the higher
            # square's side toward it: eight rows of four quarters' worth,
            # south, east, north and west, each as it is in the quarters on
            # that side; a corner is two of them laid over each other (c
            # over a over b over the background). `rise` alone, none.
            if len(f) == 1:
                rise = None
                continue
            rows = [r.split() for r in lines[i:i + 8]]
            i += 8
            for n, r in enumerate(rows):
                if len(r) != 4 or any(len(q) != 4 or set(q) - set(".abc")
                                      for q in r):
                    fail(lineno + 1 + n, "want four of 4 of '.abc', got %r"
                         % " ".join(r))
            rise = (colour(f[1], lineno, ram=True),
                    [[r[k] for r in rows] for k in range(4)])
        elif f[0] == "open":
            opens = f[1:]
        elif f[0] == "also":
            also[f[1]] = f[2:]
        elif f[0] == "join":
            # join <terrain> <tile>...: the terrain's edges are wherever a
            # neighbour is neither itself nor one of those (a road runs into
            # a town, and ends anywhere else).
            joins[f[1]] = f[2:]
        elif f[0] == "nojoin":
            # nojoin <terrain>: no join (nor drawn edges) for it after all,
            # in a set that includes another's (the fields have no clouds,
            # and no neighbour flag bit to spare for them).
            joins.pop(f[1], None)
            drawn.pop(f[1], None)
        elif f[0] == "shade":
            # shade <terrain>... [with <pixel>] [over] [east]: lit from the
            # top left. Where open ground is east or south (with `east`,
            # east only), a shadow (b, or the pixel given, dithered) over
            # the ground pixels on that side, or with `over` over whatever
            # is there (a roof's gable in shadow); west and north, nothing
            # (shaded(), below). A terrain
            # with no drawn edges has its own art for its edges, so they are
            # not mirrored, and the west's and north's cost nothing.
            words, pix = shadow_pixel(f[1:], lineno)
            flags = (pix, "over" in words, "east" not in words)
            for n in words:
                if n not in ("over", "east"):
                    shades[n] = flags
        elif f[0] == "shadowed":
            # shadowed <terrain>... by <tile>... [with <pixel>]: open ground
            # that takes the shadow those tiles cast on it, lit from the top
            # left: a band of the shadow pixel (b if none, every other
            # pixel, over whatever is there) on its west side where one of
            # them is west, and on its north side where one is north
            # (below its front: received(), below). Its edges are where
            # those tiles are, as with also, so each costs a neighbour flag
            # bit.
            words, pix = shadow_pixel(f[1:], lineno)
            if "by" not in words or words.index("by") in (0, len(words) - 1):
                fail(lineno, "shadowed <terrain>... by <tile>...")
            k = words.index("by")
            for n in words[:k]:
                receives[n] = pix
                also[n] = also.get(n, []) + [t for t in words[k + 1:]
                                             if t not in also.get(n, [])]
        elif f[0] == "dropshadow":
            # dropshadow <terrain>... [with <pixel>]: the ground a pixel
            # right and two rows below the terrain's own pixels goes to the
            # shadow (b, or the pixel given), in its art and in its drawn
            # edges alike; for a tile drawn `on` another, its - pixels are
            # the ground (drop_shadow(), below).
            words, pix = shadow_pixel(f[1:], lineno)
            for n in words:
                drops[n] = pix
        elif f[0] == "fringe":
            # fringe <terrain>...: those terrains fray where they meet open
            # ground, in the masks that follow: beside, above, both and
            # diagonal for a terrain's first variant, and beside and above
            # again for its second, so that an edge is not one notch
            # repeated. The second pair must start and end as the first.
            rows = [r.split() for r in lines[i:i + 8]]
            i += 8
            for n, r in enumerate(rows):
                if len(r) != 6 or any(len(q) != 4 or set(q) - set(".x")
                                      for q in r):
                    fail(lineno + 1 + n, "want six of 4 of '.x', got %r"
                         % " ".join(r))
            v = [[r[k] for r in rows] for k in range(6)]
            col = lambda art, c: "".join(r[c] for r in art)
            if (v[4][0], v[4][7]) != (v[0][0], v[0][7]) or \
                    (col(v[5], 0), col(v[5], 3)) != (col(v[1], 0), col(v[1], 3)):
                fail(lineno, "fringe: the second beside must start and end "
                     "as the first, and the second above too")
            seams(v[:4], lineno, "fringe")
            for n in f[1:]:
                fringes[n] = [v[:4], v[4:6] + v[2:4]]
        elif f[0] in ("tile", "sprite"):
            rows = lines[i:i + 16]
            i += 16
            legal = ".abc-" if f[0] == "tile" else ".kst"
            for n, r in enumerate(rows):
                if len(r) != 8 or any(ch not in legal for ch in r):
                    fail(lineno + 1 + n, "want 8 of %r, got %r" % (legal, r))
            if f[0] == "tile":
                # tile <name> <colour>... [on <tile>]: a - is the other
                # tile's pixel, for things that stand on a floor.
                base = None
                if "on" in f:
                    base = f[f.index("on") + 1]
                    f = f[:f.index("on")]
                elif any("-" in r for r in rows):
                    fail(lineno, "a - wants `on <tile>`")
                cols = [colour(n, lineno, ram=True) for n in f[2:]]
                if len(cols) == 1:
                    cols *= 4
                if len(cols) != 4:
                    fail(lineno, "one colour or four")
                tiles.append((f[1], cols, rows, lineno, base))
            else:
                # sprite <name> [bob] [lit]: with bob, a second frame it
                # idles between, sunk a row; with lit, its outline on its
                # shadow side only, as the figures' (tools/figures.py).
                if "lit" in f[2:]:
                    rows = figures.lit(rows)
                sprites.append((f[1], rows))
                if "bob" in f[2:]:
                    sprites.append((f[1] + " bobbing", figures.bob(rows)))
        else:
            fail(lineno, "what is %r?" % f[0])
    # What stands on something is drawn over the first of that something.
    art = {}
    for name, cols, rows, lineno, base in tiles:
        art.setdefault(name, rows)
    done = []
    OVERLAYS.clear()
    tiles = [t for t in tiles if t[0] not in uncoded or t[0] in own_codes]
    opens = [n for n in opens if n not in uncoded or n in own_codes]
    for name, cols, rows, lineno, base in tiles:
        if base:
            OVERLAYS.setdefault(name, (cols, rows))
        if base and name in drops:
            rows = drop_shadow(rows, drops[name], ground="-")
        if base:
            if base not in art:
                fail(lineno, "on %r: no such tile above" % base)
            rows = ["".join(b if ch == "-" else ch for ch, b in zip(r, br))
                    for r, br in zip(rows, art[base])]
        if name in drops:
            rows = drop_shadow(rows, drops[name])
        done.append((name, cols, rows, lineno))
    return (palette, sprcols, done, sprites, shore,
            (fringes, opens, drawn, also, joins, shades, drops, receives),
            offmap,
            fallback,
            own_codes, own_pass, uncoded, rise, single)


def shadow_pixel(words, lineno):
    """A directive's terrains, and the pixel its `with` names (b if none)."""
    if "with" not in words:
        return words, "b"
    k = words.index("with")
    if k + 1 >= len(words) or words[k + 1] not in PIX:
        fail(lineno, "with <pixel>: one of . a b c")
    return words[:k] + words[k + 2:], words[k + 1]


def drop_shadow(rows, pix="b", ground=".", dx=1, dy=2):
    """The art with the ground dx pixels right and dy rows below its own
    pixels in shadow (pix): a tree's on the ground beside it. The ground is
    the background (.), whose shape is the art's a and c pixels, or a tile
    drawn `on` another's - pixels, whose shape is everything else. Only
    within the rows given, so a quarter's edge art shades only itself."""
    shape = (lambda ch: ch in "ac") if ground == "." else (lambda ch: ch != "-")
    return ["".join(pix if ch == ground and y >= dy and x >= dx and
                    shape(rows[y - dy][x - dx]) else ch
                    for x, ch in enumerate(r)) for y, r in enumerate(rows)]


# shaded()'s shadows, for the top left quarter's 8 rows of 4 turned to face
# each quarter: to the east (a right-hand quarter, beside open ground) a
# band two pixels wide, narrower at the top of the square where the shape
# is narrower; to the south (a bottom quarter, below it) the last two rows;
# and a corner of them for the diagonal.
SHADE_EAST = [["", "3", "3", "3", "23", "23", "23", "23"],     # top right
              ["23"] * 8]                                       # bottom right
SHADE_SOUTH = ["", "", "", "", "", "", "123", "0123"]
SHADE_CORNER = ["", "", "", "", "", "", "23", "123"]


def shaded(own, q, kind, pix="b", over=False, south_too=True):
    """Quarter q's art (8 rows of 4) with the shadow its open sides cast
    (kind: beside, above or below, both, diagonal, as for every edge): the
    shadow pixel on every other pixel of the ground (with over, of whatever
    is there), light coming from the top left."""
    east, south = q & 1, q & 2
    cols = [""] * 8
    if east and kind in (0, 2):
        cols = [a + b for a, b in zip(cols, SHADE_EAST[q >> 1])]
    if south and south_too and kind in (1, 2):
        cols = [a + b for a, b in zip(cols, SHADE_SOUTH)]
    if east and south and south_too and kind == 3:
        cols = SHADE_CORNER
    # Over what is there (a wall's top), the band's outer pixel is solid,
    # an edge in shadow; on the ground, every other pixel.
    edge = "3" if over else ""
    return ["".join(pix if (over or ch == ".") and str(x) in cols[y]
                    and ((x + y) % 2 or str(x) in edge) else ch
                    for x, ch in enumerate(r))
            for y, r in enumerate(own)]


# received()'s shadows, in the same terms: on a quarter's west side (a
# left-hand quarter, the caster beside it), two pixels; on its north side
# (a top quarter, the caster above it), four rows. A caster only diagonally
# north-west casts nothing: the corner would cost each variant a character
# (the town has none to spare), and a notch there reads as the sun's angle.
RECV_WEST = ["01"] * 8
RECV_NORTH = ["0123"] * 4 + [""] * 4


def received(own, q, kind, pix="b"):
    """Quarter q's art (8 rows of 4) with the shadow cast on it by what
    stands to its west or north (kind as for every edge): the shadow pixel
    on every other pixel, whatever is there, light from the top left. A
    right-hand quarter's beside is east and a bottom one's below is south,
    which cast nothing on it."""
    west, north = not q & 1, not q & 2
    cols = [""] * 8
    if west and kind in (0, 2):
        cols = [a + b for a, b in zip(cols, RECV_WEST)]
    if north and kind in (1, 2):
        cols = [a + b for a, b in zip(cols, RECV_NORTH)]
    return ["".join(pix if str(x) in cols[y] and (x + y) % 2 else ch
                    for x, ch in enumerate(r))
            for y, r in enumerate(own)]


# The art of the last set parsed that stands `on` another tile, as drawn
# (with its - pixels): tools/mkfields.py puts it on other ground.
OVERLAYS = {}


def seams(v, lineno, what):
    """Edges that meet another square's edge of a different kind have to
    match, or the join shows: the diagonal's top row is the beside's, and
    its left column the above's; both's bottom row is the beside's, and its
    right column the above's. (Each against itself is mirrored, so meets.)"""
    col = lambda art, c: "".join(r[c] for r in art)
    for say, ok in (
            ("the diagonal's top row is the beside's", v[3][0] == v[0][0]),
            ("the diagonal's left column is the above's",
             col(v[3], 0) == col(v[1], 0)),
            ("both's bottom row is the beside's", v[2][7] == v[0][7]),
            ("both's right column is the above's",
             col(v[2], 3) == col(v[1], 3))):
        if not ok:
            sys.exit("%s:%d: %s: %s, so a join would show a seam"
                     % (SRC, lineno, what, say))


# The land round a water square, a bit a neighbour: north, then clockwise.
N, NE, E, SE, S, SW, W, NW = range(8)
# Each quarter's own three: beside it, above or below it, and the diagonal.
CORNERS = [(W, N, NW), (E, N, NE), (W, S, SW), (E, S, SE)]


def qvar(q, mask):
    """Which beach a quarter gets: 0 none, 1 beside, 2 above or below,
    3 both, 4 only the diagonal."""
    h, v, d = (bool(mask & (1 << b)) for b in CORNERS[q])
    if h and v:
        return 3
    if h:
        return 1
    if v:
        return 2
    return 4 if d else 0


def quarter(rows, q):
    """The top left quarter's art turned to face quarter q."""
    if q & 1:
        rows = [r[::-1] for r in rows]
    if q & 2:
        rows = rows[::-1]
    return rows


# The set's `ground`, while one is being built (None: plain background).
GROUND = None


def grounded(rows, q, ground=None):
    """Quarter q's 8 rows of 4, its background pixels showing the ground."""
    ground = ground or GROUND
    if not ground:
        return rows
    gx, gy = (q & 1) * 4, (q >> 1) * 8
    return ["".join(ground[gy + y][gx + x] if ch == "." else ch
                    for x, ch in enumerate(r)) for y, r in enumerate(rows)]


def glyph(rows, qx, qy, values):
    """One character of a metatile, as 8 bytes."""
    out = []
    part = [r[qx * 4:qx * 4 + 4] for r in rows[qy * 8:qy * 8 + 8]]
    for r in grounded(part, qy * 2 + qx):
        b = 0
        for ch in r:
            b = (b << 2) | values[ch]
        out.append(b)
    return tuple(out)


def build(setname):
    """One set: its blob's bytes, its name for each metatile, and what is
    worth printing about it."""
    path = os.path.join(ROOT, "assets", SET_FILE[setname])
    (palette, sprcols, tiles, sprites, shore, fringe, offmap,
     fallback, own_codes, own_pass, uncoded, rise, single) = parse(path)
    codes = tile_codes()
    for n in uncoded:
        codes.pop(n, None)
    for name, n in own_codes.items():
        if n in codes.values() and codes.get(name) != n:
            sys.exit("mkoverworld: %s: code %s $%02X is assets/tiles.txt's"
                     % (setname, name, n))
    codes.update(own_codes)

    chars = []           # (glyph bytes, colour)
    char_of = {}
    metatiles = []       # four character codes each
    water = []           # (left, right) character pairs to rotate
    by_name = {}
    mt_name, mt_art, mt_cols = [], [], []
    for name, cols, rows, lineno in tiles:
        if name not in codes:
            fail(lineno, "no tile %r in assets/tiles.txt" % name)
        quad = []
        for q in range(4):
            key = (glyph(rows, q & 1, q >> 1, PIX), cols[q])
            if key not in char_of:
                char_of[key] = len(chars)
                chars.append(key)
            quad.append(char_of[key])
        if name == "water":
            water += [(quad[0], quad[1]), (quad[2], quad[3])]
        elif name == "deep":
            # The deep sea flows as the shallows do. Its art is one
            # character in all four quarters (the set has no room for
            # more), so that character is a "pair" of itself, which
            # sm_animate rotates on its own; two halves that differ are
            # pairs as water's are.
            for pair in ((quad[0], quad[1]), (quad[2], quad[3])):
                if pair not in water:
                    water.append(pair)
        by_name.setdefault(name, []).append(len(metatiles))
        metatiles.append(quad)
        mt_name.append(name)
        mt_art.append(rows)
        mt_cols.append(cols)

    def char(g, colour):
        key = (g, colour)
        if key not in char_of:
            char_of[key] = len(chars)
            chars.append(key)
        return char_of[key]

    def art_glyph(rows, q):
        return tuple(sum(PIX[ch] << (6 - 2 * k) for k, ch in enumerate(r))
                     for r in grounded(rows, q))

    # The edges: for each metatile, quarter and kind of edge (beside, above,
    # both, diagonal), the character to draw instead of its own. With a
    # shore, water gets the beaches and grass a headland where sea is on two
    # sides; the fringe's terrains get their own art with the mask's squares
    # cut back to the background, and the drawn ones what is drawn; anything
    # else keeps its own character.
    beach = shore and [[char(art_glyph(quarter(shore[1][v], q), q),
                             shore[0] if v < 4 else shore[2])
                        for v in range(5)] for q in range(4)]
    fringes, open_names, drawn, also, joins, shades, drops, receives = fringe
    for n in (list(fringes) + open_names + list(drawn) + list(also) +
              list(shades) + list(drops) + list(receives) +
              [m for v in also.values() for m in v] + list(joins)):
        if n not in by_name:
            sys.exit("mkoverworld: %s: no tile %r in the set" % (setname, n))
    blend = []
    for m, quad in enumerate(metatiles):
        name = mt_name[m]
        art = mt_art[m]
        for q in range(4):
            for v in range(4):
                if shore and name == "water":
                    c = beach[q][v]
                elif shore and name == "grass":
                    c = beach[q][4] if v == 2 else quad[q]
                elif name in drawn:
                    nth = 0 if name in single else \
                        min(by_name[name].index(m), 1)
                    # Mirrored for a right-hand quarter only where the open
                    # side is a side: above or below is the same from both,
                    # and a mirrored tree has its shadow on the wrong side.
                    art_q = drawn[name][nth][q >> 1][v]
                    if q & 1 and v != 1:
                        art_q = [r[::-1] for r in art_q]
                    if name in drops:
                        art_q = drop_shadow(art_q, drops[name])
                    if name in shades:
                        art_q = shaded(art_q, q, v, *shades[name])
                    c = char(art_glyph(art_q, q),
                             drawn[name][2] if drawn[name][2] is not None
                             else mt_cols[m][q])
                elif name in receives:
                    own = [r[(q & 1) * 4:(q & 1) * 4 + 4]
                           for r in art[(q >> 1) * 8:(q >> 1) * 8 + 8]]
                    c = char(art_glyph(received(own, q, v, receives[name]), q),
                             mt_cols[m][q])
                elif name in shades:
                    own = [r[(q & 1) * 4:(q & 1) * 4 + 4]
                           for r in art[(q >> 1) * 8:(q >> 1) * 8 + 8]]
                    c = char(art_glyph(shaded(own, q, v, *shades[name]), q),
                             mt_cols[m][q])
                elif name in fringes:
                    nth = by_name[name].index(m)
                    mask = quarter(fringes[name][min(nth, 1)][v], q)
                    own = [r[(q & 1) * 4:(q & 1) * 4 + 4]
                           for r in art[(q >> 1) * 8:(q >> 1) * 8 + 8]]
                    cut = ["".join("." if mask[y][x] == "x" else own[y][x]
                                   for x in range(4)) for y in range(8)]
                    c = char(art_glyph(cut, q), mt_cols[m][q])
                else:
                    c = quad[q]
                blend.append(c)

    # The rises, last: a metatile of no tile code of its own, whose edges
    # stand in for grass's and the forest's where the land beside is lower
    # (sm_shores marks the square, char_at looks the edge up here). Its own
    # characters are grass's, never drawn. Each quarter's beside, above (or
    # below) and both; the fourth, the diagonal, is the square's own.
    if rise:
        rcol, (south, east, north, west) = rise
        def over(top, under):
            rank = ".bac"
            return ["".join(max(t, u, key=rank.index) for t, u in zip(a, b))
                    for a, b in zip(top, under)]
        sides = [(west, north), (east, north), (west, south), (east, south)]
        g = by_name["grass"][0]
        by_name["rise"] = [len(metatiles)]
        metatiles.append(list(metatiles[g]))
        mt_name.append("rise")
        mt_art.append(mt_art[g])
        mt_cols.append(mt_cols[g])
        for q, (h, v) in enumerate(sides):
            for art_q in (h, v, over(h, v), None):
                # Grounded as one quarter, the same pieces in two are one
                # character.
                blend.append(char(art_glyph(art_q, 0), rcol) if art_q
                             else metatiles[g][q])

    # What each tile code is to its neighbours, for sm_shores: bit 0 land
    # (not water, a pier or a bridge), bit 1 open ground, and a bit more for
    # each terrain that something frays against besides (`also`). And for
    # each tile code, which of those bits make an edge on it (bsel), and
    # whether they count when set or when clear (binv): water's edges are
    # where land is, grass's where land is not (with a shore), a fringe's
    # where open ground or its `also` terrains are; 0 for none.
    against = shore[3] if shore else None
    extra = sorted({m for v in also.values() for m in v} | set(against or []))
    bit_of = {m: 1 << (2 + k) for k, m in enumerate(extra)}
    # A joining terrain's bit is set on it and on what it joins.
    join_bit = {t: 1 << (2 + len(extra) + k) for k, t in enumerate(sorted(joins))}
    if len(extra) + len(joins) > 6:
        sys.exit("mkoverworld: also and join: %d terrains, 6 at most"
                 % (len(extra) + len(joins)))
    slot_name = [next((n for n, c in codes.items() if c - TILE_BASE == slot),
                      None) for slot in range(TILE_SLOTS)]
    # A tile this set has no art for is drawn as its fallback, so it is the
    # fallback to its neighbours and takes the fallback's edges.
    fb = fallback or mt_name[0]
    slot_name = [n if n is None or n in by_name else fb
                 for n in slot_name]
    nflag, bsel, binv = [], [], []
    for name in slot_name:
        nflag.append((name not in ("water", "deep", "dark", "bridge")) |
                     (name in open_names) << 1 | bit_of.get(name, 0) |
                     sum(b for t, b in join_bit.items()
                         if name == t or name in joins[t]))
        if name in joins:
            sel, inv = join_bit[name], 0xFF     # where it is not joined
        elif shore and name == "water":
            sel, inv = 1, 0             # where land is ...
            if against:                 # ... or only that land
                sel = 0
                for m in against:
                    sel |= bit_of[m]
        elif shore and name == "grass":
            sel, inv = 1, 0xFF
        elif (name in fringes or name in drawn or name in shades
              or name in receives):
            # Against open ground -- unless it is open ground itself (a
            # town's floor fraying into grass), when only its `also` count.
            sel = 0 if name in open_names else 2
            for m in also.get(name, []):
                sel |= bit_of[m]
            inv = 0
        else:
            sel, inv = 0, 0
        bsel.append(sel)
        binv.append(inv)

    if len(chars) > 256:
        sys.exit("mkoverworld: %s: %d characters, 256 at most"
                 % (setname, len(chars)))
    if len(metatiles) > 32:
        sys.exit("mkoverworld: %s: %d metatiles, 32 at most"
                 % (setname, len(metatiles)))
    if len(water) > WATER_MAX:
        sys.exit("mkoverworld: %s: %d water pairs, %d at most"
                 % (setname, len(water), WATER_MAX))
    # A water character shared with anything else would animate there too.
    flat = [c for pair in water for c in (set(pair) if pair[0] == pair[1]
                                         else pair)]
    if len(set(flat)) != len(flat):
        sys.exit("mkoverworld: water characters must be distinct")
    for name, quad in zip(mt_name, metatiles):
        if name not in ("water", "deep") and set(quad) & set(flat):
            sys.exit("mkoverworld: %s: %s shares a character with the water"
                     % (setname, name))

    fallback = fallback or mt_name[0]
    if fallback not in by_name:
        sys.exit("mkoverworld: %s: fallback %r has no art" % (setname, fallback))
    mt0, mt1 = [], []
    for name in slot_name:
        v = by_name.get(name, by_name[fallback])
        mt0.append(v[0])
        mt1.append(v[-1])
    offmap = offmap or fallback
    if offmap not in codes:
        sys.exit("mkoverworld: %s: offmap %r is no tile" % (setname, offmap))

    # The blob, in the order sm_tileset reads it.
    nmt = len(metatiles)
    blob = [palette[0], palette[1], palette[2], len(chars) & 255,
            len(water), codes[offmap], nmt]
    blob += [c for pair in water for c in pair]
    blob += [8 | c for _, c in chars]
    blob += mt0 + mt1 + nflag + bsel + binv
    for q in range(4):
        blob += [metatiles[m][q] for m in range(nmt)]
    blob += blend
    for g, _ in chars:
        blob += list(g)
    return {"blob": blob, "names": mt_name, "chars": len(chars),
            "metatiles": nmt, "sprites": sprites, "sprcols": sprcols,
            "extra": extra,
            # ... and the set itself, for tools/mkfields.py, which draws the
            # multicolour arena's fields with it.
            "palette": palette, "charlist": chars, "quads": metatiles,
            "blend": blend, "nflag": nflag, "bsel": bsel, "binv": binv,
            "mt0": mt0, "mt1": mt1, "codes": codes, "art": mt_art,
            "own_pass": own_pass,
            "cols": mt_cols, "by_name": by_name, "water": water,
            "overlays": dict(OVERLAYS), "ground": GROUND}


def write_figs(hero):
    """The classes' frames again, for owparty's pages (the party's making
    and the party screen): in a segment of their own, on a sprite block's
    boundary, which owparty copies into its bitmap's VIC bank."""
    out = ["; GENERATED from assets/monsters.txt by tools/mkoverworld.py -- "
           "do not edit.",
           "",
           "; The party's figures for owparty's pages (src/lib/ow_figure.c): "
           "each class's",
           "; two frames, 64 bytes a block, as the engines and the fight have "
           "them,",
           "; then each class's skin, the same way (a hi-res sprite over the "
           "figure).",
           "; owparty copies them into its bitmap's VIC bank "
           "(src/ow/partytext.s),",
           "; so they may be anywhere, on a sprite block.",
           "",
           "        .export _ow_figs",
           '        .segment "OWFIGS"',
           "_ow_figs:"]
    for name, b in hero:
        out.append("        .byte " + ",".join("$%02X" % x for x in b)
                   + "   ; " + name)
    out += ["",
            "        .assert (_ow_figs & 63) = 0, lderror, "
            "\"ow_figs: not on a sprite block\"",
            ""]
    open(OUT_FIGS, "w").write("\n".join(out))


def write_town_art(sets):
    """The town's and the castle's own sprites (the king), in the town
    overlay (OVTART, on a sprite block's boundary in the engine's VIC
    bank), with a byte each saying its first frame's sprite pointer."""
    spr = sets["town"]["sprites"] + sets["castle"]["sprites"]
    out = ["; GENERATED from assets/town_tiles.txt and castle_tiles.txt by "
           "tools/mkoverworld.py -- do not edit.",
           "",
           "; The places' own people (src/ow/town.c): 64 bytes a frame, in the",
           "; town overlay, which is in the engine's VIC bank 1",
           "; (cfg/c64-openworld.cfg's OVTART, aligned to a block), and the",
           "; sprite pointer of each one's first frame.",
           ""]
    names = [n for n, _ in spr if not n.endswith(" bobbing")]
    for n in names:
        out.append("        .export _%s_frame" % n)
    out += ['        .segment "OVTCODE"']
    for n in names:
        k = [m for m, _ in spr].index(n)
        out.append("_%s_frame: .byte <((town_art - $4000) / 64 + %d)" % (n, k))
    out += ['        .segment "OVTART"', "town_art:"]
    for name, rows in spr:
        out.append("        .byte " + ",".join(
            "$%02X" % x for x in figures.block(rows)) + "   ; " + name)
    out += ["",
            "; The hero's skin's blocks are at $7E80, the corners' at $7F00.",
            "        .assert * <= $7E80, lderror, "
            "\"town_art: over the skin's and the corners' sprites\"",
            ""]
    open(OUT_TOWN, "w").write("\n".join(out))


# Where a set's file loads: SHORE (src/ow/smooth.s), which every way into
# an area builds afresh after sm_tileset() has read the set.
SET_ADDR = 0xA000
SET_ROOM = 0x1000


def write_sets(sets, where):
    """Each set as sm_tileset reads it, a PRG file at SET_ADDR: the three
    shared colours, the numbers of characters (0 is 256), water pairs and
    metatiles, what is off the map, the water pairs, each character's colour
    RAM value, the metatiles of each tile code and of its variant, each tile
    code's neighbour flags, edge selection and inversion, the metatiles'
    characters a quarter at a time, their edges, and the characters."""
    os.makedirs(where, exist_ok=True)
    for name in SETS:
        b = bytes(sets[name]["blob"])
        if len(b) > SET_ROOM:
            sys.exit("mkoverworld: %s: %d bytes, SHORE has %d"
                     % (name, len(b), SET_ROOM))
        with open(os.path.join(where, "t." + name), "wb") as f:
            f.write(bytes([SET_ADDR & 255, SET_ADDR >> 8]) + b)
        print("mkoverworld: t.%-9s %5d bytes (%s)"
              % (name, len(b), ", ".join(sets[name]["names"])))


def main():
    sets = {name: build(name) for name in SETS}
    # The engine's text window has the character set from FONT up for its
    # letters (src/ow/smooth.s), so a set must stay below it. (Before the
    # sets are written too: a set's file can change when ow_data.s does not.)
    for name in SETS:
        if sets[name]["chars"] > FONT:
            sys.exit("mkoverworld: %s: %d characters, %d at most (the text's "
                     "font is above)" % (name, sets[name]["chars"], FONT))
    if len(sys.argv) == 3 and sys.argv[1] == "--sets":
        write_sets(sets, sys.argv[2])
        return
    ow = sets["overworld"]
    sprites, sprcols = ow["sprites"], ow["sprcols"]
    hero = figures.party()              # owparty's pages: no ground
    on_map = figures.party(shadowed=True)
    skins = figures.skins()
    codes = tile_codes()

    # Which tiles can be walked onto, from assets/tiles.txt: the same in
    # every set.
    flags = {}
    for line in open(TILES):
        f = line.split()
        if len(f) >= 5 and f[0] == "tile":
            flags[int(f[3], 16)] = f[4]
    passable = [1 if flags.get(TILE_BASE + slot) in ("pass", "enter") else 0
                for slot in range(TILE_SLOTS)]
    # ... and the sets' own that say so: the same code in another set must
    # not be a different thing, since this table is every set's.
    for name in SETS:
        for code in sets[name]["own_pass"]:
            for other in SETS:
                if code in sets[other]["codes"].values() and \
                        code not in sets[other]["own_pass"]:
                    sys.exit("mkoverworld: $%02X is walked on in %s but "
                             "not in %s" % (code, name, other))
            passable[code - TILE_BASE] = 1

    rnd = random.Random(0x0C64)
    hashes = [rnd.randrange(256) for _ in range(256)]

    out = []
    w = out.append
    w("; GENERATED from assets/*tiles.txt and overworld.txt by "
      "tools/mkoverworld.py -- do not edit.")
    w("")
    w('        .export _ow_spr1, _ow_spr2, _ow_pass')
    w('        .export ow_rnd, ow_qvar, ow_sprites, ow_nsprites, _ow_skins')
    w("")
    w("; All of it is only read, and the same in both engines, so it goes in")
    w("; the file they share, OW-DATA (cfg/c64-openworld.cfg), whose load")
    w("; address this is.")
    w('        .import __COMMON_START__')
    w('        .segment "OWADDR"')
    w('        .word __COMMON_START__')
    w('        .segment "OWDATA"')
    w("")
    w("_ow_spr1:    .byte %d" % sprcols[0])
    w("_ow_spr2:    .byte %d" % sprcols[1])
    w("ow_nsprites: .byte %d" % (len(hero) + len(sprites)))
    w("")
    w("; Whether each tile code ($60 + index) can be walked onto.")
    w("_ow_pass: .byte " + ",".join(str(b) for b in passable))
    w("")
    w("; Which edge (0 none) for each quarter and each byte of what is round")
    w("; the square: 256 a quarter.")
    w("ow_qvar:")
    for q in range(4):
        for n in range(0, 256, 32):
            w("        .byte " + ",".join(str(qvar(q, m)) for m in range(n, n + 32)))
    w("")
    w("; Which variant a square gets: ow_rnd[(ow_rnd[y] + x) & 255] & 1.")
    w("ow_rnd:")
    for n in range(0, 256, 16):
        w("        .byte " + ",".join("$%02X" % b for b in hashes[n:n + 16]))
    w("")
    w("; (The tile sets are files of their own: mkoverworld.py --sets.)")
    w("")
    w("; The sprites, 64 bytes a frame from block 64 (smooth.s's SPRITES): the")
    w("; hero as each class, two frames each (assets/monsters.txt, as the fight")
    w("; has them), then the set's own (assets/overworld.txt).")
    w("ow_sprites:")
    for name, b in on_map + [(n, figures.block(r)) for n, r in sprites]:
        w("        .byte " + ",".join("$%02X" % x for x in b) + "   ; " + name)
    w("")
    w("; The hero's skin, hi-res, a sprite of its own in the leader's skin")
    w("; colour (tools/figures.py): each class's two frames, of which the")
    w("; engine copies the leader's into the VIC's bank (engine.c).")
    w("_ow_skins:")
    for name, b in skins:
        w("        .byte " + ",".join("$%02X" % x for x in b) + "   ; " + name)
    w("")

    open(OUT, "w").write("\n".join(out))
    write_figs(hero + skins)
    write_town_art(sets)
    for name in SETS:
        st = sets[name]
        print("mkoverworld: %-9s %3d characters, %2d metatiles, %5d bytes"
              % (name, st["chars"], st["metatiles"], len(st["blob"])))
    print("mkoverworld: -> %s" % os.path.relpath(OUT, ROOT))


if __name__ == "__main__":
    main()
