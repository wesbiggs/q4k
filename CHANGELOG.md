# Changelog

Each release's section here became its notes on GitHub. The release
workflow went with the classic build; the sections up to 0.11.0 are the
classic game's.

## Unreleased

- Licensed: the code under the GPL, version 3 or later (`LICENSE`), the
  game's content in `assets/` under CC BY-SA 4.0 (`assets/LICENSE`), with
  an SPDX line in every hand-written source. The README says it is a work
  in progress and how to contribute.
- The classic game, which moved a square at a time (`q4k.prg` on its
  `.d64`), is retired, with its experimental networked build and the
  dialogue host: the open world (`dist/openworld.d81`) is the game now. The
  0.11.0 tag builds the classic one.
- The open world scrolls smoothly over multicolour tiles, a pixel or two a
  frame (`1` or `2` chooses; two slows to one on land not yet seen), and
  the party walks eight ways: the cursor keys, `WASD` or a joystick in port
  2, and `Q` `E` `Z` `X` or the stick's diagonals go aslant. Keldmarch lies
  in the middle of a sea that wraps round both ways, with a continent across
  the water to each side of it, small islands in the open sea between them,
  and a border of open sea round the whole; roads join its towns, the
  castle and its four ports.
- The world is lit from the top left: the mountains have snow and a far
  face in shadow, mountains, forests, houses and walls cast shadows, the
  towns and the castle on the map are drawn in three dimensions, the party
  and the monsters are outlined on their shadow side, and the party casts a
  shadow on the map.
- The land has three levels, stepped like terraces: a rise faces south and
  east in a red and green checker, and north and west in a red and a light
  green line. Lakes and swamps lie in the hollows, each at one level
  throughout, and the land climbs away from them to the mountains, which
  stand highest, with foothills round them. Forest edges have one shape
  where they had two, to make room in the character set.
- Keldmarch's roads follow the levels: a road keeps to one level where a
  short way round lets it, and climbs or drops only where it must, rather
  than running as straight as it can. Home's levels are worked out while
  the world is built, with its roads, so there is no pause when the game
  first starts on a new or loaded world.
- The small islands of the open sea are where they were meant to be: a
  slip in the compiled code had put some in the open sea round the whole
  and left two cells without any.
- What the party has not seen of the land is cloud, and mountains, forest
  and swamp hide what lies beyond them (in a forest, only the trees round
  you are seen). What has been seen stays on the map, and a save keeps it.
  `L` looks about the map: the direction keys move the view over what has
  been seen while the party stays put and no time passes, `SPACE` brings
  the view back to the party, and RUN/STOP or `L` ends the look.
- Monsters roam the land where you can see them, as a dungeon's do: they
  turn up at the edge of what each step brings into view, or at the
  screen's edges as the party comes out of a place, up to four at a time, and
  come for the party. One that reaches you, or that you walk into, is a
  fight. They come less often on a road, and never out of cloud.
- Every land is ringed by shallows, where nothing troubles a ship. Out on
  the deep sea, which flows as the shallows do, things come up out of the
  water by the party's level -- a sea snake, a giant crab, a sea serpent, a
  kraken -- and are fought on the ship's deck: they keep to the water, and
  most spit at you from it, and the party keeps to the deck; only a killer
  eagle comes down onto it.
- The Iron Sigil is a quest of its own: the king sends the party down the
  stair in the castle's west wing to a dungeon his guards are too
  frightened to enter, overrun with monsters since the Gaoler murdered the
  prisoners and fled. It is one level, with the Sigil in a chest where the
  stairs down would be; bring it up to the king for 100 gold and the
  Hollow Crown. The help screen has a line for each of the two new stages,
  and `tools/owsaveconv.py` brings a save from before them up to date.
- Keldmarch's four ports are towns, each made by the land's seed as the
  other made towns are, with shops and an inn of home's: Kingsport, where
  the king's ship lies, and round the coast from it Port Fairweather,
  Fishcote and Cliffhaven. A road to one ends at its gate.
- One ship, the king's, lies at the port nearest the castle. Bring him the
  Emberstone out of the Hollow Crown and he lends it: step onto it to board
  it, and off onto any land, where it waits for you; a diagonal step back
  aboard is allowed wherever the one ashore was. The quest (`?`) says which
  way across the sea the next land lies, and "You have a new task!" is
  shown when a talk or a fight moves the quest on.
