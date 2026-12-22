#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The open world's REU load cache (src/lib/ow_cache.s): what the build knows.

Every file the open world loads through the cache (the engines, their
overlays and .hi files, OW-DATA, owtown, owparty, the tile sets, the fight
module and its fields and sprites, the tunes) has a place in the REU decided
here: a directory entry in bank 0, at OWC_DIR plus 8 times a hash of its
name (or the first free entry after it, where the loader goes on to when
an entry's check is not the name's: place()), and room for the file itself from OWC_DATA up, in the order given
(include/q4k/owcache.inc's OWC_*, which this reads, as the assembly does).
The bootstrap (ow_cinit.s) lays that directory out when the REU's does not
carry this build's stamp; the loader fills a file's room the first time it
loads it, and fetches it from there every time after. dir also says the
smallest REU that holds every file.

    mkowcache.py salt NAME...           which salts place every NAME
    mkowcache.py dir OUT.s FILE=NAME... [--glob PATTERN]...
        the bootstrap's table (owc_tab) and the stamp (owc_sig); fails if
        a name's way to its entry passes one with the same check
    mkowcache.py image OUT.reu KB FILE=NAME... [--glob PATTERN]...
        an REU image as the loader would leave it with every file in it,
        for VICE's -reuimage (tools/screendump.py --reucache)

A --glob's files are named by their basenames, as the disk has them. An
--uncached NAME is a program loaded through the cache that the cache does not
keep (owseed, run once in a while): the loader finds it no room, as it finds
OW-SAVE none, only while no file the cache keeps has its entry and its check,
so dir and image fail if one does. The hash and its salt are the loader's:
the salt is include/q4k/owcache.inc's.
"""

import glob
import hashlib
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
INC = os.path.join(ROOT, "include", "q4k", "owcache.inc")

MAGIC = bytes([0x51, 0x43])


def owc(name):
    """One of owcache.inc's OWC_* (decimal, or hex with a $)."""
    m = re.search(r"^OWC_%s\s*=\s*(\$[0-9A-Fa-f]+|\d+)" % name,
                  open(INC).read(), re.M)
    v = m.group(1)
    return int(v[1:], 16) if v.startswith("$") else int(v)


def salt():
    return owc("SALT")


BANK = owc("BANK")      # the directory's bank
DIR = owc("DIR")        # 256 entries of 8 bytes
HDR = owc("HDR")        # the magic and the stamp
DATA = owc("DATA")      # the files, from here up, across the banks


def pet(name):
    """The name as cc65 compiles it, and as the disk has it: PETSCII, the
    lower case letters at $41-$5A."""
    return bytes(ord(c) - 32 if "a" <= c <= "z" else ord(c) for c in name)


def hashes(name, s):
    """ow_cache.s's owc_look: the entry, and the check its last byte holds
    (bit 0 is whether the file is there yet)."""
    h = ck = 0
    for c in pet(name):
        ck = (ck + c) & 255
        h = ((h << 1) | (h >> 7)) & 255
        h = ((h ^ c) + s) & 255
    return h, (ck & 0x7E) | 0x80


def walk(name, s, seen):
    """The entries owc_look tries for a name, in seen ({entry: name}) as
    the files before it have been placed: (entry, check) for each, until
    an empty one; (entry, check, the name there) if its check is another
    file's (ow_cache.s takes it for that file)."""
    h, ck = hashes(name, s)
    while h in seen:
        other = seen[h]
        if hashes(other, s)[1] == ck:
            return h, ck, other
        h = (h + 1) & 255
    return h, ck, None


def place(name, s, seen):
    """A name's entry, the first empty one on owc_look's way from its hash,
    and its check; (None, check) if that way passes an entry whose check
    is the same, where the loader would stop."""
    h, ck, other = walk(name, s, seen)
    return (None if other else h), ck


def found(name, s, seen):
    """The entry an uncached name would be taken for (as walk())."""
    return walk(name, s, seen)[0]


UNCACHED = []           # --uncached NAMEs (files() fills it)


def files(args):
    out, pats = [], []
    del UNCACHED[:]
    i = 0
    while i < len(args):
        if args[i] == "--glob":
            pats.append(args[i + 1])
            i += 2
            continue
        if args[i] == "--uncached":
            UNCACHED.append(args[i + 1])
            i += 2
            continue
        path, name = args[i].split("=")
        out.append((path, name))
        i += 1
    for p in pats:
        for path in sorted(glob.glob(p)):
            if not path.endswith(".stamp"):
                out.append((path, os.path.basename(path)))
    return out


def entries(args):
    s = salt()
    ents, seen = [], {}
    for path, name in files(args):
        data = open(path, "rb").read()
        if len(data) < 3:
            sys.exit("mkowcache: %s: empty" % path)
        h, ck = place(name, s, seen)
        if h is None:
            sys.exit("mkowcache: %s: its check is that of a name before it "
                     "on its way through the directory (salt %d): pick "
                     "another salt with 'mkowcache.py salt' and put it in %s"
                     % (name, s, os.path.relpath(INC, ROOT)))
        seen[h] = name
        start = data[0] | data[1] << 8
        ents.append((name, h, ck, start, data[2:]))
    for name in UNCACHED:
        h, ck = place(name, s, seen)
        if h is None:
            h = found(name, s, seen)
            sys.exit("mkowcache: %s, which is not cached, would be taken for "
                     "%s (entry %d, salt %d): pick another salt with "
                     "'mkowcache.py salt' and put it in %s"
                     % (name, seen[h], h, s, os.path.relpath(INC, ROOT)))
    stamp = hashlib.sha1()
    for name, h, ck, start, body in ents:
        stamp.update(name.encode() + bytes([start & 255, start >> 8]) + body)
    return ents, stamp.digest()[:4]


def write_dir(out, args):
    ents, stamp = entries(args)
    w = []
    w.append("; GENERATED by tools/mkowcache.py -- do not edit.")
    w.append(";")
    w.append("; The REU cache's files, for the bootstrap to lay the directory out")
    w.append("; (ow_cinit.s): each one's entry, its check, where it loads and how")
    w.append("; long it is; and the magic and this build's stamp.")
    w.append("")
    w.append("        .export owc_sig, owc_n, owc_tab")
    w.append('        .segment "RODATA"')
    w.append("owc_sig: .byte " + ",".join("$%02X" % b for b in MAGIC + stamp))
    w.append("owc_n:   .byte %d" % len(ents))
    w.append("owc_tab:")
    total = 0
    for name, h, ck, start, body in ents:
        n = len(body)
        total += n
        w.append("        .byte $%02X,$%02X,$%02X,$%02X,$%02X,$%02X  ; %s"
                 % (h, ck, start & 255, start >> 8, n & 255, n >> 8, name))
    w.append("")
    open(out, "w").write("\n".join(w))
    kb = 64
    while (BANK << 16) + DATA + total >= kb * 1024:
        kb *= 2
    print("mkowcache: %d files, %d bytes, stamp %s, all in a %dK REU -> %s"
          % (len(ents), total, stamp.hex(), kb, os.path.relpath(out, ROOT)))


def write_image(out, kb, args):
    ents, stamp = entries(args)
    size = kb * 1024
    banks = size >> 16
    img = bytearray(size)
    base = BANK << 16
    nxt = base + DATA
    for name, h, ck, start, body in ents:
        n = len(body)
        if nxt + n >= banks << 16:
            continue                    # (ow_cinit.s leaves it out too)
        img[nxt:nxt + n] = body
        e = base + DIR + h * 8
        img[e:e + 8] = bytes([nxt & 255, (nxt >> 8) & 255, nxt >> 16,
                              n & 255, n >> 8, start & 255, start >> 8,
                              ck | 1])
        nxt += n
    img[base + HDR:base + HDR + 6] = MAGIC + stamp
    open(out, "wb").write(img)
    print("mkowcache: %s, %dK, %d bytes of files"
          % (os.path.relpath(out, ROOT), kb, nxt - base - DATA))


def find_salt(names):
    """Salts that place every name (in the order given, as dir does), and
    how far the farthest is from its hash."""
    good = []
    for s in range(256):
        seen, far = {}, 0
        for n in names:
            h, ck = place(n, s, seen)
            if h is None:
                break
            seen[h] = n
            far = max(far, (h - hashes(n, s)[0]) & 255)
        else:
            good.append("%d(+%d)" % (s, far))
    print("salts that place them all:", " ".join(good) or "none")


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    cmd = sys.argv[1]
    if cmd == "salt":
        find_salt(sys.argv[2:])
    elif cmd == "dir":
        write_dir(sys.argv[2], sys.argv[3:])
    elif cmd == "image":
        write_image(sys.argv[2], int(sys.argv[3]), sys.argv[4:])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
