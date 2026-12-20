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
diagonal, and **the view is still a multicolour character map**. It is the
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
| One view's character map, from the south | 100 × 31 = **3,100 bytes** | 176 × 54 = **9,504 bytes** |
| From the east or west | 92 × 39 = 3,588 bytes | 160 × 70 = 11,200 bytes |
| All eight maps (four sides, roofed and open) | 26,752 bytes | 82,816 bytes |
| Packed, with the squares' tables (and how much of a person shows on each) | **9,074 bytes** | **14,180 bytes** |
| Unpacking a side when the town turns | 11–13 jiffies (~0.2 s) | 29–34 jiffies (~0.55 s) |
| Distinct characters, all four sides | **124** (the engine has 160 below the text font) | **169**: too many for the engine as it is |
| Characters where two surfaces wanted different own colours, all eight maps | 125 (11–27 a map) | 289 |
| Copying a 40 × 25 window into the back screen | ~18,000 cycles (counted from the code) | the same |
| Colour RAM from the screen | ~22,500 cycles (counted) | the same |
| The whole program | 13.3 KB | 18.7 KB |

The unpacking is timed by the program itself (the probe's scratch byte 0,
in jiffies of 1/60 s). The other hand-made towns are 2.2–3.3 KB a view at
scale 1. The largest a town can be (40 × 25) would be 4.2 KB.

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
   Instead, a sprite is always in front and is cut off in software: see
   "Hidden people" below.
3. **Own colours.** Multicolour characters have one own colour each. Where
   two surfaces with different own colours share a character (thatch
   against a wall's side, say), the surface with fewer such pixels draws
   them in its alt pen. That happened in 11–27 characters a map; it
   shows as a seam in a slightly different shade. Choosing the art's
   colours with this in mind keeps it small.
4. **Doors on the far walls can't be seen**, because only front and east
   faces show. Three of Millford's five doors are on west walls and don't
   show from the south. Turning the town (below) shows them from another
   side; otherwise maps for this view would want doors on south and east
   walls, which the town generator (`tgen.s`) could place.
5. **People behind a house are hidden** in the roofed view, as in any
   such game. The hero keeps his head, so he can be found.

## Turning the town

The town can be seen from each of its four sides, a quarter turn at a
time (cursor left and right). The projection never changes: side *k* is
the map turned *k* quarters clockwise, drawn again with the same art.
`mkiso.py` draws all four, with one character set for all of them, so a
turn is only a different map shown, at once. The hero's square is turned
with the map, and up is always away from the viewer.

![The gate from each side: south (as drawn), west, north, east](isotown/vice-sides.png)

What it costs: 34 more characters for the other three sides (124 in all)
and three more pairs of maps, kept packed and unpacked when the town turns
(see the table above for how long that takes). The east and west sides are 92 × 39,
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
- **Characters.** 169 for the four sides, past the 160 the engine has (the
  text font has the rest). Bigger faces mean more places where two
  surfaces and their art's phases meet. It would need fewer sides kept at
  once, plainer art, or characters for one side only, swapped on a turn.
- **Memory.** Each view's map is three to four times as big (9.5–11.2 KB),
  so it is more than the 4 KB the engine's `WORLD` keeps for a place.
  Packed, the whole town from all four sides is 14.2 KB. In the game it
  would have to be drawn on the C64 a side at a time into a bigger buffer,
  or kept packed and unpacked (about half a second a turn).
- **Colour.** Twice as many characters where two own colours meet.

Neither scale changes how much a wall hides (above) or what the program
costs a step: a window is still 1,000 characters copied.

## Hidden people

Walking between buildings, people are often partly behind something. A
sprite here is always in front of the town, and what is nearer hides it
by cutting it off: for each square, roofed and open, `mkiso.py`'s
`shown()` finds the first of a sprite's 16 rows (from the top) whose
middle half a nearer column covers half or more of, and the square
records how many rows show above it. The program copies the sprite with
the rows below that cleared (63 bytes a sprite a step). So a head and
shoulders show over a hedge, a near wall or the inn's counter, and what
is behind someone stays behind him, which the priority bit could not do.

![isotown2: inside the inn, the hero and the innkeeper behind the counter; outside the gate, behind the trees, only the hero's head](isotown/vice-hidden.png)

Behind a house the cut leaves nothing, and the people are gone. The hero
keeps his top six rows whatever (`HERO_MIN`), his head on the roof, so
he can be found. It is a straight cut, so a slanting edge in front (a
wall's side) cuts a whole row; the figure is as wide as its square, so
that is rarely seen.

Each screen has its own six sprite blocks (`$E000` and `$E180`, RAM under
the KERNAL, which the VIC reads in bank 3), so a cut sprite changes with
the screen it belongs to. The tables cost about 2.4 KB packed for all
four sides at either scale.

A hole cut in the town round a hidden hero (as Fallout does) was tried
before this, and dropped: square-edged, it looked pasted on.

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
  rectangle. Surfaces with see-through pixels (the signs, the trees'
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
   glyphs (water, drawbridge, throne room), the dungeon's.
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
| The geometry and the art | `assets/iso.txt` (head) |
| The drawing, the character set, how much of a sprite shows, the packing | `tools/mkiso.py` (head) |
| What it makes (generated, checked in) | `src/iso/iso_data.s`, `.h` (scale 1), `iso2_data.s`, `.h` (scale 2) |
