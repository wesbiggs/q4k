# An oblique (2.5D) view

The question: can the game draw its places at 45 degrees, each square a
parallelogram, rows shifted along like

```
     ______
    /_/_/_/
   /_/_/_/
  /_/_/_/
```

with a second and third layer standing up off the ground for height, on
the C64, in the engine's way? The answer is **yes**, at least for the
towns, the castle and the dungeons. It began as a program apart; it is
now the game's: Millford is drawn this way in the open world, by `owiso`
(`src/owiso.c`), a program loaded over the engine when the party goes in
at the gate, as the talk is, and which loads the engine back when they
walk out through it. A new game starts outside Millford; `+` on the town
goes in:

```bash
make run
```

Keys: `WASD`, the cursor keys or a joystick in port 2 to walk; hold one
to keep walking. The view scrolls smoothly, a step over eight frames, as
the game's does. The party, as the game block has it (up to four, their
skins, tunics and names), follows the hero. A building's roof comes off
when you step into it, and goes back on when you step out, as in the
towns the engine used to draw. Under the map are the party's lines, as the engine's.

Where it stands (the steps are in "Making it the game's", below):
every town is owiso's, and the engine draws none. The three dungeons are `owdeep`'s, owiso built again
for them (below, "Dungeons and fights in the game: the plan"), which
paints each level as the game's generator builds it.
Bumping into someone talks, shops or rests at the inn (owtalk, owtown),
Garrett's gate is shut to an unarmed party, and `I`, `?`, `P`, `M`,
`+`, `SPACE`, `F1`, `F3`, `N` and RUN/STOP do what they do in the
engine, and `Q`, `E`, `Z` and `X` step diagonally; people shift their
feet while the party stands, and the party strides as it walks, facing
the way it goes (from behind, the front or the side: `assets/isofigs.txt`). Not yet: `1`/`2`.

| Roofed, the whole map (`tools/mkiso.py --png`) | Every building open at once (`--png-open`) |
|---|---|
| ![](isotown/roofed.png) | ![](isotown/open.png) |

| In VICE: the gate (the party behind the arrow) | Up the street, the party following | Inside the inn |
|---|---|---|
| ![](isotown/vice-gate.png) | ![](isotown/vice-street.png) | ![](isotown/vice-inn.png) |

| owdeep: the Hollow Crown's first level | Its third, and the keeper (in red, for now) |
|---|---|
| ![](isotown/vice-deep.png) | ![](isotown/vice-keeper.png) |

## The idea that makes it cheap

The geometry is chosen so that **every edge in the picture lies on a
character's border or on its `/` diagonal**:

- a square's ground is two characters wide and one tall, and each map row
  is one character further right than the row south of it (one character
  of depth and one of slant: a true 45°);
- a height unit is one character row;
- a block of height *h* is its top face (the ground's parallelogram, *h*
  rows up), its front face (2 characters × *h* rows) and its east side (a
  slanted strip one character wide).

So every character on the screen shows one surface, or two split along its
diagonal, and **the view is still a multicolour character map**. (The
ridged roofs, below, break the rule, and pay for it in characters.) It is the
same kind of screen the open world scrolls today, not a bitmap. Everything
the engine already does carries over: double-buffered screens, colour RAM
made from the screen, the text window's split, and sprites for people.

Painting back to front (north rows first, west to east within a row) gives
correct occlusion for this projection.

## What the experiment found

| Millford, from the south | |
|---|---|
| A square | 2 characters wide, 1 deep, a height 1 row |
| Squares on screen | about 20 across, 22 deep, over the text window |
| Squares, padded with grass all round | 36 × 28 (3 of grass) |
| The character map, every house roofed | 100 × 35 = **3,500 bytes** (940 packed) |
| Its squares: walkable, inside, whose building, the hero hidden | 1,008 bytes (412 packed) |
| Each square's mask, roofed and with its building open | 2 × 1,008 bytes (925 packed) |
| The masks themselves (below, "Hidden people") | 49, 784 bytes |
| The five buildings' patches (below, "Roofs") | 861 bytes (595 packed), the largest 19 × 11 |
| Distinct characters | **181** (the engine has 160 below the text font; here the window has a set of its own, so the map has 256) |
| The character set and its own colours | 1,448 + 181 bytes (1,385 packed) |
| All of it packed | **4,257 bytes**, and the masks |
| The text window's character set: 96 letters and three names | 1,200 bytes (867 packed) |
| Characters where two surfaces wanted different own colours | 122 roofed, 526 in the patches |
| A building's roof off or on again | 1 jiffy (unpack a patch, swap it in) |
| Drawing the back screen, 40 × 22, and its colours into a buffer | ~23,000 cycles (1,050 a row, counted), in two halves |
| The flip's copy of that buffer into colour RAM | ~9,500 cycles, in the interrupt, ahead of the beam |
| A step's script and the sprites' plan | ~1,500 + ~3,000 cycles |
| The text window's split | about 190 cycles a frame, most of it a wait |
| People on screen | up to 16: the party's three, the town's five and the experiment's crowd of eight, multiplexed (below, "People") |
| The whole program | 15.0 KB: 8.7 KB of code (cc65's library some of it), 6.2 KB of data; smooth scrolling is 3.1 KB of the code |

The largest a town can be (40 × 25) would be a map of 4.3 KB.

## Against the engine

What the oblique view costs, against what the engine's town overlay (since
retired: `src/ow/town.c`, in the overlay slot with `tgen.s` and the towns'
maps) used for the same job, for Millford:

