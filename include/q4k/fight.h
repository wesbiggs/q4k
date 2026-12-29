/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * Quest for the King -- the multicolour fight, a module loaded for a fight.
 *
 * The fight of src/lib/battle.c again, on a field of the smooth-scrolling
 * prototype's multicolour metatiles with everything that moves a sprite:
 * src/fight/, linked on its own (cfg/c64-fight.cfg) into one file, FIGHT,
 * which whoever wants a fight loads at FIGHT_LOAD and calls. The multicolour
 * arena (src/owarena.c) is the first to; the module knows nothing of it.
 *
 *   $4000-$4BFF  the field: screen, facts and characters, one file (f.*)
 *   $4C00-$4FFF  the letters, copied from the ROM
 *   $5000-$51FF  the monster's sprites, one file (s.*: eight blocks at most)
 *   $5200-$52BF  the party's skins, which the fight copies there
 *   $5400-$57FF  FIGHT: the party's sprites, the shots ...
 *   $5800-       ... a jump to the fight, this block, and the fight
 *
 * The caller fills in the block at FIGHT (the party, the monster, which
 * field and whose sprites) and calls fight_call(); the module loads the two
 * files it names from the disk (unless the sprites' name is empty: then the
 * caller has, as the open world's ow_fight.c does through its REU cache), takes the screen (VIC bank 1, its own raster
 * interrupt), fights, puts the machine back as it found it and returns
 * BATTLE_*, or FIGHT_NODISK if a file would not load, with the party as the
 * fight left it. It shares the caller's zero page and C stack, clears its
 * own BSS on the way in, and keeps nothing between calls.
 *
 * tools/mkfields.py makes the files; the layout of a field is below.
 */

#ifndef Q4K_FIGHT_H
#define Q4K_FIGHT_H

#include <q4k/actor.h>

#define FIGHT_LOAD   0x5400     /* where the file loads */
#define FIGHT_BASE   0x5800     /* the jump; the block is 3 bytes on */
#define FIGHT_FILE   "fight"
#define SEA_FIGHT_FILE "seafight"   /* the same, at sea: SEA_FIGHT */

#define FIGHT_NAME   16         /* a monster's name, with its terminator */
#define FIGHT_FNAME  12         /* a file's */

/* A monster's sprites are the file s.<n> on the disk, n a number, so that a
   directory says nothing of what is in the game (tools/mkfields.py's
   SPRITE_NUM, which must agree): for the glyph's monsters, T_RAT to
   T_DRAGONTL, n is FIGHT_SPR_BASE plus the glyph less T_RAT; then these.
   From 140, not 0, for the REU cache's sake: no salt of its hash gives
   s.0 to s.14 and the other files an entry each (tools/mkowcache.py). */
#define FIGHT_SPR_BASE   140
#define FIGHT_SPR_WASP   149
#define FIGHT_SPR_KEEPER 150    /* the keepers, and anything else */
#define FIGHT_SPR_SEA    151    /* the sea's: serpent, eagle, seacrab, kraken */

