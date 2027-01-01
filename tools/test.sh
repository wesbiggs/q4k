#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Regression tests: run each case headlessly and compare the C64 screen
# against a golden text dump. Refresh goldens with tools/test.sh --bless,
# and only after reading the diff.
#
# A golden case is tests/golden/<name>.txt plus an optional <name>.cmd
# holding the screendump arguments. With no .cmd, the case just runs
# dist/<name>.prg. The rest are units of their own, below.
#
#   tools/test.sh [--bless] [-j N] [--group G] [NAME...]
#
# Every unit is its own VICE (or none), so they run side by side, N at a
# time (-j, default the number of CPUs; -j 1 for one after another). Each
# prints its result when it ends, with how long it took; a summary of the
# slowest and of any failures comes last. --group runs one half (goldens or
# cases: group_of() below), which is how CI splits the suite over two
# machines; NAMEs run just those units; --list prints them.
# A unit that cannot run for want of what make builds is a SKIP, and fails
# the run like a FAIL.
set -eu
cd "$(dirname "$0")/.."
self=tools/test.sh

bless=0
jobs=
group=
one=
list=0
names=
while [ $# -gt 0 ]; do
    case $1 in
        --bless) bless=1 ;;
        -j) jobs=$2; shift ;;
        -j*) jobs=${1#-j} ;;
        --group) group=$2; shift ;;
        --one) one=$2; shift ;;
        --list) list=1 ;;
        -*) echo "test.sh: unknown option $1" >&2; exit 2 ;;
        *) names="$names $1" ;;
    esac
    shift
done
[ -n "$jobs" ] || jobs=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)

# --- reporting ----------------------------------------------------------------

t0=$(date +%s)

# result PASS|FAIL|SKIP|BLESS <name> [why]: one line, with the seconds since
# the unit started.
result() {
    printf '%-5s %s  [%ss]%s\n' "$1" "$2" $(($(date +%s) - t0)) "${3:+  ($3)}"
}

# compare <name> <golden> <screendump command...>
#
# The golden goes in as --expect too, so a --settle ends as soon as the
# screen is the golden (screendump.py's settle()): a case that passes takes
# as long as it needs, one that fails the whole --settle. Not when blessing,
# which wants the screen at the end of the settle.
compare() {
    name=$1
    golden=$2
    shift 2
    [ "$bless" = 1 ] || set -- "$@" --expect "$golden"

    # Capture the failure rather than letting `set -e` abort the whole run:
    # one case that will not boot should be one FAIL, not silence.
    errs=$(mktemp)
    if ! actual=$("$@" 2>"$errs"); then
        result FAIL "$name" "did not complete"
        tail -n 5 "$errs"       # (why: the harness's last words)
        rm -f "$errs"
        return
    fi
    rm -f "$errs"

    if [ "$bless" = 1 ]; then
        printf '%s\n' "$actual" > "$golden"
        result BLESS "$name"
    elif [ "$actual" = "$(cat "$golden" 2>/dev/null)" ]; then
        result PASS "$name"
    else
        result FAIL "$name"
        printf '%s\n' "$actual" | diff -u "$golden" - || true
    fi
}

# --- the units ----------------------------------------------------------------

# A golden: tests/golden/<name>.txt, with the arguments in <name>.cmd.
u_golden() {
    name=$1
    golden=tests/golden/$name.txt
    if [ -f "tests/golden/$name.cmd" ]; then
        # shellcheck disable=SC2046
        set -- $(cat "tests/golden/$name.cmd")
    else
        set -- "dist/$name.prg"
    fi
    [ -f "$1" ] || { result SKIP "$name" "no $1 -- run make"; return; }
    compare "$name" "$golden" tools/screendump.py "$@"
}

# Old saves brought up to this version (tools/owsaveconv.py), checked
# against the disk's save taken back by hand (tools/checksaveconv.py):
# every change to the game block adds a step there, and none is played.
u_saveconv() {
    [ -f dist/ow-save.prg ] || { result SKIP saveconv "no dist/ow-save.prg"; return; }
    out=$(mktemp)
    if tools/checksaveconv.py dist/ow-save.prg >"$out" 2>&1; then
        result PASS saveconv
    else
        result FAIL saveconv
        cat "$out"
    fi
    rm -f "$out"
}

# Cheap and worth doing first: a hand-edited town can wall a person or a
# chest in, and no screen test would ever notice.
u_checkmap() {
    if tools/checkmap.py >/dev/null 2>&1; then
        result PASS checkmap
    else
        result FAIL checkmap
        tools/checkmap.py || true
    fi
}

# The continents are generated, so no screen test would notice a square a
# mountain had cut off from the landing -- only searching every one does. The
# model of the generator is searched over every game seed and compass point,
# then the C64's own continents are held up against the model's.
u_checkisle() {
    [ -f dist/isletest.prg ] || { result SKIP checkisle "no dist/isletest.prg"; return; }
    # Its output is kept rather than the check run again on a failure: a
    # second run is two minutes more, and one that passes hides why the
    # first did not.
    out=$(mktemp)
    if tools/checkisle.py --machine-seeds 16 >"$out" 2>&1; then
        result PASS checkisle
    else
        result FAIL checkisle
        cat "$out"
    fi
    rm -f "$out"
}

# The open world's roads on home (src/lib/ow_roads.s) are laid by the
# bootstrap, and only a few of their squares are ever on a golden's screen:
# the model (tools/roadref.py) is searched over every seed for a place left
# out or a road on a mountain or water, then the C64's home, roads and all,
# is held up against the model's for the quick start and seed 198 (where a
# way back once went into the place it came from).
u_ow_roads() {
    if tools/roadref.py --check 256 >/dev/null 2>&1 \
            && tools/roadref.py --machine 198 >/dev/null 2>&1; then
        result PASS openworld-roads
    else
        result FAIL openworld-roads
        tools/roadref.py --check 256 | tail -5 || true
        tools/roadref.py --machine 198 || true
    fi
}

# The arrow is one sprite block, filled from fight_arrow[] for the nearest
# of the eight ways to the foe it is aimed at (src/fight/fight.c's
# arrow_to(), loose()): with auto_seed 2 Maldrath starts up and to the left
# of Alaric, who aims at him (the only foe, so SPACE looses at once), and the block
# holds that picture after. --peek prints the last byte first, so this is
# the block's 48 bytes backwards.
u_arrow() {
    [ -f dist/owarena.prg ] && [ -f dist/owarena.d64 ] \
        || { result SKIP owarena-arrow-ul "no dist/owarena.d64"; return; }
    got=$(tools/screendump.py dist/owarena.prg --disk dist/owarena.d64 \
        --mux build/fight.lbl --poke auto_seed=2 --stage 3 --timeout 180 \
        --keys '\x85\x85\x85\x85\x85\x85\x85\x85\x85owww\x5e\x20' \
        --peek '$5580:48' 2>&1 >/dev/null \
        | sed -n 's/.*(\$\([0-9A-F]*\)).*/\1/p')
    want=0000000000000001000018000009000020000020000080000080000000020000820000880000A00000AA000000000000
    if [ "$got" = "$want" ]; then
        result PASS owarena-arrow-ul
    else
        result FAIL owarena-arrow-ul "the arrow's block: ${got:-?}"
    fi
}

# The open world saves its game block into OW-SAVE (F1), and
# F3 goes back through the bootstrap to the saved game's world. Two steps
# east of Millford, save, three more, restore: back at the first square.
# On a copy of the disk, since the save writes it and openworld-load wants
# the save the disk comes with.
u_ow_save() {
    base=$(mktemp "${TMPDIR:-/tmp}/q4kow.XXXXXX")
    saves=$base.d81
    cp dist/openworld.d81 "$saves"
    wxof() { sed -n 's/.*wx+0 @ .* = \([0-9]*\) .*/\1/p'; }
    saved=$(tools/screendump.py dist/openworld.prg --disk "$saves" \
        --splash quick --lbl build/ow-cpu.lbl --poke wf_sync=1 \
        --keys 'ddddddddddaaaaaaaa\x85yddd' \
        --settle 60 --until-peek steps:2=21 --peek wx:2 2>&1 >/dev/null | wxof) || true
    restored=$(tools/screendump.py dist/openworld.prg --disk "$saves" \
        --splash quick --lbl build/ow-cpu.lbl --keys '\x86y' \
        --settle 40 ${saved:+--until-peek wx:2=$((saved - 3))} --peek wx:2 \
        --peek wf_ram+228 2>&1 >/dev/null)
    seen=$(printf '%s\n' "$restored" | sed -n 's/.*wf_ram+228 @ .* = \([0-9]*\) .*/\1/p')
    restored=$(printf '%s\n' "$restored" | wxof)
    if [ -n "$saved" ] && [ "$restored" = $((saved - 3)) ] && [ $(( ${seen:-0} & 32 )) = 32 ]; then
        result PASS openworld-save
    else
        result FAIL openworld-save "left at ${saved:-?}, restored at ${restored:-?}, home (37, 28) seen ${seen:-?}"
    fi
    rm -f "$saves" "$base"
}

