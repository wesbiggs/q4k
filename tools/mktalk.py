#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""assets/talk.txt + assets/hints.json -> the offline build's dialogue files.

    tools/mktalk.py OUTDIR ROOM

writes OUTDIR/0 .. OUTDIR/8, one per NPC (NPC_* in town_data.h),
OUTDIR/9 .. OUTDIR/11, the rumours of each inn (inn_ids[] in town_data.c, then
every inn the town generator makes), and from TALK_FOES (q4k/dialog.h) on,
what the keepers and Maldrath say the first time the party meets them
(FOES, in the order of the dungeons and then Maldrath: owtown.c's meet();
they give nothing), and then TALK_VILLAGER, what any villager without a
name of their own says ([npc villager]; src/owtalk.c gives them a name).
The Makefile puts them on the open world's d81 under
those names, and src/lib/talk.c loads one into the talk's buffer
(src/lib/talkbuf.s) when it is needed. Each is a PRG whose load address is
ignored, then entries of

    flags            0 a greeting or a rumour, 1 a topic; | 0x02: it has
                     topics under it, | 0x04: back, | 0x08: home (a label
                     and an empty text), | 0x10: gossip (its answer is one
                     of the topics under it, never a menu: each a rumour,
                     with an empty label), | 0x40: ends (the talk is over
                     once it is said), | 0x80: give
    lo << 4 | hi     the quest stages it fits, inclusive
    parent           topics only: the number of the topic it is under (the
                     topics are numbered from 0 in the file's order), or
                     0xFF at the top
    condition        topics only: 0xFF none; a topic's number, shown once
                     that topic has been asked in this talk; | 0x80, shown
                     until then
    label, NUL       topics only
    text, NUL        ASCII

and a 0xFF where the next flags would be. Every file must fit in ROOM bytes,
the talk's buffer (TALK_SIZE in the Makefile): anything longer would load
over whatever follows the talk's engine.

A person's text may name where a place lies, as {crown} and the like
(PLACES below): each is packed as one byte, 1 + its index in PLACES, which
owtalk writes out where it lies from the town the talk is in, in the buffer
itself, before anything is said (src/ow/talkway.c). So a file that has any
must still fit once each has become the longest way there can be (WAY_MAX
letters, "far across the sea to the northwest"), and so must the line it is
in. The keepers and Maldrath (owtown's talk) and the inns' rumours have none.

    tools/mktalk.py --check FILE

reads FILE as it reads assets/talk.txt, checks every section and packs it,
and writes nothing (tests/talk/branches.txt, which `make` checks).
"""

import json
import os
import re
import sys

TALK = "assets/talk.txt"
HINTS = "assets/hints.json"
TOWN_H = "include/q4k/town_data.h"
TOWN_C = "src/lib/town_data.c"
DIALOG_H = "include/q4k/dialog.h"
FOES = ["gaoler", "drowned", "warden", "maldrath"]

LAST_STAGE = 12      # Q_REWARDED
HOST_LAST = 11       # the host was sent 11 for 12, so its 11 means 11-12 here
MAX_TOPICS = 9       # keys 1-9; RUN/STOP leaves
MAX_DEPTH = 4        # talk.c's MAX_DEEP: lines under topics, at most ">>>>"
MAX_NUMBERED = 64    # a condition's topic number is six bits
MAX_LABEL = 16       # two columns of 20: digit, space, label, gap
MAX_TEXT = 200       # about six rows of the transcript's twelve
PROC_INN = "wayside" # every inn town_gen makes; inn.c's proc_inn_id
# The places a line can say the way to, {NAME}: the order is
# src/ow/talkway.c's (home's four places, isle.h's order; its four ports,
# Kingsport first; then the four continents' story places, by slot).
PLACES = ["millford", "castle", "crown", "lair",
          "kingsport", "fairweather", "fishcote", "cliffhaven",
          "wardlow", "stair", "ashcombe", "blackpit"]
WAY_MAX = len("far across the sea to the northwest")

GREET, TOPIC, KIDS, BACK, HOME, GOSSIP, ENDS, GIVE, END = \
    0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x40, 0x80, 0xFF
VILLAGER = "villager" # [npc villager]: every villager, file TALK_VILLAGER
NONE, NOT = 0xFF, 0x80


def die(where, msg):
    sys.exit("%s: %s" % (where, msg))


def npc_numbers():
    """{id: NPC_* number}, as tools/mktowns.py numbered them."""
    return {n.lower(): int(v) for n, v in
            re.findall(r"#define\s+NPC_(\w+)\s+(\d+)", open(TOWN_H).read())}


def inn_ids():
    """inn_ids[]'s names, string literals or the static strings
    mktowns.py names them by (id_plough), then the generated inns'."""
    src = open(TOWN_C).read()
    m = re.search(r"inn_ids\[[^]]*\]\s*=\s*\{([^}]*)\}", src)
    if not m:
        die(TOWN_C, "no inn_ids")
    strs = dict(re.findall(r'char\s+(\w+)\[\]\s*=\s*"([^"]*)"', src))
    ids = []
    for item in re.findall(r'"[^"]*"|\w+', m.group(1)):
        if item.startswith('"'):
            ids.append(item[1:-1])
        elif item in strs:
            ids.append(strs[item])
        else:
            die(TOWN_C, "inn_ids names %s, which is not a string here" % item)
    n = re.search(r"#define\s+NUM_INNS\s+(\d+)", open(TOWN_H).read())
    if not n or int(n.group(1)) != len(ids):
        die(TOWN_C, "inn_ids has %d inns, NUM_INNS says %s"
            % (len(ids), n.group(1) if n else "nothing"))
    return ids + [PROC_INN]


def stages(spec, where):
    if spec == "*":
        return 0, LAST_STAGE
    m = re.fullmatch(r"(\d+)(?:-(\d+))?", spec)
    if not m:
        die(where, "bad stages %r" % spec)
    lo = int(m.group(1))
    hi = int(m.group(2) or lo)
    if not lo <= hi <= LAST_STAGE:
        die(where, "stages %r out of 0-%d" % (spec, LAST_STAGE))
    return lo, hi


def ways(text, where):
    """The places a text names the way to, {NAME}, in order."""
    found = re.findall(r"\{(\w*)\}", text)
    for name in found:
        if name not in PLACES:
            die(where, "{%s} is no place (%s)" % (name, ", ".join(PLACES)))
    rest = re.sub(r"\{\w*\}", "", text)
    if "{" in rest or "}" in rest:
        die(where, "a brace that names no place")
    return found


def check_text(text, where, limit):
    if not text:
        die(where, "nothing said")
    bad = [c for c in text if not " " <= c <= "~"]
    if bad:
        die(where, "not plain ASCII: %r" % "".join(bad))
    n = ways(text, where)
    size = len(re.sub(r"\{\w*\}", "", text)) + WAY_MAX * len(n)
    if size > limit:
        die(where, "%d characters%s, the most is %d"
            % (size, " with the longest ways" if n else "", limit))


def encode(text):
    """A text as the file has it: each {NAME} one byte."""
    return re.sub(r"\{(\w+)\}", lambda m: chr(1 + PLACES.index(m.group(1))),
                  text).encode("ascii")


def way_count(entries):
    return sum(len(ways(e.text, e.where)) for e in entries if e.text)


class Entry:
    """A line of talk.txt, or a rumour."""

    def __init__(self, flags, lo, hi, label, text, where, depth=0):
        self.flags, self.lo, self.hi = flags, lo, hi
        self.label, self.text, self.where = label, text, where
        self.depth = depth
        self.name = None        # `#name`: what a condition calls it
        self.cond = None        # (name, shown until it is asked)
        self.parent = None      # the topic it is under, an Entry
        self.num = None         # its number among the file's topics

    def is_topic(self):
        return bool(self.flags & TOPIC)

    def is_rumour(self):
        """A rumour under a gossip topic: never in a menu."""
        return self.parent is not None and bool(self.parent.flags & GOSSIP)


def parse_talk(path=TALK):
    """{npc: [Entry]}, each section's topics numbered, parented and their
    conditions resolved."""
    npcs = {}
    cur = None
    last = None
    under = []                  # under[d]: the last topic at depth d
    for n, raw in enumerate(open(path), 1):
        where = "%s:%d" % (path, n)
        line = raw.rstrip("\n")
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if line[0] in " \t":
            if last is None or last.text is None:
                die(where, "continues nothing")
            last.text += " " + line.strip()
            continue
        m = re.fullmatch(r"\[npc (\w+)\].*", line)
        if m:
            cur = m.group(1)
            if cur in npcs:
                die(where, "npc %s twice" % cur)
            npcs[cur] = []
            last = None
            under = []
            continue
        if cur is None:
            die(where, "before any [npc ID]")
        depth = len(line) - len(line.lstrip(">"))
        line = line[depth:]
        fields = [f.strip() for f in line.split("|")]
        head = fields[0].split()
        kind = head[0] if head else ""
        if kind not in ("greet", "topic", "back", "home", "rumour"):
            die(where, "expected greet, topic, rumour, back or home")
        rest = head[1:]
        spec = "*"
        if rest and re.fullmatch(r"\*|\d+(-\d+)?", rest[0]):
            spec = rest.pop(0)
        elif kind in ("greet", "topic", "rumour"):
            die(where, "%s needs its STAGES" % kind)
        marks, name, cond = [], None, None
        while rest:
            word = rest.pop(0)
            if word in ("give", "ends", "gossip") and kind == "topic" \
                    and word not in marks:
                marks.append(word)
            elif word == "give" and kind == "greet" and word not in marks:
                marks.append(word)
            elif word.startswith("#") and kind == "topic" and name is None \
                    and re.fullmatch(r"#\w+", word):
                name = word[1:]
            elif word == "if" and kind != "greet" and cond is None and rest \
                    and re.fullmatch(r"!?\w+", rest[0]):
                word = rest.pop(0)
                cond = (word.lstrip("!"), word.startswith("!"))
            else:
                die(where, "expected greet STAGES [give] | TEXT, "
                    "topic STAGES [give] [ends] [gossip] [#NAME] [if [!]NAME] "
                    "| LABEL | TEXT, rumour STAGES | TEXT, "
                    "or back|home [STAGES] [if [!]NAME] | LABEL")
        want = {"greet": 2, "topic": 3, "back": 2, "home": 2, "rumour": 2}[kind]
        if len(fields) != want:
            die(where, "%s takes %d fields" % (kind, want))
        lo, hi = stages(spec, where)
        if kind == "greet":
            if depth:
                die(where, "a greeting is said before any topic: no >")
            e = Entry(GREET | (GIVE if marks else 0), lo, hi, None,
                      fields[1], where)
        elif kind == "rumour":
            if not depth or depth > len(under) \
                    or not under[depth - 1].flags & GOSSIP:
                die(where, "a rumour goes under a gossip topic, one > down")
            e = Entry(TOPIC, lo, hi, "", fields[1], where, depth)
            del under[depth:]
            e.parent = under[depth - 1]
        else:
            if depth > MAX_DEPTH:
                die(where, "%d deep, the most is %d" % (depth, MAX_DEPTH))
            if depth > len(under):
                die(where, "no topic above it to be under")
            if kind != "topic" and not depth:
                die(where, "%s at the top goes nowhere" % kind)
            flags = TOPIC
            if kind == "topic":
                flags |= (GIVE if "give" in marks else 0) \
                    | (ENDS if "ends" in marks else 0) \
                    | (GOSSIP if "gossip" in marks else 0)
                if "gossip" in marks and depth == MAX_DEPTH:
                    die(where, "a gossip topic's rumours would be %d deep"
                        % (depth + 1))
                text = fields[2]
                if "gossip" in marks and text:
                    die(where, "a gossip topic answers with a rumour, "
                        "so its text is empty")
            else:
                flags |= BACK if kind == "back" else HOME
                text = None
            e = Entry(flags, lo, hi, fields[1], text, where, depth)
            e.name, e.cond = name, cond
            del under[depth:]
            if depth:
                e.parent = under[depth - 1]
                if e.parent.flags & GOSSIP:
                    die(where, "only rumours go under a gossip topic")
                e.parent.flags |= KIDS
            if kind == "topic":
                under.append(e)
        last = e
        npcs[cur].append(e)
    for npc, entries in npcs.items():
        number(entries, npc)
    return npcs


def number(entries, npc):
    """Number the topics and turn the conditions' names into numbers."""
    names = {}
    topics = [e for e in entries if e.is_topic()]
    if len(topics) > MAX_NUMBERED:
        die(npc, "%d topics, the most is %d" % (len(topics), MAX_NUMBERED))
    for i, e in enumerate(topics):
        e.num = i
        if e.name is not None:
            if e.name in names:
                die(e.where, "#%s twice in [npc %s]" % (e.name, npc))
            names[e.name] = e
    for e in topics:
        if e.cond is not None and e.cond[0] not in names:
            die(e.where, "if %s: no topic in [npc %s] is #%s"
                % (e.cond[0], npc, e.cond[0]))
        if e.flags & KIDS and e.flags & ENDS:
            die(e.where, "ends the talk, so the topics under it are never shown")
    return names


def parse_hints(path=HINTS):
    """{inn: [(GREET, lo, hi, None, text, where)]}"""
    inns = inn_ids()
    out = {i: [] for i in range(len(inns))}
    for k, h in enumerate(json.load(open(path))["hints"]):
        where = "%s: hint %d" % (path, k)
        st = sorted(h.get("stages", range(LAST_STAGE + 1)))
        if st != list(range(st[0], st[-1] + 1)):
            die(where, "stages %s are not one run" % st)
        lo, hi = st[0], st[-1]
        if hi == HOST_LAST:
            hi = LAST_STAGE
        for i, inn in enumerate(inns):
            if inn in h.get("inns", [inn]):
                out[i].append(Entry(GREET, lo, hi, None, h["text"], where))
    return out


def exclusive(a, b):
    """Whether two topics are never shown together: one shown once a topic
    is asked, the other until then."""
    return a.cond is not None and b.cond is not None \
        and a.cond[0] == b.cond[0] and a.cond[1] != b.cond[1]


def check(entries, name, rumours):
    for e in entries:
        if e.text is not None and not e.flags & GOSSIP:
            check_text(e.text, e.where, MAX_TEXT)
        if e.label is not None and not e.is_rumour():
            check_text(e.label, e.where, MAX_LABEL)
    for s in range(LAST_STAGE + 1):
        fit = [e for e in entries if e.lo <= s <= e.hi]
        if not any(not e.is_topic() for e in fit):
            die(name, "nothing to %s at stage %d"
                % ("say" if rumours else "greet with", s))
        menus = {}
        for e in fit:
            if e.flags & GOSSIP and not any(
                    r.parent is e for r in fit if r.is_rumour()):
                die(e.where, "no rumour under it fits stage %d" % s)
            if e.is_topic() and not e.is_rumour():
                menus.setdefault(e.parent, []).append(e)
        for parent, topics in menus.items():
            where = "the top" if parent is None else parent.where
            # The most a menu can show: what has no condition, and for each
            # name, whichever of its two sides has more.
            most = len([e for e in topics if e.cond is None])
            for n in set(e.cond[0] for e in topics if e.cond is not None):
                most += max(len([e for e in topics if e.cond == (n, False)]),
                            len([e for e in topics if e.cond == (n, True)]))
            if most > MAX_TOPICS:
                die(name, "%d topics under %s at stage %d, the most is %d"
                    % (most, where, s, MAX_TOPICS))
            for i, a in enumerate(topics):
                for b in topics[i + 1:]:
                    if a.label == b.label and not exclusive(a, b):
                        die(name, "%r twice under %s at stage %d"
                            % (a.label, where, s))


def pack(entries):
    out = bytearray([0x00, 0x40])        # load address, which LOAD ignores
    for e in entries:
        out += bytes([e.flags, e.lo << 4 | e.hi])
        if e.is_topic():
            out.append(NONE if e.parent is None else e.parent.num)
            if e.cond is None:
                out.append(NONE)
            else:
                n, until = e.cond
                num = [t for t in entries if t.name == n][0].num
                out.append(num | (NOT if until else 0))
            if ways(e.label, e.where):
                die(e.where, "a label names no way")
            out += e.label.encode("ascii") + b"\0"
        out += encode(e.text or "") + b"\0"
    out.append(END)
    return out


def check_only(path):
    """--check: every section of a file like talk.txt checked and packed."""
    for npc, entries in parse_talk(path).items():
        check(entries, npc, False)
        size = len(pack(entries)) - 2 + way_count(entries) * (WAY_MAX - 1)
        print("talk %-8s %4d bytes" % (npc, size))


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "--check":
        check_only(sys.argv[2])
        return
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    outdir = sys.argv[1]
    room = int(sys.argv[2], 0)
    os.makedirs(outdir, exist_ok=True)

    npcs = parse_talk()
    nums = npc_numbers()
    count = len(nums)
    people = sorted(n for n in npcs if n not in FOES and n != VILLAGER)
    if people != sorted(nums):
        die(TALK, "has npcs %s, the towns have %s"
            % (", ".join(people), ", ".join(sorted(nums))))
    files = {nums[n]: (npcs[n], n, False) for n in people}
    inns = parse_hints()
    for i, hints in inns.items():
        if way_count(hints):
            die(HINTS, "a rumour names a way, but owtown, where the inns "
                "are, has no room to work one out")
        files[count + i] = (hints, "inn %d" % i, True)
    first = count + len(inns)
    m = re.search(r"#define\s+TALK_FOES\s+(\d+)", open(DIALOG_H).read())
    if not m or int(m.group(1)) != first:
        die(DIALOG_H, "TALK_FOES should be %d, after the inns" % first)
    for i, n in enumerate(FOES):
        if n not in npcs:
            die(TALK, "has no [npc %s]" % n)
        if any(e.flags & GIVE for e in npcs[n]):
            die(n, "gives, but a fight follows its talk (owtown.c's no_gift)")
        if way_count(npcs[n]):
            die(n, "names a way, but owtown, where it talks, has no room to "
                "work one out")
        files[first + i] = (npcs[n], n, False)
    m = re.search(r"#define\s+TALK_VILLAGER\s+(\d+)", open(DIALOG_H).read())
    if not m or int(m.group(1)) != first + len(FOES):
        die(DIALOG_H, "TALK_VILLAGER should be %d, after the foes"
            % (first + len(FOES)))
    if VILLAGER not in npcs:
        die(TALK, "has no [npc %s]" % VILLAGER)
    if any(e.flags & GIVE for e in npcs[VILLAGER]):
        die(VILLAGER, "gives, and owtalk.c's gift knows no villager")
    files[first + len(FOES)] = (npcs[VILLAGER], VILLAGER, False)

    for num, (entries, name, rumours) in sorted(files.items()):
        check(entries, name, rumours)
        data = pack(entries)
        size = len(data) - 2 + way_count(entries) * (WAY_MAX - 1)
        if size > room:
            die(name, "%d bytes%s, the buffer holds %d"
                % (size, " with the longest ways" if way_count(entries)
                   else "", room))
        with open(os.path.join(outdir, str(num)), "wb") as f:
            f.write(data)
        print("talk %-3s %-7s %4d bytes (%d free)" % (num, name, size, room - size))


if __name__ == "__main__":
    main()