- Each group of small islands has a town or a sea cave on one of them, made
  for the party's level the first time you go in: its shop sells, and its
  monsters fight, as the lands for that level do. A sea cave goes down
  three levels with a chest or two on each, and keeps a chest at its end
  with gold and something none of the party has yet. You have one go at it:
  once you climb back out of its first level, it falls in for good.
- While something loads, the icon in the middle of the screen says what is
  happening: a floppy for a load, a twenty-sided die rolling while the
  world is built (and before a fight with whatever the dice bring), and the
  monster a dungeon fight is with, or the person a talk, a shop or an inn
  is with, flashing in their colour. Going from one part of the game to
  another, the screen stays black until the drive starts sending the file,
  and the icon shows from then on.
- Places are entered with `+`, not `>`: stepping onto a town, the castle or
  a dungeon says its name, and `+` (or the stick's button) goes in. In a
  town a building you are not in shows only its roof, which comes off as
  you step in at the door, and you walk out at any edge. Walking into the
  sign outside a shop or an inn says the place's name, as its own screen
  heads it ("The Plough and Harrow", "The Armourer"). On a dungeon's
  stairs `+` goes down and `-` up (the button, whichever they are); up from
  the first level is out. A chest opens when you stand on it, and looks
  open once it is looted. Anywhere else `+` searches where you stand and
  digs up anything hidden there.
- Underground the party sees the room it stands in, the squares round it and
  straight along the corridors; the rest is dark until it has been near, and
  what has been seen stays on the map, for every level, until you leave the
  dungeon (a save does not keep it). A dungeon's monsters are on its map,
  where they were left, and come for the party once they see it: one that
  reaches you, or that you walk into, is a fight, and one you cannot see is
  not shown. In the Hollow Crown, the Drowned Stair, Blackpit and the sea
  caves they go about in bands of one kind (across the sea, now and then
  the land's own), bigger as the party grows stronger, every one of them
  on the map: a band shows when it comes into sight, comes for you
  a square at each of your steps, and the fight begins as soon as all of
  it is close, or when you walk into one of them. That fight, and a
  keeper's (walk into it), is fought on the dungeon's own floor round you,
  everyone starting where they stood, and the crawl goes on from where the
  fight left each of them.
- The first time the party meets each keeper -- the gaoler, the Drowned
  King, the Pit Warden -- or Maldrath, they talk before the fight. A topic
  can end a talk once it is answered, as each of theirs does, and the fight
  follows that or RUN/STOP. A keeper met before does not wait to be walked
  into: it comes at you as soon as you are close and in its sight.
- The villagers in the towns the game makes talk too. Each has a name of
  their own (one of those the party is offered), the same every time you
  walk up to them, a greeting that fits where the quest stands, and Gossip:
  a rumour about the quest as it is now, the same one from the same person
  until the quest moves on, and another from their neighbour.
- Maldrath is "it" to everyone now, as in the story at the start: the
  people of Keldmarch no longer call the dragon "he".
- People say which way places lie, worked out from where they are in each
  world: Garrett and Old Tam where the castle is from Millford, the king
  and his steward where Kingsport and Maldrath's lair are, Vane where the
  Drowned Stair and Ashcombe are, and Mother Ash where Blackpit is ("far
  to the west", "across the sea to the southeast"). The king has a new
  topic, The way, for the Hollow Crown and the four places across the sea.
  Old Tam no longer says his army marched south whatever the map shows.
- The lines under the map show each member's health (green over half,
  yellow down to a quarter, red under it) and a wizard's magic, with their
  name under them, and the party's draughts, arrows and gold by their
  pictures. Anything said takes them until the next step; `SPACE` hides
  them for a bigger map.
- The party carries food: 20 rations at the start, up to 99, shown by an
  apple beside the gold and on the party screen (`I`). Every 40 steps on
  the overworld (at sea and on the isles too, not in a town or a dungeon,
  nor moving the view with `L`) the party eats one; at 5 left "The party is
  low on rations.", and at none "The party is out of food.", after which
  every 40 steps cost each of the party a hit point (never the last one).
  An inn sells rations at 5 marks each. A saved game from before food will
  not load as it is: `tools/owsaveconv.py` brings it up to date, with 20
  rations.
- A save that fails (`F1` on a full disk, or a drive that says no) keeps
  the last one: the game is written to `OW-TEMP` and takes `OW-SAVE`'s
  place only once the drive says it is written. The same for the save a
  new party makes.
- The party's gold stops at 65535 and its draughts at 99: winnings, a
  dug-up hoard or a chest past either no longer wrap round to almost
  nothing, and the apothecary says the packs are full at 99. (The king's
  rewards, which come once each, are not checked.)
- Keys on the map: `+` and `-` as above, `L` looks about, `P` is a draught
  for whoever is worst hurt, `I` is the party screen, `M` and `SHIFT+M`
  turn the music and the effects off and on, `?` lists the keys, the
  world's seed and what to do next, and RUN/STOP quits to the title (asking
  `Y` first). `F1` and `F3` save and restore, as before.
- The game saves to its own disk (`ow-save`), and loads the parts of the
  world, the fights, the shops and the conversations from it as they are
  wanted, so keep the disk in the drive. It is made for a fast drive that
  takes a D81 (a TeensyROM, an SD card drive); with an REU, everything
  loaded is kept there after the first time (all of it in a 256K REU or
  bigger), and the screen scrolls through it. A save from 0.11.0 or before will not load.
- The title picture takes `F1` for a new game and `F3` for the saved one
  (shown only when the disk has one), and a new game's world comes from how
  long the picture waited; the left `SHIFT`+`F1` (`F2`) asks for a seed
  instead, 0 to 255, and the same seed makes the same world. `F5` no longer
  chooses it. Tam, the princess, the king, Steward Merrit, Garrett the smith
  and Mistress Coyle are shown in a portrait beside what they say.
- The story at the start, the party's pages, the names under the map and in
  a fight, and the name at the top of a talk, a shop, an inn and the `?`
  screen are in Puyallup, a GEOS font; the rest of those screens is in
  proportional letters.
- A party: the king's letter went to strangers, and up to three of them
  meet in Millford. A new game scrolls the story up the screen, with
  pictures between its paragraphs and the title and credits at its end (any
  key goes on), and then offers a warrior, an archer and a wizard, named
  for you. `1`-`3` opens one's page, where `C` changes their class, `N`
  their name, `P` their pronouns (he/him, she/her, they/them or it), `S`
  their skin's colour and `T` their tunic's, and DEL sends them home; `A`
  adds another while there are fewer than three, and RETURN begins, saving
  the new game. Garrett arms each by class -- a dagger, a hunting bow (and
  arrows), a staff -- and Millford's gate stays shut until he has. Gold,
  draughts (one each to start), arrows, experience and the level are the
  party's; health, arms and a wizard's magic are each member's own. A
  fourth place is kept for a companion who joins later. The bowyer sells as
  many arrows as the quiver has room for, up to ten, at the price for that
  many.
- Only a warrior wields anything better than a short sword, only an archer
  draws anything better than a shortbow, and a wizard wears nothing heavier
  than robes, which now go between travel clothes and leather. Whatever is
  bought or dropped goes to whoever it would be better for, and you are
  asked who when that is more than one of you; what they had goes on to
  whoever it would be better for in turn.
- In a fight everyone stands on the field (15 squares by 9, seen aslant as
  the towns and dungeons are, the trees, boulders and puddles scattered on
  it in different places every time, and anyone behind one of them hidden
  by it), fanned out, and takes a turn,
  walking and striking eight ways; monsters go for whoever they can reach
  soonest. `P` is a draught for whoever's turn it is, and `I` (the party
  screen) and `?` (the help screen) work as on the map, the fight carrying
  on where it was when you come back to it; in a fight the party screen
  changes nobody's place and prepares no spells. A member who falls
  gets up after a fight that is won or fled; the fight is lost only when
  everyone falls. Fleeing takes the whole party: each walks off a side
  where it is open on their own turn, and the fight is fled when the last
  one is out.
  Sand and swamp are slow going. A monster that comes alone is tougher for
  each of the party past the first. Under the field each member's name is
  shown under their health, yellow with a `>` for whoever's turn it is,
  with the party's gold, draughts and arrows by their pictures, and the
  log is two lines. Where the field is crowded, whoever's turn it is, the
  cursor and a shot never flicker; the others of the party lose the colour
  of their skin before anything else, and the monsters flicker before the
  party does.
