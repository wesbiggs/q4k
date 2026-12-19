/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * Open world: the world's overlay.
 *
 * The overworld -- Keldmarch and the continents across the sea, streamed
 * into a window round the hero as they walk and sail -- and the ships.
 * Loaded into the slot at the start, and again on the way out of a town or
 * a dungeon (engine.h); its BSS is
 * the overworld as it was left, so coming back is putting the window back
 * (from the REU, or built again from the vault) round where the hero went
 * in. Built with --code-name OVWCODE.
 */

#include <stddef.h>
#include <stdlib.h>
#include <c64.h>
#include <peekpoke.h>
#include <string.h>

#include <q4k/dungeon.h>
#include <q4k/isle.h>
#include <q4k/names_data.h>
#include <q4k/music.h>
#include <q4k/music_map.h>
#include <q4k/ow.h>
#include <q4k/sprite.h>
#include <q4k/tiles.h>
#include <q4k/town_data.h>

#include <q4k/isles.h>
#include "engine.h"

void isl_run(void);             /* the islands in the run just loaded (wfog.s) */

#define SHIP_FRAME (64 + 8)     /* the ship's sprite frames, facing left and
                                   right, after the hero's six and the
                                   villager's two */

/* --- The world -----------------------------------------------------------

   Four cells across and four down, 64 squares each way, wrapping east to
   west and north to south: 256 by 256 squares. Keldmarch fills its cell;
   the four continents across the sea (64 by 31) lie across the middle of
   theirs, in the cells beside it; the four cells between those have the
   open sea's small islands (q4k/isles.h). The last column and row are
   deep sea and nothing else, so that what wraps round is 64 squares of
   open water, as if a border of 32 lay all round the three by three.

        . . N .
        . W K E
        . . S .
        . . . .

   Keldmarch is built once, by the bootstrap, and kept in the RAM under the
   I/O area, at $D000, where the game keeps it. Under the KERNAL there is
   room for one continent, at $E000, since the rest is the music's (a SID
   file at $E7C0-$FFF9, as in the game): the one nearest the hero, built
   here with the game's generator as they come nearer it (kept, below).
   WORLD is a window of 64
   by 64 squares round the hero, which wraps: square (X, Y) of the world is
   at WORLD[(Y & 63) * 64 + (X & 63)]. The engine's coordinates are the
   world's taken round 128 squares, which 256 divides, so a
   square has the same coordinates, and the same variant, wherever it is
   seen from. A step east brings in the column 32 squares ahead, over the
   one now 33 behind, and works out the edges a column back: a column or a
   row a step, done in frames with time to spare (the jobs, below). */

#define WORLD_W   256u
#define grid world_grid
#define CELL_HOME 5
const unsigned char world_grid[4][4] = {   /* (wfog.s reads it too) */
    { 0, 0, 1, 0 },             /* the continents are d + 1, by compass */
    { 0, 4, CELL_HOME, 2 },
    { 0, 0, 3, 0 },
    { 0, 0, 0, 0 },
};
#define ISLE_TOP 16             /* a continent's first row in its cell */

unsigned int  wx;               /* the hero's square in the world */
unsigned char wy;

/* Each continent's places (its story place, then its town), its biome. */
static unsigned char ipx[4][2], ipy[4][2], ibiome[4];

/* This run of the engine has the bootstrap's world (take_world()), and the
   window is to be built afresh, not put back: the first time in. */
static unsigned char taken, fresh;

/* --- The continent that is kept ------------------------------------------

   One, in the slot under the KERNAL: `kept`. The window reaches LOAD (16)
   squares from the hero and no two continents are within 33 of each other
   (the nearest two, north and east say, are 34 apart, corner to corner),
   so only one is ever in reach. When another becomes the nearest, its
   build starts (seek(), after every step), in the frames' spare time
   (ow_gen.s), and it goes into the slot when it is done. If the window
   comes to need it sooner -- the continents are only 17 squares off
   Keldmarch's coasts north and south, and fewer east and west, and one
   that becomes the nearest across the corner between two is in reach at
   once -- need_isle() runs the build to its end there and then, and the
   world stands still for what is left of it. */

unsigned char kept = NONE;      /* the continent in the slot (wfog.s too) */
static unsigned char want;              /* the one being built */

/* The middle of each continent: half its column, and its row. */
const unsigned char isle_mx[4] = { 80, 112, 80, 48 };
const unsigned char isle_my[4] = { 31, 95, 159, 95 };

/* Which continent the hero is nearest, by the squares to its edge, across
   or down, whichever is more (the world wraps: 128 half columns, and the
   rows as a byte does). */
unsigned char nearest(void);    /* (wfog.s, for the overlay's room) */

/* A build that has finished is the continent kept. */
static void wf_take(unsigned char k);  /* (below: the land's fog) */

static void settle(void)
{
    if (gen_state == 2) {
        kept = want;
        gen_state = 0;
        wf_take(kept);          /* and what has been seen of it */
    }
}

/* Start continent d's build, its story place a town or a dungeon as the
   bootstrap built it (openworld.c): left alone, isle_story is 0 and the
   Drowned Stair and Blackpit come out as towns. */
static void build(unsigned char d)
{
    want = d;
    isle_story = OW->slot[d] & 1;
    gen_start(d);
}

/* After a step: the nearest continent on its way into the slot, unless it
   is there or coming. (Not while one is being copied in: the next step
   asks again.) */
static void seek(void)
{
    unsigned char d = nearest();

    settle();
    if (d != kept && gen_state != 3 && !(gen_state == 1 && want == d)) {
        build(d);
    }
}

/* Continent d in the slot before this returns. */
void __fastcall__ need_isle(unsigned char d)
{
    for (;;) {
        settle();
        if (gen_state != 3) {
            if (kept == d) {
                return;
            }
            if (gen_state != 1 || want != d) {
                build(d);
            }
        }
        gen_run(sm_frame);
    }
}

/* --- What the party has seen of the land ------------------------------------

   As the dungeons' fog (dungeon.c), but out in the open: a bit a square of
   home and of each continent (owgame.h's OWG_WFOG, under the KERNAL, written
   straight through and read with sm_vcopy), and a square never seen is the
   set's `dark` in WORLD (load_run(), below), which is what is drawn; the
   open sea between the lands is always seen. What is seen is worked out
   after each step (wf_look(), below): from the hero, out to a little past
   the screen's edges, blocked by mountains and forest. */
#define T_ODARK  0x94           /* assets/overworld.txt's code dark */

#pragma codesize (push, 100)     /* (small, over fast: the slot is full) */
/* The bits of home and of the continent kept (`kept`), copied out from
   under the KERNAL (w_enter(), settle()) so that the streaming reads them
   without banking; a bit set is written to both. */
unsigned char wf_ram[OWG_WFOG_HOME + OWG_WFOG_ISLE];   /* (wfog.s: wf_ramp) */
extern unsigned char *wf_ramp;
extern unsigned char wf_isle;           /* the continent's in wf_ram */
extern unsigned char *wf_far;           /* the byte's, under the KERNAL */
extern unsigned int  wf_isle_far;       /* the continent's, there */

