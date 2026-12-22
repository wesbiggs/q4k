# An oblique (2.5D) view: feasibility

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
towns, the castle and the dungeons. The program `dist/isotown.prg` shows
Millford that way, and you can walk around it; `dist/isotown2.prg` is the
same with every square twice the size (below, "Double size"):

```bash
make dist/isotown.prg dist/isotown2.prg
```

```bash
tools/run.sh dist/isotown.prg
```

```bash
tools/run.sh dist/isotown2.prg
```

Keys: `WASD`, or cursor up and down, to walk; cursor left and right to
turn the town a quarter and see it from another side; `R` to take every
roof off. A roof comes off by itself when you step into its building.

| Roofed, the whole map (`tools/mkiso.py --png`) | Open: the walls cut down, the insides shown |
|---|---|
| ![](isotown/roofed.png) | ![](isotown/open.png) |

| In VICE: the gate | Up the street | Inside the inn |
|---|---|---|
| ![](isotown/vice-gate.png) | ![](isotown/vice-street.png) | ![](isotown/vice-inn.png) |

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

| Millford | `isotown` (scale 1) | `isotown2` (scale 2) |
|---|---|---|
| A square | 2 characters wide, 1 deep, a height 1 row | 4 wide, 2 deep, a height 2 rows |
| Squares on screen | about 20 across, 25 deep | about 10 across, 12 deep |
| Squares, padded with wood all round | 36 × 28 (3 of wood) | 32 × 24 (1 of wood) |
| One view's character map, from the south | 100 × 35 = **3,500 bytes** | 176 × 60 = **10,560 bytes** |
| From the east or west | 92 × 43 = 3,956 bytes | 160 × 76 = 12,160 bytes |
| All eight maps (four sides, roofed and open) | 29,824 bytes | 90,880 bytes |
| Packed, with the squares' tables, their masks and each side's character set | **16,668 bytes** | **23,632 bytes** |
| Masks for the people (below, "Hidden people") | 86 (1,376 bytes) | 73 (1,168 bytes) |
| Unpacking a side's character set and squares, and its map, when the town turns | 7 and 5–6 jiffies (~0.2 s) | 6 and 14–17 jiffies (~0.35 s) |
| Unpacking the other map, going in or out of a building | 6 jiffies (0.1 s) | 14–17 jiffies (~0.25 s) |
| Distinct characters, a side (each side has its own set: below) | **156–175** (the engine has 160 below the text font; 90 before the roofs) | **193–231** |
| Characters where two surfaces wanted different own colours, all eight maps | 508 | 823 |
| Copying a 40 × 25 window into the back screen | ~18,000 cycles (counted from the code) | the same |
| Colour RAM from the screen | ~22,500 cycles (counted) | the same |
| The whole program | 21.3 KB | 27.9 KB |

The unpacking is timed by the program itself (the probe's scratch bytes 0
and 1, in jiffies of 1/60 s). Only one of a side's two maps is kept
unpacked, roofed or open: both did not fit at scale 2. The roofs' overhang
adds two rows to a map. The other
hand-made towns are 2.2–3.3 KB a view at scale 1 (before the roofs, which
add two rows). The largest a town can be (40 × 25) would be 4.2 KB.

## Problems found, and what the experiment does about them

1. **Walls hide the floor behind them.** A map row is only a character
   deep, so a wall two rows high covers the two rows behind it, and a
   house's inside disappears. The open view therefore cuts walls down to one
   row, as Ultima VII and Diablo do. Doubling everything (`isotown2`)
   does not change this: depth and height grow together, so a wall two
   levels high still covers two rows of squares. Only squares deeper but
   no taller would hide less.
2. **Sprites and occlusion.** People are hardware sprites. The VIC's
   priority bit was tried first: it puts a sprite behind the character
   pens `%10` and `%11`, but behind everything in them, things beyond the
   sprite too, so someone between two rows of houses was cut by both.
   Instead, a sprite is always in front and masked in software: see
   "Hidden people" below.
3. **Own colours.** Multicolour characters have one own colour each. Where
   two surfaces with different own colours share a character (thatch
   against a wall's side, say), the surface with fewer such pixels draws
   them in its alt pen. That happened in 11–27 characters a map before
   the roofs, and in several times that with them, mostly where the
   yellow thatch's overhang meets the ground under it; it shows as a seam
   in a slightly different shade. Choosing the art's colours with this
   in mind keeps it small.
4. **Doors on the far walls can't be seen**, because only front and east
   faces show. Three of Millford's five doors are on west walls and don't
   show from the south. Turning the town (below) shows them from another
   side; otherwise maps for this view would want doors on south and east
   walls, which the town generator (`tgen.s`) could place.
5. **People behind a house are hidden** in the roofed view, as in any
   such game. Where the hero is, a white arrow points down at him.

## Turning the town

The town can be seen from each of its four sides, a quarter turn at a
time (cursor left and right). The projection never changes: side *k* is
the map turned *k* quarters clockwise, drawn again with the same art.
`mkiso.py` draws all four, each with a character set of its own, and a
turn unpacks the new side's set, squares and map (the screen is blank
meanwhile, a fifth of a second at scale 1). The hero's square is turned
with the map, and up is always away from the viewer.

