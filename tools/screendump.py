#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Read the C64 screen out of a running VICE, headlessly.

Boots a .prg in x64sc with the binary monitor enabled, waits for the program
to paint something, then reads the 40x25 screen matrix ($0400) and colour RAM
($D800) straight out of emulated memory and prints them as text. (The screen
the VIC shows, wherever it is; while it shows a bitmap, the KERNAL's text
screen, which the shops, the inns and the talks are drawn from:
src/lib/scrbm.s. A portrait's words are only in the bitmap.)

This is the assertion behind `make test`: a diffable, scriptable answer to
"what did my program actually put on screen", with no screenshots to eyeball.

  tools/screendump.py dist/owarena.prg --disk dist/owarena.d64   # text view
  ... --hex     # raw screen codes (authoritative)
  ... --color   # colour RAM nybbles

The open world starts from its bootstrap with its disk; see "The
smooth-scrolling prototype" in CLAUDE.md for the arguments.
"""

import argparse
import os
import re
import socket
import struct
import subprocess
import sys
import time

STX = 0x02
API_VERSION = 0x02

CMD_MEM_GET = 0x01
CMD_MEM_SET = 0x02
CMD_DISPLAY_GET = 0x84
CMD_EXIT = 0xAA
CMD_QUIT = 0xBB

SCREEN_RAM = 0x0400
COLOR_RAM = 0xD800
VIC_ADDR = 0xD018  # VIC-II memory pointers: which charset is on screen
KBD_BUFFER = 0x0277  # KERNAL keyboard queue
KBD_COUNT = 0x00C6   # ...and how many characters are in it
KBD_MAX = 10
PROBE = 0xCF00
PROBE_MAGIC = (0x51, 0x34)  # 'Q', '4' -- see include/q4k/probe.h
SCR_W, SCR_H = 40, 25

# PETSCII graphics have no ASCII equivalent; these approximations exist so the
# text view stays legible. `--hex` is the authoritative view.
GFX_APPROX = {
    0x66: "%",   # checkerboard
    0x71: "o",   # filled circle
    0x7E: "/",   # diagonal hatch
}


def load_tile_legend(path="assets/tiles.txt"):
    """Map custom tile codes back to the characters the map was authored in.

    Once the game patches its own glyphs into the charset, a screen code like
    $61 is a forest, not a PETSCII graphic -- and the only place that knows
    so is the tile asset. Reusing it here makes the text dump read like the
    map source.
    """
    if not os.path.exists(path):
        return {}
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    try:
        import mktiles
        return {t.code: t.mapchar for t in mktiles.parse(path)}
    except Exception:
        return {}


class Monitor:
    """Minimal client for VICE's binary monitor protocol."""

    def __init__(self, sock):
        self.sock = sock
        self.request_id = 0

    def _send(self, command, body=b""):
        self.request_id += 1
        header = struct.pack(
            "<BBIIB", STX, API_VERSION, len(body), self.request_id, command
        )
        self.sock.sendall(header + body)
        return self.request_id

    def _read_exactly(self, count):
        buf = b""
        while len(buf) < count:
            chunk = self.sock.recv(count - len(buf))
            if not chunk:
                raise ConnectionError("VICE closed the monitor connection")
            buf += chunk
        return buf

    def _await(self, request_id):
        # VICE interleaves unsolicited events (stopped/resumed) with replies.
        while True:
            stx, _api, length, rtype, error, rid = struct.unpack(
                "<BBIBBI", self._read_exactly(12)
            )
            if stx != STX:
                raise ValueError("desynced from monitor stream (bad magic)")
            body = self._read_exactly(length)
            if rid == request_id:
                if error:
                    raise RuntimeError(
                        "monitor error 0x%02x on response type 0x%02x" % (error, rtype)
                    )
                return body

    def mem_get(self, start, end, side_effects=0, memspace=0, bank=0):
        body = struct.pack("<BHHBH", side_effects, start, end, memspace, bank)
        data = self._await(self._send(CMD_MEM_GET, body))
        (length,) = struct.unpack("<H", data[:2])
        return data[2 : 2 + length]

    def mem_set(self, start, data, side_effects=0, memspace=0, bank=0):
        body = struct.pack("<BHHBH", side_effects, start,
                           start + len(data) - 1, memspace, bank) + data
        self._await(self._send(CMD_MEM_SET, body))

    def type_keys(self, text, timeout=15.0):
        """Type text into the running machine, a bufferful at a time.

        Writing the KERNAL's keyboard queue ($0277) and its count ($C6)
        directly is deterministic in a way VICE's own key injection is not:
        the characters are simply there, and the program reads them through
        the ordinary KERNAL path. The queue holds ten, so longer text goes in
        chunks, each one waiting for the program to drain the last.
        """
        # As the keyboard would send them: unshifted letters are PETSCII
        # $41-$5A, shifted ones $C1-$DA. So "Alaric" types as a C64 player
        # would, with SHIFT on the A. Everything else goes through as latin-1
        # (not ascii: the function keys are $85-$8C).
        def petscii(c):
            if "a" <= c <= "z":
                return ord(c) - 0x20
            if "A" <= c <= "Z":
                return ord(c) + 0x80
            return c.encode("latin-1")[0]
        data = bytes(petscii(c) for c in text)
        for i in range(0, len(data), KBD_MAX):
            chunk = data[i:i + KBD_MAX]
            self.mem_set(KBD_BUFFER, chunk)
            self.mem_set(KBD_COUNT, bytes([len(chunk)]))
            self.resume()

            deadline = time.time() + timeout
            while time.time() < deadline:
                time.sleep(0.02)
                if self.mem_get(KBD_COUNT, KBD_COUNT)[0] == 0:
                    break
                self.resume()
            else:
                raise TimeoutError("program never consumed typed input")

    def display(self):
        """VICE's own picture of the last frame: (width, height, pixels),
        a palette index (0-15) a pixel, border and all. What the raster
        really drew -- splits, sprites past eight -- which --shot, drawn
        from memory, cannot know."""
        body = self._await(self._send(CMD_DISPLAY_GET, bytes([1, 0])))
        (head,) = struct.unpack("<I", body[:4])
        width, height, x0, y0, iw, ih = struct.unpack("<6H", body[4:16])
        (length,) = struct.unpack("<I", body[4 + head - 4:4 + head])
        pixels = body[4 + head:4 + head + length]
        # The part a monitor shows (the debug picture has the blanking too).
        rows = [pixels[(y0 + y) * width + x0:(y0 + y) * width + x0 + iw]
                for y in range(ih)]
        return iw, ih, b"".join(rows)

    def resume(self):
        """Let the CPU run again.

        VICE halts the machine whenever a monitor command arrives (and on the
        initial connect), so every read has to be followed by a resume or the
        emulated C64 simply never gets anywhere.
        """
        self._await(self._send(CMD_EXIT))

    def quit(self):
        try:
            self._send(CMD_QUIT)
        except OSError:
            pass


def load_symbols(prg, lbl=None):
    """Read ld65's label file for the program, so tests can name globals.

    Poking state directly is how a test reaches the middle of a long quest
    without walking there -- and it keeps the debug hooks out of the game
    itself, which would otherwise have to carry a cheat channel it does not
    need.
    """
    # dist/<sub>/x.prg was linked in build/<sub>/, and the plain build is
    # just dist/.
    if not lbl:
        sub = os.path.relpath(os.path.dirname(os.path.abspath(prg)),
                              os.path.abspath("dist"))
        if sub.startswith(".."):
            sub = "."
        lbl = os.path.join("build", sub,
                           os.path.splitext(os.path.basename(prg))[0] + ".lbl")
    syms = {}
    if not os.path.exists(lbl):
        return syms
    for line in open(lbl):
        parts = line.split()
        # "al 00A370 ._quest_stage"
        if len(parts) == 3 and parts[0] == "al" and parts[2].startswith("._"):
            syms[parts[2][2:]] = int(parts[1], 16)
    return syms


def apply_pokes(mon, syms, pokes):
    for spec in pokes:
        name, _, value = spec.partition("=")
        # "party+1=16" addresses into an array or struct.
        name, _, offset = name.partition("+")
        offset = int(offset, 0) if offset else 0
        if name[:1] == "$":     # an address, not a symbol: $B74B
            base = int(name[1:], 16)
        elif name not in syms:
            raise SystemExit("screendump: no symbol %r (is it referenced by "
                             "the program?)" % name)
        else:
            base = syms[name]
        v = int(value, 0)
        data = bytes([v & 0xFF]) if v < 256 else bytes([v & 0xFF, v >> 8])
        mon.mem_set(base + offset, data)
        print("screendump: poked %s+%d=%d at $%04X"
              % (name, offset, v, base + offset), file=sys.stderr)


def peek_at(syms, spec):
    """SYM|$ADDR[+OFF][:WIDTH] -> (name, offset, address, width)."""
    name, _, width = spec.partition(":")
    name, _, offset = name.partition("+")
    offset = int(offset, 0) if offset else 0
    width = int(width) if width else 1
    if name[:1] == "$":         # an address, not a symbol: $B000
        addr = int(name[1:], 16) + offset
    elif name not in syms:
        raise SystemExit("screendump: no symbol %r" % name)
    else:
        addr = syms[name] + offset
    return name, offset, addr, width


def peek_value(mon, syms, spec):
    _, _, addr, width = peek_at(syms, spec)
    return int.from_bytes(mon.mem_get(addr, addr + width - 1)[:width], "little")


def report_peeks(mon, syms, peeks):
    for spec in peeks:
        name, offset, addr, width = peek_at(syms, spec)
        data = mon.mem_get(addr, addr + width - 1)
        if width > 8:
            # Too long to be a number: just the bytes, last one first, as
            # hex -- the same digits a number would have printed.
            print("screendump: %s+%d @ $%04X = - ($%s)"
                  % (name, offset, addr, data[:width][::-1].hex().upper()),
                  file=sys.stderr)
            continue
        value = int.from_bytes(data[:width], "little")
        print("screendump: %s+%d @ $%04X = %d ($%0*X)"
              % (name, offset, addr, value, width * 2, value),
              file=sys.stderr)


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def trap_device8():
    """The option that has VICE serve unit 8 itself: -trapdevice8 since
    VICE 3.9 (CI's 3.10), -virtualdev8 before (Ubuntu's 3.7.1)."""
    try:
        out = subprocess.run(["x64sc", "-help"], capture_output=True,
                             text=True, timeout=30).stdout
    except (OSError, subprocess.SubprocessError):
        out = ""
    return "-virtualdev8" if "-virtualdev8" in out else "-trapdevice8"


def launch(prg, port, disk=None, extra=(), fastdisk=False):
    argv = [
        "x64sc",
        "-default",
        "-silent",
        "-binarymonitor",
        "-binarymonitoraddress", "ip4://127.0.0.1:%d" % port,
        "-autostart", prg,
        "-autostartprgmode", "1",
        "+sound",
        "-jamaction", "5",   # a CPU jam quits rather than popping a dialog
    ]
    if disk:
        # A D81 (the open world's) wants a 1581 in unit 8; anything else the
        # 1541 VICE starts with.
        if disk.lower().endswith(".d81"):
            argv += ["-drive8type", "1581"]
        argv += ["-8", disk]
    argv += list(extra)
    if disk and fastdisk:
        # The drive is not emulated: VICE serves the KERNAL's LOAD from the
        # image itself, which in warp mode is a few times quicker than an
        # emulated 1581. Not for a test whose point is the drive (a STOP
        # during a LOAD, a save), which keeps the true drive.
        argv += ["+drive8truedrive", trap_device8()]
    # Warp is free speed for a self-contained program: nothing outside the
    # machine waits on wall-clock time.
    argv.append("-warp")
    return subprocess.Popen(
        argv,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


def connect(port, timeout=30.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            sock = socket.create_connection(("127.0.0.1", port), timeout=5.0)
            sock.settimeout(10.0)
            return sock
        except OSError:
            time.sleep(0.15)
    raise TimeoutError("VICE's binary monitor never came up on port %d" % port)


def wait_for_stage(mon, stage, timeout=60.0):
    """Block until the program publishes >= `stage` on the probe page.

    Polling a handshake beats sleeping: it is as fast as the program is, and
    it cannot read a half-drawn screen or -- as a naive wait does -- mistake
    the power-on RAM garbage for output.
    """
    deadline = time.time() + timeout
    seen = None
    while time.time() < deadline:
        lo, hi, got = mon.mem_get(PROBE, PROBE + 2)[:3]
        if (lo, hi) == PROBE_MAGIC:
            seen = got
            if got >= stage:
                return got  # leave the machine stopped: a consistent snapshot
        mon.resume()
        time.sleep(0.05)
    raise TimeoutError(
        "probe never reached stage %d (last seen: %s). Did the program call "
        "probe_stage()?" % (stage, "none" if seen is None else seen)
    )


# The smooth-scrolling prototype's splash screen reads F1 and F3 from the
# keyboard matrix, with the KERNAL out, so nothing typed into the KERNAL's
# buffer reaches it. While it waits it holds a mark in its hand-off block
# (OW->hook, include/q4k/ow.h), and takes a key written there as pressed.
SPLASH_HOOK = 0x02A7 + 62
SPLASH_WAIT = 0xA5
SPLASH_KEYS = {"f1": 0x85, "f2": 0x89, "f3": 0x86, "quick": 0x87}
# Written with the key: the bootstrap takes the REU for one that cannot
# scroll, and runs OW-CPU with its cache (OW_TESTCPU, q4k/ow.h).
TESTCPU, TESTCPU_ON = 0x02F1, 0xC7


def press_splash(mon, key, timeout=60.0, cpu_engine=False):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if mon.mem_get(SPLASH_HOOK, SPLASH_HOOK)[0] == SPLASH_WAIT:
            if cpu_engine:
                mon.mem_set(TESTCPU, bytes([TESTCPU_ON]))
            mon.mem_set(SPLASH_HOOK, bytes([SPLASH_KEYS[key]]))
            mon.resume()
            return
        mon.resume()
        time.sleep(0.05)
    raise TimeoutError("the splash screen never waited for a key")


def to_text(code, lowercase_charset=False, legend=None):
    """Screen code -> a printable stand-in.

    Screen codes index whichever character set $D018 points at, so the same
    byte is a different glyph depending on the charset. In the uppercase/
    graphics set $01-$1A are A-Z; in the lowercase/mixed set those are a-z and
    A-Z live at $41-$5A instead. Decoding without checking turns readable text
    into line noise.
    """
    if legend and code in legend:
        return legend[code]

    reverse = bool(code & 0x80)
    c = code & 0x7F
    if c == 0x00:
        ch = "@"
    elif c < 0x1B:
        ch = chr((0x60 if lowercase_charset else 0x40) + c)
    elif c < 0x20:
        ch = "[\u00a3]^_"[c - 0x1B]
    elif c < 0x40:
        ch = chr(c)                       # space, punctuation, digits: 1:1
    elif lowercase_charset and 0x41 <= c <= 0x5A:
        ch = chr(c)                       # A-Z live up here in this charset
    else:
        ch = GFX_APPROX.get(c, "\u00b7")
    if reverse and ch == " ":
        ch = "\u2588"                    # reversed space = a solid block
    return ch


# The VIC-II's fixed 16 colours.
PALETTE = [
    (0x00, 0x00, 0x00), (0xFF, 0xFF, 0xFF), (0x88, 0x00, 0x00),
    (0xAA, 0xFF, 0xEE), (0xCC, 0x44, 0xCC), (0x00, 0xCC, 0x55),
    (0x00, 0x00, 0xAA), (0xEE, 0xEE, 0x77), (0xDD, 0x88, 0x55),
    (0x66, 0x44, 0x00), (0xFF, 0x77, 0x77), (0x33, 0x33, 0x33),
    (0x77, 0x77, 0x77), (0xAA, 0xFF, 0x66), (0x00, 0x88, 0xFF),
    (0xBB, 0xBB, 0xBB),
]


def render_png(path, screen, colors, charset, border, background, scale=2,
               sprites=None, vic=None, text_from=SCR_H):
    """Draw the screen exactly as the VIC-II would, from emulated memory.

    VICE's -exitscreenshot only fires when the emulator quits, which is no use
    for catching a screen mid-conversation. Reading screen RAM, colour RAM and
    the character generator over the monitor gives the same picture at any
    moment, and works while the machine is stopped.
    """
    from PIL import Image

    margin = 16
    img = Image.new("RGB", (SCR_W * 8 + margin * 2, SCR_H * 8 + margin * 2),
                    PALETTE[border & 0x0F])
    px = img.load()
    bg = PALETTE[background & 0x0F]

    # Multicolour characters, fine scroll and the 38-column and 24-row
    # borders, when the registers ask for them (the smooth-scrolling
    # prototype does; the game uses none of it).
    d016 = vic[0x16] if vic else 0x08
    d011 = vic[0x11] if vic else 0x1B
    multi = bool(d016 & 0x10)
    shared = [bg, PALETTE[vic[0x22] & 0x0F] if vic else bg,
              PALETTE[vic[0x23] & 0x0F] if vic else bg]
    dx, dy = d016 & 7, (d011 & 7) - 3

    for cy in range(SCR_H):
        if cy == text_from:
            # The multicolour fight's rows of text: the background is black
            # from here down (its interrupt changes it in the row above).
            bg = shared[0] = PALETTE[0]
        for cx in range(SCR_W):
            code = screen[cy * SCR_W + cx]
            nyb = colors[cy * SCR_W + cx] & 0x0F
            fg = PALETTE[nyb]
            glyph = charset[code * 8:code * 8 + 8]
            for row in range(8):
                bits = glyph[row] if row < len(glyph) else 0
                y = margin + cy * 8 + row + dy
                if not margin <= y < margin + SCR_H * 8:
                    continue
                for bit in range(8):
                    x = margin + cx * 8 + bit + dx
                    if x >= margin + SCR_W * 8:
                        continue
                    if multi and nyb & 8:
                        pair = (bits >> (6 - (bit & 6))) & 3
                        px[x, y] = shared[pair] if pair < 3 else PALETTE[nyb & 7]
                    else:
                        px[x, y] = fg if bits & (0x80 >> bit) else bg

    if sprites:
        draw_sprites(px, img.size, margin, vic, *sprites)

    edge = PALETTE[border & 0x0F]
    left, right = (7, 9) if not d016 & 0x08 else (0, 0)
    top, bottom = (4, 4) if not d011 & 0x08 else (0, 0)
    for y in range(margin, margin + SCR_H * 8):
        for x in range(margin, margin + SCR_W * 8):
            if (x < margin + left or x >= margin + SCR_W * 8 - right
                    or y < margin + top or y >= margin + SCR_H * 8 - bottom):
                px[x, y] = edge

    if scale != 1:
        img = img.resize((img.width * scale, img.height * scale), Image.NEAREST)
    img.save(path)


def hw_sprites(vic, pointers):
    """The VIC's enabled sprites as (x, y, block, colour, multi, wide, tall),
    sprite 0 first."""
    return [(vic[n * 2] | (0x100 if vic[0x10] & (1 << n) else 0),
             vic[n * 2 + 1], pointers[n], vic[0x27 + n],
             bool(vic[0x1C] & (1 << n)),
             2 if vic[0x1D] & (1 << n) else 1,
             2 if vic[0x17] & (1 << n) else 1)
            for n in range(8) if vic[0x15] & (1 << n)]


def mux_sprites(mon, syms, marks=False):
    """The sprites the multicolour fight asks its multiplexer for (vs_* in
    src/fight/mux.s), all of them: the VIC's own eight registers hold
    whichever of them the raster had got to when the machine was stopped,
    which is no two runs the same. One is on while its y is not 0; all are
    multicolour. With `marks`, only those a text dump marks: not the
    members' skins (12-15, src/fight/fight.c's V_SKIN), which stand on the
    members, a line lower every other bob."""
    n = 16
    get = lambda name: mon.mem_get(syms[name], syms[name] + n - 1)
    x, xh, y, ptr, col = (get(k) for k in
                          ("vs_x", "vs_xh", "vs_y", "vs_ptr", "vs_col"))
    return [(x[i] | (xh[i] & 1) << 8, y[i], ptr[i], col[i], True, 1, 1)
            for i in range(12 if marks else n) if y[i]]


# The open world's engine (src/ow/smooth.s): sprites 1 and 2 are the
# viewport's rounded corners, whose pictures are these blocks, and the
# people are multiplexed over 3-6 (7 is the hero's skin: ow_skin()), so
# the VIC's registers hold whichever of them the raster had got to. What the engine asked for instead: the hero,
# the four corners and every person on the screen (sm_vx, sm_vxh, sm_vy).
OW_CORNER_BLOCKS = range(0xFC, 0x100)       # $7F00 in VIC bank 1
OW_CORNER_X = (31, 31 + 304 - 48)
OW_CORNER_Y = (54, 0xDC - 42, 246 - 42)     # top; bottom, with the window
                                            # and without


def ow_sprites(mon, syms, vic, pointers):
    hero = [sp for sp in hw_sprites(vic, pointers)[:1]
            if vic[0x15] & 1]
    def get(name, n=7):
        return mon.mem_get(syms[name], syms[name] + n - 1)
    rows = get("sm_rows", 1)[0]
    bottom = OW_CORNER_Y[1] if rows == 22 else OW_CORNER_Y[2]
    corners = [(x, y, OW_CORNER_BLOCKS[i * 2 + j], 0, False, 2, 2)
               for i, y in enumerate((OW_CORNER_Y[0], bottom))
               for j, x in enumerate(OW_CORNER_X)]
    if get("sm_sproff", 1)[0] or not vic[0x15] & 1:
        return hero + corners
    n = get("sm_npc_n", 1)[0]
    x, xh, y, ptr, col = (get(k) for k in ("sm_vx", "sm_vxh", "sm_vy",
                                           "sm_npc_ptr", "sm_npc_col"))
    return hero + corners + [(x[i] | (xh[i] & 1) << 8, y[i], ptr[i], col[i],
                              True, 1, 1) for i in range(min(n, 7)) if y[i]]


def ow_skin(vic, pointers):
    """The engine's sprite 7, the hero's skin (hi-res, over sprite 0 on
    foot): drawn by --shot, not marked in a dump, as the fight's are not."""
    if not vic[0x15] & 0x80:
        return []
    return [(vic[14] | (0x100 if vic[0x10] & 0x80 else 0), vic[15],
             pointers[7], vic[0x2E], False, 1, 1)]


def draw_sprites(px, size, margin, vic, sprites, fetch):
    """Overlay the sprites, the way the VIC would.

    Hi-res and multicolour, expanded or not, the last drawn first so
    the first ends up on top. Sprite-behind-background priority is ignored:
    q4k never sets it. `fetch(addr)` returns the sprite's 63 bytes, given its
    address in the VIC's bank.
    """
    for x, y, block, own, multi, wide, tall in reversed(sprites):
        colours = (None, PALETTE[vic[0x25] & 0x0F],
                   PALETTE[own & 0x0F], PALETTE[vic[0x26] & 0x0F])
        data = fetch(block * 64)
        # Screen column 0 is sprite X 24; row 0 is sprite Y 50.
        left = margin + x - 24
        top = margin + y - 50
        for row in range(21):
            bits = (data[row * 3] << 16) | (data[row * 3 + 1] << 8) | data[row * 3 + 2]
            for col in range(24):
                if multi:
                    pair = (bits >> (22 - (col & ~1))) & 3
                    colour = colours[pair]
                else:
                    colour = colours[2] if bits & (0x800000 >> col) else None
                if colour is None:
                    continue
                for dy in range(tall):
                    for dx in range(wide):
                        sx, sy = left + col * wide + dx, top + row * tall + dy
                        if 0 <= sx < size[0] and 0 <= sy < size[1]:
                            px[sx, sy] = colour


# What a sprite looks like in the text dump. Screen RAM does not hold the
# hero any more -- the VIC draws it over the square -- so without this the
# goldens would stop recording where the hero is standing.
SPRITE_MARK = "@"
OW_FONT = 0xA0          # the open world's text window: its letters' first code
OW_TEXT_ROW = 22        # and its first row (src/ow/smooth.s)
SPRITE_CODE = 0x100
NAME_CODE = 0x101       # a cell of a name drawn in Puyallup (ow_names())


# The party's names under the window's numbers (src/ow/stname.s): drawn
# into characters of their own, in Puyallup, so no screen code says what
# they are. ow_names() draws each member's name from the game block as
# stname.s does and, where the characters on screen are those pixels to the
# last, puts the name in the dump; where they are not, the cells stay codes,
# and a golden that had the name fails.
OWG_ADDR, OWG_COUNT, OW_ACTOR, OW_NAME = 0xCE35, 86, 21, 4
NAME_SLOT, NAME_H = 9, 12


def pf_glyphs():
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import mkgeosfont
    return mkgeosfont.geos_glyphs(mkgeosfont.geos_record(
        mkgeosfont.FONT if os.path.exists(mkgeosfont.FONT) else
        os.path.join(os.path.dirname(os.path.dirname(
            os.path.abspath(__file__))), mkgeosfont.FONT),
        mkgeosfont.POINT))[0]


def name_strip(name, gl):
    """A name (PETSCII) as stname.s draws it: nine columns of twelve lines."""
    strip = [[0] * NAME_H for _ in range(NAME_SLOT)]
    pen = 1
    for ch in name:
        if 0x20 <= ch <= 0x3F:
            a = ch
        elif 0x41 <= ch <= 0x5A:
            a = ch + 0x20
        elif 0xC1 <= ch <= 0xDA:
            a = ch - 0x80
        else:
            continue
        w, cols, _ = gl[a - 32]
        if pen + w >= NAME_SLOT * 8 + 2:
            break
        for k, col in enumerate(cols or []):
            x = pen + 8 * k
            if x >= NAME_SLOT * 8:
                break
            c, sh = x >> 3, x & 7
            for y in range(NAME_H):
                strip[c][y] |= col[y] >> sh
                if c + 1 < NAME_SLOT:
                    strip[c + 1][y] |= (col[y] << (8 - sh)) & 0xFF
        pen += w
    return strip


def ow_names(mon, screen, charset_base):
    """{(column, row): letter} for the names the window shows rightly."""
    block = mon.mem_get(OWG_ADDR, OWG_ADDR + OWG_COUNT)
    chars = mon.mem_get(charset_base, charset_base + 0x7FF)
    out, gl = {}, None
    for m in range(min(block[OWG_COUNT], 4)):
        x0 = 1 + NAME_SLOT * m
        cells = [(screen[23 * SCR_W + x0 + c], screen[24 * SCR_W + x0 + c])
                 for c in range(NAME_SLOT)]
        if any(a < OW_FONT or b != a + 1 or a & 1 for a, b in cells):
            continue            # (something said: the font's letters)
        raw = block[OW_ACTOR * m + OW_NAME:OW_ACTOR * m + OW_NAME + 9]
        name = bytes(raw).split(b"\0")[0][:8]
        gl = gl or pf_glyphs()
        want = name_strip(name, gl)
        got = [list(chars[a * 8:a * 8 + 8]) + list(chars[b * 8:b * 8 + 4])
               for a, b in cells]
        if got != want:
            continue
        text = to_text_name(name)
        for c in range(NAME_SLOT):
            out[(x0 + c, 23)] = text[c] if c < len(text) else " "
            out[(x0 + c, 24)] = " "
    return out


# The multicolour fight's names (src/fight/names.s): drawn as stname.s
# draws them, on the panel's rows 21 and 22, a member's nine columns from
# 1 + 10 * m; column k of the 36 is characters $E0 + 2k and the one after
# (k < 16), else $38 + 2k and the one after. The party is the fight's
# block's (include/q4k/fight.h), at its start.
FIGHT_PARTY, FIGHT_COUNT, FIGHT_NAME_ROW = 0x5803, 84, 21


def fight_names(mon, screen, charset_base):
    """{(column, row): letter} for the names the fight's panel shows rightly."""
    block = mon.mem_get(FIGHT_PARTY, FIGHT_PARTY + FIGHT_COUNT)
    chars = mon.mem_get(charset_base, charset_base + 0x7FF)
    out, gl = {}, None
    y = FIGHT_NAME_ROW
    for m in range(min(block[FIGHT_COUNT], 4)):
        x0 = 1 + 10 * m
        tops = [2 * k + (0xE0 if k < 16 else 0x38)
                for k in range(NAME_SLOT * m, NAME_SLOT * (m + 1))]
        cells = [(screen[y * SCR_W + x0 + c], screen[(y + 1) * SCR_W + x0 + c])
                 for c in range(NAME_SLOT)]
        if cells != [(a, a + 1) for a in tops]:
            continue
        raw = block[OW_ACTOR * m + OW_NAME:OW_ACTOR * m + OW_NAME + 9]
        name = bytes(raw).split(b"\0")[0][:8]
        gl = gl or pf_glyphs()
        want = name_strip(name, gl)
        got = [list(chars[a * 8:a * 8 + 8]) + list(chars[b * 8:b * 8 + 4])
               for a, b in cells]
        if got != want or any(any(chars[b * 8 + 4:b * 8 + 8])
                              for _, b in cells):
            continue            # (row 22's lines under the name are blank)
        text = to_text_name(name)
        for c in range(NAME_SLOT):
            out[(x0 + c, y)] = text[c] if c < len(text) else " "
            out[(x0 + c, y + 1)] = " "
    return out


def to_text_name(name):
    return "".join(chr(b + 0x20) if 0x41 <= b <= 0x5A else
                   chr(b - 0x80) if 0xC1 <= b <= 0xDA else chr(b)
                   for b in name)


def sprite_cells(sprites, fetch, square=False, skip=()):
    """The screen cell under the middle of each hi-res sprite's pixels, and
    of the 16 by 16 a multicolour one is drawn in (or every one, with
    `square`), doubled if it is: the figures of the multicolour fight and of
    the open world (tools/figures.py) shift their feet between two frames,
    so that the middle of their pixels is not always the same cell, and
    which of the two a dump catches is the harness's timing. Sprites whose
    block is in `skip` (the open world's corners) are not marked."""
    cells = set()
    for x, y, block, _, multi, wide, tall in sprites:
        if block in skip:
            continue
        if square or multi:
            cx = (x - 24 + 8 * wide) // 8
            cy = (y - 50 + 8 * tall - 1) // 8
            if 0 <= cx < SCR_W and 0 <= cy < SCR_H:
                cells.add((cx, cy))
            continue
        data = fetch(block * 64)
        lit = [(col, row) for row in range(21) for col in range(24)
               if data[row * 3 + col // 8] & (0x80 >> (col % 8))]
        if not lit:
            continue
        mid_x = (min(c for c, _ in lit) + max(c for c, _ in lit)) * wide // 2
        mid_y = (min(r for _, r in lit) + max(r for _, r in lit)) * tall // 2
        cx = (x + mid_x - 24) // 8
        cy = (y + mid_y - 50) // 8
        if 0 <= cx < SCR_W and 0 <= cy < SCR_H:
            cells.add((cx, cy))
    return cells


def grid(rows, render, gutter="", by_row=False):
    """by_row: render takes the row as well as the code."""
    width = len(render(0, 0) if by_row else render(0))
    out = ["    +" + "-" * (width * SCR_W) + "+"]
    for y, row in enumerate(rows):
        out.append("%3d |%s|" % (y, "".join(
            render(c, y) if by_row else render(c) for c in row)))
    out.append("    +" + "-" * (width * SCR_W) + "+")
    return "\n".join(out) + gutter


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("prg")
    ap.add_argument("--hex", action="store_true", help="raw screen codes")
    ap.add_argument("--color", action="store_true", help="colour RAM nybbles")
    ap.add_argument("--stage", type=int, default=1,
                    help="probe stage to wait for (default: 1)")
    ap.add_argument("--keys", metavar="STR",
                    help=r"type STR once the program is up, then wait for "
                         r"--stage. Escapes are interpreted, so \r is RETURN.")
    ap.add_argument("--then", action="append", metavar="STAGE:STR", default=[],
                    help="after the keys before it, wait for the probe to "
                         "reach STAGE, then type STR (escapes as --keys). "
                         "For keys a program would drop while it loads or "
                         "is busy: the fight waits at stage 3. In order, "
                         "after --keys")
    ap.add_argument("--key-timeout", type=float, default=15.0,
                    metavar="SECS",
                    help="how long a bufferful of --keys may wait to be "
                         "read (default: 15); longer for loads from the "
                         "emulated drive between programs")
    ap.add_argument("--ready", type=int, default=1,
                    help="stage meaning 'running and accepting input' (default: 1)")
    ap.add_argument("--raw", action="store_true",
                    help="ignore assets/tiles.txt and decode as plain PETSCII")
    ap.add_argument("--splash", choices=sorted(SPLASH_KEYS),
                    help="press this key at the smooth-scrolling "
                         "prototype's splash screen (f1 a new game, f3 the "
                         "saved one), before anything else")
    ap.add_argument("--reucache", action="store_true",
                    help="a 512K REU that starts with the open world's load "
                         "cache full (build/owcache.reu, tools/mkowcache.py), "
                         "never written back")
    ap.add_argument("--cpu-engine", action="store_true",
                    help="with --splash and an REU: the open world runs "
                         "OW-CPU, with the REU for its load cache only")
    ap.add_argument("--poke", action="append", metavar="SYM|$ADDR[+OFF]=VALUE",
                    default=[],
                    help="set a global by name (or a byte by address) once "
                         "the program is running")
    ap.add_argument("--lbl", metavar="FILE",
                    help="the label file for --poke and --peek, when the "
                         "program that runs is not the one started (the "
                         "smooth-scrolling prototype's bootstrap loads an "
                         "engine: build/ow-cpu.lbl or build/ow-reu.lbl)")
    ap.add_argument("--disk", metavar="D64",
                    help="attach a disk image as unit 8, for save and load")
    ap.add_argument("--copydisk", action="store_true",
                    help="with --disk: run on a copy of the image, thrown "
                         "away after, for a test that writes the disk (the "
                         "party's making saves the new game)")
    ap.add_argument("--fastdisk", action="store_true",
                    help="with --disk: no true drive emulation, VICE serves "
                         "the KERNAL's LOAD from the image (-trapdevice8)")
    ap.add_argument("--peek", action="append", metavar="SYM|$ADDR[+OFF][:WIDTH]",
                    default=[], help="print a global by name")
    ap.add_argument("--shot", metavar="PNG",
                    help="also render the screen to a PNG from emulated memory")
    ap.add_argument("--vicshot", metavar="PNG",
                    help="also save VICE's own picture of the last frame "
                         "(the real raster: splits and all)")
    ap.add_argument("--mux", metavar="LBL",
                    help="show the sprites the multicolour fight asks its "
                         "multiplexer for, from its label file "
                         "(build/fight.lbl), not the eight the VIC has; and "
                         "its text rows on black")
    ap.add_argument("--settle", type=float, metavar="SECS",
                    help="after typing, let the machine run this long, then dump")
    ap.add_argument("--expect", metavar="TXT",
                    help="with --settle: stop settling as soon as the dump "
                         "is this file (a golden), twice running a second "
                         "apart; else settle the whole time. Then dump")
    ap.add_argument("--until", action="append", metavar="REGEX", default=[],
                    help="with --settle: stop settling once the dump "
                         "matches every REGEX (twice running)")
    ap.add_argument("--until-peek", action="append",
                    metavar="SYM|$ADDR[+OFF][:WIDTH]=VALUE", default=[],
                    help="with --settle: stop settling once every such "
                         "value is what it says (twice running)")
    ap.add_argument("--timeout", type=float, default=60.0)
    ap.add_argument("--vice", action="append", metavar="ARG", default=[],
                    help="pass ARG to x64sc as well, e.g. --vice=-reu "
                         "--vice=-ntsc (one argument each)")
    args = ap.parse_args()
    if args.keys:
        # So a shell can pass "look\r" without needing $'...' quoting.
        args.keys = args.keys.encode("latin-1", "replace").decode("unicode_escape")
    then = []
    for spec in args.then:
        stage, _, text = spec.partition(":")
        then.append((int(stage, 0), text.encode("latin-1", "replace")
                     .decode("unicode_escape")))

    if args.reucache:
        args.vice += ["-reu", "-reusize", "512", "-reuimage",
                      os.path.join(os.path.dirname(os.path.dirname(
                          os.path.abspath(__file__))), "build", "owcache.reu"),
                      "+reuimagerw"]
    copy = None
    if args.disk and args.copydisk:
        import shutil
        import tempfile
        fd, copy = tempfile.mkstemp(suffix=os.path.splitext(args.disk)[1],
                                    prefix="q4kdisk.")
        os.close(fd)
        shutil.copyfile(args.disk, copy)
        args.disk = copy
    port = free_port()
    vice = launch(args.prg, port, args.disk, args.vice, args.fastdisk)
    sock = None
    try:
        sock = connect(port)
        mon = Monitor(sock)
        mon.resume()   # connecting drops VICE into the monitor; let it boot
        if args.splash:
            press_splash(mon, args.splash, args.timeout, args.cpu_engine)
        stage = wait_for_stage(mon, args.ready, args.timeout)
        if args.poke:
            apply_pokes(mon, load_symbols(args.prg, args.lbl), args.poke)

        if args.keys:
            mon.resume()
            mon.type_keys(args.keys, args.key_timeout)
        for at, text in then:
            # (Left stopped by the wait: typed before it runs on.)
            wait_for_stage(mon, at, args.timeout)
            mon.type_keys(text, args.key_timeout)
        legend = {} if args.raw else load_tile_legend()
        if args.settle:
            mon.resume()
            settle(mon, args, legend)
        elif args.stage > args.ready:
            stage = wait_for_stage(mon, args.stage, args.timeout)
        st = read_state(mon, args)
        if args.peek:
            syms = load_symbols(args.prg, args.lbl)
            if args.mux:
                syms = dict(load_symbols(args.prg, args.mux), **syms)
            report_peeks(mon, syms, args.peek)
        if args.vicshot:
            from PIL import Image
            mon.resume()            # a frame or two drawn since the last stop
            time.sleep(0.1)
            w, h, pixels = mon.display()
            img = Image.new("RGB", (w, h))
            img.putdata([PALETTE[p & 0x0F] for p in pixels])
            img.save(args.vicshot)
            print("screendump: wrote %s" % args.vicshot, file=sys.stderr)
        if args.shot:
            if st["rom_charset"]:
                print("screendump: charset is in ROM; --shot needs a RAM "
                      "charset", file=sys.stderr)
            else:
                cb = st["charset_base"]
                charset = mon.mem_get(cb, cb + 0x7FF)
                render_png(args.shot, st["screen"], st["colors"], charset,
                           st["vic"][0x20], st["vic"][0x21],
                           sprites=(st["sprites"],
                                    st["sprite_data"].__getitem__),
                           vic=st["vic"],
                           text_from=19 if args.mux else SCR_H)
                print("screendump: wrote %s" % args.shot, file=sys.stderr)
        mon.quit()
    finally:
        if sock:
            sock.close()
        try:
            vice.wait(timeout=5)
        except subprocess.TimeoutExpired:
            vice.kill()
            vice.wait()
        if copy:
            os.remove(copy)

    scratch = st["scratch"]
    print("probe: stage=%d counter=%d scratch=%s | charset=%s"
          % (stage, scratch[3], " ".join("%02x" % b for b in scratch[4:20]),
             "$%04X %s" % (st["charset_base"],
                           "lowercase" if st["lowercase"] else "uppercase")),
          file=sys.stderr)
    print(render_text(st, args, legend))


# How often --settle looks at the machine for --expect and --until, in
# seconds of wall clock (each look stops it for a moment).
SETTLE_POLL = 1.0


def settle(mon, args, legend):
    """Let the machine run for --settle seconds of wall clock, or less: with
    --expect, --until or --until-peek, until what they ask for has held on
    two looks in a row. A screen that is still on its way somewhere can
    look done for an instant; twice, a second apart, it is done. Under warp
    a second is a long while for the machine."""
    deadline = time.time() + args.settle
    want = None
    if args.expect:
        with open(args.expect) as f:
            want = f.read().rstrip("\n")
    until = [re.compile(r, re.M) for r in args.until]
    peeks = []
    if args.until_peek:
        syms = load_symbols(args.prg, args.lbl)
        for spec in args.until_peek:
            what, _, value = spec.rpartition("=")
            peeks.append((what, int(value, 0)))
    if want is None and not until and not peeks:
        time.sleep(args.settle)
        return
    held = 0
    while True:
        left = deadline - time.time()
        if left <= 0:
            return
        time.sleep(min(SETTLE_POLL, left))
        done = all(peek_value(mon, syms, w) == v for w, v in peeks)
        if done and (want is not None or until):
            text = render_text(read_state(mon, args), args, legend)
            done = (want is None or text.rstrip("\n") == want) \
                and all(r.search(text) for r in until)
        mon.resume()
        held = held + 1 if done else 0
        if held >= 2:
            print("screendump: settled in %.0fs of %gs"
                  % (args.settle - (deadline - time.time()), args.settle),
                  file=sys.stderr)
            return


def read_state(mon, args):
    """What the dump is drawn from: the screen the VIC shows, colour RAM,
    the sprites and the probe page. Leaves the machine stopped."""
    # Which 16K the VIC sees ($DD00 bits 1-0, inverted) and where in
    # it the screen is ($D018 bits 7-4). The game keeps bank 0 and
    # $0400; the smooth-scrolling prototype does not.
    bank = (3 - (mon.mem_get(0xDD00, 0xDD00)[0] & 3)) * 0x4000
    d018 = mon.mem_get(VIC_ADDR, VIC_ADDR)[0]
    screen_at = bank + (d018 >> 4) * 0x400
    # $D018 bits 3-1 select the charset base. $1000 is the uppercase ROM
    # set; $1800 is the lowercase one. Anything else is a RAM charset,
    # and q4k's is a copy of the lowercase set with tiles patched over it.
    charset_base = (d018 & 0x0E) << 10
    bitmap = mon.mem_get(0xD011, 0xD011)[0] & 0x20
    if bitmap:
        # A bitmap: what has text is drawn from the text screen, which is
        # the KERNAL's ($0288), in the program's own lowercase charset
        # (src/lib/scrbm.s): the shops, the inns, the talks. That is what
        # is dumped.
        bank = 0
        screen_at = mon.mem_get(0x0288, 0x0288)[0] << 8
        charset_base = 0x3800
    screen = mon.mem_get(screen_at, screen_at + SCR_W * SCR_H - 1)
    lowercase = charset_base != 0x1000
    rom_charset = bank in (0, 0x8000) and charset_base in (0x1000, 0x1800)
    charset_base += bank
    colors = mon.mem_get(COLOR_RAM, COLOR_RAM + SCR_W * SCR_H - 1)
    scratch = mon.mem_get(PROBE, PROBE + 19)
    vic = mon.mem_get(0xD000, 0xD02E)
    pointers = mon.mem_get(screen_at + 0x3F8, screen_at + 0x3FF)
    ow_engine = bank == 0x4000 and not args.mux and not bitmap
    syms = load_symbols(args.prg, args.lbl) if ow_engine and args.lbl else {}
    if args.mux:
        syms = load_symbols(args.prg, args.mux)
        sprites = mux_sprites(mon, syms)
        marked = mux_sprites(mon, syms, marks=True)
    elif "sm_vy" in syms:
        marked = ow_sprites(mon, syms, vic, pointers)
        sprites = marked + ow_skin(vic, pointers)
    else:
        sprites = marked = hw_sprites(vic, pointers)
    sprite_data = {p * 64: mon.mem_get(bank + p * 64, bank + p * 64 + 62)
                   for p in {sp[2] for sp in sprites}}
    names = (ow_names(mon, screen, charset_base) if ow_engine else
             fight_names(mon, screen, charset_base) if args.mux else {})
    return dict(names=names,
        screen=screen, colors=colors, lowercase=lowercase,
        rom_charset=rom_charset, charset_base=charset_base,
        scratch=scratch, vic=vic, sprites=sprites, sprite_data=sprite_data,
        marked=marked,
        # The open world's engine is the one thing in VIC bank 1 with a
        # text window (the fight module's is bank 1 too, but --mux).
        ow_engine=ow_engine)


def render_text(st, args, legend):
    """The dump as it is printed: what a golden holds."""
    screen = st["screen"]
    rows = [screen[y * SCR_W : (y + 1) * SCR_W] for y in range(SCR_H)]
    if args.hex:
        out = [grid(rows, lambda c: "%02x" % c)]
    else:
        # A sprite goes in as a code no byte can hold, so it cannot be
        # mistaken for anything the charset draws.
        if not args.raw:
            rows = [list(row) for row in rows]
            for cx, cy in sprite_cells(st["marked"],
                                       st["sprite_data"].__getitem__,
                                       bool(args.mux),
                                       OW_CORNER_BLOCKS if st["ow_engine"]
                                       else ()):
                rows[cy][cx] = SPRITE_CODE
            for (cx, cy), ch in st["names"].items():
                rows[cy][cx] = (NAME_CODE, ch)
        # The open world's engine: rows 22-23 are its text window (smooth.s),
        # whose letters are screen codes from OW_FONT. As text, not tiles.
        def cell(c, y):
            if isinstance(c, tuple):
                return c[1]
            if c == SPRITE_CODE:
                return SPRITE_MARK
            if st["ow_engine"] and y >= OW_TEXT_ROW and c >= OW_FONT:
                return to_text(c - OW_FONT, True)
            return to_text(c, st["lowercase"], legend)
        out = [grid(rows, cell, by_row=True)]

    if args.color:
        colors = st["colors"]
        crows = [colors[y * SCR_W : (y + 1) * SCR_W] for y in range(SCR_H)]
        out += ["", grid(crows, lambda c: "%x" % (c & 0x0F))]
    return "\n".join(out)


if __name__ == "__main__":
    sys.exit(main())