typedef struct {
    /* The party, as the game keeps it; health, magic, draughts and arrows
       come back as the fight left them. */
    Actor         party[MAX_PARTY];
    unsigned char party_count, party_level;
    unsigned char potions, arrows;
    unsigned char tunic[MAX_PARTY];     /* each member's colours: skin in
                                           the high four bits (0 light red),
                                           clothes in the low (owgame.h) */
    /* What they fight: a Monster of battle.h, with its name in place. */
    char          name[FIGHT_NAME];
    unsigned char hp, atk, def, colour, speed, size, shot, reach, kind;
    unsigned char count;                /* how many of it, 1 to MAX_FOES */
    unsigned char flee;                 /* whether the sides are a way out */
    unsigned int  seed;                 /* for rand(): the same fight again */
    char          field[FIGHT_FNAME];   /* "f.grass" */
    char          sprite[FIGHT_FNAME];  /* "s.140", a rat (FIGHT_SPR_*) */
    /* What came of it. */
    unsigned char foes;                 /* how many there were, for the pay */
    /* The music: a song of the tune under the KERNAL ($E7C0, as music.s and
       ow_tune.s have it), played from the fight's own interrupt with the
       effects (sfx.s, voice 3). */
    unsigned char song;                 /* 1 + the song, or 0: none */
    unsigned char carry;                /* in: 1 to carry on where it was
                                           paused; out: 1 if it is paused
                                           where it was, 0 if stopped */
    unsigned char quiet;                /* bit 0 music off, bit 1 effects
                                           off (OwGame's); M and X change
                                           it */
    unsigned int  rounds;               /* out: how many rounds it took */
    /* A level, if winning brings one: the fight shows it (a flash and a
       fanfare), the caller pays it (fq_foes times xp_each). */
    unsigned int  xp_each;              /* experience a foe is worth */
    unsigned int  to_level;             /* what the next level still wants,
                                           or 0: none to be had */
    unsigned int  gold;                 /* the party's, for the panel to
                                           show; the caller pays the win */
    /* Setting the fight aside for a while (FH_*): the caller's screens. */
    unsigned char hold;
} Fight;

/* 158 bytes; src/fight/block.c lays the same things down in the same order
   for the module, and head.s refuses to link if that is not as long. */

/* A fight set aside. With FH_ASIDE in `hold`, I and ? end the fight for
   now, FIGHT_PARTY or FIGHT_HELP, with everything it needs to carry on in
   the block and the FIGHT_KEEP bytes from it: the fight's own state
   (FSTATE, cfg/c64-fight.cfg, which head.s keeps inside them). The caller
   keeps those bytes, shows its screen, loads the module again, puts them
   back, adds FH_BACK, and calls: the fight carries on at the same turn,
   with the same dice to come, on the same field. The party in the block
   may have been changed meanwhile, as far as the party screen changes it
   (colours, pronouns), but not reordered. Without FH_ASIDE (the arena), ?
   is the fight's own few lines of help and I nothing. */
#define FH_ASIDE     1
#define FH_BACK      2
/* A placed fight (FH_PLACED): fought where the party met the foe, on the
   caller's squares, not the field's (owtown's, from owdeep: ow.h's
   OW_PLACED). The caller has written the field's rock and floor over its
   classes and flags (FI_WALL, FI_FLOOR) once it was loaded, and everyone's
   square to FIGHT_PLACE once the module was: nothing is scattered, the
   party and the foes start where they stood, and any open square at
   either side is a way out, not only the middle row's. */
#define FH_PLACED    4
#define FIGHT_PLACE  ((unsigned char *)0x58EC)  /* x[10], y[10]: the party's
                                                   four, then the foes' six
                                                   (head.s's FPLACE) */
/* Where the party stood as a fight ended: x[4], y[4] (head.s checks). */
#define FIGHT_STOOD  ((unsigned char *)0x58A6)
#define FIGHT_KEEP   240

#define FIGHT        ((Fight *)(FIGHT_BASE + 3))
#define fight_call() (((unsigned char (*)(void))FIGHT_BASE)())

#define FIGHT_NODISK 3          /* after BATTLE_WON, _FLED and _DEAD */
#define FIGHT_PARTY  4          /* set aside (FH_ASIDE) for the party screen */
#define FIGHT_HELP   5          /* ... or for the help screen */

/* --- inside the module ---------------------------------------------------- */

/* A field is 15 squares by 9, drawn in the oblique view (as owiso draws a
   town: docs/isotown.md): a square's ground is two characters wide and one
   tall, each row back a character further right, and what stands up (a
   bush, a boulder, a wall) stands a row. The picture is 10 rows of 39
   characters from row F_OY, column F_OX, black round it; src/fight/paint.s
   paints it from the field's squares, and a sprite on square (x,y) is at
   F_X0 + 16x - 8y, F_Y0 + 8y (tools/mkfields.py's sprite_at()). */
#define FW           15
#define FH           9
#define F_OY         4
#define F_OX         1
#define F_X0         (24 + 8 * F_OX + 8 * (FH - 1) + 4)
#define F_Y0         (50 + 8 * F_OY - 2)
#define F_GW         (FW + 4)   /* the class grid's rows: x from -2 to 16 */

#define F_SCREEN     ((unsigned char *)0x4000)
#define F_INFO       ((unsigned char *)0x4400)
#define F_COLOR      ((unsigned char *)0xD800)

/* The field's facts, from F_INFO (tools/mkfields.py writes them). */
#define FI_PAL       0          /* background, and the two shared colours */
#define FI_HX        3          /* where the leader starts */
#define FI_HY        4
#define FI_MX        5          /* and the monster */
#define FI_MY        6
#define FI_ROCK      7          /* a boulder's class */
#define FI_WALL      8          /* the field's wall's (#), 0 if none, */
#define FI_FLOOR     9          /* and the ground's under the leader */
#define FI_NCHARS    11
#define FI_NSCAT     12         /* how many kinds of scatter, 0-3 ... */
#define FI_SCAT      13         /* ... two bytes each: its class and the
                                   flag of the square it makes */
#define FI_COLOUR    32         /* each character's colour RAM value, 88 */
#define FI_FLAGS     120        /* each square: FF_* */
#define FI_GRID      256        /* each square's class, what it looks like
                                   (0 beyond the field): F_GW by 11, from
                                   (-2,-1); then paint.s's own (FI_MASKS on,
                                   tools/mkfields.py) */
