# Quest for the King — working notes

Grid-based RPG roguelike for the Commodore 64 (Ultima III lineage): an open
world that scrolls smoothly over multicolour tiles. cc65 + VICE on macOS.
README.md is the story and how to play; DEVELOPERS.md the setup, make
targets, layout and workflow.

These notes are the rules and traps that cut across files. **How a part
works is in its source**: every module opens with a comment that explains
it, and those comments are the reference. Read the file's head before
changing it, and keep the head true when you do. Put new design notes there,
not here; add something here only if it is a rule that spans files or a trap
nobody would find from the code.

## Where to look

One game: the open world (`openworld.prg`, `dist/openworld.d81`). The
classic square-at-a-time game it grew out of was retired; tag `v0.11.0`
builds it. Many library modules are the classic game's and their comments
still name its files (`battle.c`, `game.c`, `sprite.c`, `music.s`), which are
in that tag's history.

| What | Start at |
|---|---|
| The overworld's keys and main loop | `src/ow/engine.c` (head lists the keys) |
| Scrolling, the screen, raster splits, text window, corners, multiplexer, REU path | `src/ow/smooth.s` (head) |
| Core + overlay, the slot, the jump table (`ov_*`, `OVU_*`) | `src/ow/engine.h`, `src/ow/ovl.s`, `tools/owslots.py` |
| Overworld: window, streaming, ships, land fog | `src/ow/world.c`, `src/ow/wfog.s` |
| Monsters roaming the overworld | `src/ow/roam.s`, `src/ow/roamcall.s` |
| Into a town or a dungeon: the engine shows neither, but hands over to owiso or owdeep (below) | `into_town()`, `into_dungeon()` in `src/ow/engine.c` |
| Party's lines in the text window, code below `$0801` | `src/ow/stlow.s`, `src/ow/stname.s` (the names, in Puyallup) |
| The fight's panel: the names in Puyallup, as the party's lines | `src/fight/names.s`, `show_party()` in `src/fight/fight.c` |
| `L`, looking about the map | `src/ow/look.s` |
| Bootstrap, splash, building the lands | `src/openworld.c`, `src/lib/ow_splash.s`, `src/lib/ow_boot.s` |
| Loader, program hand-off, STOP handling | `src/lib/ow_run.s`, `src/lib/ow_back.s`, `include/q4k/ow.h` (`OWB`) |
| Loading icon (resident at `$CF14`) | `src/lib/ow_disk.s` |
| REU load cache | `src/lib/ow_cache.s`, `ow_cinit.s`, `tools/mkowcache.py`, `include/q4k/owcache.inc` |
| The game block, saves | `include/q4k/owgame.h`, `src/lib/owgame.c`, `tools/mkowsave.py`, `tools/owsaveconv.py` |
| Screens of text: shops, inns, help (`?`), spoils | `src/owtown.c`, `src/lib/shop.c`, `inn.c`, `help.c`, `ow_tmap.c` |
| Shops, inns, talks, help shown on a bitmap: the name (and help's headings) in Puyallup, the rest proportional | `src/lib/scrbm.s`, `include/q4k/scrbm.h`, `src/ow/nametext.s`, `src/ow/scrsmall.s` |
| The party screen (`I`): gear, spells, treasure maps | `src/lib/ow_plook.c` (in owparty, on its bitmap) |
| Conversations and portraits | `src/owtalk.c`, `src/lib/talk.c`, `talkwalk.s` (branches, gossip), `gift.c`, `src/ow/talkpic.c`, `src/ow/picshow.s`, `assets/talk.txt` (head: the format), `src/ow/talkway.c` (which way a place lies, `{crown}` in talk.txt) |
| Villagers who talk: their names, their gossip | `speaker()` in `src/owtalk.c`, `talk_to()` in `src/owiso.c`, `include/q4k/heronames.h`, `[npc villager]` in `assets/talk.txt` |
| Making the party, figures, pronouns, skin | `src/owparty.c`, `src/lib/ow_figure.c`, `ow_party.c`, `include/q4k/actor.h`, `tools/figures.py` |
| Bitmap text in the intro's font (intro, party) | `src/ow/partytext.s`, `include/q4k/pgtext.h`, `tools/mkgeosfont.py`, `assets/fonts/puyallup.cvt` |
| The story's gates and the quest | `src/lib/gift.c`, `src/lib/quest.c`, `refuse()` in the engine |
| Fights: setting up, paying, spoils | `src/lib/ow_fight.c` |
| The fight module, rules and balance constants | `src/fight/fight.c` (top), `include/q4k/fight.h`, `src/fight/head.s` |
| The fight's screen and sprite multiplexer; its field painted, sprites cut by what is in front | `src/fight/mux.s` (head), `src/fight/paint.s` |
| Fields (in the oblique view) and monster sprites | `tools/mkfields.py`, `assets/fields.txt`, `assets/iso_fields.txt`, `assets/monsters.txt` |
| Bestiary | `src/lib/bestiary.c`, `include/q4k/battle.h` (DEVELOPERS.md "Monsters") |
| Land generator and its Python model | `src/lib/isle_gen.s`, `tools/isleref.py`, `tools/checkisle.py` |
| Town generator and model (the game's made towns are drawn from its layouts, ahead: `tools/mktownpool.py`) | `src/lib/tgen.s`, `tools/townref.py` |
| Open sea's islands | `include/q4k/isles.h`, `src/lib/ow_isles.c`, `src/isl/isl_draw.s` |
| Roads and model | `src/lib/ow_roads.s`, `src/roads/roads.s` (ow-roads module), `tools/roadref.py` |
| Tile sets, edges, fonts | `assets/*tiles*.txt`, `tools/mkoverworld.py`, `tools/mkowfont.py`, `tools/mkowpfont.py` |
| Music, the theme, SFX | `assets/music.txt`, `tools/mksid.py`, `tools/mkmusic.py`, `src/lib/ow_tune.s`, `ow_play.s`, `sfx.s` |
| RAM under the ROMs (the vault) | `src/lib/vault.s`, `vault_bank.s` |
| Memory map, every program | `docs/memmap.html` (drawn by `tools/mkmemmap.py`; `blocks()` there names each block), `cfg/*.cfg`, `build/*.map` |
| Test harness | `tools/screendump.py`, `tools/test.sh`, `tests/golden/` |
| Towns in the oblique (2.5D) view: owiso, loaded over the engine (every town; the made towns' pool: `tools/mktownpool.py`) | `docs/isotown.md`, `src/owiso.c`, `src/iso/`, `tools/mkiso.py`, `assets/iso.txt`, `assets/isofigs.txt` (the party facing each way) |
| Dungeons in that view: owdeep (owiso.c built with `ISO_DEEP`: every dungeon), its painter, its bands of monsters, its chests; fights in it (placed: on its own squares), the plan | `docs/isotown.md` ("the plan"), `src/owiso.c` (head, `hand_off()`, `crowd()`), `src/iso/deepfoe.s`, `src/iso/deep.s`, `tools/mkdeep.py`, `assets/iso_deep.txt`, `placed_field()` in `src/lib/ow_fight.c` |

## Conventions

- C for game logic; assembly only where profiling says it matters, or where
  C does not fit.
- `--static-locals` is on: **no recursion**.
- Shared code goes in `src/lib/` (archived with `ar65`, so a module costs
  nothing in a program that doesn't call it). Anything with `main()` goes in
  `src/` and becomes its own `.prg`.
- Where a library module's code lands is a segment name chosen in the
  Makefile (`HIMODS`, `SMALLMODS`, the `ENG_*` lists) and placed by each
  program's cfg. Changing those needs the objects rebuilt: flags are not
  dependencies. `SMALLMODS` are built `-Or` (smaller); nothing timed is on it.
- A new hand-written source starts with `SPDX-License-Identifier:
  GPL-3.0-or-later` in its comment syntax; generated ones do not.
- Generated sources are checked in; `make` regenerates them from `assets/`.
- **Every commit keeps `CHANGELOG.md`'s Unreleased section up to date**, in
  that same commit: anything a player would see or do differently, or a
  change to how the game is built or run, goes in. The section describes
  the next release as the game now stands, not a list of commits, so change
  the entry the commit makes untrue rather than adding one after it, and
  leave out what no player would notice (memory, tests, refactors) and fixes
  to things no release had. A section becomes a release's notes when it is
  tagged.

## Memory: the rules

**Space is the usual constraint.** Read `make`'s `owslots:` lines and the
`.map` after any change; `docs/memmap.html` shows what is free per region
(`make` redraws it when an address moves). Regions that are full or nearly:
the world's overlay, OW-CPU's MAIN, HIGH, OWLO, TAIL, the roam halves, the
loading icon, FIGHTBOT, owtalk's MAIN and BSS, and the fight module, code
and BSS together, which must end within owtown's talk buffer or the pay
lands on owtown's game (`mkmemmap.py --fit`, run by the disk's rule, says
by how much). Room is usually found by moving code to assembly, to
`ow-data` (COMMON), to TAIL, or under the KERNAL.

- **`$CF00-$CFFF` is the probe page** (`include/q4k/probe.h`) in every cfg.
  Above what the probe uses, `$CF14` on is the loading icon's in the engines
  and `BSS2` elsewhere (ld65 does not clear `BSS2`).
- **The game block** (`OwGame`, `include/q4k/owgame.h`, `$CE35-$CEFF`) is
  what every program leaves alone and what a save is. ld65 does not clear
  it. Put a new field last. If a field moves or the block grows, update all
  of: `OWG_ADDR`, `OWG_SIZE`, the engines' cfg (`_party`, BSS end),
  `deepfoe.s`'s `FOE_A`, `ow_back.s`'s and `ow_play.s`'s `G_*`, `stlow.s`'s base, `tools/mkowsave.py`,
  `tools/test.sh`'s `party+N` peeks and pokes (goldens' `.cmd`s too), and add a version step to
  `tools/owsaveconv.py` (bump `OWG_MAGIC`; the bootstrap takes only the
  current version).
- **owtown's `$4000-$63FF` and owtalk's `$4000-$7F3F` are the bitmap** the
  shops, inns, talks and help are shown on (`src/lib/scrbm.s`). Only what
  is done with before it is first shown may be loaded there: the cfgs'
  TITLE area (owtown) and HIGH (owtalk). In owtalk `nametext.s`, the
  title's code, is in it, and must stay clear of the title's own rows (the
  bitmap's first `$280` bytes and its colours' first `$50`); owtown copies
  it to `$C040-$CCFF` (TRUN), where its BSS stops, nearly full.
- **`__RSBUF__` (`$CD00`)** is where owtalk's and the flat cfg's BSS stops
  (owtown's TRUN); check the memory map before taking any of
  `$CD00-$CE3E`.
- **The vault** (RAM under I/O and the KERNAL, `src/lib/vault.s` head has
  the map): reaching it is all-RAM (`$01 = $34`), so interrupts are off,
  and only code in ordinary RAM that calls nothing of the KERNAL's may run.
  **Write the NMI vector with the KERNAL banked in**: written with it out,
  an NMI between the two bytes jumps through half of each (that hung the
  way back from a fight). Anything that keeps interrupts off for long calls
  `sm_guard()` first, or the text window's raster split is missed.
- **A fight set aside** (`I` or `?` in it: `include/q4k/fight.h`'s
  `FH_ASIDE`) waits in the vault at `$F2E8-$F3FF` (`ow.h`'s `OW_ASIDE`)
  while owparty or owtown's help runs, and is loaded again and carried on.
  Whatever of the fight lasts from one turn to the next must be in its
  `FSTATE` (`fight.c`), or a fight carried on loses it; `head.s` keeps that
  inside `FIGHT_KEEP`. A placed fight (owdeep's: `ow.h`'s `OW_PLACED`)
  hands its squares over in the same room before the fight, and its rock
  in the last `OW_WALLS` bytes, past what a fight set aside takes
  (`ow_fight.c` checks), so that one carried on still has it.
- **`local[]` is the font image** (`src/lib/local.s`): install the charset
  (`charset_install()`) before anything writes a map. In an engine it is at
  `$8000` and in no file.
- **The charset's spare glyphs** (`CHDATA1-3`, in owtown/owtalk) hold
  read-only data via `#pragma rodata-name`; check `assets/tiles.txt` before
  drawing any glyph above `$91`.
- **String literals go to RODATA (COMMON) whatever `#pragma rodata-name`
  says**: use `static const char[]` under the pragma.
- **No program's C stack may be in `$8800-$9F4B`**: `ow_back(0)`, the way
  back to the engine, loads OW-DATA there before it reads its argument,
  which is on the C stack, and then loads whatever the overwritten
  argument points to (owdeep's stack, moved out of MAIN, is at
  `$CD00-$CE34` for this).
- **OW-CPU's MAIN must stop four bytes short of `$4000`**: cc65's startup
  pushes `main()`'s arguments there before `sm_stack()` moves the stack
  (`smooth.s` asserts it).
- **`ow-data` must be byte-identical from both engines' links** (the
  Makefile fails otherwise): data only, no code or engine addresses. Code
  there reaches back through vectors the overlay sets.
- **The overlay** (the world's, the only one): the core calls it only
  through `ovl.s`'s jump table. `OWSTART` (start-up code in the slot) may be
  called only by `main()` before the overlay loads over it, and the `.hi` is
  loaded only by `main()`. `tools/owslots.py` enforces this at link time. A
  new overlay is
  a file in `OWPARTS`, a segment and memory area in the cfg, a table in
  `ovl.s` and a line in `owslots.py`'s `SEGS`.
- **Only the loader stub or the bootstrap may call the icon at `$CF14`**,
  never an engine's C code: its sprite block 15 is the engines' C stack top.
- **The text window's letters are not always letters.** While the party's
  lines are up, 72 of its 96 characters (`$A0-$F5` but the space, `/` and
  digits) hold the names' pixels (`src/ow/stname.s`). Anything written to
  the window in the font goes through `sm_say()`, which puts the letters
  back first; nothing may write letters there another way.
- **No tile set may have more than 160 characters** (`$A0-$FF` are the text
  window's font; `mkoverworld.py` checks). The overworld set is at 160.
  `$97` is the `exit` tile: no set may take it.
- **Music lives in `$E7C0-$E9FF`** (header + 512 bytes); `mksid.py disk`
  refuses a tune that goes outside it, uses voice 3 (the effects'), or
  overspends its cycle budget. A tune at another address needs relocating
  to `$E800`.

## Timing: the rules

- **Nothing may be added to the frame a step ends in** (the engine's main
  loop): a few thousand cycles there cost a missed frame every step. Do the
  work when the step starts or over the frames after.
- **Never build into the back screen in the frame a flip was committed.**
- NTSC with the CPU engine is the tight case. Measure with `--peek late`
  (missed frames) over a golden's walk (`openworld-sail` for the overworld),
  on PAL and `--vice=-ntsc`, with and without `--vice=-reu`, before and
  after any change to the engine's per-frame work. `tools/test.sh
  openworld-late` does all four over that walk against a ceiling each.
- `sm_ink` takes 0-7 only (8-15 is a multicolour character).
- An NMI breaks the KERNAL's serial transfers: `disk_on()` sets `sm_sproff`
  so the corners' NMI is not started during a load or save.
- A load from the REU cache does not pause the music; a load from the drive
  does, with a twelve-jiffy wait so VICE's audio buffer goes silent first.
- **While a portrait is up nothing may call the KERNAL** (between
  `ts_ready()` and `ts_close()`).
- **While the splash picture is up** the KERNAL is out and `$C000-$FFFF`
  holds the picture: no disk, and the icon is copied to `$CF14` only after.

## Things that will bite you

**cl65 makes `foo.s` from `foo.c` in the source directory and deletes it
afterwards.** An assembly module named like a C module is overwritten and
deleted without complaint (hence `isle_gen.s`, `tgen.s`). One `.c` compiled
twice races on its `.s` under `make -j`; `src/ow/*.c` go through
`build/ow/NAME-cpu.s` / `-reu.s` (`OWPART` in the Makefile) for that reason.

**cc65 miscompiles some conditions.** A chain of `&&` and `||` compiled to a
wrong branch pair; `if (c ? f(x) : g(x))` branched on the flags the call
left, not its value. Spell such tests as nested `if`s, put call results in
variables, and read the generated `.s` when a condition misbehaves. An
assembly function returning a char should load A last (`ldx #0`, then
`lda`): cc65 may test the flags it leaves. Indexing an array by a char
expression (`a[c >> 2]`) can take the index's high byte from whatever X held
(src/lib/ow_isles.c): put the index in a variable first.

**cc65 re-encodes character literals to PETSCII.** `'a'` is `$41`, `'A'`
`$C1`, `'\r'` `$0A`. Right for `conio`, wrong for the screen, the disk's
ASCII files and the keyboard matrix. **Any comparison or literal involving
non-PETSCII data uses numeric constants.**

**Screen codes are not ASCII and not PETSCII.** The screens of text use the
lowercase set (`$D018 = $17`), which `conio` expects: `$41-$5A` are `A-Z`,
`$01-$1A` `a-z`, `$20-$3F` ASCII 1:1, `$A0` a solid block.

**Colour RAM is nybbles at `$D800`** and does not move with the VIC bank.

**A `.byte $2C` skip hides two bytes only.** Before a three-byte
instruction it runs the last byte; use a jump.

**A bad line can hide the 1581's answer to a byte sent with EOI** (a
file name's last byte, a save's last byte): it holds DATA low for only
60 microseconds, the KERNAL looks every 27, and a bad line stops the CPU
for 40 or more, after which the C64 and the drive wait on each other for
ever. With DEN off there are no bad lines: `ow_run.s`'s loader keeps the
screen blank until the file comes in (`quiet`, `pirq`). Saves and the
bootstrap's loads, with the screen on, are still exposed.

**Disk access needs MEMSIZ (`$0283`) raised to `$CF00` first**, or SAVE
writes nothing and LOAD walks into the weeds, silently.

**`cbm_save`'s last argument is a byte count**, not an end address (an end
address saves a two-byte file and returns success). KERNAL SAVE reads the
ROM over the vault; `src/lib/wf_save.s`'s `wf_save()` sends those bytes
itself.

**RUN/STOP and loads.** `$7F` in `$91` means STOP is held; `$FF` is
released. Every program `ow_run()` loads has the STOP vector pointed at
`nostop` (`ow_run.s`), so no load can be broken; STOP still arrives through
`GETIN` as `$03`.

**cc65's `rand()` starts from a fixed seed in every program.** Sampling a
timer at boot is not a fix (same seed two runs in four). Seed from what the
player did: the splash's frames, the game's turn and seed (`owtown`), the
arena's waits (`rng_stir()`). The generators have LFSRs of their own and
seed deliberately.

**People block movement**: two in a line wall the inner one in. Run
`tools/checkmap.py` after editing `assets/towns.txt`, and
`tools/isoreport.py --check` for the oblique view's rules (doors, alleys,
people in sight).

**Generators have Python models, draw for draw** (`isleref.py`,
`townref.py`, `roadref.py`). Change both or the checks fail.

**`bestiary.c` is copied in part**: `roam.s` (the overworld's: picture,
colour, speed) and `owiso.c` (owdeep's: `from`, picture, colour). Change a
monster in all three.

**The fight module's block** (`Fight`, `include/q4k/fight.h`) is laid down
again in `block.c`, and `head.s` refuses a link if it moved or changed
length: change both.

**Measure before optimising; 6502 intuitions do not transfer.** Walking an
array by pointer measured slower than indexing (cc65 keeps the pointer out
of zero page). `--peek` a counter plus the jiffy clock at `$A2` settles it.

## Testing

**Do not run the full suite (`make test`) locally.** Push a branch; the
GitHub Actions workflow (`.github/workflows/test.yml`) runs it on every
push, and its result is the one that counts. `tools/test.sh NAME...` runs a
few units locally, which is fine (`--list` names them).

**A cloud session**: `sudo tools/cloud-setup.sh` first (DEVELOPERS.md
"Setup"), then `tools/test.sh NAME`.

Goldens are `tests/golden/<name>.txt` (the whole 40x25 screen) with a
`.cmd` of `screendump.py` arguments. Call `probe_stage(n)` at points worth
asserting on. **Re-bless deliberately, never reflexively.** A new case in
`tools/test.sh` is a `u_` function, a line in `run_unit()` and its name in
`all_units()`, slowest first; give it an `--expect`, `--until` or
`--until-peek` so its `--settle` (wall-clock seconds) ends early.

**The harness** (`tools/screendump.py`; `--help` and its head list every
option). What to know before using it:

- It types into the KERNAL's buffer (`$0277`/`$C6`) ten keys at a time;
  VICE's own key injection was unreliable. How many frames pass before the
  next ten is the host's speed (VICE runs in warp), and so is how much
  `j` padding a waiting program has eaten: keys for a later screen go in
  `--then STAGE:KEYS`, typed once the probe reaches STAGE (the fight
  waits at 3, its spoils at 4), not after padding (`openworld-roam`). A `.cmd` is read with
  `set -- $(cat NAME.cmd)`, never `eval`: write `\x5e`, `\x2a`, `\x03`.
- Open-world tests start the bootstrap: `screendump.py dist/openworld.prg
  --disk dist/openworld.d81 --splash quick --lbl build/ow-cpu.lbl`
  (`ow-reu.lbl` with `--vice=-reu`). `--splash f1|f3|quick` presses the
  splash's key (quick: a lone warrior outside Millford with every key and
  `OWG_CALM`, so nothing wanders out; `--poke enc_always=N` overrides, see
  `ow_fight.c`/`roam.s` for the values).
- `--peek SYM[+OFF][:WIDTH]` / `--poke SYM=VALUE` use the ld65 label file
  (either takes `$ADDR` for an address, as `openworld-board` pokes a
  mountain into the window); prefer them to debug hooks. **Never `--poke`
  an engine label in a test that starts in `owtown`**: pokes land on the
  first stage, over its code. `--poke seed=N` lands after the first land
  is built.
- The party's names in the text window are drawn, not characters: the dump
  shows a name only where the character set holds exactly Puyallup's
  drawing of the game block's name (`ow_names()`), and the cell codes
  otherwise. The same for the fight's panel (`fight_names()`, with
  `--mux`, from the fight's block).
- A shop, an inn or a talk is shown on a bitmap drawn from the text screen
  (`scrbm.s`): the dump reads the text screen, as before. A portrait's
  words are only in the bitmap (`openworld-portrait` peeks it).
- Sprites are shown as `@` in the text dump (which is also character 0:
  compare, don't count); `--raw`/`--hex` show plain screen RAM. `--shot`
  draws from memory; `--vicshot` is VICE's own frame, the only way to see
  raster splits. `--mux` reads the fight's sixteen sprites.
- Never measure mid-fight from the probe page (it is published between
  turns): `--peek` a counter.
- `--fastdisk` (most goldens) skips drive emulation; tests about the drive
  keep it. `--reucache` attaches a preloaded REU cache; `--cpu-engine` runs
  `ow-cpu` with an REU. `--copydisk` for anything that saves.
- VICE halts the CPU on every binary-monitor command, including the
  connect: follow each with `MON_CMD_EXIT` (`0xAA`). `screendump.py` does.
- The open world needs its disk; `make` rebuilds it. **Never `git stash`
  round a `make`** (the objects end up newer than the sources). Don't edit
  `screendump.py` while a run is going.
- A build dir from before `--create-full-dep` has no `.d` files: clean it.
- **A town is owiso, loaded over the engine**, which is loaded again only
  on the way out (a shop, a talk or a fight goes straight back to owiso or
  owdeep, `ow_back.s`): a poke to an engine label does not outlast a town
  (`enc_always` and `still` are in page 2, `ow.h`'s `OW_ENC` and
  `OW_STILL`, so that they do), and the engine empties the keyboard's
  buffer as it starts, so keys typed ahead of it are lost: type them with
  `--then` at a stage. Keys typed across loads from the emulated drive may
  want `--key-timeout`.
- **So is a dungeon, owdeep** (every one, the castle's too), the same
  way. Wait for it with `--until-peek
  '$CF05=209'` (owdeep's scratch byte 5 is `$D0` + the level). A sea
  cave left by owdeep falls in as the engine starts (`OWG_FELL`); up out
  of the castle's, the engine starts the castle on its stair
  (`OWG_STAIR`).
- `make playtown TOWN=id` (DEVELOPERS.md) starts a save inside one town;
  in a test wait for it with `--until-peek area=N`, not `--stage 2`.

## Debugging a hang in VICE

A screen test that times out ("probe never reached stage N") says nothing
about why. `screendump.py`'s `Monitor` class (`launch`, `connect`,
`press_splash`, `wait_for_stage`) is easy to drive from a throwaway script
(`sys.path.insert(0, "tools"); import screendump as sd`):

- **Where is it?** Registers are command `0x31` (body: one byte, 0): a
  count, then for each a size, an id and a 16-bit value; id 3 is PC, 4 is S.
  Sample PC a few times a second and name it from the `.lbl` (nearest label
  below). A static C function has no label: `cc65 <same flags> -o x.s
  file.c; ca65 -l x.lst x.s`, then add the module's CODE offset from the
  `.map`.
- **Breakpoints**: checkpoint set is `0x12` (start, end, stop when hit,
  enabled, operation: 4 exec or 2 store, temporary). A store checkpoint on
  `$02-$03` watches cc65's C stack pointer, one on `$0001` the banking.
  Step with `0x71`. An exec checkpoint at each return point of `main()`'s
  calls finds the one that never comes back.
- **Compare against the last commit** in a scratch `git worktree`.

Past finds: the `make -j` race on `src/ow/NAME.s`; an interrupt arriving
with the KERNAL banked out (it reads its vector from the RAM under it); the
C stack pointer past `$0400` in an engine (its stack is the tape buffer).