/* n bytes from under the KERNAL to `to`, 128 at a time (vc_n is a byte). */
static void wf_fetch(unsigned char *from, unsigned char *to, unsigned int n)
{
    vc_sstep = vc_dstep = 1;
    for (; n; n -= vc_n, from += vc_n, to += vc_n) {
        vc_n = n > 128 ? 128 : n;
        vc_src = from;
        vc_dst = to;
        sm_vcopy();
    }
}

/* Continent k's bits into wf_ram, if they are not there. */

static void wf_take(unsigned char k)
{
    if (wf_isle != k) {
        wf_isle = k;
        wf_isle_far = OWG_WFOG + OWG_WFOG_HOME + k * OWG_WFOG_ISLE;
        wf_fetch((unsigned char *)wf_isle_far, wf_ram + OWG_WFOG_HOME,
                 OWG_WFOG_ISLE);
    }
}

extern unsigned char wf_mask;   /* the square's bit in its byte (wfog.s's) */

/* Where the byte with world square (x, y)'s bit is, in wf_ram (and in
   wf_far under the KERNAL), and its bit in wf_mask; or 0 out on the open
   sea, where everything is seen: wfog.s's, from wf_ux and wf_uy. */
extern unsigned int  wf_ux;
extern unsigned char wf_uy;
unsigned char *wf_byte_(void);

static unsigned char *wf_byte(unsigned int x, unsigned char y)
{
    wf_ux = x;
    wf_uy = y;
    return wf_byte_();
}

/* The run load_run() has just copied into the window, n squares from world
   square (x, y) along the row or down the column (never across a cell),
   at dst: each never seen is dark (wfog.s's wf_dark()). */
extern unsigned char *wf_dp, *wf_bp;   /* (wfog.s's) */
extern unsigned char wf_n, wf_down;
void wf_dark(void);

static void wf_dark_run(unsigned int x, unsigned char y, unsigned char n,
                        unsigned char down, unsigned char *dst)
{
    wf_bp = wf_byte(x, y);
    if (wf_bp) {
        wf_dp = dst;
        wf_n = n;
        wf_down = down;
        wf_dark();
    }
}

#pragma codesize (pop)

/* Where square (x, y) of the world is kept, or 0 for the sea; and in
   kept_run, how many squares on from it, along its row (or down its column),
   are kept the same way (wfog.s: in assembly, for the overlay's room). It
   leaves the cell and the square in it in kc, kx, ky, for isl_run(). */
unsigned char kept_run, kc, kx, ky;
unsigned char * __fastcall__ kept_at(unsigned int x, unsigned char y,
                                     unsigned char down);
#define run kept_run

/* A column of the world, from one up to a world's width past it (the
   world is 256 across, a power of two). */
static unsigned int wrapx(unsigned int x)
{
    return x & (WORLD_W - 1);
}

/* n squares of the world from (x, y), along the row or down the column,
   into the window. A run never crosses a cell, so never the window's
   wrap either (both are at multiples of 64). */
static void load_run(unsigned int x, unsigned char y, unsigned char n,
                     unsigned char down)
{
    while (n) {
        vc_src = kept_at(x, y, down);
        if (!vc_src) {
            vc_src = (unsigned char *)T_DEEP;   /* sm_vcopy fills with it */
        }
        vc_n = run < n ? run : n;
        vc_dst = WORLD + ((unsigned int)(y & 63) << 6) + (x & 63);
        vc_sstep = vc_dstep = down ? 64 : 1;
        sm_vcopy();
        if (vc_src >= (unsigned char *)0x100) {
            wf_dark_run(x, y, vc_n, down,
                        WORLD + ((unsigned int)(y & 63) << 6) + (x & 63));
        } else {
            isl_run();          /* the open sea's small islands */
        }
        n -= vc_n;
        if (down) {
            y += vc_n;
        } else {
            x = wrapx(x + vc_n);
        }
    }
}

/* The window is 64 by 64, but only what is LOAD round the hero is kept in
   it: the edges need a square more than theirs (EDGE_X, EDGE_Y), and a few
   steps' lag. */
#define LOAD 16
static void load_col(unsigned int x)
{
    load_run(x, wy - LOAD, LOAD * 2 + 1, 1);
}

static void load_row(unsigned char y)
{
    load_run(wrapx(wx + WORLD_W - LOAD), y, LOAD * 2 + 1, 0);
}

static void fill_window(void)
{
    unsigned char r;

    for (r = 0; r < 64; ++r) {  /* all of it, for sm_shores() */
        load_run(wrapx(wx + WORLD_W - 32), wy - 32 + r, 64, 0);
    }
}

/* --- Streaming: what a step leaves to do ----------------------------------

   Loading a column or a row, and working out the edges of the one behind
   it (in two halves, each under a frame): done one a frame, in frames with
   nothing else to build, in the order they were asked for. The window has
   room to lag: what is loaded is 32 squares off, what is seen 10. */

#define J_COL    0              /* a = the column, in the world */
#define J_ROW    1              /* a = the row */
#define J_ECOL   2              /* edges down column a, from row b: in */
#define J_EROW   5              /* thirds; along row a, from column b */
#define JOBS     32
#define JOBS_BEHIND 8           /* queued, at most, before one runs late */
#define EDGE_X   14             /* the edges are kept this far round the */
#define EDGE_Y   10             /* hero; the view needs 11 by 7 */
static unsigned char job_kind[JOBS];
static unsigned int  job_a[JOBS];
static unsigned char job_b[JOBS];
unsigned char job_head, job_tail;     /* not static: tests peek them */
/* How many raster lines each kind takes, at most: a guess to start with,
   and then the most that jobs() has measured. Small jobs, so that they fit
   what a frame has left. */
unsigned char job_lines[8] = { 60, 60, 90, 90, 90, 90, 90, 90 };
#define EQ_LINES 120            /* and a chunk of the edges of what it shows */
static unsigned char wf_lines = 30;     /* what a row is given (w_idle()) */
#define WF_LINES 30             /* the raster lines a row of the look wants
                                   (more when it shows land, for its edges) */

/* The edges of n squares of the window from (x, y) (each 0-63), down or
   across, in as many pieces as the window's wrap cuts them into. */
static void edges(unsigned char x, unsigned char y, unsigned char n,
                  unsigned char down)
{
    unsigned char m;

    while (n) {
        m = 64 - (down ? y : x);
        if (m > n) {
            m = n;
        }
        sm_sh_x0 = x;
        sm_sh_y0 = y;
        if (down) {
            sm_sh_x1 = x;
            sm_sh_y1 = y + m - 1;
            y = 0;
        } else {
            sm_sh_x1 = x + m - 1;
            sm_sh_y1 = y;
            x = 0;
        }
        sm_shores_rect();
        n -= m;
    }
}