- The up-arrow key (or the stick's button) aims a bow, instead of `F` and a
  direction: a yellow cursor marks the nearest foe in reach with a clear
  line, the direction keys go through the others, `SPACE` looses, and any
  other key lowers the bow without spending the turn. A shot flies straight
  at its foe at any angle, but nothing can be aimed at past a boulder, a
  tree, a wall, another foe or one of the party. Monsters shoot and cast
  the same way, along any clear line, not only the eight directions.
- Wizards cast (`*`) the spells they have prepared, for magic that comes
  back slowly on the road, fully at an inn and with a level: Spark, Heal,
  Ward, Sleep, Bolt and Blaze, with Spark and Bolt aimed as a bow is. Every
  wizard knows Spark; the others are books, each from a level, at two magic
  shops: Keldmarch's own town (not Millford) sells Heal, Ward and Sleep, and
  Ashcombe's, across the sea, Ward, Sleep, Bolt and Blaze. A wizard prepares
  two spells at first and one more every third level, up to five (`I`, then
  `S`).
- `I` shows the party one at a time and what each carries: cursor left and
  right go through them, `1`-`3` puts the one shown in that place (the first
  leads), `T` changes their tunic's colour, `P` their pronouns, `S` prepares
  a wizard's spells and `M` lists the treasure maps.
- As in the classic game, a fight won now and then leaves something: arms
  from a foe that goes armed, for whoever in the party they would be better
  for, and out on the land a treasure map, which says where on that land
  something is buried. `M` on the party screen lists the maps by the nearest
  place; stand on the spot and press `+` to dig it up.
- The fights are balanced for a party, measured by having the arena play
  itself hundreds of times (`tools/balance.py`). A keeper, Maldrath or any
  monster that comes alone has more health and hits harder for each of the
  party past the first, and moves between their turns. Archers' arrows and
  wizards' spells grow stronger with the party's level, wizards turn some of
  every blow with their own wards and regain a point of magic each round of
  a fight, and Ward is a little stronger.
- `make` builds the disk and `make run` plays it in VICE (`make run-reu`
  with a 512K REU, `make run-ntsc-reu` the same on an NTSC machine); `make
  playtown TOWN=id` starts a saved game inside one town, for trying it out,
  `make playdeep DUN=crown` (or `stair`, `pit`) at the top of a dungeon,
  either with `PARTY=2` to `4` for a party instead of a lone warrior,
  and `tools/worldmap.py` draws a seed's whole world to scale. Under `make
  -j` a generator that writes several sources runs once, not once for each
  of them at the same time. A test that cannot run because the build did
  not make what it needs fails the run instead of being skipped. CI and `tools/cloud-setup.sh` take cc65 and VICE
  from wesbiggs/c64-cloud-toolchain.
- Millford is drawn at 45 degrees, from above and to the south-east: its
  houses and walls stand up off the ground under thatch roofs, gabled to
  the front and standing out past the walls, and it scrolls smoothly as
  the world does, the party striding about the hero rather than in
  single file behind him, each facing the way they walk, among more
  people than the C64 has sprites for, with the party's lines under it,
  the map's corners rounded off as the world's are, and the footsteps
  and other sounds the towns had. A building's roof
  comes off when you step into it. Whatever is nearer hides people pixel
  by pixel (a head over a hedge, a body through a tree); where the hero
  would be all but hidden, a blinking white arrow points down at him. Its
  people talk, and its shop and inn trade, as before, and Garrett still
  keeps an unarmed party in. The party screen, help, a draught, the music
  and saving and loading work there as anywhere, and the party steps on
  the diagonals too, and its people shift their feet as they stand. Back
  from a talk, a shop, an inn or a screen, each of the party is where they
  stood. The towns
  the game makes -- each land's, the islands', home's ports -- are drawn
  the same way: each is one of sixteen layouts in `assets/towns.txt`,
  dealt anew each game and for the editing, and keeps its own ground
  (grass, wood, swamp, shore or stones) rather than its land's. The
  castle (slate roofs over stone, its moat, drawbridge and throne room),
  Wardlow and Ashcombe are drawn so too: every town is. The towns are
  laid out for the view: every door is on a south or east wall, facing
  you; buildings stand against each other or a wall, or with streets
  four squares wide between them, so no alley hides behind a roof; and
  nobody out of doors is hidden. Millford, Wardlow, Ashcombe and the
  made towns are new layouts, and the castle's armourer and weaponsmith
  open onto its forecourt. `tools/mkiso.py`
  draws them from
  `assets/iso.txt` (and, with `--scene`, a dungeon and a fight the same
  way, as pictures; `docs/isotown.md`).
- The dungeons -- the Hollow Crown, the Drowned Stair, Blackpit, the
  sea caves and the castle's own -- are drawn the same way, each level painted as it is built:
  the rock standing up round the rooms and corridors, the stairs and chests
  on the floor, the party walking it as in a town, smoothly and aslant,
  with the rock in front of them hiding their feet. What the party has not
  seen is dark, as before: they see round them, along the corridors, the
  whole width of one and its walls, and the whole of a room as they come
  into it, and what they have seen stays seen. A chest opens as you step
  onto it and stays there, open, once emptied (the castle's, once the
  Sigil is yours); a keeper stands where the way down would be, hidden in
  the dark until seen. Up out of the castle's dungeon is onto the
  castle's stair. For now `L` does not look about there.
- Dungeon levels, the sea caves' and the castle's too, have bigger rooms
  (5 to 10 squares across and 4 to 7 deep) and corridors three squares
  wide, so the rock in front of them hides less.
- Known issue: on an emulated 1581 (VICE's true drive emulation), about
  one walk into a town in twelve hangs on a black screen as owiso loads
  (`docs/isotown.md`, "Known issues"). A real 1581 may do the same. The
  game is meant for virtual drives (a TeensyROM+'s TDrive, the C64
  Ultimate's drive emulation, VICE without true drive emulation), where it
  does not.

## 0.11.0 — 2026-11-06

- The offline build takes a joystick in port 2: it moves on the map and in a
  fight, and the button is `F` in a fight and `>` or `<` on the map, whichever
  fits where the hero stands. A held direction repeats.
- Leaving a continent's town now redraws the continent at once, instead of
  showing the town until the next move.

## 0.10.0 — 2026-11-01

- An offline build, `q4k-0.10.0-offline.d64`: no modem and no host. What
  everyone says is on the disk, picked from a menu of topics, and the inns'
  rumours with it. Keep the disk in the drive. It also has each continent's
  own monsters, arms that monsters drop, and lightning.
- Towns, dungeons and stairs are entered with `>` and left with `<`, standing
  on them, rather than by walking in; ports and the dragon's lair still work
  by walking. Saving and restoring ask for `Y` first.
- Moving the story on shows the next step in the message window, as on the
  `?` screen, which also shows the world's seed. `F5` on the title screen
  chooses the seed for a new game.
- Dungeon fights are half as likely per step. Shops say one thing on a sale
  and towns no longer announce themselves or the road out.
- The music stops while the world is built (the first time out of Millford)
  and comes back after, if it was on.
- Fights come about half as often, and there is no running (`R` is gone):
  fight, or reach a gap in the side of the field.
- Deeper dungeon levels draw tougher monsters, in bigger groups, and their
  chests hold more.
- `L` where there is nothing to find can raise the dead.
- Mother Ash and Garrett hand things over when asked, not the moment you
  walk up; once Maldrath is banished the people know it.
- Treasure maps measure from the nearest place, not always Millford.
- The bow shoots arrows, one a shot: a first bow comes with twelve, the bowyer
  sells ten for 12 marks (fourth item on his list), and some fights leave a
  few. A quiver holds forty. The panel shows how many; saves are `Q4K8`.
- Fight fields have an exit in the middle of each side, with about ten boulders in
  different places every time; walking out of one is a sure way to run,
  if the thing chasing you lets you get there.
- More rumours, and the place's name no longer flashes under a fight.

## 0.9.0 — 2026-09-26

The first numbered release.

- Keldmarch: a wrapping overworld, towns and a castle to walk into, and three
  dungeons whose levels are generated, dark, and lit as you explore.
- People who answer in their own voices, through a language model on the
  machine running the emulator, reached over the C64's modem port. They know
  the real roads, and some things have to be earned by what you say. The
  game checks the line at startup and says on the title screen if there is
  no host or no model; then people simply hand over what the quest needs,
  and the game can still be finished.
- Shops for blades, armour, bows and draughts; inns with ale, rumours and a
  bed; treasure hidden in towns, in the open and in dungeon chests (`L`).
- Fights on a field of the ground you were crossing. Monsters start anywhere
  in the top third, and some shoot back: bandits and skeleton archers with
  bows, the Drowned King with water, Maldrath with fire.
- Eleven kinds of wandering monster, each turning up from its own level, from
  rats to drakes, plus three dungeon keepers and Maldrath himself.
- Saved games on a disk in unit 8 (`F1` saves, `F3` restores, and `F3` on the
  title screen loads).
- The version is shown on the title screen.