![The gate from each side: south (as drawn), west, north, east](isotown/vice-sides.png)

What it costs: three more pairs of maps and character sets, kept packed
and unpacked when the town turns (see the table above for how long that
takes). One set for all four sides was enough before the roofs (124
characters, 34 more than one side's 90), but not with them (271 at scale
1). The east and west sides are 92 × 41,
taller than the screen, so the camera scrolls up and down there too. The
light turns with the camera: front faces are always the lit ones. Only
quarter turns are possible, and a turn is a cut to the new side.

In the game, keeping eight maps (26.7 KB for Millford) is too much. There
the town would be drawn again on the C64 (below) when it turns, one side
at a time, at a cost of a short pause.

## Double size

`isotown2` is the same program over Millford drawn with every square
twice the size each way (`mkiso.py --scale 2`): four characters wide, two
deep, a height two rows. Every edge still falls on a character's border or
its diagonal, so it is the same kind of map. The art is the same, tiled
over the bigger faces, except where a face's art makes sense only once:
`assets/iso.txt` draws a scale-2 window, eave, plaster and door
(`window:2` and so on), 16 pixels by 16, one to a storey.

![isotown2 in VICE: the gate, turned to the west, up the street, inside the inn](isotown/vice-scale2.png)

What it gives: bigger, more detailed houses, one window to a storey with
its timber frame, and a scene that reads at a glance. The people are
doubled too (the VIC's sprite expansion), 32 pixels tall, two storeys of a
house, as a person is two levels of a wall: blocky, but in proportion.

What it costs:

- **A quarter of the view.** About 10 squares across and 12 deep: less
  than the game's 20 × 11 today, and a town is seen a corner at a time.
- **Characters.** Up to 231 a side with the roofs, past the 160 the
  engine has (the text font has the rest). Bigger faces mean more places
  where two surfaces and their art's phases meet. It would need plainer
  art, or the text window's font out of the set.
- **Memory.** Each view's map is three to four times as big (10.6–12.2 KB),
  so it is more than the 4 KB the engine's `WORLD` keeps for a place.
  Packed, the whole town from all four sides is 23.6 KB. In the game it
  would have to be drawn on the C64 a side at a time into a bigger buffer,
  or kept packed and unpacked (about a third of a second a turn, and a
  quarter going into or out of a building).
- **Colour.** Twice as many characters where two own colours meet.

Neither scale changes how much a wall hides (above) or what the program
costs a step: a window is still 1,000 characters copied.

## Hidden people

Walking between buildings, people are often partly behind something. A
sprite here is always in front of the town, and what is nearer hides it
through a mask: for each square, roofed and open, `mkiso.py`'s
`mask_of()` works out which of a sprite's 8 × 16 pixels a nearer column
covers there (at scale 2 a sprite's pixel is two by two of the screen's,
covered if half of them are). The distinct masks are a table (86 of
them, 1.3 KB), and each square has its mask's number. The program
copies a person's sprite with those pixels cleared, and the town's own
pixels show through: a head over a hedge or the inn's counter, a body
between a tree's leaves, a shoulder out from behind a wall, and what is
behind someone stays behind him, which the VIC's priority bit could not
do. It costs 16 bytes ANDed a sprite a step.

Where a mask leaves less than 40% of the hero (`mkiso.py`'s `HIDDEN`),
as in an alley with a house on its south side, the square says so, and
the program shows a white arrow pointing down at where he stands instead
of what is left of him. The townsfolk are simply hidden.

![isotown2: outside the gate behind the trees, the arrow; inside the inn, the hero and the innkeeper behind the counter; in an alley behind a house, the arrow; turned to the west, behind a roof, the arrow](isotown/vice-masks.png)

Each screen has its own six sprite blocks (`$E000` and `$E180`, RAM under
the KERNAL, which the VIC reads in bank 3), so a masked sprite changes
with the screen it belongs to. The character set is there too, at
`$F000`: at `$D000`, under the I/O, VICE's VIC showed the character ROM.

Two other ways were tried before this, and dropped: a hole cut in the
town round a hidden hero (as Fallout does), which, square-edged, looked
pasted on; and cutting a sprite off below the first row something nearer
covers, which drew the hero over the edge of a wall he was coming out
from behind.

The masks are a sprite-sized version of drawing the nearer thing again
over the person, as a sprite of its own: they give the same picture
without spending sprites, since the town's pixels are already on the
screen under the hole the mask makes.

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
thickness at the eaves is a character row at either scale, so the slope
starts on a row. The programs lay the ridges along the view, pitch 1
(a rise of one level a square), the roof standing a quarter of a square
out past the walls all round: a timbered gable in front, the west slope
lit and the east one in shade. Other ways, with the same art
(`--ridge`, `--pitch`, `--overhang`):

![Millford's roofs: ridges along the view with the overhang, as the programs draw them; ridges across the view, pitch 0.5, no overhang; ridges along each house's longer side, seen from the west](isotown/roofs.png)

| Ridges | How it looks | Characters a side at most, scale 1 / 2 |
|---|---|---|
| Along the view, pitch 1, overhang ¼ (the programs) | A gable in front, timbered, and both slopes, lit and shaded, the eaves standing out over the walls | 175 / 231 |
| The same with no overhang (`--overhang 0`) | Flush with the walls, boxier | 141 / 181 |
| Across the view, pitch 0.5 (`--ridge x --pitch 0.5 --overhang 0`) | The near slope, a dark band of the far slope above the ridge, the gable at the east end | 129 / 165 |
| Along each house's longer side (`--ridge long`) | As a real town: across the view or along it as the house lies, and turning with the town | 176 / 219 |

The ridges along the view whichever side the town is seen from are a
cheat: a house's ridge turns with the camera. `--ridge long` is the
honest version, and fits as well. A pitch of 1 across the view puts the
far slope edge-on and the roof reads as flat, hence 0.5 for that one. The
overhang costs the most, its edges falling between rows: a quarter of a
square costs more characters at scale 2 than half of one (231 against
203), whose edges fall on rows there. With every side's set its own, the
limit is 256 a side; all four sides in one set came to 271 at scale 1.

## Dungeons and fights

`mkiso.py --scene` draws a scene of `assets/iso_scenes.txt` with the
game's own sprites, as pictures (no program shows them): a dungeon level
of the kind the generator makes, in the dungeons' colours
(`assets/iso_deep.txt`), and the grass fight field of
`assets/fields.txt`.

![A dungeon level: at scale 1 with its rock standing two levels and cut down to one; the same at scale 2](isotown/dungeon.png)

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

## What it would take to make it the game's

The experiment draws each town **offline**, in Python. The game can't
work that way everywhere:

- **Generated towns** (`tgen.s`) and **roofs coming off one building at a
  time** need the drawing done on the C64. The way to do that cheaply is
  the same edge trick the engine uses for coasts. The tool would emit
  a table from (surface above the diagonal, surface below it) to a
  character for every pair that can occur. The 6502 painter would then
  write surface numbers into a cell buffer, square by square, and finish
  with one lookup per character. A building's roof is a patch over its
  rectangle; a ridged one is pieces that are not on the diagonals, so it
  would come as pictures drawn ahead, one per size of building and side. Surfaces with see-through pixels (the signs, the trees'
  trunks) need their combinations listed too, or have to go.
- **Smooth scrolling**: `smooth.s` already builds the back screen by
  copying the front shifted, plus a new row or column. Here the new
  row or column would come from the town's character map instead of
  being expanded from metatiles. A step east is two characters, as now; a
  step north is one character up and one right, which is a diagonal shift
  the engine already makes for its aslant moves.
- **Memory**: one view of the largest town (40 × 25) is 4.2 KB from the
  south, about the size of `WORLD` (`$B000`, 4 KB), and 5.3 KB from the
  east or west, which would need more room. Every existing town fits from
  any side. The open view can be patched per building rather than kept
  whole.
- **The overworld** is a larger job. Its land already has three levels,
  which suit this view. But it is generated, has its edges and blends,
  land fog, roaming monsters and the sea. Composed whole it would be
  192 × 67 characters, about 13 KB a view, so it would need the C64-side
  painter and probably the REU or the vault. It is best left until the
  towns are settled.

## Suggested next steps

1. Choose the scale: compare `isotown` and `isotown2` by eye. If neither
   is right, squares deeper but no taller (2 wide, 2 deep, a height 1) are
   the one geometry that hides less behind walls, and `mkiso.py` would
   need its depth and height scales apart.
2. Do an art pass in `assets/iso.txt`: furniture and signs, the castle's
   glyphs (water, drawbridge, throne room); and decide whether the roofs'
   ridges turn with the town (`--ridge long`, above).
3. Add smooth scrolling to `isotown` by borrowing `smooth.s`'s
   double buffer and colour chase.
4. Write the C64-side painter (surface pairs to characters), so that
   `tgen.s`'s towns and the castle work, and roofs come off one
   building at a time.
5. Then decide whether the town overlay (`src/ow/town.c`) draws this way
   behind a switch.

## Where things are

| | |
|---|---|
| The program, its keys and its memory | `src/iso/isotown.inc` (head), `cfg/c64-iso.cfg`; `src/isotown.c` and `src/isotown2.c` are it at each scale |
| The window copy, colour RAM, unpacking | `src/iso/isodraw.s` |
| The geometry and the art | `assets/iso.txt` (head); the dungeon's `assets/iso_deep.txt` |
| The dungeon and the fight drawn as pictures | `assets/iso_scenes.txt` (head), `tools/mkiso.py --scene` |
| The drawing, the roofs, the character set, the people's masks, the packing | `tools/mkiso.py` (head) |
| What it makes (generated, checked in) | `src/iso/iso_data.s`, `.h` (scale 1), `iso2_data.s`, `.h` (scale 2) |