/* --- What the hero sees -----------------------------------------------------

   From the hero's square out to WF_X squares across and WF_Y down, two past
   what the screen shows, so that a step's new column or row has been seen
   (or not) before the scrolling draws it: a quarter at a time, row by row
   out from the hero, each square seen if the one before it on the way back
   to the hero was seen and is not a mountain, forest or swamp (those by the
   slope: across, down, or the diagonal), and the hero's own square seen
   through whatever it is. So a range hides what is behind it, and in a
   forest or a swamp only the squares round the hero are seen. A square seen for the
   first time is drawn (its true tile into WORLD from where the world keeps
   it), its bit set, and the box of what changed grows round it (as offsets
   from the hero); then the edges of that box are worked out again, and
   what of it is on the screen drawn (wf_paint()). */
#pragma codesize (push, 100)
#define WF_X 12
#define WF_Y 8
#define WF_ROW (WF_X + 1)

/* wfog.s's, in OW-DATA: */
extern unsigned char vis[];     /* 2 seen and open, 1 seen and blocking, 0 not */
extern unsigned char wf_q, wf_dy;       /* the quarter and row next; 4 done */
extern signed char wf_box[4];   /* (wfog.s's) what changed, from the look's
                                   square: x0 x1 y0 y1, x0 > x1 none */
#define wf_x0 wf_box[0]
#define wf_x1 wf_box[1]
#define wf_y0 wf_box[2]
#define wf_y1 wf_box[3]
extern unsigned int  wf_wx;             /* the hero, when it started */
extern unsigned char wf_wy, wf_hx, wf_hy;

/* World square (x, y) seen for the first time: its tile into WORLD (at
   *at), its bit set (straight through to the RAM under the KERNAL). */
static unsigned char wf_show(unsigned int x, unsigned char y,
                             unsigned char *at)
{
    unsigned char *b = wf_byte(x, y);

    vc_src = kept_at(x, y, 0);
    if (!vc_src) {
        vc_src = (unsigned char *)T_DEEP;
    }
    vc_dst = at;
    vc_n = 1;
    vc_sstep = vc_dstep = 1;
    sm_vcopy();
    if (b) {
        *wf_far = *b |= wf_mask;    /* (a write under the ROM reaches the RAM) */
    }
    return *at;
}

static void show_ships(void);
#pragma code-name (push, "CODE")    /* (the world's overlay is full) */
/* Whether the king's ship's square has been seen: WORLD holds every square
   within sight, and one never seen is cloud. */
static unsigned char ship_seen(void)
{
    return WORLD[((unsigned int)(ship_y[0] & 63) << 6) + (ship_x[0] & 63)]
           != T_ODARK;
}
#pragma code-name (pop)
/* The ship in sight but under cloud, left out until the look sees its
   square (w_idle()). */
static unsigned char ship_hid;

/* The monsters that roam the overworld (roam.s, under the KERNAL, called
   through roamcall.s): what roam(op) is told, and what it says. */
unsigned char __fastcall__ roam(unsigned char op);
#define R_ENTER 0               /* back on the overworld (the screen off) */
#define R_CLEAR 1               /* into a place: none */
#define R_ROLL  2               /* a step's end: their turn, and a roll */
#define R_MOVE  3               /* a step's end with no roll: their turn */
#define R_SHOW  4               /* after the ship, among the people */
#define R_IDLE  5               /* every frame */
#define R_CAN   8               /* + d: may the hero step that way (0 no;
                                   a monster there is a fight) */
/* What roam.s reads for itself, at its own addresses. */
typedef char roam_level[2 * (offsetof(OwGame, party_level) == 87) - 1];
typedef char roam_cls[2 * (offsetof(Actor, cls) == 13) - 1];
typedef char roam_quiet[2 * (offsetof(OwGame, quiet) == 138) - 1];
typedef char roam_g[2 * (OWG_ADDR == 0xCE35) - 1];
typedef char roam_ow[2 * (offsetof(OwWorld, ibiome) == 30) - 1];
typedef char roam_fog[2 * (OWG_FOG == 0xFC00) - 1];
typedef char roam_calm[2 * (OWG_CALM == 4) - 1];
typedef char roam_native[2 * (OWG_NATIVE == 16) - 1];
typedef char roam_home[2 * (ISLE_HOME == 4) - 1];
typedef char roam_grass[2 * (T_GRASS == 0x60) - 1];
typedef char roam_forest[2 * (T_FOREST == 0x61) - 1];
typedef char roam_shore[2 * (T_SHORE == 0x65) - 1];
typedef char roam_swamp[2 * (T_SWAMP == 0x66) - 1];
typedef char roam_floor[2 * (T_FLOOR == 0x6C) - 1];
typedef char roam_deep[2 * (T_DEEP == 0x95) - 1];

/* (x, y), from where the look started, into the box of what changed
   (its edges to be worked out again) and, if it is within the screen of
   it, the box to be drawn. */
extern signed char wf_pbox[4];  /* and what to draw */
#define wf_px0 wf_pbox[0]
#define wf_px1 wf_pbox[1]
#define wf_py0 wf_pbox[2]
#define wf_py1 wf_pbox[3]
extern signed char gx, gy;      /* (wfog.s's) */

/* Box b (x0, x1, y0, y1: x0 > x1 is none) grown round (gx, gy): wfog.s. */
void __fastcall__ box_grow(signed char *b);

static void __fastcall__ wf_grow(unsigned char t)
{
    (void)t;
    box_grow(wf_box);           /* (the clouds' edges round it, and its own) */
    box_grow(wf_pbox);          /* (wf_paint() keeps it to the screen) */
}

/* A square the look (wf_row(), wfog.s) has seen for the first time:
   world square (wf_ux, wf_uy), at wf_at in WORLD, (wf_gx, wf_gy) from the
   hero. Returns its tile. */
extern unsigned char *wf_at;     /* (wfog.s's) */
extern signed char   wf_gx, wf_gy;
extern unsigned char (*wf_hitv)(void);

/* The row of the look under way, as the world keeps it (wf_fill()), dx
   0 on from where it starts, if wf_lok: so that each square it shows is
   not a copy from under the ROMs of its own, each waiting for the split. */
extern unsigned char wf_line[], wf_lok;  /* (wfog.s's) */
extern void (*wf_fillv)(void);

/* The look's row as the world keeps it, into wf_line: when its first
   square never seen is met (wf_hit()). */
void wf_fill(void)
{
    static unsigned int x;
    static unsigned char n, *d;

    x = wf_q & 1 ? wrapx(wf_wx + WORLD_W - WF_X) : wf_wx;
    vc_sstep = vc_dstep = 1;
    for (n = WF_X + 1, d = wf_line; n; n -= vc_n, d += vc_n) {
        vc_src = kept_at(x, wf_uy, 0);
        if (!vc_src) {
            vc_src = (unsigned char *)T_DEEP;
        }
        vc_n = run < n ? run : n;
        vc_dst = d;
        sm_vcopy();
        x = wrapx(x + vc_n);
    }
}


unsigned char wf_hit(void)
{
    unsigned char t;

    t = wf_show(wf_ux, wf_uy, wf_at);   /* (the near look's: wfog.s does
                                           the look's own) */

    gx = wf_gx;
    gy = wf_gy;
    wf_grow(t);
    return t;
}

void __fastcall__ wf_row(unsigned char last);   /* (wfog.s) */

