#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Quest for the King -- what the oblique view hides, town by town.

    tools/isoreport.py [TOWN...] [--out FILE]

The towns are drawn from the south (and a little east), so what faces
north or west, or stands behind something taller, is not seen. For each
town of assets/towns.txt (or those named), drawn as tools/mkiso.py draws
it for the game (its drawing, not a copy of it), this lists, in the map's
own squares (x, y, as towns.txt has them, 0 at the top left):

  - doors on a building's north or west wall, which face away: the
    player sees a wall, and finds the way in only by walking round it;
  - chests none of which shows (mkiso.py has no open drawing for them),
    and those that show so little that the hero on them is hidden;
  - people (talk, shops, inns, villagers) who stay mostly hidden even with
    their building open, or out of doors: hard to find to bump into;
  - the stair, if the hero on it is hidden;
  - how many squares the hero can walk to where he is hidden (the blinking
    arrow shows instead), roofed and inside buildings.

"Hidden" is mkiso.py's: less than HIDDEN of the hero's figure shows. The
report is Markdown, to stdout or --out. It writes nothing else: mkiso.py's
town files go to a scratch directory and are thrown away.
"""

import argparse
import contextlib
import io
import os
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mkiso                            # noqa: E402

KIND = {"npc": "talks", "shop": "shop", "inn": "inn", "villager": "villager"}


def town_ids():
    out = []
    for line in open(mkiso.TOWNS):
        f = line.split()
        if len(f) >= 2 and f[0] == "town":
            out.append((f[1], " ".join(f[2:])))
    return out


def report(tid, title, art, scratch):
    palette, surfaces, columns, hero_rows = art
    args = argparse.Namespace(out=os.path.join(scratch, "x.s"), png=None,
                              png_open=None, side=0, scale=1)
    with contextlib.redirect_stdout(io.StringIO()):
        t = mkiso.one_town(args, tid, palette, surfaces, columns, hero_rows)
    ents, rows = mkiso.read_town(mkiso.TOWNS, tid)
    grid, W, H, start, people = mkiso.squares(rows, ents)
    roofed, inside, rect, home = mkiso.buildings(grid, W, H, start)
    flags = t["flags"]
    P = mkiso.PAD

    def at(x, y):
        return "(%d, %d)" % (x - P, y - P)

    def hidden(x, y):
        """The hero on (x, y) hidden: in its building open, or roofed."""
        if (x, y) in inside:
            return bool(flags[y][x] & 8)
        return bool(flags[y][x] & 4)

    lines = []
    doors = []
    for y in range(H):
        for x in range(W):
            if grid[y][x] != "+":
                continue
            b = home.get((x, y))
            if b is None:
                continue
            x0, x1, y0, y1 = b
            if y == y0:
                doors.append("door %s on the north wall of the building "
                             "%s-%s" % (at(x, y), at(x0, y0), at(x1, y1)))
            elif x == x0:
                doors.append("door %s on the west wall of the building "
                             "%s-%s" % (at(x, y), at(x0, y0), at(x1, y1)))
    shown = {(c[0], c[1]) for c in t["chests"]}
    chests = []
    for y in range(H):
        for x in range(W):
            if grid[y][x] != "*":
                continue
            if (x, y) not in shown:
                chests.append("chest %s: none of it shows" % at(x, y))
            elif hidden(x, y):
                chests.append("chest %s: little of it shows (the hero on it "
                              "is hidden)" % at(x, y))
    stairs = ["stair %s: the hero on it is hidden" % at(x, y)
              for y in range(H) for x in range(W)
              if grid[y][x] == ">" and hidden(x, y)]
    folk = []
    for x, y, e in people:
        if hidden(x, y):
            what = KIND.get(e[0], e[0]) if e else "?"
            name = " ".join(e[1:]) if e and e[0] != "villager" else ""
            where = "inside, with the roof off" if (x, y) in inside \
                else "out of doors"
            folk.append("%s%s %s: mostly hidden %s"
                        % (what, " " + name if name else "", at(x, y), where))
    walk_out = walk_in = 0
    for y in range(H):
        for x in range(W):
            if not flags[y][x] & 1:
                continue
            if hidden(x, y):
                if (x, y) in inside:
                    walk_in += 1
                else:
                    walk_out += 1
    lines.append("## %s (`%s`)" % (title if title != "*" else tid, tid))
    lines.append("")
    items = doors + chests + stairs + folk
    for i in items:
        lines.append("- " + i)
    if not items:
        lines.append("- nothing faces away or hides")
    lines.append("- the hero is hidden on %d squares out of doors and %d "
                 "inside" % (walk_out, walk_in))
    lines.append("")
    return lines, len(doors), len(chests) + len(stairs) + len(folk)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("towns", nargs="*", help="towns.txt ids (default: all)")
    ap.add_argument("--out", help="the report's file (default: stdout)")
    a = ap.parse_args()
    os.chdir(mkiso.ROOT)
    palette, surfaces, columns = mkiso.read_art(mkiso.ART, 1)
    art = (palette, surfaces, columns,
           mkiso.read_sprite(mkiso.MONSTERS, "warrior"))
    towns = town_ids()
    if a.towns:
        towns = [(t, n) for t, n in towns if t in a.towns]
    head = ["# What the oblique view hides", "",
            "From `tools/isoreport.py`: each town as `tools/mkiso.py` draws "
            "it, seen from the south. Squares are towns.txt's (x, y), 0 at "
            "the top left of the town's map. A door on a north or west wall "
            "faces away; a hidden person or chest shows little enough that "
            "the hero standing there would be the blinking arrow.", ""]
    body, nd, nh = [], 0, 0
    with tempfile.TemporaryDirectory() as scratch:
        for tid, title in towns:
            lines, d, h = report(tid, title, art, scratch)
            body += lines
            nd += d
            nh += h
    head += ["%d towns: %d doors facing away, %d chests, stairs and people "
             "hidden." % (len(towns), nd, nh), ""]
    text = "\n".join(head + body)
    if a.out:
        open(a.out, "w").write(text)
    else:
        sys.stdout.write(text)


if __name__ == "__main__":
    main()