| | The engine | The oblique view | |
|---|---|---|---|
| The town as data | 278 bytes (30 × 22 squares, run-length packed) | 4,257 bytes packed, and 784 of masks | **about 18 times** |
| Its characters | the town tile set, 159, shared by every town (2,382 bytes with its metatiles) | 181, Millford's own: another town would add its own | over the 160 the text font leaves |
| In memory while there | `local[]` (2 KB) and `WORLD` (4 KB) | map 3,500, squares and masks 3,024, patch buffers 418, colours 256: 7.2 KB | about 1.2 times |
| Code to show it and walk it | the overlay's 9,015 bytes, of which `town.c` 5,389, the roofs a part of it | 7.5 KB with smooth scrolling, the party following and the multiplexer, but with nothing of the people's walking, talk or the generator | |
| Generated towns (`tgen.s`, 890 bytes) | drawn from the same tiles | drawn offline too: a set of them, generated and drawn ahead, on the disk | disk space, not code |
| Per step | the screen shifted, a column or row added, and the colour chase | a screen drawn whole for each character crossed (two a step east or west, one north or south), and 16 bytes ANDed a sprite | about the same |

So the view itself is cheap to show; what it costs is data, and the
reason is that each town is drawn ahead, whole, rather than built from a
shared set of tiles: every town brings its own map of characters, its own
characters, masks for its squares and a patch for each building. The
four hand-made places (Millford, the castle, Wardlow, Ashcombe) at
Millford's 5 KB would be 20 KB, which is disk space, loaded a place at a
time, not memory. The generated towns can be the same: rather than
generated as the game is played, a set of them generated ahead
(`tools/townref.py` is `tgen.s` draw for draw) and drawn by `mkiso.py`,
the game choosing among them. A game meets between nine and thirteen
generated towns (home, one on each continent, the four ports and up to
four of the islands: only four of the open sea's cells have an island,
each a town or a dungeon), so sixteen layouts, dealt out at random each
game, would be about 80 KB of a 1581's 800. In memory it is close to what the engine already spends on a place.
The thing the engine would really have to find is **characters**: 181
here against the 160 the text font leaves, and the count grows with the
art.

## Problems found, and what the experiment does about them

1. **Walls hide the floor behind them.** A map row is only a character
   deep, so a wall two rows high covers the two rows behind it, and a
   house's inside disappears. A building open therefore has its walls cut
   down to one row, as Ultima VII and Diablo do. Squares deeper but no
   taller would hide less.
2. **Sprites and occlusion.** People are hardware sprites. The VIC's
   priority bit was tried first: it puts a sprite behind the character
   pens `%10` and `%11`, but behind everything in them, things beyond the
   sprite too, so someone between two rows of houses was cut by both.
   Instead, a sprite is always in front and masked in software: see
   "Hidden people" below.