/* Start again from where the hero is now. */
static unsigned char wf_part = 15;     /* the quarters this look covers */

/* (wfog.s) The look to start from engine square (hx, hy): what of the
   last is still to be drawn moved to be from there too. */
void __fastcall__ wf_from(unsigned int hxy);

/* (Quarter q is bit q: bit 0 of q west, bit 1 north.) Walking, a look
   covers only the quarters the hero is going toward, whose squares are
   the new ones; standing, all four. */
static void __fastcall__ wf_start(unsigned char part)
{
    wf_from(hx | (hy << 8));
    wf_part = part;
    wf_q = wf_dy = 0;
    lag = (lag >> 1) & LAG_WAS_NEW;     /* (the engine's: LAG_NEW, now the last
                                           look's, and no steps) */
    wf_wx = wx;
    wf_wy = wy;
}

/* The next row, if there is one. Returns 0 once it has all been seen. */
/* The box's edges, to be worked out again (and a square round it, whose
   edges it decides): a band of rows, one at a time (wf_band()), since
   each costs three raster lines a square and a row of the look's land
   can want more of them than a frame has. Then no box. */
static unsigned char eq[5];     /* (the band's, as one: wf_step() sets it
                                   aside round the near look's own) */
#define eq_x    eq[0]
#define eq_n    eq[1]
#define eq_y    eq[2]
#define eq_left eq[3]
#define eq_done eq[4]
#define EQ_CHUNK 8              /* squares of a band's row at a time */

static void wf_queue(void)
{
    if (wf_x0 > wf_x1) {
        return;
    }
    eq_x = (wf_hx + wf_x0 - 1) & 63;
    eq_n = wf_x1 - wf_x0 + 3;
    eq_y = (wf_hy + wf_y0 - 1) & 63;
    eq_left = wf_y1 - wf_y0 + 3;
    wf_x0 = 1;                  /* (none, from here) */
    wf_x1 = 0;
}

/* The band's next row, if it has one: 0 if not. */
static unsigned char wf_band(void)
{
    static unsigned char m;

    if (!eq_left) {
        return 0;
    }
    m = eq_n - eq_done;
    if (m > EQ_CHUNK) {
        m = EQ_CHUNK;
    }
    edges((eq_x + eq_done) & 63, eq_y, m, 0);
    eq_done += m;
    if (eq_done >= eq_n) {
        eq_done = 0;
        eq_y = (eq_y + 1) & 63;
        --eq_left;
    }
    return 1;
}

/* One row of the look out to dx = last, and the edges of what it showed
   queued (now: the band, all of it, with `now`). */
static void __fastcall__ wf_look_row(unsigned char last)
{
    wf_row(last);
    wf_queue();
}

static void wf_flush(void)
{
    while (wf_band()) {
    }
}

static unsigned char wf_next(void)
{
    while (wf_q < 4 && !(wf_part & (1 << wf_q))) {
        ++wf_q;
    }
    if (wf_q >= 4) {
        return 0;
    }
    wf_lok = 1;                 /* (wf_line filled when it is wanted) */
    wf_look_row(WF_X);
    if (wf_lok == 2 && wf_dy < 6) {
        lag |= LAG_NEW;         /* (the row found land never seen, on the
                                   screen's rows) */
    }
    wf_lok = 0;
    if (++wf_dy > WF_Y) {
        wf_dy = 0;
        ++wf_q;
    }
    return 1;
}

/* What the look has shown on the screen, drawn into the screen on show
   (wfog.s's wf_draw()), as the dungeons' fog draws while the hero stands
   still: only ever with the hero standing, at the end of a step or after.
   Then no box. */
void wf_draw(void);
static void wf_paint(void)
{
    static signed char c0, c1, r0, r1;

    if (wf_px0 > wf_px1) {
        return;
    }
    /* On the screen: from the look's square's first character (wf_hx: the
       hero may have moved on since), a square more each way. */
    c0 = (signed char)(wf_hx * 2 - sm_ox);
    r0 = (signed char)(wf_hy * 2 - sm_oy);
    c1 = c0 + 2 * wf_px1 + 3;
    r1 = r0 + 2 * wf_py1 + 3;
    c0 += 2 * wf_px0 - 2;
    r0 += 2 * wf_py0 - 2;
    wf_px0 = 1;
    wf_px1 = 0;
    if (c0 < 0) c0 = 0;
    if (r0 < 0) r0 = 0;
    if (c1 > 39) c1 = 39;
    if (r1 >= (signed char)sm_rows) r1 = sm_rows - 1;
    if (c0 > c1 || r0 > r1) {
        return;                 /* none of it on the screen */
    }
    sm_box_c0 = c0;
    sm_box_c1 = c1;
    sm_box_r0 = r0;
    sm_box_r1 = r1;
    wf_draw();                  /* into the screen on show, there and then */
    pre_dir = NONE;             /* (over any shift made for the next step) */
}

/* All of it at once, from where the hero is (the screen is about to be
   drawn whole): its edges, but nothing drawn. */
static void wf_all(void)
{
    wf_start(15);
    while (wf_next()) {
        wf_flush();
    }
    wf_px0 = 1;
    wf_px1 = 0;
}

/* For tests: each step's look done all round at its end, and drawn, so
   that a screen does not depend on how much of a frame the look had. */
unsigned char wf_sync;

/* Once a look is done, the next: from where the hero is, ahead of them
   (the quarters toward where they last stepped). And one still going that
   the hero has walked more than WF_LAG squares on from is given up for one
   from here: its far side would be further off than the window keeps
   (LOAD, behind the hero as well as ahead: wf_row() would show a square
   of the world into the slot another has taken), and what it has still to
   draw further than wf_paint() can reckon. */
#define WF_LAG 16
static void wf_ahead(void)
{
    static unsigned char s;

    if (wf_q >= 4 || ((hx - wf_hx + WF_LAG) & 63) > 2 * WF_LAG
        || ((hy - wf_hy + WF_LAG) & 63) > 2 * WF_LAG) {
        s = 0;
        if (dirdx[dir] > 0) s |= 0x5;
        if (dirdx[dir] < 0) s |= 0xA;
        if (dirdy[dir] > 0) s |= 0x3;
        if (dirdy[dir] < 0) s |= 0xC;
        wf_start(s);
    }
}

/* The end of a step: the squares round the hero seen there and then (a
   step into a forest shows the trees about it), and what of the look so
   far is on the screen drawn; the look goes on in the frames after
   (w_idle()), and once it is done the next starts from where the hero is
   then. So a long walk is looked at a few steps late, which the two
   squares the look reaches past the screen make up for. */