# F1 on a full disk (a copy, filled up with c1541): the save fails, says
# so, and leaves the disk's own save (the castle's gate, at wx 186) for F3
# to find, since the new one is written to OW-TEMP before it takes
# OW-SAVE's place (src/lib/ow_save.s). Scratching OW-SAVE first, as F1 once
# did, lost it.
u_ow_save_full() {
    base=$(mktemp "${TMPDIR:-/tmp}/q4kow.XXXXXX")
    full=$base.d81
    cp dist/openworld.d81 "$full"
    free=$(c1541 -attach "$full" -list 2>&1 | sed -n 's/^\([0-9]*\) blocks free.*/\1/p')
    head -c $(( ${free:-0} * 254 )) /dev/zero > "$base.fill"
    c1541 -attach "$full" -write "$base.fill" filler >/dev/null 2>&1
    said=$(tools/screendump.py dist/openworld.prg --disk "$full" \
        --splash quick --lbl build/ow-cpu.lbl --keys 'dddd\x85y' \
        --settle 30 --until 'The save failed.' 2>/dev/null | grep -c 'The save failed.')
    wxof() { sed -n 's/.*wx+0 @ .* = \([0-9]*\) .*/\1/p'; }
    restored=$(tools/screendump.py dist/openworld.prg --disk "$full" \
        --splash quick --lbl build/ow-cpu.lbl --keys '\x86y' \
        --settle 40 --until-peek wx:2=186 --peek wx:2 2>&1 >/dev/null | wxof)
    if [ "${said:-0}" -ge 1 ] && [ "$restored" = 186 ]; then
        result PASS openworld-save-full
    else
        result FAIL openworld-save-full "failure said: ${said:-0}; restored at ${restored:-?}, not 186"
    fi
    rm -f "$full" "$base" "$base.fill"
}

# The princess's portrait (src/ow/talkpic.c): from the castle's gate to
# the tower, a step into her, padding while owtalk loads (it empties the
# buffer as it starts), and 2 asks about her father. The screen is a
# bitmap, which a text dump cannot read, so this reads the machine: the
# question's row is white and the answer's light green, beside the PAL
# portrait (cells 17 on: $4000 + 40 * row + 17), and the VIC is in bitmap
# mode ($D011's bit 7, read, is the raster's line bit 8: where the beam
# was when the harness looked, so it is masked off). Then RUN/STOP goes
# back to the castle (owiso, src/owiso.c), below where she stood: its
# probe's scratch has the hero's square ($CF06, $CF07) once he stands.
PRINCESS='ddddddddddddssssdsssdsdddddddddddddddddddsssssddddddsd+wwwwwwwwwssdddddwwdwwwwawwdddw'
u_ow_portrait() {
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke still=1 \
        --keys "${PRINCESS}jjjjjjjjjjj2" --settle 30 \
        --until-peek '$4061=16' --until-peek '$4089=208' \
        --peek '$4061' --peek '$4089' --peek '$D011' \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' \
        | awk 'NR == 3 { $0 = $0 % 128 } 1' | tr '\n' ' ')
    if [ "$got" != "16 208 59 " ]; then
        result FAIL openworld-portrait "question, answer, \$D011: ${got:-?}; not 16 208 59"
        return
    fi
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke still=1 \
        --keys "${PRINCESS}jjjjjjjjjjj2jjjjjjjjjj\\x03jjjjjjjjjj" --stage 2 --settle 30 \
        --until-peek '$CF07=6' --peek '$CF06' --peek '$CF07' \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if [ "$got" = "21 6 " ]; then
        result PASS openworld-portrait
    else
        result FAIL openworld-portrait "back in the castle at ${got:-?}; not 21 6"
    fi
}

# Which way a place lies (src/ow/talkway.c): Garrett, asked about the
# letter, says where the castle is from Millford. His portrait's words are
# only in the bitmap, so this reads his lines in owtalk's talk buffer
# (build/owtalk.lbl's _talk, TALK_SIZE of it), where the way was written as
# they loaded: the quick start's land has the castle 40 squares east of
# Millford and 14 south, so "far to the east", and the line goes on after
# it, so the rest of the file moved to make room.
u_ow_ways() {
    talk=$(sed -n 's/^al 00\(....\) \._talk$/\1/p' build/owtalk.lbl)
    size=$(sed -n 's/^TALK_SIZE := \(.*\)/\1/p' Makefile)
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --reucache --cpu-engine --splash quick --lbl build/ow-cpu.lbl \
        --poke wf_sync=1 --poke quest_stage=0 --poke still=1 \
        --keys 'da+wwwwwwwwwwwwaaawaaaawwwwakkkkkkkkkkkkkkkkkkkk2' --settle 30 \
        --until-peek '$4061=16' --until-peek '$4089=208' \
        --peek "\$$talk:$((size))" 2>&1 >/dev/null \
        | sed -n 's/.* = - (\$\([0-9A-F]*\)).*/\1/p' \
        | python3 -c 'import sys
b = bytes.fromhex(sys.stdin.read().strip())[::-1]  # (printed last byte first)
print(b.split(b"\0")[[i for i, t in enumerate(b.split(b"\0"))
      if t.startswith(b"Sealed")][0]].decode("ascii")[-40:])' 2>/dev/null)
    case $got in
        *"His castle lies far to the east.") result PASS openworld-ways ;;
        *) result FAIL openworld-ways "Garrett's letter line ends ${got:-?}" ;;
    esac
}

# P: Alaric, hurt to 5, drinks the quick start's one draught (12 back,
# its floor) and the second P finds none.
u_ow_quaff() {
    hp=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke party+2=5 --keys pp \
        --settle 4 --until-peek party+2=17 --peek party+2 2>&1 >/dev/null \
        | sed -n 's/.*party+2 @ .* = \([0-9]*\) .*/\1/p') || true
    if [ "$hp" = 17 ]; then
        result PASS openworld-quaff
    else
        result FAIL openworld-quaff "health ${hp:-?}, not 17"
    fi
}

# I, then T twice: Alaric's clothes (14, light blue, from his name) go to
# 15 and round past black to 1, his skin staying light red (10, from his
# name too); P steps his pronouns from he/him on to she/her (the top two
# bits of his `known`, party+19, actor.h); and RUN/STOP goes back to the
# engine, whose hero is drawn in them (sm_tunic, sm_skin). The colour byte
# is skin << 4 | clothes. The j's are padding while owtown loads (it
# empties the buffer as it starts).
u_ow_recolour() {
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl \
        --keys 'ijjjjjjjjjttp\x03' --settle 15 \
        --peek party+139 --peek sm_tunic --peek sm_skin --peek party+19 \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if [ "$got" = "161 1 10 128 " ]; then
        result PASS openworld-recolour
    else
        result FAIL openworld-recolour "colours in the block, the hero's, Alaric's pronouns: ${got:-?}; not 161 1 10 128"
    fi
}