3. **Own colours.** Multicolour characters have one own colour each. Where
   two surfaces with different own colours share a character (thatch
   against a wall's side, say), the surface with fewer such pixels draws
   them in its alt pen. It happens most where the yellow thatch's overhang
   meets the ground under it, and in the open buildings' patches; it
   shows as a seam in a slightly different shade. Choosing the art's
   colours with this in mind keeps it small.
4. **Doors on the far walls can't be seen**, because only front and east
   faces show. Three of Millford's five doors are on west walls. Maps for
   this view would want doors on south and east walls, which the town
   generator (`tgen.s`) could place.
5. **People behind a house are hidden**, as in any such game. Where the
   hero is, a white arrow points down at him.

## Roofs

A house's roof rises from its walls to a ridge, a layer of thatch on top
of the walls: `mkiso.py`'s `roof()`. Each square of a building has its
piece of the roof over it, the slope (or the two, where the ridge
crosses it) and, at the building's edges, the thatch's thickness and the
gable wall under it. A piece is convex and its building's walls are
boxes under it, so drawing a square's piece with the square keeps the
painter's order right. A face is drawn if it faces the viewer: the view
is along (east 1, south 2, up 2), so a face whose outward normal has a
positive dot product with that shows. The walls stand two levels high,
window and plaster, under it.

The slopes' edges are not on the characters' diagonals, so the roofs are
painted as polygons, pixel by pixel, and cost characters. To keep that
down, their art repeats every character (4 pixels by 8), so a slope is
the same character all over and only its edges differ, and the thatch's
thickness at the eaves is a character row, so the slope starts on a row.
The ridges run along the view, pitch 1 (a rise of one level a square),
the roof standing a quarter of a square out past the walls all round: a
timbered gable in front, the west slope lit and the east one in shade.
Other ways, with the same art (`--ridge`, `--pitch`, `--overhang`;
`--side` draws the town from another side, as pictures):

![Millford's roofs: ridges along the view with the overhang, as the program draws them; ridges across the view, pitch 0.5, no overhang; ridges along each house's longer side, seen from the west](isotown/roofs.png)

| Ridges | How it looks | Characters, one view |
|---|---|---|
| Along the view, pitch 1, overhang ¼ (the program) | A gable in front, timbered, and both slopes, lit and shaded, the eaves standing out over the walls | 181 with the patches |
| Across the view, pitch 0.5, no overhang | The near slope, a dark band of the far slope above the ridge, the gable at the east end | 120 |
| Along each house's longer side (`--ridge long`) | As a real town: across the view or along it as the house lies | 116 from the south, 191 from the west |

The overhang costs the most characters, its edges falling between rows.

**Taking a roof off**: only the
building you step into (its doorway or its floor) opens. For each
building `mkiso.py` draws the town again with that building's roof off
and its walls cut down to a level, the rest as they were, and keeps the
rectangle of characters that changed: a patch, 126–209 bytes, about 120
packed. Each square knows its building (the top four bits of its flags;
a door the building it opens into). Stepping in, the program unpacks the
patch, keeps what it covers and copies it over the map; stepping out, it
copies that back: a jiffy either way. People in a building that is
roofed are not shown, as in the game; in the open one they are masked by
what the open drawing has in front of them.

## Hidden people

Walking between buildings, people are often partly behind something. A
sprite here is always in front of the town, and what is nearer hides it
through a mask: for each square, roofed and with its building open,
`mkiso.py`'s `mask_of()` works out which of a sprite's 8 × 16 pixels a
nearer column covers there. The distinct masks are a table (49 of them),
and each square has its mask's number. The program copies a person's
sprite with those pixels cleared, and the town's own pixels show
through: a head over a hedge or the inn's counter, a body between a
tree's leaves, a shoulder out from behind a wall, and what is behind
someone stays behind him, which the VIC's priority bit could not do. It
costs 16 bytes ANDed a sprite a step.

Where a mask leaves less than 40% of the hero (`mkiso.py`'s `HIDDEN`),
as in an alley with a house on its south side, the square says so, and
the program shows a white arrow pointing down at where he stands instead
of what is left of him. It blinks, a quarter of a second on and a quarter
off, so that it is not taken for something in the town. The rest are
simply hidden, the party's two too.

![Outside the gate behind the trees, the arrow, the party under it; inside the inn, the party and the innkeeper behind the counter, the other houses roofed; in an alley behind a house, the arrow and the wizard; behind the inn's gable, the arrow](isotown/vice-masks.png)

The sixteen sprite blocks are at `$E000`, RAM under the KERNAL, which
the VIC reads in bank 3. A step's party is masked for the squares they
step from until half way, then for the squares they step onto. The
character set is there too, at `$F000`: at `$D000`, under the I/O,
VICE's VIC showed the character ROM.

## People

**The party.** The hero walks with two of the party, an archer and a
wizard (`mkiso.py`'s `PARTY`), who start on his square and follow him.
(In the game, the rest of the party: up to three.) They do not walk in
single file but about him, each step taking a square within two of his,
a little apart from one another and with a little chance in it
(`src/iso/follow.s`), under his roof or none as he is. Where no such
square will do, as when he goes through a door, a member takes the trail
(the square the one ahead has just left) and hurries, two squares a
step, until it is near him again. When he steps onto one of theirs, he
and that one swap places. They are masked as anyone is, and a roof hides
them as it hides the town's people.

**Sprites.** The party's three, Millford's five (three of whom are in
shops, so hidden under a roof until you go in) and eight more standing in
the streets for the experiment (`assets/iso.txt`'s `crowd` line) are
sixteen people: twice the VIC's eight, two of which are the map's
rounded corners (as the world's and the fight's: sprites 0 and 1, the
top two and then, from an interrupt on line 110, the bottom two).
`src/iso/isomux.s` shows the people as the fight does
(`src/fight/mux.s`): once a step the program sorts everyone shown by how
high they stand and gives each a real sprite in turn, 7 down to 2 and
round again; the first six are set at the top of the frame, and each one
after takes the sprite of the one six before it, from a raster interrupt
on the line that one is done with. Handing them out from 7 down keeps the
painter's order among people too: of two that overlap, the nearer one is
lower on the screen and has the lower sprite, drawn in front. One with no
room (seven standing on two neighbouring rows) is left out of that
frame.
The interrupt also does the flip, so a new screen and the sprites drawn
for it change in the same frame.

## Smooth scrolling

A step is eight frames, as the engine's: east or west 16 pixels, two a
frame; north or south 8 up and 8 across, a pixel a frame each way. The
camera is in pixels, the hero held in the middle of the window and the
window kept on the map. The hardware's fine scroll does the pixels, and
each time the camera crosses a character the screen flips to the other
one, drawn whole from the town's character map (in the engine the back
screen is the front one shifted, with a new row or column; here the town
is one map of characters already, so a window copy is all it takes, and
costs the same).

`walk()` writes a step as a **script**, frame by frame: the fine scroll,
how far the camera has moved, how far each of the party has walked, and
which frames flip. `isomux.s`'s interrupt plays it a frame at a frame,
moving every sprite back by the camera's move and the party on by their
walk, so the step keeps time whatever the program is doing. The program
meanwhile draws the next flip's screen into the hidden one (half at a
time, `service()`), as soon as the one before is shown; a flip whose
screen is not drawn yet waits, the frame before it shown again. Two
scripts and two plans are kept, so the next step is made while this one
plays and the interrupt takes it up the frame after this one's last: a
held key walks on with no frame between steps, and a key at rest starts
the step on the next frame.

The time is tight in places, and three things make it fit:

- **Where the camera rests.** At rest the camera is 3 pixels into a
  character across and 4 down. A step north or south then crosses a
  character both ways on the same frame (the fifth or fourth), so it
  flips once, not twice; east flips on the third and seventh frames,
  west on the second and sixth. From 2 and 2, a step north flipped on
  the third and sixth, and the sixth's screen could not be drawn in time.
- **What comes first.** The flips' screens of the step that is playing
  are drawn before anything of the next step is made, and the party's
  masks are changed between the halves of a screen.
- **Assembly where C was slow.** The plan (sorting the people, handing
  out the sprites) and the script are in `isomux.s`; in C they took four
  frames between a key and the step. The town's people are handed to the
  sort already in order, so it has only the party to move.

What is left: a step west from rest shows its first frame twice (its
first flip is on the second frame, and its screen takes nearly two to
draw), and stepping into or out of a building pauses about six frames,
the steps before it finished, the roof patched (a jiffy), the people
inside dressed and the screen redrawn whole. Near the map's edges, where
the camera stops, a step's flips can come sooner and wait.

## The text window

The engine's text window, rows 22-24 under the map, takes 96 of its
character set's 256 for its letters ($A0-$FF), which leaves the map 160,
and Millford wants 181. Nothing in the window can be cut to fit: the
party's names are drawn in Puyallup into 72 characters of their own,
which are the 96's (stname.s), and `sm_say` puts the letters back over
them whenever something is said.

So the window gets a set of its own. It already has a raster split above
it, which sets the fine scroll that keeps it still; one more write there,
to `$D018`, shows the window from another character set, and the
interrupt at the bottom of the frame puts the map's back. The map then has
all 256 characters, and the window its 96 letters and, separately, the
names' 72 (168 in all), so the swapping in `sm_say` goes too.

`isotown` has it: the map is rows 0-21, as the engine's, and under it the
window, laid out as the engine's (`src/ow/stlow.s`): the party's health,
the wizard's magic, the names in Puyallup, the draughts, arrows, food and
gold; and before the first step, something said in their place, as the
engine greets a new game. Its letters are the engine's (`mkowfont.py`'s),
at `$C800`, with the names after them, drawn by `mkiso.py` (the engine
draws them as it starts; here the party is the experiment's own). The
split is `isomux.s`'s, after the people's events: the sprites go off, so
nobody is drawn over the window, and the vertical scroll goes from 3 to
7, so the window starts four lines lower, at the engine's `$E7`, with the
same black band above it; then the window's background and character set.

![The text window under the map: each member's health, the wizard's magic and the name; the draughts, arrows, food and gold; and the greeting before the first step](isotown/vice-window.png)

**In the engine** the set must be in the VIC's bank ($4000-$7FFF), which
is full: the screens and the map's characters, ten sprite blocks at
`$5000-$527F`, code to `$59FF`, the overlay slot and more sprites to
`$7FFF`. A character set only needs the characters that are drawn, so the
window's could be at `$5000` past the sprite blocks: the 96 letters in
768 bytes (`$5280-$557F`), or with the names' own 1,344 (to `$57BF`).
That much of the code at `$5280-$59FF` (VICTOP and HIGH) would have to
move, under the KERNAL, to TAIL or to `ow-data`, as CLAUDE.md says room
is usually found. The split's interrupt gains a write, and the flip's
interrupt writes `$D018` every frame, not only on a flip.

## Tried and dropped

- **Turning the town** a quarter at a time, to see it from each side:
  four maps and, with the roofs, a character set each (up to 175), a
  fifth of a second a turn. One view is enough; `--side` still draws the
  others as pictures.
- **Double size** (every square twice the size each way, people expanded
  to 32 pixels): bigger, more detailed houses, but a quarter of the view,
  up to 231 characters and three times the memory. `mkiso.py --scale 2`
  still draws it as pictures.
- **Every roof off at once** inside a building, and an `R` key for it:
  the game takes off only the roof of where you are.
- **A hole cut in the town** round a hidden hero (as Fallout does), which,
  square-edged, looked pasted on; and **cutting a sprite off** below the
  first row something nearer covers, which drew the hero over the edge of
  a wall he was coming out from behind.

## Dungeons and fights

`mkiso.py --scene` draws a scene of `assets/iso_scenes.txt` with the
game's own sprites, as pictures (no program shows them): a dungeon level
of the kind the generator makes, in the dungeons' colours
(`assets/iso_deep.txt`), and the grass fight field of
`assets/fields.txt`.

![A dungeon level: with its rock standing two levels and cut down to one; the same at scale 2](isotown/dungeon.png)

The dungeon is rooms and corridors cut out of rock: the rock's top dark,
its faces brown stone, the floor grey flags. It is cheap, 25 characters
for both drawings at scale 1 and 27 at scale 2, because nothing in it is
anything but blocks. But it is where the first problem above bites most:
the rock standing two levels high hides the two rows of floor behind it,
so a room five deep shows three, the stairs down behind a south wall are
not seen at all, and the hero two squares north of a wall is half hidden.
Cut down to a level (top right), the rooms are whole. A dungeon in this
view would be drawn cut down all the time, or cut down round the party,
as Diablo does.

![The grass field: the party of three against three goblins, at scale 1](isotown/fight.png)

A fight is a field seen whole, without scrolling, and the oblique view is
two characters a square across and one more for every row deep: the
game's fields, 20 squares by 9, would be 49 characters wide. The picture
is the middle 15 columns (39 characters); a field for this view would be
15 or 16 squares across. It is 11 rows high, leaving the panel its seven
and some to spare, and 24 characters. At scale 2 a field this size would
be 78 characters wide: fights would stay at scale 1, the people at 16
pixels, as the game has them. The boulders and the trees stand up and
can hide someone behind them, which the fight would have to show (the
masks would do it, a square at a time).

### Dungeons and fights in the game: the plan

Both are to be drawn this way, leaving the overworld the only place the
party walks that is not. Decided: the dungeons first; their levels
painted on the C64 as the generator builds them (not a pool drawn
ahead), so they stay as varied as they are; and the fields narrowed to
15 squares by 9, which is what fits 40 columns (a rule change: less
room to run and to shoot across).

**The painter** (`tools/mkdeep.py`). A level is drawn as the scene's,
at scale 1 and cut down to a level, so that no rock hides the floor
behind it. Then every character is painted by three squares at most:
the one whose ground its row is and two of its neighbours, which two
depending on the character's parity (`(-1,0) (0,0) (0,1)` or
`(0,0) (0,1) (1,1)`, x east and y south), and each face's art is tiled
from the face, not the screen. So a character is a table's: for six
glyphs (floor, rock, not yet seen, the way down, the way up, a chest)
that is 2 × 6³ = 432 entries and 50 characters, and painting a 48 by 32
level, 128 by 33 characters, is three loads and a lookup each. As the fog
lifts off a square, the six characters it paints are painted again.
`mkdeep.py --check N` paints N random levels by the table and compares
them with `mkiso.py`'s drawing of the whole (the test suite's
`deep-painter`). What has not been seen is a black block a level high
(`?` in `assets/iso_deep.txt`), so it hides what is behind it as rock
does, and shows nothing.

Steps, each to be played and tested before the next:

1. **Done**: the painter's table, checked (above).
2. **Done**: `owdeep`, `src/owiso.c` built again with `ISO_DEEP` (its
   head says what differs), a program of the open world as `owiso` is,
   sharing its scrolling, multiplexer and masks (`src/iso/`). It builds
   a level with the game's generator (`dungeon_build()`,
   `src/lib/dungeon.c`), works out each square's flags
   and paints the map from the table (`src/iso/deep.s`; the table, the
   characters and the masks made by `mkdeep.py --emit`), and lets the
   party walk it, smooth as in a town. A sprite is hidden only by the
   two squares in front of it, so a square's mask is one of four, by
   whether each stands up (`mkdeep.py`'s `masks()`). The engine
   hands over (`engine.c`'s `into_dungeon()`: `OWB_DEEP`, or `OWB_BACK` where
   they stood); `+` and `-` take the stairs, up from
   the first level is out to the world, and the keeper (for now a figure
   in red) is walked into for the fight. A level takes about a second:
   the generator 0.45 s, the flags 0.2 s, the painting 0.4 s, with the
   last view up and the music going. Checked on the Hollow Crown's
   levels: the map and the flags are, byte for byte, what `mkdeep.py`
   paints.
   Its monsters, its loot, the sea caves and the castle's dungeon came
   after (4 and 5, below); it has no `L` yet.
3. **Done**: the fog. The classic game's sight (round the hero, along the
   corridors, the room come into), but three rays each way, seeing what is beside them too, for
   corridors the generator now cuts three wide (rooms 5-10 by 4-7), so
   that a corridor is seen its whole width, walls and all; a ray cast
   from the last square, along the step's way, is not cast again (its
   fog is the same, checked bit for bit on three walks). It is kept in
   the game block's `OWG_FOG`, so that what is seen stays seen between
   owdeep and the engine (whose one ray a way sees less now: owdeep's,
   before the wider rays, was checked against it on a walk, bit for bit),
   and the map and flags are checked against `mkdeep.py`'s painting of
   what was seen. What is new is kept in a box
   for each source (round the hero, each ray, the room), and drawn a row at a time: only what is round the hero as a
   step sets out, so that its screens show it; the rays, the room and
   their drawing while the step plays, a row at each turn of the main
   loop, shown at the next step's screens, or the screen redrawn once
   the party stands. A step's own share is some 10,000 cycles, a row
   2,000-12,000. Over a 50-step walk through three rooms (the
   `openworld-deep` golden's level, then west, south and east) the
   frames a step stood waiting on its screen are as many as without
   the fog, 4 on PAL, 7 on NTSC; the frames the party stood between
   steps with a key typed, 5-6 against 4 on NTSC, 7-12 against 2 on
   PAL, most of them a start from standing, the keys typed ten at a
   time.
4. The monsters, in groups of one kind, each of them on the map as a
   sprite of its own, masked by what is nearer as the party is; a group
   out of the hero's sight is not on the map and does not move. One in
   sight comes for the party, a square a step, and once all of it is
   close it starts a fight: not on a field of its own but **where they
   meet** (a placed fight). owdeep
   leaves the 15 by 9 squares round the party and the foes under the
   KERNAL (`hand_off()`: their rock, seen or not, and everyone's square:
   `q4k/ow.h`'s `OW_PLACED`); owtown writes the rock
   over `f.floor` before it loads the module (`ow_fight.c`'s
   `placed_field()`), and the module starts everyone where they stood
   and scatters nothing (`fight.h`'s `FH_PLACED`), any open square on a
   side being a way out; then back to owdeep (`OWB_BACK`), the dead gone.
   Running the fight in owdeep itself, with no load and no change of
   screen, does not fit: the rules are some 14K, owdeep has under 1K
   free. **Done**: the placed fight, the keeper's and the groups';
   owdeep's third file, `owdeep.lo` (`$B300-$CCFF`), for what has no
   room in MAIN or HIGH (the generator, moved out of MAIN, the hand-off,
   the groups' placing, waking and pictures, the chests; the C stack, which
   static locals keep shallow, down to `$CD00-$CE34`, and the names'
   drawing moved to `$92D2`, past the map); the groups (`owiso.c`'s `crowd()`,
   the game block's six a level, each its leader's square
   and kind, over the sea a quarter of them the land's natives, how many
   it is told each time), their turns in
   `src/iso/deepfoe.s`, a group at each turn of the main loop while a
   step plays; the keeper not hostile until the party has talked to them
   (walked into, the talk, then the fight), and once met (`OWG_MET`) a
   foe that starts the fight when the hero is close and in its sight.
5. The rest of a dungeon. **Done**: the stairs between levels; the
   chests (stepped onto, each a `looted[]` bit,
   and left open once taken, a glyph of the painter's own, `c`:
   `chests()`, `chest()`, and `deep.s`'s `deep_redo()` for the square);
   the sea caves (made for the level they were found at, `isl_peek()`;
   the chest at the end owtown's to give, `OWB_HOARD`; falling in on the
   way out, which the engine does as it starts, `OWG_FELL`); the
   castle's own dungeon (its chest the Sigil's, open once the Sigil is
   held; up out of it onto the castle's stair, which the engine hands to
   `owiso` as it starts, `OWG_STAIR`). **To come**: `L`.
6. **Done**: the engine's dungeon overlay is gone, with its tile set,
   its gliding monsters and its fog, and nothing is loaded for a dungeon
   but owdeep: the hand-over is the core's, `into_dungeon()` in
   `src/ow/engine.c`.

Then the fights:

7. **Done**: the fields at 15 by 9: `FW` in `fight.h`,
   `assets/fields.txt` and `mkfields.py`, the way out and where each
   side starts, and the balance looked at again (`tools/balance.py`: a
   lone warrior's fights against the four keepers took as many rounds
   and draughts as before, give or take one, so the rules stand).
8. **Done**: the fields drawn this way, painted on the C64 as a
   dungeon's level is, so that what the fight scatters on them
   (boulders, bushes, puddles) is still in a different place every
   time. `mkfields.py` writes into each field's file what it is made of
   (each square's class, what it looks like: six at most, the black
   beyond it one), the characters, the painter's table and the masks,
   from `assets/iso_fields.txt` (a bush, a boulder, a wall cut down to a
   level, and the ground); the fight scatters on the classes and
   `src/fight/paint.s` paints the picture, 39 characters by 10 (its
   `paint()` in `mkfields.py`, checked against `mkiso.py`'s drawing of
   each field, plain and scattered on). A sprite is cut by the two
   squares in front of it, as owdeep's: every plan, `mux.s` has
   `paint.s` copy each one with something in front of it, cut, into a
   spare block (the old corners' four, and seven where the painter's
   table was), and puts its own block back after. The field is a
   parallelogram on black, so the rounded corners went, which gives the
   multiplexer all eight sprites: rows of squares are half as far apart
   as they were, so a crowd is three rows now, not two. A big monster's
   four sprites stand on its front row as a block. The module has 12
   bytes to spare (the interrupt's sprites set in a loop paid for it,
   and what the painter reads is the field's file's, not the module's).

## What it would take to make it the game's

The experiment draws each town **offline**, in Python. The game can't
work that way everywhere:

- **Generated towns** (`tgen.s`) can be generated ahead, a set of them,
  and drawn offline as Millford is (above, "Against the engine"). Drawing
  them on the C64 instead, as they are generated, would need a painter
  there. The way to do that cheaply is the same edge trick the engine uses for
  coasts. The tool would emit a table from (surface above the diagonal,
  surface below it) to a character for every pair that can occur. The
  6502 painter would then write surface numbers into a cell buffer,
  square by square, and finish with one lookup per character. A ridged
  roof is pieces that are not on the diagonals, so it would come as
  pictures drawn ahead, one per size of building. Surfaces with
  see-through pixels (the signs, the trees' trunks) need their
  combinations listed too, or have to go.
- **Smooth scrolling**: `isotown` does it (above, "Smooth scrolling"),
  with a script per step played by the interrupt. In the engine,
  `smooth.s` builds the back screen by copying the front shifted, plus a
  new row or column; here the new row or column would come from the
  town's character map instead of being expanded from metatiles. A step
  north is a diagonal shift, which the engine already makes for its
  aslant moves.
- **Characters**: this view wants about 180 for a town, each town its
  own, and the engine's text window takes 96 of the 256. Giving the
  window a set of its own frees them (below, "The text window"), at the
  cost of finding it room in the engine's VIC bank.
- **The overworld** is a larger job. Its land already has three levels,
  which suit this view. But it is generated, has its edges and blends,
  land fog, roaming monsters and the sea. Composed whole it would be
  192 × 67 characters, about 13 KB, so it would need the C64-side painter
  and probably the REU or the vault. It is best left until the towns are
  settled.

- **People who walk.** The party follows the hero; the town's people
  stand. Walking them needs their
  squares in the squares' table to change, and a mask looked up for each
  every step, which the program already does.

## Making it the game's

1. **Done**: `owiso` on the game's disk (and in the REU's cache), Millford
   in and out from the open world. The engine hands over (`into_town()` in
   `engine.c`); coming back from another program goes straight to
   `owiso` (or `owdeep`), each of the party where they stood
   (`ow_back()`, `OW_STOOD`).
2. Talk, shops and inns, Garrett's gate, the engine's other keys
   (**done**: `talk_to()`, `gate_shut()`, `command()` in `owiso.c`; the
   town's loot is `+`, as in the engine, and `N` and `F3` load OW-DATA
   back first, which the bootstrap expects to find; the diagonals; the
   castle's stair, `stair()`). People shift their feet as the engine's
   do, every sixteen jiffies: each shape has a second frame (the party's
   figures' second, `iso_figs`, and the villager's sunk a row, `ISO_BOB`,
   as `tools/figures.py`'s `bob()`), and `fidget()` dresses everyone shown
   again in it, only while the party stands (a step's frames have enough
   to do). Still to do: `1`/`2`, the slow walk (the step's script is eight frames; a slow one sixteen).
   `L` does nothing in a town.
3. The castle, Wardlow and Ashcombe drawn (**done**): water, carpet,
   chests, the stair, the throne, the locked door, the drawbridge,
   shelves, books, the forest and the magic sign in `assets/iso.txt`, and
   the castle's own slate roofs and two-level stone walls (`@castle`: a
   surface, column or palette for one town alone). The drawing's pad has
   two rows of open ground south of every map (`mkiso.py`'s `squares()`),
   as the pool's own, so a wall on the map's last row shows. owiso opens
   the castle's chests when stepped on (`arrived()`), says where its
   stair is, and puts a party come up from below on it (`OWB_ISO` with
   `arg` 1, from `into_town()`). From the south, the stair room and the
   alcoves of the throne room's chests are behind walls: the hero there
   is the arrow. A taken chest is drawn open: for each chest the town's
   file has a patch of the characters that change when it is drawn open
   (against the town roofed, or with the chest's building open, which
   hides it otherwise), which owiso lays over the map as the town loads,
   as the building opens, or as the chest is emptied (`open_chests()`).
   A chest none of which shows from the south has none: so the castle's
   east one, behind the throne room's wall, and most of the west one.
   Maps for this view want chests, like doors, where the south sees
   them.
4. The generated towns (**done**): sixteen layouts generated ahead into
   `assets/towns.txt` (**done**: `town made0` to `made15`, written once by
   `tools/mktownpool.py` with `tools/townref.py`'s buildings, laid out by
   the view's rules that `tools/isoreport.py --check` holds every town
   to, and hand-editable since;
   `mktowns.py` leaves them out of the engine's tables, `checkmap.py`
   checks them, and `mkiso.py` draws them, at about 3K a town). Each
   keeps the ground it was made with. The pad round every town is open
   grass (it was wood, two levels tall, which hid the south wall and the
   way out).
   Each is drawn into `w.N` on the disk, with its game map and people
   (every town's file has them now); owiso's `deal()` picks its layout from the seed and the
   town, `town_name()` names it as the engine did, and `talk_to()` makes
   home's item shop sell magic. The generator (`tgen.s`) is in neither
   engine now; `isletest` still checks its model against it.
5. The town overlay is gone (**done**), with its two tile sets and its
   maps: nothing is loaded for a town but owiso and the town's file. The
   way back from a shop, a talk, a screen or a fight is straight to
   `owiso` or `owdeep` (`ow_home()` in `src/lib/ow_back.s`), not by way of
   the engine, which is loaded only on the way out, or for a tune that is
   not the one under the KERNAL.
   The tests are done: the goldens that walk a town walk owiso's, and
   the test settings a town's trip would lose (`enc_always`, `still`)
   are in page 2.

## Known issues

**A load into a town can hang on an emulated 1581.** With VICE's true
drive emulation, about one walk into a town in twelve (and now and then
the load after a talk) stops on a black screen with the disk icon: the
engine loads the town's tune and then owiso straight after (`play_for()`,
then `ow_leave()`), and as owiso's name goes to the
drive, UNLISTEN sends its last byte with EOI and the KERNAL waits at
`$ED55` for the drive's acknowledgement, which it has missed (the stack:
the stub's LOAD, `$F4CB`, the serial OPEN's `$F657`, UNLISTEN, LISTEN's
`$ED1C`; `$94`/`$95` hold the waiting `o`). It is not the test harness
(a run VICE was left alone through stalled the same way), nor the
corners' NMI (`disk_on()` and `sm_quit()` leave none), and loads on
`main`, the same stub and icon, never did; why this one misses it was not
found. A real 1581 may do the same; the virtual drives the game is meant
for (a TeensyROM+'s TDrive, the C64 Ultimate's, VICE's served loads) do
not wait on the bus that way. So `openworld-talk`, which walked into
Millford on the emulated drive to try RUN/STOP during a LOAD, runs with
`--fastdisk`, as the other town tests do.

## Where things are

| | |
|---|---|
| The program, its keys and its memory | `src/owiso.c` (head), `cfg/c64-owiso.cfg`; a town's file, `cfg/iso-town.cfg` |
| The dungeons' program, owdeep: owiso.c with `ISO_DEEP`, the painter, its memory | `src/owiso.c` (head), `src/iso/deep.s` (head), `cfg/c64-owdeep.cfg`; the hand-over, `into_dungeon()` in `src/ow/engine.c` |
| The made towns' pool, and the hand-over | `include/q4k/isotowns.h` (generated), `into_town()` in `src/ow/engine.c` |
| A step, smooth: its script, the flips' screens drawn | `walk()`, `service()` in `owiso.c`; `mx_script()` and the interrupt in `src/iso/isomux.s` |
| The window copy, colour RAM, unpacking | `src/iso/isodraw.s` |
| The people's sprites, multiplexed, and the text window's split | `src/iso/isomux.s` (head), its `mx_plan()` |
| The text window's lines | `say()`, `names()` and `party_lines()` in `owiso.c`; its letters, `text_set()` in `tools/mkiso.py` |
| The geometry and the art | `assets/iso.txt` (head); the dungeon's `assets/iso_deep.txt` |
| The dungeon and the fight drawn as pictures | `assets/iso_scenes.txt` (head), `tools/mkiso.py --scene` |
| The dungeon painter's table, and its check | `tools/mkdeep.py` (head), `assets/iso_deep.txt` |
| The drawing, the roofs and their patches, the character set, the people's masks, the packing | `tools/mkiso.py` (head) |
| What it makes (generated, checked in) | `src/iso/iso_data.s`, `.h`; a town's `src/iso/t_NAME.s`; `mkdeep.py`'s `src/iso/deep_data.s`, `.h`, `.inc` |