static void wf_step(void)
{
    static unsigned char q, d, ohx, ohy, owy, s, eqs[5], y, x, *r;
    static unsigned int owx;
    static signed char pb[4];

    /* Nothing more at all unless a square round the hero is still dark:
       the frame a step ends in has nothing to spare (on NTSC, nor PAL
       with the CPU scrolling). */
    if (wf_sync) {              /* (the tests': all of it, now) */
        while (wf_next()) {
            wf_flush();
        }
        wf_start(15);
        while (wf_next()) {
            wf_flush();
        }
        wf_paint();
        return;
    }
    for (y = hy - 1, s = 0; y != (unsigned char)(hy + 2); ++y) {
        r = WORLD + ((unsigned int)(y & 63) << 6);
        for (x = hx - 1; x != (unsigned char)(hx + 2); ++x) {
            if (r[x & 63] == T_ODARK) {
                s = 1;
            }
        }
    }
    if (!s) {
        return;
    }
    wf_ahead();
    q = wf_q;                   /* (the look's, round the near one) */
    d = wf_dy;
    ohx = wf_hx;
    ohy = wf_hy;
    owx = wf_wx;
    owy = wf_wy;
    wf_hx = hx;
    wf_hy = hy;
    wf_wx = wx;
    wf_wy = wy;
    memcpy(pb, wf_pbox, 4);     /* (the look's, drawn once the hero stops) */
    wf_px0 = 1;
    wf_px1 = 0;
    memcpy(eqs, eq, 5);         /* (the look's band waits) */
    eq_left = eq_done = 0;
    for (wf_q = 0; wf_q < 4; ++wf_q) {
        for (wf_dy = 0; wf_dy < 2; ++wf_dy) {
            wf_row(1);
        }
    }
    wf_queue();                 /* the near squares' edges, now, and drawn:
                                   both from the hero's square, which is
                                   what their boxes were grown from */
    wf_flush();
    wf_paint();
    memcpy(eq, eqs, 5);
    wf_q = q;
    wf_dy = d;
    wf_hx = ohx;
    wf_hy = ohy;
    wf_wx = owx;
    wf_wy = owy;
    memcpy(wf_pbox, pb, 4);
}

#pragma codesize (pop)

/* One job of the window's, the oldest. A column or a row it takes in is
   wherever the window is when it runs; the edges are where it was when they
   were asked for, so that the thirds agree, and they are far enough ahead
   of the view (EDGE_X, EDGE_Y) to be a few steps late. */
static void job_run(void)
{
    unsigned char k, a, b;

    k = job_kind[job_head];
    a = (unsigned char)job_a[job_head] & 63;
    b = job_b[job_head];
    if (k == J_COL) {
        load_col(job_a[job_head]);
    } else if (k == J_ROW) {
        load_row((unsigned char)job_a[job_head]);
    } else if (k < J_EROW) {    /* 21 rows: 7 each */
        k -= J_ECOL;
        edges(a, (b + k * 7) & 63, 7, 1);
    } else {                    /* 29 columns: 10, 10, 9 */
        k -= J_EROW;
        edges((b + k * 10) & 63, a, k == 2 ? 9 : 10, 0);
    }
    job_head = (job_head + 1) % JOBS;
}

static void job_add(unsigned char kind, unsigned int a, unsigned char b)
{
    if ((job_tail + 1) % JOBS == job_head) {
        job_run();              /* behind by more than the queue holds */
    }
    job_kind[job_tail] = kind;
    job_a[job_tail] = a;
    job_b[job_tail] = b & 63;
    job_tail = (job_tail + 1) % JOBS;
}

/* Whatever of the queue fits in what is left of this frame: the raster
   lines before the interrupt at 252, which starts the next. (ov_idle: the
   core calls it at the end of every frame on the overworld.) */
void w_idle(void)
{
    unsigned int r, t, n = PEEK(0x2A6) ? 312 : 263;     /* PAL or NTSC */
    unsigned char k;

    roam(R_IDLE);               /* the monsters about (or their fight) */
    if (ship_hid && ship_seen()) {
        show_ships();           /* its square seen: the ship out of the */
        sm_npcs();              /* cloud */
    }
    while (job_head != job_tail && sm_frame == frame) {
        r = VIC.rasterline | ((VIC.ctrl1 & 0x80) << 1);
        t = r <= 252 ? 252 - r : 252 + n - r;
        k = job_kind[job_head];
        if (t < job_lines[k]
            && (unsigned char)(job_tail - job_head) % JOBS < JOBS_BEHIND) {
            return;
        }
        job_run();
        /* What it took, if the interrupt did not come in the middle: the
           most yet is what that kind is given from now on. */
        t = VIC.rasterline | ((VIC.ctrl1 & 0x80) << 1);
        t = t >= r ? t - r : t + n - r;
        if (sm_frame == frame && t > job_lines[k] && t < 252) {
            job_lines[k] = (unsigned char)t;
        }
    }
    if (looking) {
        return;                 /* (L shows what has been seen, no more) */
    }
    /* Then what the hero sees, a row at a time while there is room. */
    while (sm_frame == frame) {
        r = VIC.rasterline | ((VIC.ctrl1 & 0x80) << 1);
        t = r <= 252 ? 252 - r : 252 + n - r;
        if (eq_left) {          /* the edges first: the look waits */
            if (t < EQ_LINES || !wf_band()) {
                break;
            }
        } else {
            if (t < wf_lines || !wf_next()) {
                break;
            }
            /* What that row took, if the frame is still this one: the most
               yet is what a row is given, easing off a line a row. */
            t = VIC.rasterline | ((VIC.ctrl1 & 0x80) << 1);
            t = t >= r ? t - r : t + n - r;
            if (sm_frame == frame && t > wf_lines && t < 252) {
                wf_lines = (unsigned char)t;
            } else if (wf_lines > WF_LINES) {
                --wf_lines;
            }
        }
    }
    if (!moving && wf_q >= 4
        && (wf_part != 15 || wf_wx != wx || wf_wy != wy)) {
        wf_start(15);           /* standing: all round, from here (the last
                                   look may have been from a square the
                                   hero has since walked on from) */
    }
    if (!moving && !eq_left && wf_px0 <= wf_px1 && sm_frame == frame) {
        wf_paint();
    }
}

/* After a step of (dx, dy): the column and row it brings into the window,
   and the edges of the ones inside them, whose neighbours they are. */
static void stream(signed char dx, signed char dy)
{
    unsigned char k, e;

    if (dx) {
        job_add(J_COL, wrapx(dx > 0 ? wx + LOAD : wx + WORLD_W - LOAD), 0);
    }
    if (dy) {
        job_add(J_ROW, (unsigned char)(dy > 0 ? wy + LOAD : wy - LOAD), 0);
    }
    if (dx) {
        e = wx + (dx > 0 ? EDGE_X : 64 - EDGE_X);
        for (k = 0; k < 3; ++k) {
            job_add(J_ECOL + k, e, wy - EDGE_Y);
        }
    }
    if (dy) {
        e = wy + (dy > 0 ? EDGE_Y : 256 - EDGE_Y);
        for (k = 0; k < 3; ++k) {
            job_add(J_EROW + k, e, wx - EDGE_X);
        }
    }
}

/* --- Ships ----------------------------------------------------------------- */

static unsigned char ship_at(unsigned int x, unsigned char y)
{
    if (boat || ship_y[0] != y || ship_x[0] != x) {
        return NONE;            /* (one ship: SHIPS) */
    }
    return 0;
}

/* Whether ship s will not sail yet: the king's, until he lends it to the
   party (IT_SHIP: he does when they bring him the Emberstone, gift.c). */