# I, then T twice, from the REU cache with the CPU engine, staying on the
# party screen: Alaric's clothes go 14 -> 15 -> 1 in the game block (party+139,
# skin << 4 | clothes, 161), and the figure on owparty's bitmap shows them at
# once: sprite 0 (the clothes) white, sprite 1 (the skin) light red, both on,
# with the VIC in bitmap mode ($D011 bit 5). $D027/$D028 read with their top
# nybble set; $D011's top bit is the raster's, so only bit 5 is looked at.
u_ow_colour() {
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --reucache --cpu-engine --splash quick --lbl build/ow-cpu.lbl \
        --keys ijjjjjjjjjtt --settle 30 \
        --until-peek 'party+139=161' --until-peek '$D027=241' \
        --peek party+139 --peek '$D027' --peek '$D028' --peek '$D015' --peek '$D011' \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    # shellcheck disable=SC2086
    set -- $got
    if [ "$1 $2 $3 $4" = "161 241 250 3" ] && [ -n "$5" ] && [ $(($5 & 32)) = 32 ]; then
        result PASS openworld-colour
    else
        result FAIL openworld-colour "block, sprites 0 and 1, sprites on, \$D011: ${got:-?}; not 161 241 250 3 and bitmap mode"
    fi
}

# A fight: enc_always makes the second step's roll one, a goblin on the
# grass; Alaric stands firm (six SPACEs) until it comes to him, from
# above, then strikes up until it is over; any key leaves the screen
# that says what came of it, and the engine is back. The dice come from
# the game's turn, so it goes the same way every time: won, 4
# experience, 6 marks, 6 health left. (Where it comes from follows the
# dice and the field's scatter: a change to either can need the keys
# worked out again, with --shot.) The j's are padding (no key in the
# engine or the fight), while owtown and the module load.
# The overworld's tune goes on once the engine has all its files in: the
# first way out of a town (a save in Millford, and out by its gate) and a
# game that starts on the map. The roaming monsters' files are loaded then,
# after the tune has started; a load pauses it, and it was left paused, which
# the first footstep's volume turned into one held note.
u_ow_music() {
    tmp=$(mktemp -d)
    tools/mkowsave.py "$tmp/s.prg" --town millford
    cp dist/openworld.d81 "$tmp/s.d81"
    c1541 -attach "$tmp/s.d81" -delete ow-save -write "$tmp/s.prg" ow-save \
        >/dev/null 2>&1
    ow="dist/openworld.prg --fastdisk --lbl build/ow-cpu.lbl --stage 2"
    ow="$ow --until-peek ow_tune_on=1 --settle 15 --peek ow_tune_on --peek party+103"
    got=$(tools/screendump.py $ow --disk "$tmp/s.d81" --splash f3 \
            --then 2:ddsds --until-peek party+103=0 2>&1 >/dev/null \
            | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    got=$got$(tools/screendump.py $ow --disk dist/openworld.d81 --splash quick \
            --keys d 2>&1 >/dev/null \
            | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    rm -rf "$tmp"
    if [ "$got" = "1 0 1 0 " ]; then
        result PASS openworld-music
    else
        result FAIL openworld-music "playing, area, out of Millford and from the start: ${got:-?}; not 1 0 1 0"
    fi
}

u_ow_fight() {
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke enc_always=1 \
        --keys "ddjjjjjjjjjjjjjjjjjjjj      $(printf 'w%.0s' $(seq 20))" \
        --settle 30 --until-peek party+2=6 --until-peek party+88:2=4 \
        --until-peek party+90:2=15 \
        --peek party+2 --peek party+88:2 --peek party+90:2 \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if [ "$got" = "6 4 15 " ]; then
        result PASS openworld-fight
    else
        result FAIL openworld-fight "health, experience, gold: ${got:-?}; not 6 4 15"
    fi
}

# A fight lost: openworld-fight's goblin, with Alaric at 1 health and
# 101 marks, standing firm until it strikes him down (q4k.c's died(), in
# ow_fight.c): half the purse (50), mended (22 of 22), and a SPACE later
# awake in Millford (the game block's area 1, place 0).
u_ow_fall() {
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke enc_always=1 \
        --poke party+2=1 --poke party+90=101 \
        --keys "ddjjjjjjjjjjjjjjjjjjjj$(printf ' %.0s' $(seq 30))" \
        --settle 30 --until-peek party+103=1 --until-peek party+90:2=50 \
        --peek party+2 --peek party+3 --peek party+90:2 --peek party+103 \
        --peek party+105 \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if [ "$got" = "22 22 50 1 0 " ]; then
        result PASS openworld-fall
    else
        result FAIL openworld-fall "health, of, gold, area, place: ${got:-?}; not 22 22 50 1 0"
    fi
}

# A fight set aside: openworld-fight's goblin, with ? (the help screen,
# owtown again) and I (the party screen, owparty) pressed in it, once on
# the first turn and once more after four turns standing firm, a step
# and two more: each sets the fight aside (q4k/fight.h's FH_ASIDE) under
# the KERNAL, goes to its screen (stage 5 while it waits for its key) and
# comes back to the fight, which carries on where it was, with the same
# dice to come: so it ends as openworld-fight does, 6 4 15, and nothing is
# left set aside (OW_ASIDE, $02F3, 0). Each key waits for the screen that
# takes it, since owtown and owparty empty the keyboard as they start.
u_ow_aside() {
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke enc_always=1 \
        --keys dd --then '3:?' --then 5:j --then 3:i --then '5:\x03' \
        --then '3:    ' --then 3:i --then '5:\x03' --then '3:  w' \
        --then '3:?' --then 5:j --then "3:$(printf 'w%.0s' $(seq 19))" \
        --settle 40 --until-peek party+2=6 --until-peek party+88:2=4 \
        --until-peek party+90:2=15 \
        --peek party+2 --peek party+88:2 --peek party+90:2 --peek '$02F3' \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if [ "$got" = "6 4 15 0 " ]; then
        result PASS openworld-aside
    else
        result FAIL openworld-aside "health, experience, gold, set aside: ${got:-?}; not 6 4 15 0"
    fi
}

# The monsters about on the overworld (roam.s): enc_always=4 lets them
# out in spite of OWG_CALM and makes every roll one, so the first steps
# east bring four into view, one on each edge they show; a rat comes for
# Alaric as he walks to and fro, he waits for it and strikes it down (2
# experience, 11 marks, 9 health). Back on the overworld the three he did not fight are
# still about (sm_npc_n 3: there is no ship in view). The walk is one
# bufferful, so no wait of the harness's falls inside it (the monsters'
# turns run a square a frame, and a step tried while one is coming is
# refused, its key gone); the fight's keys wait for the fight to ask
# (stage 3), and the key for its spoils for those (stage 4, ow_fight.c):
# padding instead was used up at the host's speed, and under load the
# fight's keys came too soon or too late.
u_ow_roam() {
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke enc_always=4 --poke wf_sync=1 \
        --keys dddadadada --then '3:      esssww' --then 4:j \
        --settle 40 --until-peek area=0 --until-peek party+88:2=2 \
        --peek party+2 --peek party+88:2 --peek party+90:2 --peek sm_npc_n \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if [ "$got" = "9 2 11 3 " ]; then
        result PASS openworld-roam
    else
        result FAIL openworld-roam "health, experience, gold, people: ${got:-?}; not 9 2 11 3"
    fi
}

# Out of a town onto the overworld (roam.s's R_ENTER): a roll on each of
# the screen's four edges, one in, so with enc_always=4 (every roll one)
# Alaric walks out of Millford (at 19,92) to four monsters about, one on
# each edge, the first on the right's (28,87). (The engine is loaded again
# out of the town, owiso, its rand() from the top; enc_always, in page 2,
# lasts.)
u_ow_roam_out() {
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke enc_always=4 --poke wf_sync=1 \
        --keys "da+ddsds" --settle 30 --until-peek area=0 --until-peek sm_npc_n=4 \
        --peek area --peek sm_npc_n --peek sm_npc_x --peek sm_npc_y \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if [ "$got" = "0 4 28 87 " ]; then
        result PASS openworld-roam-out
    else
        result FAIL openworld-roam-out "area, people, the first one's square: ${got:-?}; not 0 4 28 87"
    fi
}

# A fight at sea: enc_always=3 makes every roll in the deep sea a fight
# (and nothing on land, OWG_CALM's), so walking to the king's ship and
# sailing east off the shallows meets a sea snake, which the seafight
# module (SEA_FIGHT) puts in the water round the ship's deck. It spits
# water from wherever it has a clear line (it never needs to swim up beside
# anyone, so a lone warrior with nothing to shoot could not reach it):
# Alaric is given a hunting bow and 20 arrows (party+16, party+95), steps
# to the rail and shoots (^, SPACE) until it is over, "Nothing is in
# reach." costing no turn; the engine is back with him still aboard: 14
# health, 6 experience, 15 marks, boat 1. (The keys follow the dice and
# where the shallows end: a change to the generator can need them worked
# out again, with --vicshot.)
u_ow_seafight() {
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke enc_always=3 \
        --poke party+16=1 --poke party+95=20 \
        --keys "dddddddddddddddeddddddddxxxxxdddddddddddddd$(printf 'j%.0s' $(seq 20))w$(printf '\\x5e %.0s' $(seq 10))$(printf 'j%.0s' $(seq 20))" \
        --settle 40 --until-peek area=0 --until-peek party+88:2=6 \
        --peek party+2 --peek party+88:2 --peek party+90:2 --peek boat \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if [ "$got" = "14 6 15 1 " ]; then
        result PASS openworld-seafight
    else
        result FAIL openworld-seafight "health, experience, gold, boat: ${got:-?}; not 14 6 15 1"
    fi
}

# Back aboard by the diagonal that put the party ashore (w_can_step()). The
# king's ship is poked into the shallows at 138,93, west of Millford, and a
# mountain on to 139,93 in the window (WORLD, $B000: row 93 & 63, column 139
# & 63), so the shore square 139,94 has the mountain at its north corner
# and sea at its west one. Alaric walks west along the road to 138,92,
# steps south aboard, steps off south-east to 139,94 (a ship passes a
# corner of sea), and back north-west: he is aboard at 138,93, boat 1,
# after 12 steps. Judging that step's corners as the party on foot does
# left him stranded ashore at 139,94. (The squares are the quick start's
# world: a change to the generator can move this shore.)
u_ow_board() {
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl \
        --poke ship_x=138 --poke ship_y=93 --poke '$B74B=98' \
        --keys "aaaaaaaaasxq" --stage 2 \
        --peek wx:2 --peek wy --peek boat --peek steps:2 \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if [ "$got" = "138 93 1 12 " ]; then
        result PASS openworld-board
    else
        result FAIL openworld-board "x, y, boat, steps: ${got:-?}; not 138 93 1 12"
    fi
}

# Spoils: openworld-fight's goblin, with loot_always (OWF_LOOT) so that the
# win leaves all it can: its arms, a short sword, which Alaric takes up
# over his dagger, and a treasure map of Keldmarch (the game block's
# tmap[0], $554E: home, 14,21), on owtown's spoils screen (owtown loaded
# again: src/lib/ow_tmap.c). A key and the engine is back; I, then M,
# lists the map from the place nearest it, on owparty's bitmap, which a
# text dump cannot read: so the line is read from owparty's tmap_text
# (src/lib/ow_plook.c), PETSCII, its bytes printed last first. The j's are
# padding while owtown, owparty and the engine load.
u_ow_spoils() {
    pad=$(printf 'j%.0s' $(seq 60))
    at=$(sed -n 's/^al 00\([0-9A-F]*\) \._tmap_text$/\1/p' build/owparty.lbl)
    out=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke enc_always=1 \
        --poke loot_always=128 \
        --keys "ddjjjjjjjjjjjjjjjjjjjj      $(printf 'w%.0s' $(seq 20))j${pad}i${pad}m" \
        --settle 40 --until-peek "\$$at=53" \
        --peek party+193:2 --peek "\$$at:40" 2>&1)
    map=$(echo "$out" | sed -n 's/.*party+193 @ .* = \([0-9]*\) .*/\1/p')
    line=$(echo "$out" | sed -n 's/.*\$'"$at"'+0 @ .* (\$\([0-9A-F]*\)).*/\1/p' \
        | python3 -c 'import sys; b = bytes.fromhex(sys.stdin.read().strip())[::-1]
print(bytes(c ^ 0x20 if 0x41 <= c <= 0x5A else c & 0x7F if 0xC1 <= c <= 0xDA
            else c for c in b.split(b"\0")[0]).decode())')
    if [ "$map" = 21838 ] && [ "$line" = '5 leagues west, 7 north of Millford' ]; then
        result PASS openworld-spoils
    else
        result FAIL openworld-spoils "map ${map:-?}, not 21838, or the list's line '${line}', not 5 west, 7 north of Millford"
    fi
}

# L on a treasure map's square: one poked onto the quick start's (home,
# 19,28: $5713) is dug up, 16 a quest stage past the second (Q_HEART: 144)
# and 15 from where it lay (19 ^ 28), and two draughts, and the map is
# gone: 9 + 159 gold, 3 draughts.
u_ow_dig() {
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke party+193=19 \
        --poke party+194=87 --poke grave_odds=0 --keys "jj+" \
        --settle 20 --until 'You dig up 159 gold and 2 draughts!' \
        --until-peek party+193:2=0 \
        --peek party+193:2 --peek party+90:2 --peek party+94 \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if [ "$got" = "0 168 3 " ]; then
        result PASS openworld-dig
    else
        result FAIL openworld-dig "map, gold, draughts: ${got:-?}; not 0 168 3"
    fi
}

# The same dig with the purse and the packs nearly full: the gold stops
# at 65535 and the draughts at 99 (owgame.h's OWG_GOLD_ADD and
# OWG_POTIONS_MAX), where they once wrapped round to next to nothing.
u_ow_dig_full() {
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke party+193=19 \
        --poke party+194=87 --poke grave_odds=0 --poke party+90=65500 \
        --poke party+94=98 --keys "jj+" \
        --settle 20 --until 'You dig up 159 gold and 2 draughts!' \
        --until-peek party+193:2=0 \
        --peek party+193:2 --peek party+90:2 --peek party+94 \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if [ "$got" = "0 65535 99 " ]; then
        result PASS openworld-dig-full
    else
        result FAIL openworld-dig-full "map, gold, draughts: ${got:-?}; not 0 65535 99"
    fi
}

# The frame budget (CLAUDE.md, "Timing"): the frames the main loop missed
# (engine.c's `late`) over openworld-sail's walk east along the coast and
# out to sea, on PAL and NTSC, with each engine (OW-REU with an REU). Each
# has a ceiling a little over what it measures (PAL 15-19, NTSC 25-26;
# OW-REU 11-12 and 12-23): work added to the frame a step ends in shows
# here before it shows anywhere else. (OW-CPU on NTSC was 16 before home's
# port towns, which moved the roads and the landings the walk goes by;
# the engine's own work grew only by a longer lookup of home's places.)
# With wf_sync left alone, as a game has it, the count is the same run
# after run, but for OW-REU on NTSC's, 12 or 22 by when the harness's keys
# come. Lower a ceiling when
# the engine gets faster; raise one only having measured why.
LATE_WALK=dddddddddddddddeddddddddxxxxxddddddddddxxxxx
late_of() {
    tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --poke still=1 --keys $LATE_WALK --stage 2 --settle 12 \
        --timeout 300 --peek late --peek steps:2 "$@" 2>&1 >/dev/null \
        | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' '
}
u_ow_late() {
    d=$(mktemp -d)
    # (one after another: four VICEs at once in one unit of -j starved the
    # units beside it on CI's machines)
    late_of --lbl build/ow-cpu.lbl > "$d/cpu-pal"
    late_of --lbl build/ow-cpu.lbl --vice=-ntsc > "$d/cpu-ntsc"
    late_of --lbl build/ow-reu.lbl --vice=-reu > "$d/reu-pal"
    late_of --lbl build/ow-reu.lbl --vice=-reu --vice=-ntsc > "$d/reu-ntsc"
    bad=
    for c in cpu-pal:22 cpu-ntsc:28 reu-pal:14 reu-ntsc:25; do
        set -- $(cat "$d/${c%%:*}")
        # (late, then steps: all 44 taken, or the walk went wrong)
        if [ "${2:-0}" != 44 ] || [ "${1:-999}" -gt "${c#*:}" ]; then
            bad="$bad ${c%%:*}: ${1:-?} late in ${2:-?} steps (at most ${c#*:} in 44);"
        fi
    done
    rm -rf "$d"
    if [ -z "$bad" ]; then
        result PASS openworld-late
    else
        result FAIL openworld-late "$bad"
    fi
}

# Hunger (engine.c's hunger()): out of food, a meal due at the first step,
# Alaric at 2 health, and openworld-late's walk of 44 steps, in which two
# meals are missed (steps 1 and 41, OWG_MEAL 40 apart): the first costs him
# a point, the second nothing, since hunger never takes the last (1 0 3: health, food,
# and the steps toward the next meal).
u_ow_starve() {
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke still=1 \
        --poke party+201=0 --poke party+202=39 --poke party+2=2 \
        --keys $LATE_WALK --settle 40 --until-peek steps:2=44 \
        --peek party+2 --peek party+201 --peek party+202 \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if [ "$got" = "1 0 3 " ]; then
        result PASS openworld-starve
    else
        result FAIL openworld-starve "health, food, meal: ${got:-?}; not 1 0 3"
    fi
}

# Into the Hollow Crown from the quick start, for the dungeon's units: a
# dungeon is owdeep's (src/owiso.c, ISO_DEEP).
ow_enter=dddssssssssssssssssdsssssaasaaaaaa+a

# A dungeon's monster beaten: the quick start's OWG_CALM keeps them out but
# enc_always=2 lets them in. Into the Hollow Crown, east along its first
# room and down the corridor south of it toward a rat (group 0, placed at
# 27,19), which comes up the corridor at him: a fight, in which it stands
# south of him; he steps back north from it, and as it follows strikes it
# down (2 experience). Then it is dead in
# the game block (its kind OWG_FOE_DEAD, at 27,17: $DB, $F1), and he is back
# in owdeep on the first level ($CF05), where the fight left him, 27,14, not
# at 27,15 where it began (OW_STOOD). Straight there, with no engine loaded
# between, which would stop at once: OW->magic, $02A7, is wiped. The fight's keys wait for it (stage
# 3), and the key for its spoils for those (stage 4), as openworld-roam's.
# The placing follows the game's turn and the level, so a change to the
# generator, the walk or the dice can want the keys worked out again, with
# --vicshot.
u_ow_foes() {
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke still=1 --poke enc_always=2 \
        --poke '$02A7=0' \
        --keys "${ow_enter}ddddddddddddssssssssass" --then 3:wssssssss --then 4:j \
        --settle 40 --until-peek party+144=219 --until-peek '$CF05=209' \
        --peek party+144 --peek party+168 --peek party+88:2 --peek '$CF05' \
        --peek '$CF06' --peek '$CF07' \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if [ "$got" = "219 241 2 209 27 14 " ]; then
        result PASS openworld-foes
    else
        result FAIL openworld-foes "rat in the block (a, b), experience, the level, his square: ${got:-?}; not 219 241 2 209 27 14"
    fi
}

# owdeep's monsters (src/owiso.c, ISO_DEEP; src/iso/deepfoe.s), which
# enc_always=2 lets in too, for a party of level 6 (party+87), whose bands
# are bigger: into the Hollow Crown, where a band of six goblins (group 5)
# is in sight of the hero from the start, and one step south, at which it
# comes up, all of it within the squares a fight round him is on: a fight
# with them, on those squares (OWB_FIGHT, OWF_FOE, group 5: $040509;
# placed, as openworld-keeper's is), the first and the sixth of them on
# its x 8 ($58F0, $58F5: FIGHT_PLACE's x[4], x[9]). The placing follows
# the game's turn and the level, as openworld-foes' does.
u_ow_band() {
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke still=1 --poke enc_always=2 \
        --poke party+87=6 --keys "${ow_enter}s" --stage 3 \
        --peek '$02ED:3' --peek '$02F7' --peek '$58A0' --peek '$58F0' --peek '$58F5' \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if [ "$got" = "263433 4 5 8 8 " ]; then     # $040509
        result PASS openworld-band
    else
        result FAIL openworld-band "hand-off, placed, the first and sixth goblin: ${got:-?}; not 263433 4 5 8 8 (\$040509)"
    fi
}

# The keeper: down the Hollow Crown to the Gaoler, who stands on the
# bottom level while the party has no Emberstone (the quick start has
# every stone, so items=55 takes it away), and walk into him: the fight
# is asked for (OWB: OWB_FIGHT, the dungeon, OWF_KEEPER). The first time,
# owtown has him talk first (meet()): topic 1, then RUN/STOP, and the fight
# module is up (its stage 3) with the party now having met him (the game
# block's quiet, party+138: OWG_CALM | OWG_MET(0), 20), fought where they
# met (a placed fight: the block's hold, $58A0, FH_ASIDE | FH_PLACED, 5;
# OW_PLACED, $02F7, 4), the hero on the squares' (4,4) and the Gaoler
# north of him (FIGHT_PLACE, $58EC: x[10], y[10]). The j's are padding
# while owtown loads, which empties the keyboard's queue as it starts. The
# keys come from the levels' maps (dungeon_build() and the quick start's
# seed): the first level's from (16,3) to its way down (41,26), the
# second's from its way up (35,19) to its way down (6,6), and the third's
# from its way up (30,26) into the Gaoler (3,5).
ow_l1=ddddddddddddddddsssssdsddddddddsssssssssssssssss
ow_down=${ow_l1}+aaaaaaaaawwwwwwwwwwwaawwaaaaaaaaaaaaaaaaaa+
ow_bump=aaaaaaaaaaaaaaaaaaaaaaaaawwwwwwwwwwwawawwwwwwwww
u_ow_keeper() {
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke still=1 --poke items=55 \
        --keys "${ow_enter}${ow_down}${ow_bump}$(printf 'j%.0s' $(seq 20))1\x03" \
        --stage 3 --peek '$02ED:3' --peek party+138 --peek '$58A0' --peek '$02F7' \
        --peek '$58EC' --peek '$58F6' --peek '$58F0' --peek '$58FA' \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if [ "$got" = "65545 20 5 4 4 4 4 3 " ]; then     # $010009
        result PASS openworld-keeper
    else
        result FAIL openworld-keeper "hand-off, quiet, placed, squares: ${got:-?}; not 65545 20 5 4 4 4 4 3 (\$010009, met, placed, hero 4,4, Gaoler 4,3)"
    fi
}

# The Gaoler met already (quiet, party+138: OWG_CALM | OWG_MET(0), 20): no
# talk, and no need to walk into him: openworld-keeper's walk, and once
# the hero is close and in his sight, he starts the fight (owdeep's
# mon_step()), on the squares round them, the hero at (4,6) of them and
# the Gaoler at (4,2), four north.
u_ow_keeper_met() {
    got=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke still=1 --poke items=55 \
        --poke party+138=20 --keys "${ow_enter}${ow_down}${ow_bump}" \
        --stage 3 --peek '$02ED:3' --peek '$58A0' --peek '$58EC' --peek '$58F6' \
        --peek '$58F0' --peek '$58FA' \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if [ "$got" = "65545 5 4 6 4 2 " ]; then     # $010009
        result PASS openworld-keeper-met
    else
        result FAIL openworld-keeper-met "hand-off, placed, squares: ${got:-?}; not 65545 5 4 6 4 2 (\$010009, hero 4,6, Gaoler 4,2)"
    fi
}

# owdeep's stairs (src/owiso.c, ISO_DEEP): down the Hollow Crown's first
# flight, as openworld-keeper's walk goes, to the second level on its way
# up (35,19; owdeep's scratch byte 5 $D0 + the level, the game block's
# depth 2), and back up it with -, onto the first level's way down (41,26).
u_ow_deep() {
    ow="dist/openworld.prg --disk dist/openworld.d81 --fastdisk --splash quick
        --lbl build/ow-cpu.lbl --poke still=1"
    down=$(tools/screendump.py $ow --keys "${ow_enter}${ow_l1}+" \
        --stage 2 --settle 30 --until-peek '$CF05=210' --until-peek '$CF06=35' \
        --peek '$CF05' --peek '$CF06' --peek '$CF07' --peek party+106 \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    up=$(tools/screendump.py $ow --keys "${ow_enter}${ow_l1}+-" \
        --stage 2 --settle 30 --until-peek '$CF05=209' --until-peek '$CF06=41' \
        --peek '$CF05' --peek '$CF06' --peek '$CF07' --peek party+106 \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if [ "$down" = "210 35 19 2 " ] && [ "$up" = "209 41 26 1 " ]; then
        result PASS openworld-deep-stairs
    else
        result FAIL openworld-deep-stairs "down: ${down:-?} (not 210 35 19 2); up: ${up:-?} (not 209 41 26 1)"
    fi
}

# Saved in owdeep (F1, on a copy of the disk): four steps west into the
# Hollow Crown's first level (12,3), and the saved game (F3) brings the
# party back there, through the engine, which hands it to owdeep where they
# stood (OWB_BACK).
u_ow_deep_save() {
    base=$(mktemp "${TMPDIR:-/tmp}/q4kdeep.XXXXXX")
    saves=$base.d81
    cp dist/openworld.d81 "$saves"
    ow="dist/openworld.prg --disk $saves --fastdisk --splash quick
        --lbl build/ow-cpu.lbl --poke still=1"
    saved=$(tools/screendump.py $ow --keys "${ow_enter}aaaa\x85y" \
        --stage 2 --settle 40 --until 'The game is saved' \
        --peek '$CF05' --peek '$CF06' --peek '$CF07' \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    back=$(tools/screendump.py $ow --keys '\x86y' \
        --stage 2 --settle 60 --until-peek '$CF05=209' --until-peek '$CF06=12' \
        --peek '$CF05' --peek '$CF06' --peek '$CF07' \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    rm -f "$saves" "$base"
    if [ "$saved" = "209 12 3 " ] && [ "$back" = "209 12 3 " ]; then
        result PASS openworld-deep-save
    else
        result FAIL openworld-deep-save "saved at ${saved:-?}, back at ${back:-?} (level and square: 209 12 3)"
    fi
}

# The Gaoler's talk itself (assets/talk.txt's [npc gaoler]), on the text
# screen, as openworld-keeper's walk has it: his answer to topic 1, and the
# hint that RUN/STOP goes on to the fight. His topic 6 ends the talk itself
# (`ends`): a key after it, and the fight. And once met (OWG_MET(0) poked
# into the game block's quiet with OWG_CALM: 20), no talk: the fight at once.
u_ow_keeper_talk() {
    out=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke still=1 --poke items=55 \
        --keys "${ow_enter}${ow_down}${ow_bump}$(printf 'j%.0s' $(seq 20))1" \
        --settle 60 --until 'not one word of' --until 'RUN/STOP fights' 2>&1)
    again=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke still=1 --poke items=55 \
        --poke party+138=20 \
        --keys "${ow_enter}${ow_down}${ow_bump}$(printf 'j%.0s' $(seq 20))" \
        --stage 3 --peek '$02ED:3' \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p')
    ended=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 --fastdisk \
        --splash quick --lbl build/ow-cpu.lbl --poke still=1 --poke items=55 \
        --keys "${ow_enter}${ow_down}${ow_bump}$(printf 'j%.0s' $(seq 20))6 " \
        --stage 3 --peek '$02ED:3' --peek party+138 \
        2>&1 >/dev/null | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    if echo "$out" | grep -q 'The Gaoler' && echo "$out" | grep -q 'not one word of' \
        && echo "$out" | grep -q 'RUN/STOP fights' && [ "$again" = 65545 ] \
        && [ "$ended" = "65545 20 " ]; then
        result PASS openworld-keeper-talk
    else
        result FAIL openworld-keeper-talk "no talk screen with his answer and the hint, met again talks (hand-off ${again:-?}), or his last topic does not end it (${ended:-?})"
    fi
}

# The REU load cache (src/lib/ow_cache.s): into Millford and out with a
# 256K REU that starts empty (the smallest that holds every file, its rooms
# running from bank 0 on through bank 3), so the world's overlay and its
# tile set come back from the REU (cache_hits), on the screen openworld-out
# has; then OW-CPU
# with an REU (--cpu-engine) that starts full (--reucache, the image make
# writes), which loads nothing from the disk at all (cache_misses 0).
u_ow_cache() {
    [ -f build/owcache.reu ] || { result SKIP openworld-cache "no build/owcache.reu"; return; }
    log=$(mktemp "${TMPDIR:-/tmp}/q4kcache.XXXXXX")
    peek() { sed -n "s/.*$1+0 @ .* = \([0-9]*\) .*/\1/p" "$log"; }
    # shellcheck disable=SC2046
    set -- $(sed 's/ow-cpu\.lbl/ow-reu.lbl/' tests/golden/openworld-out.cmd)
    cold=$(tools/screendump.py "$@" \
               --vice=-reu --vice=-reusize --vice=256 --peek cache_hits:2 \
               2>"$log" | diff -q tests/golden/openworld-out.txt - >/dev/null \
           && echo same)
    hits=$(peek cache_hits)
    # shellcheck disable=SC2046
    set -- $(cat tests/golden/openworld-out.cmd)
    full=$(tools/screendump.py "$@" --reucache --cpu-engine \
               --peek cache_hits:2 --peek cache_misses:2 \
               2>"$log" | diff -q tests/golden/openworld-out.txt - >/dev/null \
           && echo same)
    fhits=$(peek cache_hits)
    fmiss=$(peek cache_misses)
    rm -f "$log"
    if [ "$cold" = same ] && [ "${hits:-0}" -gt 0 ] && [ "$full" = same ] \
            && [ "${fhits:-0}" -gt 0 ] && [ "$fmiss" = 0 ]; then
        result PASS openworld-cache
    else
        result FAIL openworld-cache "empty: ${cold:-another screen}, ${hits:-?} hits; full: ${full:-another screen}, ${fhits:-?} hits, ${fmiss:-?} misses"
    fi
}

# L, looking about the map (src/ow/look.s): forty squares east over the
# overworld (more than the window has room to lag, so it is filled again),
# SPACE back, three west, RUN/STOP, and a step east: the party took that one
# step and no other, and the map is the one a plain step east shows. No time
# passed in the look, so the party ate nothing in it: from 10 rations and no
# meal due, the one step leaves 10 and a step toward the next (engine.c's
# hunger(), which counted the view's steps once).
u_ow_look() {
    ow="dist/openworld.prg --disk dist/openworld.d81 --fastdisk --splash quick
        --lbl build/ow-cpu.lbl --poke still=1 --poke wf_sync=1"
    east=$(printf 'd%.0s' $(seq 40))
    a=$(tools/screendump.py $ow --poke party+201=10 --poke party+202=0 \
        --keys "jjl${east} aaa\x03jjjjjjjjjjd" \
        --settle 30 --until-peek steps=1 --peek steps --peek wx:2 --peek looking \
        --peek party+201 --peek party+202 \
        2>&1 | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    m1=$(tools/screendump.py $ow --keys "jjl${east} aaa\x03jjjjjjjjjjd" \
        --settle 30 --until-peek steps=1 2>/dev/null | sed -n '/^ *0 |/,/^ *21 |/p')
    m2=$(tools/screendump.py $ow --keys "jjd" --settle 20 --until-peek steps=1 \
        2>/dev/null | sed -n '/^ *0 |/,/^ *21 |/p')
    if [ "$a" = "1 148 0 10 1 " ] && [ "$m1" = "$m2" ] && [ -n "$m1" ]; then
        result PASS openworld-look
    else
        result FAIL openworld-look "steps, wx, looking, food, meal: ${a:-?} (not 1 148 0 10 1); map the same: $([ "$m1" = "$m2" ] && echo yes || echo no)"
    fi
}

# The open sea's islands (q4k/isles.h): with seed 7, the cell south-east
# of home has a town on an island at 210,146 and the one north-east a sea
# cave at 227,18 (src/lib/ow_isles.c; tools/worldmap.py lists them). A
# save on each (mkowsave.py --world) on a copy of the disk: F3, and the
# town's square is in the window as a town ($67 at WORLD + 18 * 64 + 18);
# + goes in (owiso, which names it at the gate), and it is Stonebridge,
# the island's own (the game block's place, party+105: TOWN_PROC + 1 + its
# cell, 11); and the cave is dungeon NUM_DUNGEONS + 3, in owdeep (its
# scratch byte 5, $D0 + the level).
u_ow_isle() {
    tmp=$(mktemp -d)
    for k in t:210,146 d:227,18; do
        tools/mkowsave.py "$tmp/${k%%:*}.prg" 7 --world "${k#*:}"
        cp dist/openworld.d81 "$tmp/${k%%:*}.d81"
        c1541 -attach "$tmp/${k%%:*}.d81" -delete ow-save \
            -write "$tmp/${k%%:*}.prg" ow-save >/dev/null 2>&1
    done
    ow="dist/openworld.prg --fastdisk --splash f3 --lbl build/ow-cpu.lbl"
    t=$(tools/screendump.py $ow --disk "$tmp/t.d81" --keys "+" --settle 30 \
        --until 'Stonebridge' --peek party+105 2>&1 \
        | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p;s/.*\(Stonebridge\).*/\1/p' \
        | tr '\n' ' ')
    w=$(tools/screendump.py $ow --disk "$tmp/t.d81" --settle 20 \
        --until-peek '$B492=103' --peek '$B492' 2>&1 \
        | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    d=$(tools/screendump.py $ow --disk "$tmp/d.d81" --keys "+" --settle 30 \
        --until 'Entering a sea cave' --peek party+105 --peek '$CF05' 2>&1 \
        | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    rm -rf "$tmp"
    if [ "$t" = "16 Stonebridge " ] && [ "$w" = "103 " ] \
        && [ "$d" = "6 209 " ]; then
        result PASS openworld-isle
    else
        result FAIL openworld-isle "town: ${t:-?}; its square: ${w:-?} (103); cave: ${d:-?} (6 209)"
    fi
}

# A sea cave is owdeep's (src/owiso.c, ISO_DEEP), from openworld-isle's
# save on its square (seed 7, 227,18; calm): + goes in, and its first
# level's first chest, at (35,17), is taken by stepping onto it (looted[]
# bit 21, of those no dungeon has: party+100's 32; a draught, the second);
# and + then - (the hero comes in on the way up) is out again, the cave
# fallen in behind them (OWG_FELL: the engine's take_block()), as the
# world says (area 0, home).
u_ow_cave() {
    tmp=$(mktemp -d)
    tools/mkowsave.py "$tmp/d.prg" 7 --world 227,18
    cp dist/openworld.d81 "$tmp/d.d81"
    c1541 -attach "$tmp/d.d81" -delete ow-save -write "$tmp/d.prg" ow-save \
        >/dev/null 2>&1
    ow="dist/openworld.prg --fastdisk --splash f3 --lbl build/ow-cpu.lbl"
    c=$(tools/screendump.py $ow --disk "$tmp/d.d81" --settle 40 \
        --keys "+sdddddddddddsssssdddddddddddddd" \
        --until-peek 'party+100=32' --peek party+100 --peek party+94 2>&1 \
        | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    o=$(tools/screendump.py $ow --disk "$tmp/d.d81" --settle 40 --keys "+-" \
        --until 'The sea cave collapses' --peek party+103 2>&1 \
        | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p;s/.*\(The sea cave collapses\).*/\1/p' \
        | tr '\n' ' ')
    rm -rf "$tmp"
    if [ "$c" = "32 2 " ] && [ "$o" = "0 The sea cave collapses " ]; then
        result PASS openworld-cave
    else
        result FAIL openworld-cave "chest: ${c:-?} (32 2); out: ${o:-?} (0 The sea cave collapses)"
    fi
}

# The castle's dungeon, owdeep's (src/owiso.c, ISO_DEEP): from a save on
# the castle's stair (6,10) with the king's errand given (stage 2,
# Q_SENT) and no Sigil (items 0xBE), down, to the one chest for the Sigil
# (stage 3, Q_FOUND; looted[] bit DUN_CASTLE_BIT, party+100's top bit),
# one step off it, back to the way up and up it: into the castle
# (area 2), on its stair again ($CF06, $CF07).
GAOL='+saaaaaaaaaaasssssssssssaasssssadwwwwwwwwwwwwwwwwwddddddddddddd-'
u_ow_gaol() {
    tmp=$(mktemp -d)
    tools/mkowsave.py "$tmp/g.prg" 7 --town castle --at 6,10 --quest 2,0xBE
    cp dist/openworld.d81 "$tmp/g.d81"
    c1541 -attach "$tmp/g.d81" -delete ow-save -write "$tmp/g.prg" ow-save \
        >/dev/null 2>&1
    got=$(tools/screendump.py dist/openworld.prg --fastdisk --splash f3 \
        --lbl build/ow-cpu.lbl --disk "$tmp/g.d81" --settle 60 --keys "$GAOL" \
        --until-peek party+96=3 --until-peek '$CF06=6' --until-peek '$CF07=10' \
        --peek party+96 --peek party+97 --peek party+100 --peek party+103 2>&1 \
        | sed -n 's/.*@ .* = \([0-9]*\) .*/\1/p' | tr '\n' ' ')
    rm -rf "$tmp"
    if [ "$got" = "3 191 128 2 " ]; then
        result PASS openworld-gaol
    else
        result FAIL openworld-gaol "quest, items, looted, area: ${got:-?}; not 3 191 128 2"
    fi
}

# A villager talks (owiso.c's talk_to(), owtalk.c's speaker(),
# assets/talk.txt's [npc villager]): a save in the made town that layout 0
# is dealt, at quest stage 4, in the house below its first villager, one
# step up into them. Their name is the same every time (seed 7's town,
# their place among its people), and so is their greeting, the game's turn
# being the save's: Ulric, and the Gossip topic.
u_ow_villager() {
    tmp=$(mktemp -d)
    tools/mkowsave.py "$tmp/v.prg" 7 --town made0 --at 8,4 --quest 4,0xBF
    cp dist/openworld.d81 "$tmp/v.d81"
    c1541 -attach "$tmp/v.d81" -delete ow-save -write "$tmp/v.prg" ow-save \
        >/dev/null 2>&1
    got=$(tools/screendump.py dist/openworld.prg --fastdisk --splash f3 \
        --lbl build/ow-cpu.lbl --disk "$tmp/v.d81" --settle 60 \
        --keys jjjjjjjjw --until Gossip 2>/dev/null \
        | sed -n 's/^  0 |\([A-Za-z]*\) .*/\1/p; s/^ 17 |1 \([A-Za-z]*\) .*/\1/p' \
        | tr '\n' ' ')
    rm -rf "$tmp"
    if [ "$got" = "Ulric Gossip " ]; then
        result PASS openworld-villager
    else
        result FAIL openworld-villager "name, topic: ${got:-?}; not Ulric Gossip"
    fi
}

# A sign walked into says the name of the place it stands outside, as that
# place's screen heads it (owiso.c's sign()). Millford, from the quick
# start: its inn's (The Plough and Harrow) and its forge's, Garrett's,
# which sells nothing (The Smithy, the weapon sign's). Home's made town,
# seed 7 (made7): its inn's, the name made from the seed and the land
# (The Last Lantern), the same as the inn's own screen heads it (row 0),
# and its item shop's, which sells magic there (The Magic Shop). An
# island's made town (made0), its land the island's: the inn's (The
# Wayfarer), and the inn's screen again.
u_ow_signs() {
    tmp=$(mktemp -d)
    for t in gen:7 made0:7; do
        tools/mkowsave.py "$tmp/${t%%:*}.prg" "${t#*:}" --town "${t%%:*}" >/dev/null
        cp dist/openworld.d81 "$tmp/${t%%:*}.d81"
        c1541 -attach "$tmp/${t%%:*}.d81" -delete ow-save \
            -write "$tmp/${t%%:*}.prg" ow-save >/dev/null 2>&1
    done
    # row ROW of the screen, the party walked by KEYS: from the quick start
    # (no DISK), or from a save in a town (DISK), typed once it stands, the
    # machine let run till TEXT shows (or 40 seconds)
    said() {
        if [ -z "${4:-}" ]; then
            out=$(tools/screendump.py dist/openworld.prg --disk dist/openworld.d81 \
                --fastdisk --splash quick --lbl build/ow-cpu.lbl --poke still=1 \
                --keys "da+$2" --stage 2 --settle 40 --until "$3" \
                --timeout 180 2>/dev/null) || true
        else
            out=$(tools/screendump.py dist/openworld.prg --disk "$4" --fastdisk \
                --splash f3 --lbl build/ow-cpu.lbl --stage 2 --then "2:$2" \
                --settle 40 --until "$3" --timeout 180 2>/dev/null) || true
        fi
        printf '%s\n' "$out" | sed -n "s/^ *$1 |\(.*\)|$/\1/p" | sed 's/^ *//; s/ *$//'
    }
    got=$(said 22 wwwwwdddd "Plough and Harrow")
    got="$got/$(said 22 wwwwwwwwwwwwaaaaaaaaw "The Smithy")"
    got="$got/$(said 22 wwwaaaaaaaa "Last Lantern" "$tmp/gen.d81")"
    got="$got/$(said 0 wwwaaaaaaaawww "Last Lantern" "$tmp/gen.d81")"
    got="$got/$(said 22 wwwwwwwwwwwdw "Magic Shop" "$tmp/gen.d81")"
    got="$got/$(said 22 wwdddwa "Wayfarer" "$tmp/made0.d81")"
    got="$got/$(said 0 wwdddwawww "Wayfarer" "$tmp/made0.d81")"
    rm -rf "$tmp"
    want="The Plough and Harrow/The Smithy/The Last Lantern/The Last Lantern/The Magic Shop/The Wayfarer/The Wayfarer"
    if [ "$got" = "$want" ]; then
        result PASS openworld-signs
    else
        result FAIL openworld-signs "said: ${got:-?}; not $want"
    fi
}

# run_unit <name>: one unit, whatever it needs missing is a SKIP.
# The oblique view's dungeons are painted on the C64 from a table of a
# character's three nearest squares (tools/mkdeep.py): random levels painted
# by the table must be mkiso.py's drawing of them, character for character.
u_deep_painter() {
    out=$(mktemp)
    if tools/mkdeep.py --check 200 >"$out" 2>&1; then
        result PASS deep-painter
    else
        result FAIL deep-painter
        cat "$out"
    fi
    rm -f "$out"
}

run_unit() {
    case $1 in
        checkmap) u_checkmap ;;
        deep-painter) u_deep_painter ;;
        saveconv) u_saveconv ;;
        checkisle) u_checkisle ;;
        owarena-arrow-ul) u_arrow ;;
        openworld-save|openworld-save-full|openworld-quaff|openworld-recolour|openworld-colour|openworld-fight|openworld-aside|\
        openworld-spoils|openworld-dig|openworld-dig-full|openworld-late|openworld-fall|openworld-starve|openworld-foes|openworld-keeper|openworld-band|openworld-keeper-met|openworld-keeper-talk|openworld-cache|openworld-roads|\
        openworld-music|openworld-portrait|openworld-ways|openworld-seafight|openworld-board|openworld-look|openworld-isle|openworld-cave|openworld-gaol|openworld-villager|openworld-roam|openworld-roam-out|\
        openworld-deep-stairs|openworld-deep-save|openworld-signs)
            [ -f dist/openworld.d81 ] || { result SKIP "$1" "no dist/openworld.d81"; return; }
            case $1 in
                openworld-save) u_ow_save ;;
                openworld-deep-stairs) u_ow_deep ;;
                openworld-deep-save) u_ow_deep_save ;;
                openworld-save-full) u_ow_save_full ;;
                openworld-quaff) u_ow_quaff ;;
                openworld-recolour) u_ow_recolour ;;
                openworld-colour) u_ow_colour ;;
                openworld-fight) u_ow_fight ;;
                openworld-aside) u_ow_aside ;;
                openworld-spoils) u_ow_spoils ;;
                openworld-dig) u_ow_dig ;;
                openworld-dig-full) u_ow_dig_full ;;
                openworld-late) u_ow_late ;;
                openworld-fall) u_ow_fall ;;
                openworld-starve) u_ow_starve ;;
                openworld-foes) u_ow_foes ;;
                openworld-keeper) u_ow_keeper ;;
                openworld-band) u_ow_band ;;
                openworld-keeper-met) u_ow_keeper_met ;;
                openworld-keeper-talk) u_ow_keeper_talk ;;
                openworld-cache) u_ow_cache ;;
                openworld-roads) u_ow_roads ;;
                openworld-music) u_ow_music ;;
                openworld-portrait) u_ow_portrait ;;
                openworld-ways) u_ow_ways ;;
                openworld-seafight) u_ow_seafight ;;
                openworld-board) u_ow_board ;;
                openworld-look) u_ow_look ;;
                openworld-isle) u_ow_isle ;;
                openworld-cave) u_ow_cave ;;
                openworld-gaol) u_ow_gaol ;;
                openworld-villager) u_ow_villager ;;
                openworld-signs) u_ow_signs ;;
                openworld-roam) u_ow_roam ;;
                openworld-roam-out) u_ow_roam_out ;;
            esac ;;
        *)
            if [ -f "tests/golden/$1.txt" ]; then
                u_golden "$1"
            else
                result FAIL "$1" "no such test"
            fi ;;
    esac
}

