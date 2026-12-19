#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check tools/owsaveconv.py against saves made down from a current one.

    tools/checksaveconv.py [SAVE.prg]      (default dist/ow-save.prg)

A save of this version (mkowsave.py's, the disk's) is taken back a version
or two by hand -- the block cut to what it was, the quest stage put back,
the magic of then -- with what the party had seen of the lands after it,
and owsaveconv.py must bring it up to the save it came from: the food a new
game's, the bits after the block where they were. One cut short must be
refused, not mended into a block with the food in the wrong place. Run by
tools/test.sh (openworld-saveconv); every version step owsaveconv.py gains
wants a case here.
"""

import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import owsaveconv as conv   # noqa: E402

# The lands' bits a save carries after the block: a pattern, so that a
# shift shows.
BITS = bytes((i * 7 + 3) & 255 for i in range(conv.WFOG_SIZE + conv.ISL_CELLS))


def run(data):
    """owsaveconv.py on DATA (a PRG's bytes): (exit status, the PRG out)."""
    with tempfile.TemporaryDirectory() as d:
        src, dst = os.path.join(d, "in.prg"), os.path.join(d, "out.prg")
        open(src, "wb").write(data)
        p = subprocess.run([sys.executable, os.path.join(HERE, "owsaveconv.py"),
                            src, dst], capture_output=True, text=True)
        out = open(dst, "rb").read() if p.returncode == 0 else None
        return p.returncode, out, (p.stdout + p.stderr).strip()


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else "dist/ow-save.prg"
    prg = open(path, "rb").read()
    addr, now = prg[:2], bytearray(prg[2:2 + conv.OWG_SIZE])
    if now[conv.O_MAGIC] != conv.MAGIC or len(prg) < 2 + conv.OWG_SIZE:
        sys.exit("checksaveconv: %s is not a save of $%02X" % (path, conv.MAGIC))
    # What a conversion gives: a new game's food, no meal due.
    want = bytearray(now)
    want[conv.OLD_SIZE:conv.OWG_SIZE] = bytes([conv.FOOD, 0])
    fails = []

    def case(name, old, expect):
        # (a save cut short has nothing after it: that is how it is short)
        status, out, said = run(addr + bytes(old)
                                + (BITS if expect is not None else b""))
        if expect is None:
            if status == 0:
                fails.append("%s: taken, should be refused" % name)
            return
        if status != 0:
            fails.append("%s: refused (%s)" % (name, said))
        elif out[2:2 + conv.OWG_SIZE] != bytes(expect):
            diff = [i for i in range(conv.OWG_SIZE)
                    if out[2 + i] != expect[i]]
            fails.append("%s: the block differs at %s" % (name, diff[:8]))
        elif out[2 + conv.OWG_SIZE:] != BITS:
            fails.append("%s: the lands' bits moved or changed" % name)
        else:
            print("checksaveconv: %s: %s" % (name, said))

    # $4B: the block before the food.
    v5 = bytearray(now[:conv.OLD_SIZE])
    v5[conv.O_MAGIC] = conv.V5
    case("$4B", v5, want)

    # $4A: and before the castle's two stages (and its chest's bit, which a
    # party with the Sigil gets).
    v4 = bytearray(v5)
    v4[conv.O_MAGIC] = conv.V4
    if v4[conv.O_STAGE] >= conv.Q_SENT + 2:
        v4[conv.O_STAGE] -= 2
    bit = conv.O_LOOTED + (conv.CASTLE_BIT >> 3), 1 << (conv.CASTLE_BIT & 7)
    v4[bit[0]] &= ~bit[1] & 255
    want4 = bytearray(want)
    if want4[conv.O_ITEMS] & conv.IT_SIGIL:
        want4[bit[0]] |= bit[1]
    case("$4A", v4, want4)

    # Cut short: a $4B save a byte under its block, and this version's.
    case("$4B cut short", v5[:conv.OLD_SIZE - 1], None)
    case("$%02X cut short" % conv.MAGIC, now[:conv.OWG_SIZE - 1], None)
    # Already this version: given back as it was.
    case("$%02X" % conv.MAGIC, now, now)

    for f in fails:
        print("checksaveconv: FAIL %s" % f)
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