static unsigned char ship_held(unsigned char s)
{
    (void)s;
    return !(items & IT_SHIP);
}

/* The king's ship, if it is within sight, not sailed and on a square the
   party has seen (sm_npcs places it): nothing shows on cloud. */
static void show_ships(void)
{
    sm_npc_n = 0;
    ship_hid = 0;
    if (!boat && wrapx(ship_x[0] + WORLD_W + 12 - wx) <= 24
        && (unsigned char)(ship_y[0] - wy + 9) <= 18) {
        sm_npc_x[0] = ship_x[0] & 127;  /* (one ship: SHIPS) */
        sm_npc_y[0] = ship_y[0] & 127;
        sm_npc_ptr[0] = SHIP_FRAME + 1;
        sm_npc_col[0] = COLOR_BROWN;
        if (ship_seen()) {
            sm_npc_n = 1;
        } else {
            ship_hid = 1;
        }
    }
    roam(R_SHOW);               /* and the monsters about */
}

/* The frame after a step: what it brings into the window, the ships in
   view, which continent to have ready, every fourth step (it is 33
   squares off when it changes: see kept), and the party's food (engine.c's
   hunger()). Not in the frame the step ended: on NTSC neither has time to
   spare. */
void w_after(void)
{
    stream(dirdx[after - 1], dirdy[after - 1]);
    show_ships();
    sm_npcs();
    if (!looking) {
        wf_ahead();             /* (and the next look, if the last is done) */
    }
    if (!(steps & 3)) {
        seek();
    }
    hunger();                   /* (the core's: a meal every so often) */
}

/* --- The overworld --------------------------------------------------------- */

/* Whether the step being judged boards a ship: world_ok() sets it, on the
   step's own square, for its corners. */
static unsigned char boards;

/* On the overworld, the square dx, dy from the hero: on foot, land, or a
   ship to board; in a ship, open water, or land to step off onto. A corner
   of a step that boards is judged as from the ship, which is how the same
   step back off it is judged. */
static unsigned char world_ok(signed char dx, signed char dy)
{
    unsigned int x = wrapx(wx + WORLD_W + dx);
    unsigned char y = wy + dy, t = tile_at(x, y);

    if (t == T_WATER || t == T_DEEP) {
        if (ship_at(x, y) != NONE) {
            /* Board it (a ship cannot sail into one), if it may sail: the
               king's, once he has lent it (ship_held()). */
            return boards = !boat && !ship_held(ship_at(x, y));
        }
        if (boat | boards) {
            return 1;
        }
    }
    return ow_pass[(t - 0x60) & 63];
}

/* Whether a step that way can be taken: onto open ground, and on a
   diagonal not squeezing between two corners, of sea or of mountain. A
   diagonal on to the ship takes the corners a ship would, sea or open
   land, so the diagonal that put the party ashore always takes it back
   aboard: off beside a mountain, they were stranded. */
unsigned char __fastcall__ w_can_step(unsigned char d)
{
    signed char dx = dirdx[d], dy = dirdy[d];

    /* Not while a monster is coming for a fight; and one on that square
       is a fight now. */
    if (!roam(R_CAN + d)) {
        return 0;
    }
    boards = 0;
    if (!world_ok(dx, dy)) {
        return 0;
    }
    return !dx || !dy || world_ok(dx, 0) || world_ok(0, dy);
}

/* The overworld's music: the sea in a ship, else the land you are on. */
static void play_world(void)
{
    play_for(boat ? MUSIC_SEA :
          grid[wy >> 6][wx >> 6] == CELL_HOME ? MUSIC_HOME : MUSIC_ISLE);
}

/* The end of a step on the overworld: where the hero is in the world;
   on to a ship, or off one onto land, leaving it at the last of the water;
   and what the window has to take in. */
static void view_step(void)
{
    wx = wrapx(wx + WORLD_W + (signed char)dirdx[dir]);
    wy += dirdy[dir];
    hx = wx & 127;
    hy = wy & 127;
    after = dir + 1;            /* (the streaming, next frame: w_after()) */
}

static void step_world(void)
{
    unsigned char s;
    static unsigned char ashore;

    view_step();
    /* The land underfoot, which what wanders out is chosen by (a land's
       natives, ow_fight.c) and a save keeps: the cell's, or as it was out
       on the open sea, where nothing wanders. */
    s = grid[wy >> 6][wx >> 6];
    if (s) {
        land = s == CELL_HOME ? ISLE_HOME : s - 1;
    }
    if (!boat) {
        s = ship_at(wx, wy);
        if (s != NONE) {
            boat = s + 1;
            VIC.spr0_color = COLOR_BROWN;
            sm_sprite(hero_frame(dir, 0));
            ashore = 1;
        }
    } else if ((s = tile_at(hx, hy)) == T_WATER || s == T_DEEP) {
        ship_x[boat - 1] = wx;      /* the ship goes where you sail it */
        ship_y[boat - 1] = wy;
    } else {
        boat = 0;                   /* ashore: it stays where it was */
        VIC.spr0_color = sm_tunic;
        sm_sprite(hero_frame(dir, stride));
        ashore = 1;
    }
    if (ashore) {
        /* Aboard or ashore is the only way the overworld's music changes:
           there is sea between any two lands. */
        ashore = 0;
        play_world();
        sm_blank(0);                /* (if that had to load a tune) */
    }
}

/* --- Going in and out of places --------------------------------------- */

/* The screen off, and the overworld put away if that is where you are: the
   window finished first, since what the REU keeps it puts back, and a
   place's map must not get the overworld's jobs. A continent on its way
   into the slot is seen in or dropped: a place's map is built in local[],
   where a continent is too. */
static void w_leave(void)
{
    leave_area();
    if (area != AREA_HOME) {
        return;
    }
    roam(R_CLEAR);              /* the monsters about stay out here */
    if (after) {
        stream(dirdx[after - 1], dirdy[after - 1]);
        after = 0;
    }
    while (job_head != job_tail) {
        job_run();
    }
    out_wx = wx;
    out_wy = wy;
    while (gen_state == 3) {
        gen_run(sm_frame);
    }
    if (gen_state == 1) {
        gen_state = 0;          /* seek() starts it again, back outside */
    }
#ifdef OW_REU
    sm_reu_keep(1);             /* the window, edges and all, into the REU */
#endif
}

/* Into a town or a dungeon: its overlay takes over (town.c's t_enter(),
   dungeon.c's d_enter()). */
static void to_town(unsigned char index)
{
    w_leave();
    town_index = index;
    ov_want = OV_TOWN;
}

static void to_dungeon(unsigned char index)
{
    w_leave();
    dun_index = index;
    ov_want = OV_DUNGEON;
}

/* Back on the overworld where the hero went in (the screen is off): the window as it was, edges and all, from the REU,
   or built again from the vault. The first time in, from the bootstrap's
   world. */