# Every unit, the slowest first (from CI's timings), so that what starts
# last is short and the run does not wait on one long case at the end.
all_units() {
    echo openworld-save openworld-save-full openworld-late checkisle openworld-foes openworld-aside openworld-fight openworld-fall \
        openworld-seafight openworld-roam openworld-roam-out openworld-spoils openworld-recolour
    for g in tests/golden/*.txt; do basename "$g" .txt; done
    echo openworld-music openworld-portrait openworld-ways openworld-board openworld-look openworld-isle openworld-cave openworld-gaol openworld-villager openworld-signs openworld-quaff openworld-dig openworld-dig-full openworld-starve openworld-keeper-talk openworld-keeper openworld-keeper-met openworld-band openworld-deep-stairs openworld-deep-save openworld-colour openworld-cache \
        openworld-roads owarena-arrow-ul checkmap saveconv deep-painter
}

# Which half of the suite a unit is in, for CI's two machines: the open
# world's goldens, and everything else (its cases of their own, the arena,
# the generators' checks).
group_of() {
    if [ -f "tests/golden/$1.txt" ] && [ "${1#openworld}" != "$1" ]; then
        echo goldens
    else
        echo cases
    fi
}

# --- the run ------------------------------------------------------------------

if [ -n "$one" ]; then
    # One unit, for xargs: its lines in one go when it ends, so that two
    # ending together do not interleave. Always 0: xargs stops on 255.
    unit_log=$TEST_OUT/$one
    run_unit "$one" > "$unit_log" 2>&1 \
        || result FAIL "$one" "the unit itself failed" >> "$unit_log"
    cat "$unit_log"
    exit 0
fi

if [ -n "$names" ]; then
    units=$names
else
    units=
    for u in $(all_units); do
        if [ -z "$group" ] || [ "$(group_of "$u")" = "$group" ]; then
            units="$units $u"
        fi
    done
fi
if [ "$list" = 1 ]; then
    printf '%s\n' $units
    exit 0
fi

TEST_OUT=$(mktemp -d "${TMPDIR:-/tmp}/q4ktest.XXXXXX")
export TEST_OUT
trap 'rm -rf "$TEST_OUT"' EXIT
flags=
[ "$bless" = 1 ] && flags=--bless
echo "test.sh: $(printf '%s\n' $units | wc -l | tr -d ' ') units, $jobs at a time"
# shellcheck disable=SC2086
printf '%s\n' $units | xargs -P "$jobs" -n 1 sh "$self" $flags --one || true

total=$(($(date +%s) - t0))
cat "$TEST_OUT"/* > "$TEST_OUT.all" 2>/dev/null || true
echo
echo "Slowest:"
awk '/^(PASS|FAIL|SKIP|BLESS) / { t = $3; gsub(/[^0-9]/, "", t); print t, $2 }' \
    "$TEST_OUT.all" | sort -rn | head -8 | awk '{ printf "  %4ds  %s\n", $1, $2 }'
failed=$(grep '^FAIL' "$TEST_OUT.all" | awk '{ print $2 }' | tr '\n' ' ' || true)
# A SKIP is something the build did not make: a failure too, or a build
# that stopped making a program would pass every test that needs it.
skipped=$(grep '^SKIP' "$TEST_OUT.all" | awk '{ print $2 }' | tr '\n' ' ' || true)
passed=$(grep -c '^PASS' "$TEST_OUT.all" || true)
rm -f "$TEST_OUT.all"
echo "test.sh: $passed passed, ${failed:+failed: }${failed:-none failed}${skipped:+, skipped (a failure): $skipped}, ${total}s"
[ -z "$failed" ] && [ -z "$skipped" ]