#define f_class(x, y) (F_INFO[FI_GRID + (unsigned char)(((y) + 1) * F_GW \
                                                         + (x) + 2)])

#define FF_OPEN      0
#define FF_WATER     1          /* nothing walks on it; a shot crosses it */
#define FF_BLOCK     2
#define FF_KIND      3          /* which of those three */
#define FF_SLOW      0x0C       /* and what a step onto it costs, in tenths */
#define FF_COST(f)   (10 + 5 * (((f) >> 2) & 3))     /* 10, 15 or 20 */

/* Sprite blocks, as the VIC counts them in bank 1. */
#define SPR_MONSTER  0x40       /* $5000: the monster's file */
#define SPR_SKIN     0x48       /* $5200: a class's skin, multicolour, over
                                   the figure (fight_skins, copied there) */
#define SPR_PARTY    0x50       /* $5400: two frames a class */
#define SPR_ARROW    0x56       /* one block, filled for the way it flies */
#define SPR_FIRE     0x57
#define SPR_WAVE     0x58
#define SPR_BOLT     0x59
#define SPR_CURSOR   0x5A
#define SPR_HIT      0x5B
/* $5700-$57FF, and $4640-$47FF once the field is painted (its table is
   there till then): where paint.s copies a sprite with what stands in
   front of it cut out of it, for the plan to show (mux.s). */

/* The multiplexer (src/fight/mux.s): sixteen sprites to ask for, eight to
   show them with. One is on while its vs_y is not 0. */
#define MX_SPRITES   16
extern unsigned char vs_x[MX_SPRITES], vs_xh[MX_SPRITES], vs_y[MX_SPRITES];
extern unsigned char vs_ptr[MX_SPRITES], vs_col[MX_SPRITES];
extern unsigned char mx_act;            /* whose turn it is: never left
                                           out of a crowd (mux.s) */
extern unsigned char mx_frame;          /* counts the frames */
extern unsigned char mx_drops;          /* sprites the last plan had no room
                                           for */
extern unsigned char mx_most;           /* the most any plan has shown */

void mx_font(void);     /* the ROM's letters to $4C00 */
void mx_colour(void);   /* colour RAM for the field, from its facts */
void mx_start(void);    /* take the screen and the interrupt */
void mx_stop(void);     /* and give them back */
void mx_plan(void);     /* show the sprites as they are now, from the next
                           frame, cut where something stands in front */
void mx_wait(void);     /* until the next frame */

/* The painter (src/fight/paint.s). */
extern unsigned char fp_skip;   /* the monster's sprites from V_FOE that are
                                   never cut: a big one's top two */
void fp_paint(void);    /* the field's picture, from its classes */

#endif /* Q4K_FIGHT_H */
