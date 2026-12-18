#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""After an open-world engine links: check its overlays' calls.

    tools/owslots.py MAP OBJ...

The engine (src/ow/engine.h) is a core and three overlays, the world's
(world-*.o), the town's (town-*.o) and the dungeon's (dungeon-*.o, and
ow_dungeon.o, the generator's copy), that take turns in one slot. Code in
an overlay is only there while that overlay is loaded, so the core may reach
it only through the jump table at the start of the slot (ovl.s, the only
module allowed to name both), and an overlay may not reach the other's. This
reads each object's imports with od65 and fails if anything else uses a
symbol an overlay defines in its code (its data, in BSS, stays put and may be
shared). Then it says how full the slot is.

The engine's start-up (OWSTART: engine.c's start(), smooth.s's sm_init()) is
in the slot too, before any overlay: it runs once and the first overlay
loads over it. Only the engine's own module (engine-*.o, whose main() calls
start() before the first overlay) may call into it; anything else that
names a symbol in it fails the link as well.
"""

import os
import re
import subprocess
import sys

SEGS = {"world": ("OVWHEAD", "OVWCODE"),
        "town": ("OVTHEAD", "OVTCODE", "OVTART", "OVTBSS"),
        "dungeon": ("OVDHEAD", "OVDCODE", "OVDART")}


def od65(obj, what):
    text = subprocess.run(["od65", "--dump-" + what, obj], capture_output=True,
                          text=True, check=True).stdout
    return set(re.findall(r'Name:\s+"([^"]+)"', text))


def part_of(obj):
    base = os.path.basename(obj)
    if base in ("ow_dungeon.o", "foe_art.o", "foes.o"):
        return "dungeon"
    if base in ("ow_isle.o", "genbuild.o", "wfog.o", "roamcall.o"):
        return "world"
    if base in ("ow_tgen.o", "ow_town_gen.o", "ow_town_data.o",
                "ow_town_maps.o", "ow_rle.o"):
        return "town"
    for p in SEGS:
        if base.startswith(p + "-"):
            return p
    return "core"


def main():
    mapfile, objs = sys.argv[1], sys.argv[2:]
    text = open(mapfile).read()
    segs = {}
    for m in re.finditer(r"^(\w+)\s+([0-9A-F]{6})\s+([0-9A-F]{6})\s+([0-9A-F]{6})",
                         text.split("Segment list:")[1], re.M):
        segs[m.group(1)] = (int(m.group(2), 16), int(m.group(3), 16))
    exports = {}
    for m in re.finditer(r"(\w+)\s+([0-9A-F]{6}) R\w*", text.split("Exports list by name:")[1]):
        exports[m.group(1)] = int(m.group(2), 16)

    def in_code(sym, part):
        a = exports.get(sym)
        return a is not None and any(
            s in segs and segs[s][0] <= a <= segs[s][1] for s in SEGS[part])

    code = {}           # symbol -> the overlay whose code defines it
    for obj in objs:
        p = part_of(obj)
        if p != "core":
            for sym in od65(obj, "exports"):
                if in_code(sym, p):
                    code[sym] = p

    bad = []
    for obj in objs:
        base = os.path.basename(obj)
        if base == "ovl.o":
            continue
        p = part_of(obj)
        for sym in od65(obj, "imports"):
            owner = code.get(sym)
            if owner and owner != p:
                bad.append("%s (%s) calls %s, in the %s overlay" % (
                    base, p, sym.lstrip("_"), owner))
    if bad:
        print("owslots: reaches into an overlay that may not be loaded:")
        for b in sorted(bad):
            print("   ", b)
        return 1

    # What the core defines in OWSTART: the core's exports at its addresses
    # (the overlays' code shares them, and ovl.s's labels are the slot's).
    start = segs.get("OWSTART")
    early = []
    if start:
        once = set()
        for obj in objs:
            if part_of(obj) == "core" and os.path.basename(obj) != "ovl.o":
                once |= {sym for sym in od65(obj, "exports")
                         if start[0] <= exports.get(sym, -1) <= start[1]}
        for obj in objs:
            base = os.path.basename(obj)
            if base.startswith("engine-"):
                continue
            for sym in sorted(od65(obj, "imports") & once):
                early.append("%s calls %s" % (base, sym.lstrip("_")))
    if early:
        print("owslots: reaches into the start-up code (OWSTART), which the "
              "first overlay loads over:")
        for b in early:
            print("   ", b)
        return 1

    sizes = []
    for p, (head, *body) in SEGS.items():
        lo = segs[head][0]
        hi = max(segs[s][1] for s in body if s in segs)
        sizes.append("%s %d" % (p, hi - lo + 1))
    cfg = open(os.path.join(os.path.dirname(os.path.dirname(
        os.path.abspath(__file__))), "cfg", "c64-openworld.cfg")).read()
    m = re.search(r"SLOTW:.*size\s*=\s*\$([0-9A-Fa-f]+)", cfg)
    if start:
        sizes.append("start-up %d" % (start[1] - start[0] + 1))
    print("owslots: slot at $%04X, %d bytes: %s" % (
        segs["OVWHEAD"][0], int(m.group(1), 16), ", ".join(sizes)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