static void back_home(void)
{
    area = AREA_HOME;
    sm_npc_n = 0;               /* the place's people stay in it */
    tileset(ts_overworld);
    sm_torus = 1;
    area_w = area_h = 64;
    wx = out_wx;
    wy = out_wy;
    play_world();
#ifdef OW_REU
    if (!fresh) {
        sm_reu_keep(0);         /* the window as it was, edges and all */
    } else {
        fill_window();
        sm_shores();            /* (show_area leaves them to the REU) */
    }
#else
    fill_window();              /* (show_area works out the edges) */
#endif
    fresh = 0;
    if (boat) {                 /* (started in one: a save, a fight) */
        VIC.spr0_color = COLOR_BROWN;
        sm_sprite(hero_frame(DIR_RIGHT, 0));
    }
    seek();
    hx = wx & 127;              /* (show_area() sets them too) */
    hy = wy & 127;
    wf_all();
    roam(R_ENTER);              /* the monsters: the rest of a fight's, or
                                   what is about on the screen's edges */
    show_ships();               /* (and them after the ship) */
    show_area(wx & 127, wy & 127);
}

/* Just loaded into the slot: the overworld, round where the hero went in
   (or starts: the core sets out_wx, out_wy from the hand-off block). */
#pragma rodata-name (push, "OVWCODE")  /* (OW-DATA has no room) */
static const char fell[] = "The sea cave collapses!";
#pragma rodata-name (pop)

void w_enter(void)
{
    if (!taken) {
        taken = fresh = 1;
        wf_hitv = wf_hit;       /* (wfog.s's look, in OW-DATA, calls it) */
        wf_fillv = wf_fill;
        wf_ramp = wf_ram;
        wf_fetch((unsigned char *)OWG_WFOG, wf_ram, OWG_WFOG_HOME);
        memcpy(ipx, OW->ipx, sizeof ipx);
        memcpy(ipy, OW->ipy, sizeof ipy);
        memcpy(ibiome, OW->ibiome, sizeof ibiome);
    }
    back_home();
    if (isl_fell) {             /* out of a sea cave, which is gone now */
        isl_fell = 0;           /* (islmark.s's isl_gone()) */
        sm_say(fell);
    }
}

/* The refusals' words, in the overlay (OW-DATA has little room). */
static const char not_yet[]  = "The ship sails on the king's word.";
static const char sealed[]   = "The way in is sealed.";
static const char the_heat[] = "The heat drives you back.";
static const char dug[]      = "You dig up ";
static const char dug2[]     = " gold and 2 draughts!";

/* A step that could not be taken: a refusal, if it was a ship that will
   not sail yet. */
void __fastcall__ w_bump(unsigned char d)
{
    unsigned int x = wrapx(wx + WORLD_W + (signed char)dirdx[d]);
    unsigned char y = wy + dirdy[d], s = ship_at(x, y);

    if (s != NONE && ship_held(s)) {
        refuse(not_yet);
    }
}

/* L: what a treasure map says is buried here (the game block's tmap[],
   which owtown's spoils fill: src/lib/ow_tmap.c), dug up and the map torn
   up, as the game's dig() has it: gold worth more as the story goes on, 16
   a stage, some five fights' worth, for the walk (and the last bit from
   where it lay, so that no two are the same and a test can know), and two
   draughts. Or nothing out here, or now and then the dead. */
#define said ((char *)0x0200)   /* (engine.c's: the line being made up) */

void w_look(void)
{
    unsigned char x = wx & 63, y = wy & 63, amount, i;
    unsigned int t, *m;

    if (boat) {
        return;                 /* (no digging at sea) */
    }
    if (land != ISLE_HOME) {
        y -= ISLE_TOP;
    }
    /* OWG_TMAP(land, x, y), a byte at a time: smaller */
    t = ((unsigned int)(((land + 1) << 4) | (y >> 2)) << 8)
        | (unsigned char)((y << 6) | x);
    for (m = G->tmap, i = OWG_MAPS; i; ++m, --i) {
        if (*m == t) {
            *m = 0;
            /* 16 a stage, as it was before the castle's two stages came
               ahead of the king's quest (game.h): a byte, Q_REWARDED's
               at most 207 */
            amount = quest_stage;
            if (amount < Q_QUESTED) {
                amount = amount ? Q_SUMMONED + 2 : 2;
            }
            amount = (amount << 4) + ((x ^ y) & 15);
            OWG_GOLD_ADD(amount);
            G->potions += 2;
            if (G->potions > OWG_POTIONS_MAX) {
                G->potions = OWG_POTIONS_MAX;
            }
            ++G->game_turn;
            strcpy(said, dug);
            utoa(amount, said + sizeof dug - 1, 10);
            strcat(said, dug2);
            sm_ink = COLOR_YELLOW;
            sm_say(said);
            return;
        }
    }
    look_nothing(tile_at(hx, hy));
}

/* A dungeon is gone into (w_use()) if its seal is broken: the Sigil for
   the Hollow Crown, the Tidal and Ashen Keys for the others. Else a
   refusal, and the hero stays on the square. game.h's table, defined here
   as engine.c defines the others of game.c's that the engine uses (game.c
   is not linked). */
const unsigned char dungeon_key[NUM_DUNGEONS] = {
    IT_SIGIL, IT_TIDAL, IT_ASHEN
};

/* At the end of a step: whatever the square does. Home's places are, in
   isle_fx's order, Millford, the castle, the Hollow Crown, Maldrath's lair
   (which is the dragon, and not here) and a town of its own. */
/* The place on the hero's square, if any: its name, with what it is
   (PK_TOWN or PK_DUNGEON) in pk and which in pa. Home's places are, in
   isle_fx's order, Millford, the castle, the Hollow Crown, Maldrath's
   lair (which is the dragon, and not here) and a town of its own, then
   its four ports' towns (game.h's TOWN_PORT); a continent's its story
   place (a town or a dungeon, by the seed's
   shuffle), then its own town. The names are the overlay's own copies:
   the towns' and the dungeons' are in their overlays. */
#define PK_TOWN    1
#define PK_DUNGEON 2
static unsigned char pk, pa;

static const char pn_mill[]  = "Millford";
static const char pn_cast[]  = "Castle Matheson";
static const char pn_ward[]  = "Wardlow";
static const char pn_ash[]   = "Ashcombe";
static const char pn_crown[] = "The Hollow Crown";
static const char pn_stair[] = "The Drowned Stair";
static const char pn_pit[]   = "Blackpit";
static const char pg0[] = "Harrowby";
static const char pg1[] = "Thistledown";
static const char pg2[] = "Marrow Ford";
static const char pg3[] = "Oldcombe";
static const char pg4[] = "Saltmere";
static const char pg5[] = "Greywick";
static const char pg6[] = "Fenhallow";
static const char pg7[] = "Stonebridge";
/* names_data.h's TOWN_NAMES, which town_gen_name() picks from */
static const char *const pn_gen[TOWN_COUNT] = {
    pg0, pg1, pg2, pg3, pg4, pg5, pg6, pg7
};
static const char *const pn_town[NUM_TOWNS] = {
    pn_mill, pn_cast, pn_ward, pn_ash
};
static const char pn_cave[] = "A sea cave";
static const char *const pn_dun[NUM_DUNGEONS + 1] = {
    pn_crown, pn_stair, pn_pit, pn_cave     /* (the islands' all) */
};
static const char to_enter[] = " (+ to enter)";

