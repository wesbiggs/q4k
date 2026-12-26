/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * Quest for the King -- the towns in the oblique view (owiso).
 *
 * A program of the open world, loaded over the engine (q4k/ow.h) when the
 * party goes into a town that has been drawn this way (q4k/isotowns.h):
 * the engine's town overlay hands over as it starts (src/ow/town.c's
 * t_enter()), at the gate (OWB_ISO) or, back from a talk, a shop or an inn
 * or a saved game, where they stood (OWB_BACK, the game block's x and y).
 * It carries on from the game block (owgame.h) and leaves through it: out
 * by a way out, the block says the overworld, where the party went in,
 * and the engine is loaded back (leave()).
 *
 * The town is seen from above and to the south-east at 45 degrees, its
 * houses standing up off the ground (assets/iso.txt has the geometry and
 * the art, tools/mkiso.py draws it, docs/isotown.md says how). Walk about
 * it with W A S D, the cursor keys or a joystick in port 2; held, they
 * walk on, as in the engine (held()).
 *
 * The town is drawn once, offline, from the south, every house roofed,
 * and packed, with its squares (sq[]: walkable, inside, and whose
 * building) and their masks: a file of its own (o.N, N the town's number,
 * TOWN_* in town_data.h), loaded at ISO_AT and unpacked at the start. The
 * file also holds what the game knows of the town (its tiles: the ways
 * out; its people, as town_data.c has them); a square of the game's map
 * is ISO_PAD squares in and down on the drawing's.
 *
 * The castle's chests are opened by stepping on them (arrived()), as in
 * the engine, and a taken one is drawn open: the town's file has a small
 * patch for each (mkiso.py draws the town again with it open), laid over
 * the map as the town is unpacked, as its building opens, or as it is
 * emptied (open_chests()); its stair goes down to the dungeon below (stair()), and a
 * party come up it is put on it (OWB_ISO with arg 1).
 *
 * Every town the game makes (TOWN_PROC on: one to a land, the islands',
 * home's ports) is one of a pool of layouts, assets/towns.txt's madeN,
 * each drawn into w.N: deal() picks it from the seed and the town, the
 * same all game, and town_name() names it as the engine did. Home's is
 * one with an item shop, which there sells magic (talk_to()).
 *
 * Roofs come off as in the engine's towns: only the building you step
 * into. For each building mkiso.py draws the town again with that one open
 * (its roof off, its walls cut down to a level, so its floor shows), and
 * keeps the rectangle of characters that changed, a patch. Stepping in
 * unpacks its patch into patch[], keeps what it covers in saved[] and
 * copies it over map[]; stepping out copies saved[] back. The probe's
 * scratch byte 5 is how many jiffies the last of those took.
 *
 * The people are the party (the hero, and up to three about him: step(),
 * src/iso/follow.s) and the town's, up to sixteen, each a sprite with its own block,
 * multiplexed onto the VIC's eight (src/iso/isomux.s, which makes the plan
 * too), always in front of the town. What is nearer the viewer hides them
 * through a mask: each square has the number of one, roofed (mr[]) and
 * with its building open (mo[]), of the town's masks, which says which of
 * a sprite's pixels something nearer covers there (mkiso.py's mask_of()).
 * The sprite is copied with those pixels cleared, and the town's own
 * pixels show through: a head over a hedge, a body through a tree, a
 * shoulder out from behind a wall. People in a building that is roofed
 * are not shown, as in the engine. Where too little of the hero would
 * show (ISO_HID_*), a marker is shown instead, a white arrow pointing down
 * at him, blinking so that it is not taken for part of the town. The
 * party's blocks are masked for the squares they step from until half
 * way, then for those they step onto (service()). The party face the way
 * they last stepped (turn(): from behind going north, from the side going
 * east or west), in figures of their own (assets/isofigs.txt, unpacked at
 * $7900, FIGS); the villagers always face the front. While the party
 * stands, everyone shifts their feet between the two frames of their
 * shape every sixteen jiffies (fidget()), as in the engine, but for one
 * of the party seen from the side; as it walks, the party strides, in the
 * second frame until half way (their stride blocks at $7800, walk()).
 *
 * The map is rows 0-21; rows 22-24 are the text window, as the engine's
 * (src/ow/stlow.s): the party's lines, or what is said over them until
 * the next step (say(), party_lines()). It has a character set of its own
 * (TEXTCH: the engine's 96 letters, then the names, drawn in Puyallup by
 * the engine's own stname.s), which isomux.s's split shows it in, so the
 * map has all 256 characters and the names need no letters put back.
 *
 * Moving is a square at a time, scrolled smoothly over eight frames, as
 * the engine's (src/ow/smooth.s): a step east is 16 pixels, two a frame,
 * one north 8 up and 8 right, a pixel a frame each way. The camera is in
 * pixels (cam_x, cam_y), the hero held at the window's middle (camera());
 * the fine scroll does the pixels and a flip to the other screen, drawn
 * whole, each character crossed. walk() writes a step as a script for
 * isomux.s's interrupt to play a frame at a time (the scroll, the camera's
 * move, the party's walks, the flips) with the plan for its first frame,
 * and queues the flips' screens; the main loop (service()) draws them,
 * each as soon as the one before is shown, half a screen at a time, and
 * changes the party's masks half way. A held key's next step is made
 * while this one plays, once its screens are drawn, so that it follows
 * with no frame between. A building's roof comes off or goes on with the
 * steps before it all shown, the screen redrawn whole at the step's start.
 *
 * Memory (cfg/c64-owiso.cfg): the VIC in bank 1, as the engines'; two
 * screens at $4000 and $4400 (drawn into the hidden one, then flipped),
 * the text window's letters at $4800, the sprites' blocks at $6C00, the
 * map's character set at $7000; the town's file at $8000; and nothing of
 * what the open world's programs keep (the game block, the RAM under the
 * ROMs). The sound effects are the engine's (src/lib/sfx.s, assembled for
 * owiso into its MAIN, ticked by isomux.s's interrupt): a footstep by the
 * ground each step, the "no" where a way is barred, the draught. The town's
 * tune plays on from the engine (src/lib/ow_play.s), a
 * frame at a time from isomux.s's interrupt.
 *
 * The engine's other keys do what they do there (command(): I, ?, P, M,
 * SHIFT+M, +, SPACE, F1, F3, N, RUN/STOP), in its words; I, ? and a talk
 * go to their programs and come back here (OWB_BACK), N and F3 through
 * the bootstrap, which finds OW-DATA where the engine would have left it.
 * What nothing times is in owiso.hi (ISOHI, from go() to main()).
 *
 * owdeep is this program built again with ISO_DEEP: the dungeons in the
 * same view (docs/isotown.md, "the plan"). The engine's dungeon overlay
 * hands over as it starts (src/ow/dungeon.c's d_enter(): OWB_DEEP, at the
 * top of the first level, or OWB_BACK, where they stood on G->depth). A
 * level is built by the game's own generator (src/lib/dungeon.c, into
 * local[], at $9800 here) and painted on the spot (src/iso/deep.s), each
 * character from a table by the glyphs of the three squares that draw it
 * (tools/mkdeep.py, src/iso/deep_data.s), at a square of rock round the
 * level (PAD 1); a square's flags (sq[]) are its glyph, whether it can be
 * walked on and which of the four masks hides a sprite there (only the
 * two squares in front of it stand in the way), so there are no roofs,
 * no buildings and no mr[]. The map and a header for it (IsoTown's, which
 * follow.s and the scroll read) are made at ISO_AT. + goes down the
 * stairs and - up them (stair()), out of the first level to the world;
 * the keeper (a figure in red, for now) is walked into for a fight, the
 * fight module's, and back (talk_to()). What the party has not seen is
 * dark, as the engine's dungeon has it (the game block's OWG_FOG, a bit a
 * square): the hero sees round them, along the corridors and the room
 * they come into (fov(), src/iso/deep.s), the step's screens drawn with
 * what is round them, the rest drawn while the step plays and shown at
 * the next. For now there is no monster about and no loot: dungeon.c's
 * own until they are here too.
 * The C stack is moved first thing, out of MAIN, which has no room for
 * it (cfg/c64-owdeep.cfg's DSTACK).
 *
 * For tests (tools/screendump.py), as the engine: steps can be typed, and
 * stage 2 is published whenever the hero stands still with nothing typed
 * left (1 while a step is under way), with his square, on the game's map,
 * in scratch bytes 6 and 7; owdeep's scratch byte 5 is then $D0 and the
 * level (owiso's, the jiffies a roof took), once what they see is all
 * drawn and shown.
 */

#include <c64.h>
#include <cbm.h>
#include <stdlib.h>
#include <string.h>
#include <peekpoke.h>

#include <q4k/actor.h>
#include <q4k/game.h>
#include <q4k/ow.h>
#include <q4k/battle.h>
#include <q4k/owgame.h>
#include <q4k/owsave.h>
#include <q4k/rle.h>
#include <q4k/tiles.h>
#include <q4k/town_data.h>
#include <q4k/loot_data.h>
#include <q4k/isle.h>
#include <q4k/isles.h>
#include <q4k/isotowns.h>
#include <q4k/music.h>
#include <q4k/names_data.h>
#include "iso/iso_data.h"
#ifdef ISO_DEEP
#include <q4k/dungeon.h>
#include "iso/deep_data.h"
#define PAD 1                   /* squares of rock round the level */
#else
#define PAD ISO_PAD
#endif

#if ISO_S != 1
#error "isotown scrolls a step a character: scale 1 only"
#endif

#define SCR_A    ((unsigned char *)0x4000)
#define SCR_B    ((unsigned char *)0x4400)
#define CHARS    ((unsigned char *)0x7000)
#define SPRITES  ((unsigned char *)0x6C00)  /* sixteen blocks */
#define STRIDES  ((unsigned char *)0x7800)  /* the party's strides */
#define STRIDE_PTR 0xE0                     /* (their blocks in bank 1) */
#define FIGS     ((unsigned char *)0x7900)  /* the party's figures (iso_figs
                                               unpacked: 24 blocks, then
                                               isomux.s's four corners) */
#define NV       16                     /* people: sprites, multiplexed */
#define ISO_PARTY 4                     /* the party's: people 0-3 (isomux.s's
                                           PARTY), whoever of them there is */
#define D018_A   0x0C                   /* screen +$0000, chars +$3000 */
#define D018_B   0x1C                   /* screen +$0400 */
#define TEXTCH   ((unsigned char *)0x4800)  /* the text window's letters */
#define MAPROWS  22                     /* the map's rows; then the window */
#define TEXT_A   (SCR_A + MAPROWS * 40)
#define TEXT_B   (SCR_B + MAPROWS * 40)
#define TEXT_C   ((unsigned char *)0xD800 + MAPROWS * 40)
#define EVLAST   0xD5                   /* isomux.s's: no event after it */
#define YMAX     0xCD                   /* and nobody below it */
#define STEPF    8                      /* frames a step */
#define PROBE ((unsigned char *)0xCF00)
#define JIFFY (*(unsigned char *)0xA2)

#define K_UP    0x91
#define K_DOWN  0x11
#define K_LEFT  0x9D
#define K_RIGHT 0x1D

extern unsigned char *bl_src, *bl_dst, *bl_cb, bl_stride, bl_rows;
extern unsigned char mx_cbuf[];
extern const unsigned char *lz_src;
extern unsigned char *lz_dst, *lz_end;
void iso_build(void);
void iso_mask(void);
extern const unsigned char *mk_src, *mk_mask, *mk_src2;
extern unsigned char *mk_dst, *mk_dst2;
void iso_unpack(void);
void mx_start(void);
void owt_music_on(void);                /* (src/lib/ow_play.s) */
void owt_music_off(void);
void owt_music_pause(void);
void owt_music_resume(void);
extern unsigned char owt_nowait;
void st_names_init(void);               /* (src/ow/stname.s) */
extern unsigned char st_namebuf[];   /* its columns, twelve lines each */
extern volatile unsigned char mx_pending, mx_ready, sc_f;
extern unsigned char mx_cur, mx_bg, mx_shown;
extern unsigned char p_x[32], p_xh[32], p_y[32], p_bit[32], p_num[32];
extern unsigned char p_ptr[32], p_col[32], p_mov[32], p_line[32];
extern unsigned char p_n[32], p_ena[32];
extern unsigned char sc_n[2], sc_d011[18], sc_d016[18], sc_dx[18];
extern unsigned char sc_dxh[18], sc_flip[18];
extern signed char sc_dy[18], mv_x[72], mv_y[72];
/* The script written, beside the one the interrupt plays: its frames at
   sb (0 or 9) of each table, the party's walks at mb (0 or 36), its
   length at sc_n[sn]; the plan at mx_cur ^ 16 has it. */
static unsigned char sb, mb, sn;

unsigned char iso_ccol[256];            /* the characters' own colours */

#ifdef ISO_DEEP
/* The level, a square of rock round it: its squares and its map, at
   ISO_AT after a header as a town's file has it (IT), made by main(). */
#define DEEP_W    (DUN_W + 2 * PAD)
#define DEEP_H    (DUN_H + 2 * PAD)
#define DEEP_MAPW (2 * (DEEP_W - 1) + (DEEP_H - 1) + 3)
#define DEEP_MAPH (DEEP_H + 1)
#define DEEP_Y0   (DEEP_MAPH - 1)
#define map ((unsigned char *)ISO_AT + 0x80)
void deep_stack(void);                  /* (src/iso/deep.s: the C stack
                                           to cfg/c64-owdeep.cfg's DSTACK) */
typedef char deep_map_fits[2 * (0x80 + DEEP_MAPW * DEEP_MAPH
                                <= 0x9800 - ISO_AT) - 1];   /* (local[]) */
/* A square's flags: ISO_WALK; which mask hides a sprite on it (SQ_MASK);
   its glyph (SQ_GLYPH, DG_*) */
#define SQ_MASK(f)  (((f) >> 1) & 3)
#define SQ_GLYPH(f) ((f) >> 4)
unsigned char sq[DEEP_W * DEEP_H];      /* (follow.s reads these) */
#define open_b 0                        /* (no buildings) */
#else
static unsigned char map[ISO_MAPBUF];
unsigned char sq[ISO_SQBUF];            /* (follow.s reads these) */
static void open_chests(unsigned char b);
static unsigned char mr[ISO_SQBUF], mo[ISO_SQBUF];
static unsigned char patch[ISO_PATCHBUF], saved[ISO_PATCHBUF];
static unsigned char open_b;            /* the building open, 0 none */
#endif
/* The people: 0 the hero, 1 to np - 1 the rest of the party, then the town's from ISO_PARTY; their squares, sprites
   (iso_spr[64 * n]) and colours; and which of here_ents each of the
   town's is. */
unsigned char wx[NV], wy[NV], shape[NV], who[NV];
unsigned char np;                       /* the party's count */
unsigned char wcol[NV], npeople;        /* (isomux.s's mx_plan() reads */
void mx_plan(void);                     /* these, mp_x, mp_y and seen) */
static unsigned char marked;            /* the marker is up (it blinks) */
static unsigned char blank;             /* and blinked off */
unsigned char mx_drops;                 /* left out of the last plan */
static unsigned char blink;             /* the jiffy it last blinked */
static unsigned char front;             /* the screen shown, 0 A, 1 B */
int cam_x, cam_y;                /* the camera, in pixels */
unsigned char ox[ISO_PARTY], oy[ISO_PARTY];  /* where they were */

static void unpack(const unsigned char *src, unsigned char *dst,
                   unsigned int n)
{
    lz_src = src;
    lz_dst = dst;
    lz_end = dst + n;
    iso_unpack();
}

#ifdef ISO_DEEP
/* The dungeon (DUN_*: the game block's place), and the game's tile at a
   square of the drawing's (rock off the level). */
static unsigned char dun;

static unsigned char tile_at(unsigned char x, unsigned char y)
{
    x -= PAD;
    y -= PAD;
    if (x >= DUN_W) {
        return T_WALL;
    }
    if (y >= DUN_H) {
        return T_WALL;
    }
    return local[LOCAL_AT(x, y)];
}

/* What the generator reads and writes of the game's (the engine has
   these too). */
unsigned char lore_seed, local_w, local_h;
const unsigned char dungeon_deep[NUM_DUNGEONS] = { 3, 3, 4 };
const unsigned char dungeon_prize[NUM_DUNGEONS] = { IT_EMBER, IT_TEAR, IT_HEART };

unsigned char has(unsigned char item)
{
    return G->items & item;
}

#pragma code-name (push, "ISOHI")      /* (a level's start: nothing times) */

/* The level's squares' flags from local[] and what has been seen of it,
   and its map painted from them; what the party sees, and what is newly
   seen drawn (src/iso/deep.s, which has DEEP_W, DEEP_H and DEEP_MAPW by
   number). */
void deep_squares(void);
void deep_paint(void);
void deep_fogload(void);
void deep_near(void);
void deep_rays(void);
void deep_room(void);
void deep_light(void);
unsigned char deep_lit(void);
void deep_fix(void);
extern unsigned char *deep_fogat;
extern unsigned char deep_ox, deep_oy;
typedef char deep_s_agrees[2 * (DEEP_W == 50) * (DEEP_H == 34)
                           * (DEEP_MAPW == 134) * ((unsigned)map == 0x8080) - 1];

/* The header a town's file has (IT), for this level, which follow.s and
   the scroll read too; the characters and their colours. */
static void header(void)
{
    IsoTown *t = (IsoTown *)ISO_AT;

    t->pal[0] = DEEP_PAL0;
    t->pal[1] = DEEP_PAL1;
    t->pal[2] = DEEP_PAL2;
    t->mapw = DEEP_MAPW;
    t->maph = DEEP_MAPH;
    t->w = DEEP_W;
    t->h = DEEP_H;
    t->y0 = DEEP_Y0;
    t->masks = deep_masks;
    memset(CHARS, 0, 0x800);
    memcpy(CHARS, deep_chars, sizeof deep_chars);
    memcpy(iso_ccol, deep_ccol, sizeof deep_ccol);
}

#pragma code-name (pop)

#else
/* The town's file (at ISO_AT): a drawn town's o.N (TOWN_*), a made
   town's w.N, the layout of the pool (assets/towns.txt's madeN) it is
   dealt; and from it its character set and their colours, its map, its
   squares and their masks, the game's own map of it, for its tiles, and
   its people. */
static char town_file[] = "o.00";
static unsigned char tiles[TOWN_MAX_W * TOWN_MAX_H];
static unsigned char town, tw, th;      /* TOWN_*, and the game's map's size */
static unsigned char made;              /* 1 + the layout, or 0: drawn */
static const TownEnt *ents;
static unsigned char nents;

#pragma code-name (push, "ISOHI")      /* (once, at the start) */

/* A made town's layout: the same for the same town all game (its index,
   or its land's for TOWN_PROC, one to a land), and for a new game a new
   deal; home's one with an item shop (ISO_HOMES), which sells magic
   there, as the generator's did. Two towns of a game may share one: the
   game makes 21, and the pool is ISO_MADE. */
static const unsigned char homes[ISO_NHOMES] = ISO_HOMES;

static unsigned char deal(void)
{
    unsigned char key = town;

    if (town == TOWN_PROC) {
        if (G->land == ISLE_HOME) {
            return homes[G->seed % ISO_NHOMES];
        }
        key = G->land;
    }
    return (unsigned char)(G->seed + 5 * key) % ISO_MADE;
}

static void load_town(void)
{
    if (town >= TOWN_PROC) {
        made = deal();
        town_file[0] = 'w';
        utoa(made, town_file + 2, 10);
        ++made;
    } else {
        town_file[2] = '0' + town;
        town_file[3] = 0;
    }
    while (!ow_cload(town_file, 0)) {
    }
    unpack(IT->chars, CHARS, 0x800);
    unpack(IT->ccols, iso_ccol, 256);
    unpack(IT->map, map, ISO_MAPBUF);
    unpack(IT->sq, sq, ISO_SQBUF);
    unpack(IT->mr, mr, ISO_SQBUF);
    unpack(IT->mo, mo, ISO_SQBUF);
    tw = IT->tw;
    th = IT->th;
    unpack(IT->tiles, tiles, tw * th);
    ents = IT->ents;
    nents = IT->nents;
    open_chests(0);
}

/* A made town's name, as the engine's (town_gen.c, world.c): a port's
   own, or one of the names, by the seed and its land (an island's is a
   land of its own). */
static const char *const gen_names[TOWN_COUNT] = TOWN_NAMES;
static const char pn0[] = "Kingsport";
static const char pn1[] = "Port Fairweather";
static const char pn2[] = "Fishcote";
static const char pn3[] = "Cliffhaven";
static const char *const port_names[NUM_HOME_PORTS] = { pn0, pn1, pn2, pn3 };

static const char *town_name(void)
{
    unsigned char d;

    if (!made) {
        return town_names[town];
    }
    if (town >= TOWN_PORT) {
        return port_names[town - TOWN_PORT];
    }
    d = G->land;
    if (town > TOWN_PROC) {
        d = town - (TOWN_PROC + 1) + ISL_LAND;
    }
    return gen_names[(G->seed + TOWN_STRIDE * d) & (TOWN_COUNT - 1)];
}

#pragma code-name (pop)

/* The game's tile at a square of the drawing's (0 off the game's map). */
static unsigned char tile_at(unsigned char x, unsigned char y)
{
    x -= ISO_PAD;
    y -= ISO_PAD;
    if (x >= tw) {
        return 0;
    }
    if (y >= th) {
        return 0;
    }
    return tiles[y * tw + x];
}

#endif

#ifndef ISO_DEEP
/* Building b's patch over the map (swap 1: saved[] keeps what it covers),
   or what it covered back (0). */
static void patch_rows(unsigned char b, unsigned char swap)
{
    unsigned char w = IT->pw[b - 1], h = IT->ph[b - 1], r;
    unsigned char *m = map + IT->pr[b - 1] * IT->mapw + IT->pc[b - 1];
    unsigned char *p = patch, *k = saved;

    for (r = 0; r < h; ++r) {
        if (swap) {
            memcpy(k, m, w);
            memcpy(m, p, w);
        } else {
            memcpy(m, k, w);
        }
        m += IT->mapw;
        p += w;
        k += w;
    }
}

/* Building b open, the one open before roofed again (b 0: none open). */
static void open_building(unsigned char b)
{
    unsigned char t = JIFFY;

    if (b == open_b) {
        return;
    }
    if (open_b) {
        patch_rows(open_b, 0);
    }
    if (b) {
        unpack(IT->patch[b - 1], patch, IT->pw[b - 1] * IT->ph[b - 1]);
        patch_rows(b, 1);
        open_chests(b);
    }
    open_b = b;
    PROBE[5] = JIFFY - t;
}
#endif

/* Where square (x, y) is, in the map's pixels: the left of its ground
   (sx) and the character row of its ground (sy). */
static int sx, sy;
static void at_square(unsigned char x, unsigned char y)
{
    unsigned char d = IT->h - 1 - y;

    sx = 8 * (2 * x + d);
    sy = 8 * (IT->y0 - d);
}

/* The camera (the map's pixel at the window's top left) for the hero at
   (hx, hy) in the map's pixels: him in the middle, the window kept on the
   map (isomux.s's mx_script() the same, CAM_X and CAM_Y). At rest the
   camera is 3 into a character across and 4 down: a step north or south
   (a pixel a frame each way) crosses a character both ways on the same
   frame, the fifth or fourth, so it flips once; east (two a frame) on the
   third and seventh, west on the second and sixth. */
#define CAM_X 149
#define CAM_Y 92
static unsigned int cx, cy;
extern unsigned int cx_max, cy_max;     /* (isomux.s's, set by main()) */
static void camera(unsigned int hx, unsigned int hy)
{
    cx = 0;
    if (hx >= CAM_X) {
        cx = hx - CAM_X;
        if (cx > cx_max) {
            cx = cx_max;
        }
    }
    cy = 0;
    if (hy >= CAM_Y) {
        cy = hy - CAM_Y;
        if (cy > cy_max) {
            cy = cy_max;
        }
    }
}

/* The window at the camera (cx, cy)'s character to be drawn into screen
   scr (0 A, 1 B), and its colours into mx_cbuf, for the next flip: by
   iso_build(), half at a time (bl_left rows left). */
static unsigned char bl_left;
static void build(int x, int y, unsigned char scr)
{
    bl_src = map + (y >> 3) * IT->mapw + (x >> 3);
    bl_stride = IT->mapw;
    bl_dst = scr ? SCR_B : SCR_A;
    bl_cb = mx_cbuf;
    bl_left = MAPROWS;
}

/* Person i's block, as it stands on (x, y): its shape masked as the
   square says (mr[], or mo[] in the building open; the hero's marker where
   the square's hid bit says), or nothing in a roofed building. 0 then.
   The shape's second frame while bob is set: the town's people's always,
   the party's while they stand (stand). The party's are their figures
   facing the way they last stepped (face[], turn()), and the second frame
   goes into their stride blocks too, masked the same (STRIDES: walk());
   dface[] is the way each faces as last dressed. */
static unsigned char bob, stand;
static unsigned char face[ISO_PARTY], dface[ISO_PARTY];
extern unsigned char mx_sptr[];         /* (isomux.s) */

static unsigned char dress(unsigned char i, unsigned char x, unsigned char y)
{
    unsigned int at = y * IT->w + x;
    unsigned char f = sq[at];
#ifndef ISO_DEEP
    unsigned char b = ISO_BLD(f);
#endif
    const unsigned char *src = iso_spr + 64 * shape[i];
    const unsigned char *mask;
    unsigned char *blk = SPRITES + 64 * i;
    unsigned char hid, k;

    mk_dst2 = 0;
    if (i >= ISO_PARTY) {
        if (bob) {
            src += 64 * ISO_BOB;
        }
    } else {                            /* the party's: the way it faces, */
        k = face[i];                    /* and its stride too */
        dface[i] = k;
        src = FIGS + 64 * (ISO_FIGS * shape[i] + 2 * k);
        mk_dst2 = STRIDES + 64 * i;
        mk_src2 = src + 64;
        if (bob) {
            if (stand) {
                if (k < ISO_FACE_RIGHT) {   /* (from the side the second */
                    src += 64;              /* frame strides) */
                }
            }
        }
    }

#ifdef ISO_DEEP
    if (i >= ISO_PARTY) {               /* (the keeper: not in the dark) */
        if (SQ_GLYPH(f) == DG_UNSEEN) {
            memset(blk, 0, 48);
            return 0;
        }
    }
    mask = deep_masks + 16 * SQ_MASK(f);    /* (never hidden: rock stands */
    hid = 0;                                /* a level) */
#else
    if (b == 0) {
        mask = IT->masks + 16 * mr[at];
        hid = f & ISO_HID_ROOFED;
    } else if (b == open_b) {
        mask = IT->masks + 16 * mo[at];
        hid = f & ISO_HID_OPEN;
    } else {
        memset(blk, 0, 48);             /* under its roof */
        mk_dst2 = 0;
        return 0;
    }
#endif
    if (i == 0) {
        marked = 0;
        if (hid) {
            src = iso_spr + 64 * ISO_MARKER;    /* unmasked */
            mk_src2 = src;
            mask = IT->masks;
            marked = 1;
            blank = 0;
        }
    }
    mk_src = src;
    mk_mask = mask;
    mk_dst = blk;
    iso_mask();
    return 1;
}

/* Person i, standing on (x, y): its sprite's place with the camera at 0
   (mkiso.py's sprite_xy()), the town's people's once. */
int mp_x[NV], mp_y[NV];
unsigned char byy[NV];                  /* the town's people by y, x; the party */
static void place(unsigned char i, unsigned char x, unsigned char y)
{
    at_square(x, y);
    mp_x[i] = sx + 35;
    mp_y[i] = sy + 44;
}

/* The flips to draw, in order (a ring of eight): each one's camera and
   the screen it goes to (0 A, 1 B). front is the screen in front once all
   of them are shown. */
static unsigned char fq_n, fq_i;
static int fq_x[8], fq_y[8];
static unsigned char fq_s[8];

/* A flip at the script's frame f, to the camera (cx, cy)'s window, drawn
   into the screen behind the last one queued. */
static void add_flip(unsigned char f)
{
    unsigned char k = fq_n & 7;

    front ^= 1;
    fq_x[k] = cx;
    fq_y[k] = cy;
    fq_s[k] = front;
    ++fq_n;
    sc_flip[sb + f] = front ? D018_B : D018_A;
}

/* The party's masks for where they now stand, due when the plan at
   due_cur is on show and its script at frame STEPF / 2 (or its last);
   party_ok while their blocks are for where they stand (wx, wy). */
static unsigned char due, due_cur, party_ok, dk;

/* What the main loop does while a step plays: the next flip's screen
   drawn as soon as the one before it is shown (mx_ready clear), and the
   party's masks changed when due. */
static void service(void)
{
    unsigned char k;

    if (bl_left) {
        bl_rows = MAPROWS / 2;
        iso_build();
        bl_left -= MAPROWS / 2;
        if (!bl_left) {
            mx_ready = 1;
        }
    } else if (fq_i != fq_n && !mx_ready) {
        k = fq_i & 7;
        build(fq_x[k], fq_y[k], fq_s[k]);
        ++fq_i;
    }
    if (!due || mx_pending) {
        return;
    }
    if (mx_cur != due_cur) {
        return;
    }
    k = sc_f;
    if (k < STEPF / 2) {
        if (k < sc_n[sn]) {
            return;
        }
    }
    k = dk;                             /* one of them a call, so that */
    mx_sptr[(mx_cur >> 2) + k] = 0;     /* screens are drawn between: its */
    dress(k, wx[k], wy[k]);             /* stride shown till now */
    if (++dk >= np) {
        dk = 0;
        due = 0;
        party_ok = 1;
    }
}

/* Nothing left to draw, show or play */
static unsigned char idle(void)
{
    if (fq_i != fq_n) {
        return 0;
    }
    if (bl_left) {
        return 0;
    }
    if (mx_ready) {
        return 0;
    }
    if (mx_pending) {
        return 0;
    }
    if (due) {
        return 0;
    }
    return sc_f >= sc_n[sn];
}

static void finish(void)
{
    while (!idle()) {
        service();
    }
}

/* The party stride as they walk: as each step sets out, their shape's
   second frame is shown (isomux.s's put, from mx_sptr), from their stride
   blocks (STRIDES, in the VIC's bank), until from halfway service()
   dresses each, one at a time, for where they go, in the first frame
   again. dress() masks both in one pass (isodraw.s's iso_mask), as a
   second dress() of each, every step, takes time a step has not got on
   NTSC.

   The party's walk (ox, oy to wx, wy) as a script of STEPF frames from
   the camera at (cam_x, cam_y), or none (steps 0), and its plan, for the
   interrupt to take up when the one playing is done: the screen redrawn
   whole at frame 0 if redraw (a roof on or off: the last step finished
   first). Its flips are queued for service() to draw. mp_x, mp_y have the
   party where they were (ox, oy); then where they go. */
static unsigned char shown_b = 0xFF;   /* the building open when the
                                           town's people were dressed */
unsigned char seen[NV];                 /* and which of them show */

void mx_script(void);
extern unsigned char ms_n, ms_sb, ms_mb, ms_flip[9];
extern unsigned int ms_hx, ms_hy;
extern signed char ms_pvx[ISO_PARTY], ms_pvy[ISO_PARTY];

static void walk(unsigned char steps, unsigned char redraw)
{
    int gx[ISO_PARTY], gy[ISO_PARTY];
    unsigned char f, i;

    sn = (mx_cur ^ 16) ? 1 : 0;
    sb = sn ? 9 : 0;
    mb = sn ? ISO_PARTY * 9 : 0;        /* (isomux.s's PARTY * NFRAMES) */
    memset(sc_flip + sb, 0, 9);
    if (shown_b != open_b) {            /* the town's people in a building */
        for (i = ISO_PARTY; i < npeople; ++i) {     /* whose roof has */
            f = ISO_BLD(sq[wy[i] * IT->w + wx[i]]); /* come off or gone */
            if (shown_b != 0xFF) {                  /* on (all, at first) */
                if (!f) {
                    continue;
                }
                if (f != open_b) {
                    if (f != shown_b) {
                        continue;
                    }
                }
            }
            seen[i] = dress(i, wx[i], wy[i]);
        }
        shown_b = open_b;
    }
    for (i = 0; i < np; ++i) {
        if (!party_ok) {
            dress(i, ox[i], oy[i]);
        }
        at_square(wx[i], wy[i]);        /* a frame's walk: -2 to 2 */
        gx[i] = sx + 35;
        gy[i] = sy + 44;
        ms_pvx[i] = (signed char)((gx[i] - mp_x[i]) >> 3);
        ms_pvy[i] = (signed char)((gy[i] - mp_y[i]) >> 3);
        seen[i] = 1;
    }
    party_ok = 0;
    for (i = 0; i < ISO_PARTY; ++i) {   /* their strides: see below */
        f = 0;
        if (steps) {
            if (i < np) {
                if (dface[i] == face[i]) {  /* (a turn: not till halfway) */
                    f = STRIDE_PTR + i;
                }
            }
        }
        mx_sptr[sn * ISO_PARTY + i] = f;
    }
    ms_hx = mp_x[0] - 35;               /* the hero, in the map's pixels */
    ms_hy = mp_y[0] - 44;
    ms_n = steps;
    ms_sb = sb;
    ms_mb = mb;
    mx_script();
    cx = cam_x;
    cy = cam_y;
    if (redraw) {
        add_flip(0);
    }
    for (f = 1; f <= steps; ++f) {      /* the camera's at each flip */
        if (ms_flip[f]) {
            cx = cam_x + (sc_dx[sb + f] | (sc_dxh[sb + f] << 8));
            cy = cam_y + sc_dy[sb + f];
            add_flip(f);
        }
    }
    cx = cam_x + (sc_dx[sb + steps] | (sc_dxh[sb + steps] << 8));
    cy = cam_y + sc_dy[sb + steps];
    sc_n[sn] = steps;
    mx_plan();
    for (i = 0; i < np; ++i) {
        mp_x[i] = gx[i];
        mp_y[i] = gy[i];
    }
    due_cur = mx_cur ^ 16;
    due = 1;
    mx_pending = 1;
    cam_x = cx;
    cam_y = cy;
    blink = JIFFY;
}

/* The text window, rows 22-24 of both screens (isomux.s's split shows them
   in a character set of their own, TEXTCH): what is said, or the party's
   lines, laid out as the engine's (src/ow/stlow.s's st_draw). tpos is
   where out() writes, 0-39 row 22 and 40-79 row 23, in tink. */
static unsigned char tpos, tink, msg_up;

static void put(unsigned char c)        /* a screen code */
{
    TEXT_A[tpos] = c;
    TEXT_B[tpos] = c;
    TEXT_C[tpos] = tink;
    ++tpos;
}

static void out(unsigned char c)        /* PETSCII, as cc65 has it */
{
    if (c >= 0xC0) {
        c &= 0x7F;                      /* A-Z */
    } else if (c >= 0x40) {
        c &= 0x1F;                      /* a-z */
    }
    put(c);
}

static unsigned char dbuf[5];

static unsigned char digits(unsigned int v)
{
    unsigned char n = 0;

    do {
        dbuf[n++] = 0x30 + v % 10;
        v /= 10;
    } while (v);
    return n;
}

static void num(unsigned int v)         /* from tpos */
{
    unsigned char n = digits(v);

    while (n) {
        put(dbuf[--n]);
    }
}

static void numr(unsigned int v)        /* ending just before tpos */
{
    unsigned char n = digits(v);

    tpos -= n;
    num(v);
}

static void at(unsigned char pos, unsigned char ink)
{
    tpos = pos;
    tink = ink;
}

static void text_clear(void)
{
    memset(TEXT_A, 0x20, 120);
    memset(TEXT_B, 0x20, 120);
    memset(TEXT_C, 0, 120);
}

/* Something said: up to two lines, broken at a space. */
static void say(const char *s, unsigned char ink)
{
    unsigned char n, cut, i;

    text_clear();
    at(1, ink);
    n = strlen(s);
    cut = n;
    if (n > 38) {
        for (cut = 38; cut && s[cut] != ' '; --cut) {
        }
    }
    for (i = 0; i < cut; ++i) {
        out(s[i]);
    }
    if (cut < n) {
        at(41, ink);
        for (i = cut + 1; i < n; ++i) {
            out(s[i]);
        }
    }
    msg_up = 1;
}

/* The party's names, drawn in Puyallup by the engine's own stname.s into
   its buffer, a column's twelve lines after another's, nine columns a
   member; here each column is two characters of TEXTCH from ISO_NAME_CH,
   the even one row 23 and the odd one the four lines of row 24 that show,
   so a column's twelve lines are twelve bytes in a row there too. */
static void names(void)
{
    unsigned char c;
    unsigned char *d = TEXTCH + 8 * ISO_NAME_CH;

    st_names_init();
    for (c = 0; c < 4 * ISO_NAME_SLOT; ++c, d += 16) {
        memcpy(d, st_namebuf + 12 * c, 12);
        memset(d + 12, 0, 4);
    }
}

#pragma code-name (push, "ISOHI")      /* (to the step's own code) */

/* The party's lines, as the engine's: each member's health (green over
   half, yellow down to a quarter, red under it) and a wizard's magic
   (cyan) on row 22, the name under it in its characters; and, with room
   (fewer than four), the draughts, arrows, food and gold in the last
   columns. */
static void party_lines(void)
{
    unsigned char m, c, col, ch, ink;
    const Actor *a;

    text_clear();
    for (m = 0; m < np; ++m) {
        a = &G->party[m];
        col = 9 * m;
        ink = COLOR_GREEN;
        if (a->hp <= a->hp_max / 2) {
            ink = COLOR_YELLOW;
            if (a->hp < (unsigned char)((a->hp_max + 3) >> 2)) {
                ink = COLOR_RED;
            }
        }
        at(col + 1, ink);
        num(a->hp);
        out('/');
        num(a->hp_max);
        if (a->mp_max) {
            at(col + 7, COLOR_CYAN);
            num(a->mp);
        }
        ch = ISO_NAME_CH + 2 * ISO_NAME_SLOT * m;
        for (c = 0; c < ISO_NAME_SLOT; ++c) {
            at(41 + col + c, COLOR_WHITE);
            put(ch);
            TEXT_A[tpos + 39] = ch + 1;
            TEXT_B[tpos + 39] = ch + 1;
            TEXT_C[tpos + 39] = COLOR_WHITE;
            ch += 2;
        }
    }
    if (np < MAX_PARTY) {
        at(30, COLOR_PURPLE);
        put(0x5E);                      /* a draught */
        at(34, COLOR_WHITE);
        numr(G->potions);
        at(35, COLOR_RED);
        put(0x5F);                      /* an arrow */
        at(39, COLOR_WHITE);
        numr(G->arrows);
        at(70, COLOR_GREEN);
        put(0x5C);                      /* an apple */
        at(73, COLOR_WHITE);
        numr(G->food);
        at(74, COLOR_YELLOW);
        put(0x5D);                      /* a coin */
        at(79, COLOR_WHITE);
        numr(G->gold);
    }
    msg_up = 0;
}

/* The party's lines, or nothing while SPACE has hidden them (OWG_HIDE, as
   the engine has it). */
static void status(void)
{
    if (G->quiet & OWG_HIDE) {
        text_clear();
        msg_up = 0;
        return;
    }
    party_lines();
}

/* Where the party goes as the hero steps (src/iso/follow.s): member fk
   to a square about him (0), or on his trail (ox, oy: 1), or it stays
   (2). */
extern unsigned char fk, rnd;
unsigned char follow(void);

/* The hero steps from his square to (x, y), and the party after him
   (follow()): onto one of theirs, that one takes his square. */
/* The way each of the party faces, from the step just decided (ox, oy to
   wx, wy): a step north (and north-west) is up the screen, away (the
   back); south (and south-east) toward it (the front); east and north-east
   to the right, west and south-west to the left. One who stays keeps
   facing as it did. */
static void turn(void)
{
    unsigned char j;
    signed char dx, dy;

    for (j = 0; j < np; ++j) {
        dx = (signed char)(wx[j] - ox[j]);
        dy = (signed char)(wy[j] - oy[j]);
        if (dy < 0) {
            if (dx <= 0) {
                face[j] = ISO_FACE_BACK;
                continue;
            }
        }
        if (dy > 0) {
            if (dx >= 0) {
                face[j] = ISO_FACE_FRONT;
                continue;
            }
        }
        if (dx > 0) {
            face[j] = ISO_FACE_RIGHT;
        } else if (dx < 0) {
            face[j] = ISO_FACE_LEFT;
        }
    }
}
#pragma code-name (pop)

static void step(unsigned char x, unsigned char y)
{
    unsigned char j, swapped = 0;

    rnd ^= JIFFY;
    if (!rnd) {
        rnd = 1;
    }
    wx[0] = x;
    wy[0] = y;
    for (j = 1; j < np; ++j) {
        if (x == wx[j]) {
            if (y == wy[j]) {
                wx[j] = ox[0];          /* (and goes no further this */
                wy[j] = oy[0];          /* step) */
                swapped = j;
            }
        }
    }
    for (fk = 1; fk < np; ++fk) {
        if (fk != swapped) {
            if (follow() == 1) {        /* behind: a second square, */
                follow();               /* hurrying */
            }
        }
    }
    turn();
}

/* A way held down, as the engine's held() (src/ow/engine.c): the stick
   in port 2, or a key still down in the keyboard's matrix (W 9, S 13,
   A 10, D 18, the cursor keys 7 and 2 with or without shift), as the key
   it would type; 0 for none. */
static unsigned char held(void)
{
    unsigned char k = PEEK(0xCB), shift = PEEK(0x28D) & 1;
    unsigned char j = ~PEEK(0xDC00) & 0x0F;

    if (j == 5  || k == 62) return 'q';     /* the diagonals, as the */
    if (j == 9  || k == 14) return 'e';     /* engine's: Q E Z X */
    if (j == 6  || k == 12) return 'z';
    if (j == 10 || k == 23) return 'x';
    if ((j & 1) || k == 9) return 'w';
    if ((j & 2) || k == 13) return 's';
    if ((j & 4) || k == 10) return 'a';
    if ((j & 8) || k == 18) return 'd';
    if (k == 7) return shift ? 'w' : 's';
    if (k == 2) return shift ? 'a' : 'd';
    return 0;
}

/* The people's robes, as the engine's town (town.c's robes[], by who they
   are, so it stays theirs); the king's gold. */
static const unsigned char robes[7] = {
    COLOR_CYAN, COLOR_YELLOW, COLOR_PURPLE, COLOR_BLUE, COLOR_ORANGE,
    COLOR_LIGHTBLUE, COLOR_WHITE
};

/* Out by a way out: the game block says the overworld, where the party
   went in (G->wx, G->wy, which the engine left), and the engine is
   loaded back. */
static unsigned int steps;

/* From here to main(), the code nothing times: in owiso.hi (HIGH), as
   MAIN has no room. */
#pragma code-name (push, "ISOHI")

/* To another program of the open world, `next` (0: the engine, through
   OW-DATA), the game block saying where the party is: the steps taken
   counted as turns, the raster's interrupts stopped and the KERNAL's
   again, on the CIA's timer (the music's pause counts its jiffies), the
   screen off (the load is over the town) and the music paused where it
   is, for the next to carry on with (OWB->song is the engine's still).
   Never returns. */
static const char ow_data[] = "ow-data";
static const char s_boot[] = "openworld";

static void go(const char *next)
{
    finish();
    G->game_turn += steps;
    steps = 0;
    owt_nowait = ow_cached(next ? next : ow_data);  /* (no drive: no wait) */
    asm("sei");
    VIC.imr = 0;
    VIC.irr = 0xFF;
    POKEW(0x0314, 0xEA31);
    CIA1.icr = 0x81;
    asm("cli");
    VIC.spr_ena = 0;
    VIC.spr_exp_x = 0;                  /* (the corners') */
    VIC.spr_exp_y = 0;
    VIC.ctrl1 &= 0x6F;
    owt_music_off();
    if (next == s_boot) {       /* N and F3: the bootstrap finds OW-DATA */
        while (!ow_cload(ow_data, 0)) {     /* where the engine left it */
        }                                   /* (src/openworld.c's again) */
    }
    ow_back(next);
}

/* Out by a way out: the overworld, where the party went in. */
static void leave(void)
{
    G->area = AREA_HOME;
    G->x = OWG_GATE;
    go(0);
}

/* Where the party stands, into the game block, for whatever comes next
   (and comes back here: OWB_BACK). */
static void where(void)
{
    G->x = wx[0] - PAD;
    G->y = wy[0] - PAD;
}

/* A step into person n (of the town's: ISO_PARTY on): a conversation
   (owtalk), a shop or an inn (owtown), as the engine's town has it
   (town.c's talk_to()); a villager is a wall. Back from it, ow_back()
   brings the engine, whose town overlay brings this program again with
   the party where it stood (OWB_BACK). While it loads, the loader's icon
   is the person, doubled, flashing in their colour (q4k/ow.h). */
static const char owtalk[] = "owtalk";
static const char owtown[] = "owtown";

#ifdef ISO_DEEP
/* The keeper, walked into: a fight (the fight module's, by way of
   owtown, as the engine's dungeon.c's d_bump()), back here where they
   stood after it, by way of the engine (OWB_BACK). The loader's icon is
   the keeper's figure, flashing red. */
static void talk_to(unsigned char n)
{
    OWB->mode = OWB_FIGHT;
    OWB->arg = OWF_KEEPER;
    OWB->npc = dun;
    OW_ICON_SRC = (unsigned int)(SPRITES + 64 * n);
    OW_ICON_COL = COLOR_RED;
    OW_ICON_MODE = OW_ICON_FLASH;
    where();
    go(owtown);
}
#else
static void talk_to(unsigned char n)
{
    const TownEnt *e = ents + who[n];
    const char *next = owtown;

    switch (e->kind) {
    case ENT_NPC:  OWB->mode = OWB_TALK; next = owtalk; break;
    case ENT_SHOP: OWB->mode = OWB_SHOP; break;
    case ENT_INN:  OWB->mode = OWB_INN;  break;
    default:       return;
    }
    OWB->npc = OWB->arg = e->param;
    if (e->kind == ENT_SHOP) {          /* home's made town sells magic */
        if (made) {
            if (town == TOWN_PROC) {
                if (G->land == ISLE_HOME) {
                    if (e->param == SHOP_ITEM) {
                        OWB->arg = SHOP_MAGIC;
                    }
                }
            }
        }
    }
    OW_ICON_SRC = (unsigned int)(FIGS + 64 * ISO_FIGS * shape[n]);
    OW_ICON_COL = wcol[n];
    OW_ICON_MODE = OW_ICON_FLASH;
    where();
    go(next);
}
#endif

/* Whether a step onto (x, y) is out of Millford before Garrett has armed
   the party (the game's rule: nobody leaves without a weapon; town.c's
   gate_shut()). */
#ifndef ISO_DEEP
static const char unarmed[] = "Garrett would see you armed first.";

static unsigned char gate_shut(unsigned char x, unsigned char y)
{
    if (G->quest_stage != Q_START) {
        return 0;
    }
    if (town != TOWN_MILLFORD) {
        return 0;
    }
    return tile_at(x, y) == T_EXIT;
}
#endif

/* The engine's other keys, as it has them (src/ow/engine.c's typed()):
   I the party's screen (owparty), ? the keys (owtown), P a draught, M and
   SHIFT+M the music and the effects, SPACE the party's lines hidden or
   shown, F1 save, F3 the saved game and N the next world (through the
   bootstrap), RUN/STOP quit to the title. Its words are the engine's. */
static const char s_quit[] = "Quit to the title? Y or N";
static const char s_onwith[] = "On with the quest, then.";
static const char s_mon[] = "Music on.";
static const char s_moff[] = "Music off.";
static const char s_xon[] = "Sound effects on.";
static const char s_xoff[] = "Sound effects off.";
static const char s_save_q[] = "Overwrite save? (Y/N)";
static const char s_load_q[] = "Load game? (Y/N)";
static const char s_saved[] = "The game is saved.";
static const char s_unsaved[] = "The save failed.";
static const char s_nobody[] = "Nobody needs a draught.";
static const char s_nodraughts[] = "No draughts left.";
static const char s_drinks[] = " drinks a draught.";
static const char s_nothing[] = "You dig, and find nothing.";
#ifndef ISO_DEEP
static const char s_taken[] = "You've already taken everything.";
static const char s_draught[] = "You find a draught.";
static const char s_find[] = "You find ";
static const char s_draughts[] = " draughts.";
static const char s_gold[] = " gold.";
static const char s_barred[] = "The king's guards bar the stair.";
static const char s_stair[] = "Stairs down (+ to descend)";
#endif
static const char owparty[] = "owparty";
static char said[40];

/* A question, Y or N (RUN/STOP is no). */
static unsigned char yes(const char *q)
{
    unsigned char k;

    say(q, COLOR_YELLOW);
    for (;;) {
        k = cbm_k_getin();
        if (k == 'y') {
            return 1;
        }
        if (k == 'n') {
            return 0;
        }
        if (k == 0x03) {
            return 0;
        }
    }
}

/* P: a draught for whoever of the party is worst hurt (the engine's
   quaff()). */
static void quaff(void)
{
    unsigned char i, who = 0xFF, lack = 0, amount;
    Actor *a;

    for (i = 0; i < np; ++i) {
        a = &G->party[i];
        if (a->hp) {
            if (a->hp_max - a->hp > lack) {
                lack = a->hp_max - a->hp;
                who = i;
            }
        }
    }
    if (who == 0xFF) {
        sfx_play(SFX_NO);
        say(s_nobody, COLOR_WHITE);
        return;
    }
    if (!G->potions) {
        sfx_play(SFX_NO);
        say(s_nodraughts, COLOR_WHITE);
        return;
    }
    --G->potions;
    a = &G->party[who];
    amount = (unsigned char)(((unsigned int)a->hp_max * POTION_SHARE) / 100);
    if (amount < POTION_FLOOR) {
        amount = POTION_FLOOR;
    }
    if (amount < lack) {
        a->hp += amount;
    } else {
        a->hp = a->hp_max;
    }
    strcpy(said, a->name);
    strcat(said, s_drinks);
    sfx_play(SFX_DRINK);
    say(said, COLOR_WHITE);
}

/* F1: the game block and the land fog into OW-SAVE, by way of OW-TEMP
   (the engine's save_game(); src/lib/ow_save.s, wf_save.s): the border
   light blue while the drive works, red for a second if it would not, the
   music paused meanwhile. */
unsigned char __fastcall__ wf_save(unsigned char lfn);

static void save(void)
{
    unsigned char ok = 0, t;

    where();
    G->game_turn += steps;
    steps = 0;
    owt_music_pause();
    VIC.bordercolor = COLOR_LIGHTBLUE;
    ow_save_begin();
    if (cbm_open(2, 8, 2, ow_temp_name) == 0) {
        ok = wf_save(2) == 0;
    }
    cbm_close(2);
    ok = ow_save_end(ok);
    if (!ok) {
        VIC.bordercolor = COLOR_RED;
        t = JIFFY;
        while ((unsigned char)(JIFFY - t) < 50) {
        }
    }
    VIC.bordercolor = COLOR_BLACK;
    owt_music_resume();
    if (ok) {
        say(s_saved, COLOR_WHITE);
    } else {
        say(s_unsaved, COLOR_RED);
    }
}

/* Back through the bootstrap (the engine's rebuild()): the saved game's
   world (OWB_LOAD) or the next seed's (OWB_NONE), the die rolling while it
   is built, and no tune to carry on. */
static void rebuild(unsigned char mode)
{
    OWB->mode = mode;
    OWB->song = 0;
    OW->seed = OW->seed + 1;
    OW_ICON_MODE = OW_ICON_ROLL;
    OW_ICON_SRC = OW_ICON_D20;
    OW_ICON_COL = COLOR_WHITE;
    where();
    go(s_boot);
}

#ifdef ISO_DEEP
/* What the hero sees from where they stand (wx[0], wy[0]), into the
   level's fog (src/iso/deep.s), as the engine's dungeon.c's fov(): what
   is round them (fov(), drawn as the step sets out, deep_fix(), so that
   the step's screens show it); along the corridors, and the room they
   stand in, walls and all, when they have just come into it (rays()).
   Those the main loop does while it waits on the step playing (fog_more():
   the rays, the room's squares seen a row at a time, and what they saw
   drawn a row at a time), or the next step first, the rays, if they were
   not done; what is drawn so shows at the next step's screens, or, once
   all is done while they stand, the screen redrawn (fog_dirty). */
static unsigned char rays_due, fog_dirty;
static void rays(void)
{
    rays_due = 0;
    deep_rays();
    deep_room();
}

static void fov(void)
{
    if (rays_due) {
        rays();                         /* (the last step's, not yet done) */
    }
    deep_ox = wx[0] - PAD;
    deep_oy = wy[0] - PAD;
    deep_near();
    rays_due = 1;
}

/* While the main loop waits: the rays, then the room seen and what they
   saw drawn, a row at a time; 0 if all is done. */
static unsigned char fog_more(void)
{
    if (rays_due) {
        rays();
        return 1;
    }
    if (deep_lit()) {
        fog_dirty = 1;
        return 1;
    }
    return 0;
}

/* The party on (nx, ny), all of them (a level just painted, or back from
   another program), and the keeper where the way down would be, if it
   still lives (dungeon.c's T_MONSTER), in red: a person (ISO_PARTY), its
   figure the villagers' for now. */
static void people(unsigned char nx, unsigned char ny)
{
    unsigned char i, n = ISO_PARTY;

    for (i = 0; i < np; ++i) {
        wx[i] = ox[i] = nx;
        wy[i] = oy[i] = ny;
        place(i, nx, ny);
    }
    if (local[LOCAL_AT(dun_dn_x, dun_dn_y)] == T_MONSTER) {
        wx[n] = dun_dn_x + PAD;
        wy[n] = dun_dn_y + PAD;
        shape[n] = ISO_VILLAGER;
        wcol[n] = COLOR_RED;
        place(n, wx[n], wy[n]);
        byy[0] = n;
        ++n;
    }
    npeople = n;
    for (i = 0; i < ISO_PARTY; ++i) {
        byy[n - ISO_PARTY + i] = i;
    }
    memset(seen, 0, sizeof seen);
    shown_b = 0xFF;                     /* (the keeper to be dressed) */
    party_ok = 0;
    rays_due = 0;                       /* what they see from there, and */
    fov();                              /* the level drawn so */
    rays();
    deep_light();
    deep_squares();
    deep_paint();
    at_square(nx, ny);
    camera(sx, sy);
    cam_x = cx;
    cam_y = cy;
}

/* Level G->depth of the dungeon built, and what has been seen of it
   (the game block's OWG_FOG, from the way in from the world on); people()
   draws it, once the party is on it. */
static void level(void)
{
    dungeon_build(dun, G->depth);
    deep_fogat = (unsigned char *)OWG_FOG + (G->depth - 1) * OWG_FOG_LEVEL;
    deep_fogload();
}

/* + down the stairs and - up them, or out of the first level to the
   world where the party went in (the engine's d_use()): the next level
   painted while the screen shows this one, then drawn whole. */
static const char s_down[] = "Stairs down (+ to descend)";
static const char s_up[]   = "Stairs up (- to climb)";
static const char s_out[]  = "The way out (- to leave)";
static void stair(unsigned char k)
{
    unsigned char t = tile_at(wx[0], wy[0]);

    if (t == T_STAIRDN) {
        if (k != '+') {
            return;
        }
        ++G->depth;
    } else if (t == T_STAIRUP) {
        if (k != '-') {
            return;
        }
        if (G->depth == 1) {
            leave();
        }
        --G->depth;
    } else {
        if (k == '+') {
            say(s_nothing, COLOR_WHITE);
        }
        return;
    }
    G->game_turn += steps;
    steps = 0;
    finish();
    level();
    if (t == T_STAIRDN) {
        people(dun_up_x + PAD, dun_up_y + PAD);
    } else {
        people(dun_dn_x + PAD, dun_dn_y + PAD);
    }
    status();
    walk(0, 1);
}

/* At the end of a step, on t: the stairs say which way they go. */
static void arrived(unsigned char t)
{
    if (G->quiet & OWG_HIDE) {
        return;
    }
    if (t == T_STAIRDN) {
        say(s_down, COLOR_WHITE);
    } else if (t == T_STAIRUP) {
        say(G->depth == 1 ? s_out : s_up, COLOR_WHITE);
    }
}
#else
/* +: the town's hidden gold or draughts (assets/loot.txt) on the hero's
   square, once (the engine's t_look(), src/ow/place.h's loot_found()):
   otherwise nothing, and no dead rise in a town. */
static unsigned char took;              /* (dig() took something) */

static void dig(unsigned char stepped)
{
    const Loot *l = loot_table;
    unsigned char i, b, mask, x = wx[0] - ISO_PAD, y = wy[0] - ISO_PAD;
    unsigned int n;

    for (i = 0; i < NUM_LOOT; ++i, ++l) {
        if (l->map != town) {
            continue;
        }
        if (l->x != x) {
            continue;
        }
        if (l->y != y) {
            continue;
        }
        b = DUN_LOOT + i;
        mask = 1 << (b & 7);
        b >>= 3;
        if (G->looted[b] & mask) {
            if (!stepped) {             /* (a chest stepped on: nothing to */
                say(s_taken, COLOR_WHITE);  /* say, as the engine's, which */
            }                           /* draws it open) */
            return;
        }
        G->looted[b] |= mask;
        took = 1;
        ++G->game_turn;
        n = l->amount;
        if (l->kind == LOOT_DRAUGHT) {
            G->potions += (unsigned char)n;
            if (G->potions > OWG_POTIONS_MAX) {
                G->potions = OWG_POTIONS_MAX;
            }
            if (n == 1) {
                say(s_draught, COLOR_WHITE);
                return;
            }
            strcpy(said, s_find);
            utoa(n, said + 9, 10);
            strcat(said, s_draughts);
        } else {
            OWG_GOLD_ADD(n);
            strcpy(said, s_find);
            utoa(n, said + 9, 10);
            strcat(said, s_gold);
        }
        say(said, COLOR_YELLOW);
        return;
    }
    say(s_nothing, COLOR_WHITE);
}

/* + on the castle's stair (the engine's t_use()): down to the dungeon
   below it, once the king has sent the party for his Sigil, by way of the
   engine, which starts it from the top (OWG_GATE: not where it was). */
static void stair(void)
{
    if (G->quest_stage < Q_SENT) {
        sfx_play(SFX_NO);
        say(s_barred, COLOR_CYAN);
        return;
    }
    G->area = AREA_DUNGEON;
    G->place = DUN_CASTLE;
    G->x = OWG_GATE;
    go(0);
}
#endif

static void command(unsigned char k)
{
    switch (k) {
#ifdef ISO_DEEP
    case '+':
    case '-':
        stair(k);               /* (returns if there are none) */
        break;
#else
    case '+':
        if (tile_at(wx[0], wy[0]) == T_STAIRDN) {
            stair();            /* (returns if barred) */
        } else {
            dig(0);
        }
        break;
#endif
    case 'i':
        OWB->mode = OWB_PARTY;
        where();
        go(owparty);
    case '?':
        OWB->mode = OWB_HELP;
        where();
        go(owtown);
    case 'p':
        quaff();
        break;
    case 'm':                   /* the music paused, or on again */
        G->quiet ^= 1;
        if (G->quiet & 1) {
            owt_music_pause();
            POKE(0xD404, 0);    /* its notes cut, and the volume up for */
            POKE(0xD40B, 0);    /* the effects (as the engine's music */
            POKE(0xD418, 15);   /* off) */
            say(s_moff, COLOR_WHITE);
        } else {
            owt_music_resume();
            say(s_mon, COLOR_WHITE);
        }
        break;
    case 'M':                   /* the effects (sfx.s) */
        G->quiet ^= 2;
        sfx_toggle();
        say(G->quiet & 2 ? s_xoff : s_xon, COLOR_WHITE);
        break;
    case ' ':
        G->quiet ^= OWG_HIDE;
        status();
        break;
    case 0x85:                  /* F1 */
        if (yes(s_save_q)) {
            save();
        } else {
            status();
        }
        break;
    case 0x86:                  /* F3 */
        if (yes(s_load_q)) {
            rebuild(OWB_LOAD);
        }
        status();
        break;
    case 'n':
        rebuild(OWB_NONE);
    case 0x03:
        if (!yes(s_quit)) {
            say(s_onwith, COLOR_WHITE);
            break;
        }
        OW->magic = 0;
        OWB->mode = OWB_NONE;
        OWB->song = 0;
        where();
        go(s_boot);
    }
}

#ifndef ISO_DEEP
/* Whether the loot on the game's square (x, y) has been taken. */
static unsigned char taken(unsigned char x, unsigned char y)
{
    const Loot *l = loot_table;
    unsigned char i, b;

    for (i = 0; i < NUM_LOOT; ++i, ++l) {
        if (l->map != town) {
            continue;
        }
        if (l->x != x) {
            continue;
        }
        if (l->y != y) {
            continue;
        }
        b = DUN_LOOT + i;
        return G->looted[b >> 3] & (1 << (b & 7));
    }
    return 0;
}

/* The chests of building b (0: those under no roof) that have been taken,
   drawn open on the map (mkiso.py's patches of them). */
static void open_chests(unsigned char b)
{
    const unsigned char *c = IT->chests;
    unsigned char n, r, w, h;
    unsigned char *d;

    for (n = IT->nchests; n; --n) {
        w = c[5];
        h = c[6];
        if (c[2] == b) {
            if (taken(c[0] - ISO_PAD, c[1] - ISO_PAD)) {
                d = map + c[4] * IT->mapw + c[3];
                for (r = 0; r < h; ++r, d += IT->mapw) {
                    memcpy(d, c + 7 + r * w, w);
                }
            }
        }
        c += 7 + w * h;
    }
}

#endif

/* Standing: everyone shown shifts their feet, between the two frames of
   their shape, every sixteen jiffies, as the engine's people do (town.c's
   t_idle()). (Not while walking, whose frames have enough to do.) The
   hero's marker stays as it is. */
static void fidget(void)
{
    unsigned char i;

    if (!(((JIFFY >> 4) ^ bob) & 1)) {
        return;
    }
    bob ^= 1;
    stand = 1;
    for (i = 0; i < npeople; ++i) {
        if (!seen[i]) {
            continue;
        }
        if (i == 0) {
            if (marked) {
                continue;
            }
        }
        dress(i, wx[i], wy[i]);
    }
}

#ifndef ISO_DEEP
/* At the end of a step, on t: a chest of the castle's opened by stepping
   on it, or the stair's sign. */
static void arrived(unsigned char t)
{
    if (t == T_CHEST) {
        took = 0;
        dig(1);
        if (took) {             /* drawn open now */
            open_chests(open_b);
            finish();
            party_ok = 0;
            walk(0, 1);
        }
    }
    if (t == T_STAIRDN) {
        if (!(G->quiet & OWG_HIDE)) {
            say(s_stair, COLOR_WHITE);
        }
    }
}

/* Where the castle's stair is (stx, sty), for a party come up it. */
static unsigned char stx, sty;

static void on_stair(void)
{
    unsigned char x, y;

    for (y = ISO_PAD; y < th + ISO_PAD; ++y) {
        for (x = ISO_PAD; x < tw + ISO_PAD; ++x) {
            if (tile_at(x, y) == T_STAIRDN) {
                stx = x;
                sty = y;
            }
        }
    }
}

#endif

#pragma code-name (pop)

/* The program's names on the disk: its read-only data's, which is not in
   that data (RODATA is in owiso.hi, not here until it is loaded). */
#ifdef ISO_DEEP
static char hi_file[] = "owdeep.hi";

/* The dungeons' names, for "Entering ...", as the engine's dungeon.c has
   them. */
static const char s_entering[] = "Entering ";
static const char dn_crown[] = "the Hollow Crown";
static const char dn_stair[] = "the Drowned Stair";
static const char dn_pit[]   = "Blackpit";
static const char *const dungeon_names[NUM_DUNGEONS] = {
    dn_crown, dn_stair, dn_pit
};
#else
static char hi_file[] = "owiso.hi";
#endif

int main(void)
{
    unsigned char k, nx, ny, i, b, redraw, gate;
    const TownEnt *e;

#ifdef ISO_DEEP
    deep_stack();                       /* (src/iso/deep.s: first) */
#endif
    while (!ow_cload(hi_file, 0)) {     /* RODATA, from $4D40 */
    }
    unpack(iso_text, TEXTCH, ISO_TEXTLEN);  /* (ISOONCE: first, before */
    unpack(iso_figs, FIGS, ISO_FIGLEN);     /* anything is made over it) */
    VIC.spr_ena = 0;
    VIC.ctrl1 &= 0x6F;                  /* the screen off while it is made
                                           (bit 7 clear: below) */
#ifdef ISO_DEEP
    dun = G->place;
    lore_seed = G->seed;
    header();
    level();
#else
    town = G->place;
    load_town();
#endif
    VIC.bordercolor = COLOR_BLACK;
    VIC.bgcolor0 = IT->pal[0];
    VIC.bgcolor1 = IT->pal[1];
    VIC.bgcolor2 = IT->pal[2];
    memset(SCR_A, 0, 0x800);
    memset(SPRITES, 0, 0x400);          /* (rows 16-20 are never written) */
    memset(STRIDES, 0, 64 * ISO_PARTY); /* (their third bytes stay 0) */
    POKE(0x7FFF, 0);                    /* what the VIC shows where it has
                                           no row to show (isomux.s's band) */
    VIC.spr_mcolor = 0xFF;
    VIC.spr_bg_prio = 0;
    VIC.spr_mcolor0 = COLOR_BLACK;
    VIC.spr_mcolor1 = COLOR_LIGHTRED;
    VIC.ctrl2 |= 0x10;                  /* multicolour characters */
    VIC.addr = D018_B;                  /* (a blank screen) */
    CIA2.pra = (CIA2.pra & 0xFC) | 2;   /* bank 1: $4000-$7FFF */
    front = 1;
    mx_shown = D018_B;

    /* The party, all on the hero's square: at the gate, or where they
       stood (back from a talk, a shop or an inn). */
    np = G->party_count;
#ifdef ISO_DEEP
    gate = OWB->mode != OWB_BACK;       /* (at the top of the first level: */
    nx = dun_up_x + PAD;                /* the way in) */
    ny = dun_up_y + PAD;
    if (!gate) {
        nx = G->x + PAD;
        ny = G->y + PAD;
    }
    OWB->mode = OWB_NONE;
    for (i = 0; i < np; ++i) {
        shape[i] = G->party[i].cls;
        wcol[i] = OWG_DRESS(G->tunic[i]);
    }
    people(nx, ny);
#else
    nx = IT->start_x;
    ny = IT->start_y;
    gate = OWB->mode != OWB_BACK;
    if (!gate) {
        nx = G->x + ISO_PAD;
        ny = G->y + ISO_PAD;
    } else if (OWB->arg) {      /* up the castle's stair: on it */
        gate = 0;
        on_stair();
        nx = stx;
        ny = sty;
    }
    OWB->mode = OWB_NONE;
    for (i = 0; i < np; ++i) {
        wx[i] = nx;
        wy[i] = ny;
        shape[i] = G->party[i].cls;
        wcol[i] = OWG_DRESS(G->tunic[i]);
    }
    npeople = ISO_PARTY;
    for (i = 0, e = ents; i < nents && npeople < NV; ++i, ++e) {
        wx[npeople] = e->x + ISO_PAD;
        wy[npeople] = e->y + ISO_PAD;
        shape[npeople] = ISO_VILLAGER;
        wcol[npeople] = robes[i % 7];
        if (e->kind == ENT_NPC && e->param == NPC_KING) {
            wcol[npeople] = COLOR_YELLOW;
        }
        who[npeople] = i;
        ++npeople;
    }
    for (i = 0; i < npeople; ++i) {
        place(i, wx[i], wy[i]);
    }
    for (i = ISO_PARTY; i < npeople; ++i) {     /* (once: they stay put) */
        k = i;
        for (b = i - ISO_PARTY; b; --b) {
            nx = byy[b - 1];
            if (mp_y[nx] < mp_y[k]) {
                break;
            }
            if (mp_y[nx] == mp_y[k]) {
                if (mp_x[nx] <= mp_x[k]) {
                    break;
                }
            }
            byy[b] = nx;
        }
        byy[b] = k;
    }
    for (i = 0; i < ISO_PARTY; ++i) {
        byy[npeople - ISO_PARTY + i] = i;
    }
#endif
    cx_max = (IT->mapw - 40) * 8;
    cy_max = (IT->maph - MAPROWS) * 8;
    names();
    mx_bg = IT->pal[0];
#ifdef ISO_DEEP
    status();
    if (gate) {                         /* in from the world */
        if (!(G->quiet & OWG_HIDE)) {
            strcpy(said, s_entering);
            strcat(said, dungeon_names[dun]);
            strcat(said, ".");
            say(said, COLOR_WHITE);
        }
    }
#else
    k = ISO_BLD(sq[wy[0] * IT->w + wx[0]]);
    if (k) {                            /* (back in a building: open) */
        open_building(k);
    }
    status();
    if (gate) {
        say(town_name(), COLOR_YELLOW);         /* in at the gate */
    }
#endif
    owt_music_on();                     /* the engine's tune, carried on */
    if (G->quiet & 2) {
        sfx_toggle();                   /* (the effects off, as the engine */
    }                                   /* had them) */
    mx_start();
    for (i = 0; i < np; ++i) {
        ox[i] = wx[i];
        oy[i] = wy[i];
    }
    at_square(wx[0], wy[0]);
    camera(sx, sy);
    cam_x = cx;
    cam_y = cy;
    walk(0, 1);
    finish();
    /* The screen on. Bit 7 of $D011 read is the raster's line now, bit 8,
       and written is bit 8 of the line the interrupt comes at: kept as
       read below the 256th line, the interrupt would wait for a line no
       frame has, and never come again (the text window's split with it).
       So it is written clear, with the interrupt held off, which writes
       $D011 itself. */
    asm("sei");
    VIC.ctrl1 = (VIC.ctrl1 & 0x7F) | 0x10;
    asm("cli");
    PROBE[2] = 1;
    PROBE[1] = 0x34;
    PROBE[0] = 0x51;
    if (!gate) {        /* back from a talk, a shop, ...: the keyboard's
                           buffer emptied, as the engine's start does
                           (which hands over to here before it gets
                           there): the RUN/STOP that left a talk is not a
                           quit here. (At the gate, what was typed ahead
                           is kept, to walk on with.) */
        POKE(0xC6, 0);
    }

    for (;;) {
        service();
#ifdef ISO_DEEP
        if (!bl_left) {                 /* (the room come into, lit a row */
            if (fq_i == fq_n) {         /* at a time while the step plays, */
                k = mx_cur ? 1 : 0;     /* and two frames of the one */
                if (sc_f + 2 <= sc_n[k]) {  /* playing left, at least) */
                    fog_more();
                }
            }
        }
#endif
        if (due) {
            continue;                   /* no next step yet, */
        }
        if (mx_pending) {
            continue;
        }
        if (bl_left) {
            continue;                   /* nor before this one's screens */
        }
        if (fq_i != fq_n) {
            continue;
        }
        k = held();
        if (k) {
            POKE(0xC6, 0);              /* a tap is a step, not two */
        } else {
            k = cbm_k_getin();
        }
        if (!k) {
            if (!idle()) {
                continue;
            }
#ifdef ISO_DEEP
            if (fog_more()) {           /* (and while they stand, then */
                continue;               /* what was drawn shown) */
            }
            if (fog_dirty) {
                fog_dirty = 0;
                walk(0, 1);
                continue;
            }
#endif
            PROBE[6] = wx[0] - PAD;     /* (the hero's square, as the */
            PROBE[7] = wy[0] - PAD;     /* game's map has it) */
#ifdef ISO_DEEP
            PROBE[5] = 0xD0 + G->depth; /* (owdeep, and on which level) */
#endif
            PROBE[2] = 2;               /* (for tests: standing still, */
            fidget();                   /* nothing typed left, as the */
            if (!marked) {              /* engine has it) */
                continue;
            }
            if ((unsigned char)(JIFFY - blink) >= 15) {
                blink = JIFFY;          /* four times a second */
                if (blank) {
                    dress(0, wx[0], wy[0]);
                } else {
                    memset(SPRITES, 0, 48);
                    blank = 1;
                    party_ok = 0;
                }
            }
            continue;
        }
        PROBE[2] = 1;
        if (stand) {                    /* (the party walks in its first */
            stand = 0;                  /* frame) */
            party_ok = 0;
        }
        nx = wx[0];
        ny = wy[0];
        if (k == K_UP || k == 'w') {
            --ny;
        } else if (k == K_DOWN || k == 's') {
            ++ny;
        } else if (k == K_LEFT || k == 'a') {
            --nx;
        } else if (k == K_RIGHT || k == 'd') {
            ++nx;
        } else if (k == 'q') {
            --nx;
            --ny;
        } else if (k == 'e') {
            ++nx;
            --ny;
        } else if (k == 'z') {
            --nx;
            ++ny;
        } else if (k == 'x') {
            ++nx;
            ++ny;
        } else {
            command(k);
            continue;
        }
        if (nx != wx[0]) {              /* a diagonal: not squeezed */
            if (ny != wy[0]) {          /* between two corners */
                if (!(sq[wy[0] * IT->w + nx] & ISO_WALK)) {
                    if (!(sq[ny * IT->w + wx[0]] & ISO_WALK)) {
                        continue;
                    }
                }
            }
        }
        if (!(sq[ny * IT->w + nx] & ISO_WALK)) {
            for (i = ISO_PARTY; i < npeople; ++i) {
                if (wx[i] == nx) {
                    if (wy[i] == ny) {
                        talk_to(i);     /* (returns for a villager) */
                    }
                }
            }
            continue;
        }
#ifndef ISO_DEEP
        if (gate_shut(nx, ny)) {
            sfx_play(SFX_NO);
            say(unarmed, COLOR_CYAN);
            continue;
        }
#endif
        {
            redraw = 0;
#ifndef ISO_DEEP
            b = ISO_BLD(sq[ny * IT->w + nx]);
            if (b && b != open_b) {     /* the roof off as he steps in, */
                finish();               /* the steps before all shown */
                open_building(b);
                party_ok = 0;
                redraw = 1;
            }
#endif
            for (i = 0; i < np; ++i) {
                ox[i] = wx[i];
                oy[i] = wy[i];
            }
            step(nx, ny);
            ++steps;
            sfx_step(tile_at(nx, ny));  /* a footstep, by the ground */
#ifdef ISO_DEEP
            fov();                      /* what they will see from there, */
            deep_fix();                 /* drawn for the step's screens */
            if (npeople > ISO_PARTY) {  /* (and the keeper, once seen: */
                if (!seen[ISO_PARTY]) { /* walk() dresses it) */
                    i = sq[wy[ISO_PARTY] * IT->w + wx[ISO_PARTY]];
                    if (SQ_GLYPH(i) != DG_UNSEEN) {
                        shown_b = 0xFF;
                    }
                }
            }
            fog_dirty = 0;              /* (all drawn so far: the step's */
#endif                                  /* screens show it) */
            walk(STEPF, redraw);
            k = tile_at(nx, ny);
            if (k == T_EXIT) {
                leave();                /* (never returns) */
            }
#ifndef ISO_DEEP
            if (b != open_b) {          /* and on as he is out */
                finish();
                open_building(b);
                party_ok = 0;
                for (i = 0; i < np; ++i) {
                    ox[i] = wx[i];
                    oy[i] = wy[i];
                }
                walk(0, 1);
            }
#endif
            if (msg_up) {
                status();
            }
            arrived(k);                 /* (what it says stays up) */
            ++PROBE[3];
        }
    }
    return 0;
}
