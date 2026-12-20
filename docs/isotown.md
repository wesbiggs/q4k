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
Millford that way, and you can walk around it:

```bash
make dist/isotown.prg
```

```bash
tools/run.sh dist/isotown.prg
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

| | Millford |
|---|---|
| Squares (padded with 3 of wood all round) | 36 × 28 |
| Character map | 100 × 31 = **3,100 bytes** per view |
| Distinct characters, roofed and open views together | **90** from one side, **124** from all four (the engine has 160 below the text font) |
| Characters where two surfaces wanted different own colours | 11–27 a map (the tool resolves these: below) |
| Copying a 40 × 25 window into the back screen | ~18,000 cycles (counted from the code) |
| Colour RAM from the screen | ~22,500 cycles (counted) |
| All eight maps (four sides, roofed and open) | 26,752 bytes |
| The whole program | 34.6 KB |

The other hand-made towns are 2.2–3.3 KB a view. The largest a town can
be (40 × 25) would be 4.2 KB.

## Problems found, and what the experiment does about them

1. **Walls hide the floor behind them.** A map row is only a character
   deep, so a wall two rows high covers the two rows behind it, and a
   house's inside disappears. The open view therefore cuts walls down to one
   row, as Ultima VII and Diablo do. A deeper geometry (two characters of
   depth per square, true-45° squares 16 × 16) would hide less, show about
   11 rows of depth instead of 25, and cost more characters. It is worth
   trying in `mkiso.py` before settling.
2. **Sprites and occlusion.** People are hardware sprites. The VIC's
   priority bit puts a sprite behind the character pens `%10` and `%11`
   (mc2 and the character's own colour). So the art keeps the ground to
   background and mc1, and draws what stands up mostly in mc2 and its own
   colour. `mkiso.py` works out, for each square, whether nearer things
   cover half the sprite's box or more. The program sets the bit from that
   table. The limit: the bit is per sprite, so a sprite set behind is
   behind everything in those pens, including things beyond it. Someone
   between two rows of houses is cut by both. The half-the-box threshold
   keeps people in front of low walls and keeps this rare. Doing better
   means masking sprites in software.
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
   such game.

## Turning the town

The town can be seen from each of its four sides, a quarter turn at a
time (cursor left and right). The projection never changes: side *k* is
the map turned *k* quarters clockwise, drawn again with the same art.
`mkiso.py` draws all four, with one character set for all of them, so a
turn is only a different map shown, at once. The hero's square is turned
with the map, and up is always away from the viewer.

![The gate from each side: south (as drawn), west, north, east](isotown/vice-sides.png)

What it costs: 34 more characters for the other three sides (124 in all)
and three more pairs of maps. The east and west sides are 92 × 39,
taller than the screen, so the camera scrolls up and down there too. The
light turns with the camera: front faces are always the lit ones. Only
quarter turns are possible, and a turn is a cut to the new side.

In the game, keeping eight maps (26.7 KB for Millford) is too much. There
the town would be drawn again on the C64 (below) when it turns, one side
at a time, at a cost of a short pause.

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

1. Try the deeper geometry (2 characters of depth a square) in
   `mkiso.py` and compare the two by eye. The tool is built so that only
   the projection's few lines change.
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
| The program, its keys and its memory | `src/isotown.c` (head), `cfg/c64-iso.cfg` |
| The window copy and colour RAM | `src/iso/isodraw.s` |
| The geometry and the art | `assets/iso.txt` (head) |
| The drawing, the character set, the sprites' priority | `tools/mkiso.py` (head) |
| What it makes (generated, checked in) | `src/iso/iso_data.s`, `src/iso/iso_data.h` |