/* Home's five places, in isle_gen.s's order: Millford, the castle, the
   Hollow Crown, Maldrath's lair and its own town; then its four ports. */
static const unsigned char home_pk[HOME_SPOTS] = {
    PK_TOWN, PK_TOWN, PK_DUNGEON, 0, PK_TOWN,
    PK_TOWN, PK_TOWN, PK_TOWN, PK_TOWN
};
static const unsigned char home_pa[HOME_SPOTS] = {
    TOWN_MILLFORD, TOWN_CASTLE, 0, 0, TOWN_PROC,
    TOWN_PORT, TOWN_PORT + 1, TOWN_PORT + 2, TOWN_PORT + 3
};
/* Home's ports (game.h's TOWN_PORT), Kingsport first: the town overlay's
   too (engine.h). The names in the engine's spare room past the screens,
   HICODE: OW-DATA has no room for them, and nor has the slot. */
#pragma rodata-name (push, "HICODE")
static const char pp0[] = "Kingsport";
static const char pp1[] = "Port Fairweather";
static const char pp2[] = "Fishcote";
static const char pp3[] = "Cliffhaven";
#pragma rodata-name (pop)
const char *const port_name[NUM_HOME_PORTS] = { pp0, pp1, pp2, pp3 };

static const char *place_here(void)
{
    unsigned char i, k, lx, ly, d, t = tile_at(hx, hy);

    pk = 0;
    if (t != T_TOWN && t != T_CASTLE && t != T_DUNGEON) {
        return 0;
    }
    d = (wy >> 6) * 4 + (wx >> 6);
    k = grid[0][d];
    lx = wx & 63;
    ly = wy & 63;
    if (!k) {
        /* An island's (q4k/isles.h): one place a cell, so the tile says
           which, and the cell which of them. */
        if (t == T_TOWN) {
            pk = PK_TOWN;
            pa = TOWN_PROC + 1 + d;
        } else {
            pk = PK_DUNGEON;
            pa = NUM_DUNGEONS + d;
        }
    } else if (k == CELL_HOME) {
        for (i = 0; i < HOME_SPOTS; ++i) {
            if (home_fx[i] == lx && home_fy[i] == ly) {
                break;
            }
        }
        land = ISLE_HOME;
        if (i < HOME_SPOTS) {   /* (the lair, 3, is no place to go in) */
            pk = home_pk[i];
            pa = home_pa[i];
        }
    } else {
        k -= 1;
        ly -= ISLE_TOP;
        for (i = 0; i < 2; ++i) {
            if (ipx[k][i] == lx && ipy[k][i] == ly) {
                break;
            }
        }
        land = k;
        isle_biome = ibiome[k];
        if (i == 0) {
            d = OW->slot[k];  /* which story place */
            if (d & 1) {
                pk = PK_DUNGEON; pa = 1 + (d >> 1);
            } else {
                pk = PK_TOWN; pa = TOWN_WARDLOW + (d >> 1);
            }
        } else if (i == 1) {
            pk = PK_TOWN; pa = TOWN_PROC;
        }
    }
    if (pk == PK_DUNGEON) {
        return pn_dun[pa < NUM_DUNGEONS ? pa : NUM_DUNGEONS];
    }
    if (pk == PK_TOWN) {
        if (pa < NUM_TOWNS) {
            return pn_town[pa];
        }
        if (pa >= TOWN_PORT) {
            return port_name[pa - TOWN_PORT];
        }
        d = pa > TOWN_PROC ? pa - TOWN_PROC - 1 + ISL_LAND : land;
        return pn_gen[(lore_seed + TOWN_STRIDE * d) & (TOWN_COUNT - 1)];
    }
    return 0;
}

/* At the end of a step: whatever the square does. A place says its name
   and waits for + (w_use()); Maldrath's lair is a fight at once. */
void w_arrived(void)
{
    const char *name;

    step_world();
    wf_step();
    /* Where the look is, for the engine, which takes the next step at a
       pixel a frame if it is behind on new land (engine.h's LAG_). (A
       look 32 steps long would carry into LAG_WAS_NEW: a slow step.) */
    lag = ((lag & ~LAG_BUSY) + 1) | (wf_q < 4 || eq_left ? LAG_BUSY : 0);
    if (tile_at(hx, hy) == T_LAIR && grid[wy >> 6][wx >> 6] == CELL_HOME) {
        /* Maldrath: with Dragonbane, until it is banished. */
        if (quest_stage < Q_VICTORY) {
            if (items & IT_BLADE) {
                ow_fight_with(OWF_DRAGON, 0);
            }
            refuse(the_heat);   /* the heat drives you back */
        }
        return;
    }
    name = place_here();
    /* The monsters' turn; and off a place, a roll on the edge the step
       brought into view, for what may be there (roam.s: as the old roll
       had it, out of 200 by the ground, but the ground rolled for). */
    roam(name ? R_MOVE : R_ROLL);
    if (name && !(G->quiet & OWG_HIDE)) {
        /* (hidden, a message would bring the window back) */
        strcpy(said, name);
        strcat(said, to_enter);
        sm_ink = COLOR_WHITE;
        sm_say(said);
    }
}

/* Into dungeon pa (place_here()'s), if its seal is broken (dungeon_key);
   else a refusal, and the hero stays on the square. A sea cave's has no
   seal; one fallen in is not here (isl_draw.s draws ground). Where there
   is room for it: the engines are full in different places. */
#ifdef OW_REU
#pragma code-name (push, "HICODE")    /* (OW-REU's slot is full) */
#else
#pragma code-name (push, "OVWCODE")   /* (OW-CPU's HICODE is full) */
#endif
static void to_dungeon_pa(void)
{
    if (pa < NUM_DUNGEONS) {
        if (!(items & dungeon_key[pa])) {
            refuse(sealed);
            return;
        }
    }
    to_dungeon(pa);
}
#pragma code-name (pop)

/* + (or fire, k 1): into the place on the hero's square. */
unsigned char __fastcall__ w_use(unsigned char k)
{
    switch (k) {
    case OVU_STEP:              /* L: the view has moved a square */
        view_step();
        /* fall through */
    case OVU_LOOK:
        return 1;
    case OVU_HOME:              /* the view back on the party (the core */
    case OVU_END:               /* has put wx, wy back): what the window */
        while (job_head != job_tail) {  /* was still loading, and all of */
            job_run();                  /* it again if the view went */
        }                               /* farther than it has room for */
        if (look_far > 32) {
            fill_window();
            sm_shores();
        }
        show_ships();
        return 1;
    }
    if (k != '-' && place_here()) {
        if (pk == PK_TOWN) {
            if (pa > TOWN_PROC) {       /* an island's: made for the */
                if (pa < TOWN_PORT) {   /* level found at (not a port's) */
                    isl_mark(pa - (TOWN_PROC + 1));
                }
            }
            to_town(pa);
        } else {
            to_dungeon_pa();
        }
        return 1;
    }
    return 0;
}
