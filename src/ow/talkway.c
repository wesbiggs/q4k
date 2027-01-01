/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * Quest for the King -- which way a place lies, said in a talk (owtalk).
 *
 * A person's line may name where a place lies: {crown} in assets/talk.txt,
 * which tools/mktalk.py packs as one byte, 1 + the place's number below.
 * The land is made afresh every game, so the way is worked out here, from
 * where the talk is to where the place is, and written into the person's
 * lines in the talk's buffer (src/lib/talkbuf.s) in the byte's place, once,
 * as soon as they are loaded and before anything is said: tw_fill(), which
 * ts_ready() (talkpic.c) calls. mktalk.py makes sure a file still fits once
 * every way in it is the longest one.
 *
 * Where everything is comes from the bootstrap's block (q4k/ow.h), which
 * every program has: home's places and its ports, and each continent's
 * story place and which of the story's slots it is. Where the talk is comes
 * from the game block (q4k/owgame.h): in a town, wx and wy are the square
 * the party went in at, on the land it went in from. Both are put in the
 * world's squares (src/ow/world.c: Keldmarch in the middle cell, a
 * continent in the cell beside it at its compass point), and the way is
 * read off the map as the player sees it, without going round the world's
 * wrap.
 *
 * The code, its words and its variables are in HIGH (TITLECODE,
 * TITLEDATA), which the portrait or the text screen's bitmap takes once it
 * is up: that is why it all happens once, before.
 */

#include <q4k/game.h>
#include <q4k/isle.h>
#include <q4k/ow.h>
#include <q4k/owgame.h>

#pragma code-name (push, "TITLECODE")
#pragma rodata-name (push, "TITLEDATA")
/* Its variables too (--static-locals: every one), which are done with as
   soon as the ways are written, and owtalk's BSS is full. */
#pragma bss-name (push, "TITLEDATA")

extern unsigned char talk[], talk_end[];    /* src/lib/talkbuf.s */

/* talk.c's entries (tools/mktalk.py has the layout). */
#define T_TOPIC 0x01
#define T_END   0xFF

/* The places, as mktalk.py's PLACES numbers them from 1. */
#define TW_HOME   0     /* 0-3: home's places, isle.h's order */
#define TW_PORT   4     /* 4-7: its ports, Kingsport first (game.h) */
#define TW_SLOT   8     /* 8-11: the story's four, by slot (game.h) */
#define TW_COUNT  12

/* Each continent's corner in the world, by compass point (world.c's grid,
   and ISLE_TOP rows down its cell). */
static const unsigned char isle_ox[4] = { 128, 192, 128, 64 };
static const unsigned char isle_oy[4] = { 16, 80, 144, 80 };

/* Nearer than NEAR (the squares across or down, with half the other) on
   the same land is "just to the"; past FAR, "far to the". Over the sea,
   past SEA_FAR. */
#define CLOSE   4
#define NEAR    16
#define FAR     40
#define SEA_FAR 100

static const char s_close[] = "close by";
static const char s_just[]  = "just ";
static const char s_far[]   = "far ";
static const char s_sea[]   = "across the sea ";
static const char s_to[]    = "to the ";
static const char s_north[] = "north";
static const char s_south[] = "south";
static const char s_east[]  = "east";
static const char s_west[]  = "west";

static char way[40];            /* the way to one place */
static unsigned char wlen;

/* A word onto way[], as ASCII: cc65 wrote it in PETSCII, where its small
   letters are $41-$5A (CLAUDE.md), and the talk's lines are ASCII. */
static void add(const char *s)
{
    unsigned char c;

    while ((c = *s++) != 0) {
        if (c >= 0x41 && c <= 0x5A) {
            c += 0x20;
        }
        way[wlen++] = c;
    }
}

/* The way from where the talk is to place `p`, into way[]. All of it in
   bytes, each way's sign kept apart (cc65 and ints: CLAUDE.md). */
static void way_to(unsigned char p)
{
    unsigned char tx, ty, tl, sx, sy, d, i;
    unsigned char ax, ay, east, south, sea, long_way;

    if (p < TW_PORT) {
        tx = 128 + OW->home_fx[p];
        ty = 64 + OW->home_fy[p];
        tl = ISLE_HOME;
    } else if (p < TW_SLOT) {
        p -= TW_PORT;
        tx = 128 + OW->port_x[p];
        ty = 64 + OW->port_y[p];
        tl = ISLE_HOME;
    } else {
        p -= TW_SLOT;
        tl = 0;
        for (i = 0; i < 4; ++i) {
            if (OW->slot[i] == p) {
                tl = i;
            }
        }
        tx = isle_ox[tl] + OW->ipx[tl][0];
        ty = isle_oy[tl] + OW->ipy[tl][0];
    }
    sx = (unsigned char)G->wx;
    sy = G->wy;
    east = tx >= sx;
    if (east) {
        ax = tx - sx;
    } else {
        ax = sx - tx;
    }
    south = ty >= sy;
    if (south) {
        ay = ty - sy;
    } else {
        ay = sy - ty;
    }
    /* How far: the squares across or down, with half the other, in a
       byte (the world is 256 squares each way, and nothing is more than
       three cells apart, so no more than 191 + 95). */
    if (ax > ay) {
        d = ax + (ay >> 1);
    } else {
        d = ay + (ax >> 1);
    }
    if (d < ax || d < ay) {
        d = 255;                /* (carried out: far anyway) */
    }
    sea = tl != G->land;
    wlen = 0;
    if (!sea) {
        if (d < CLOSE) {
            add(s_close);
            return;
        }
        long_way = d >= FAR;
        if (d < NEAR) {
            add(s_just);
        }
    } else {
        long_way = d >= SEA_FAR;
    }
    if (long_way) {
        add(s_far);
    }
    if (sea) {
        add(s_sea);
    }
    add(s_to);
    /* Half as far one way as the other, or less, is straight the other
       way; between, it is both: eight points. North is up the map. */
    if (ay >= (ax >> 1)) {
        if (south) {
            add(s_south);
        } else {
            add(s_north);
        }
    }
    if (ax >= (ay >> 1)) {
        if (east) {
            add(s_east);
        } else {
            add(s_west);
        }
    }
}

/* Past a string. */
static unsigned char *past(unsigned char *s)
{
    while (*s++) {
    }
    return s;
}

/* An entry's text, past its label if it has one. */
static unsigned char *text_at(unsigned char *e)
{
    if (*e & T_TOPIC) {
        return past(e + 4);
    }
    return e + 2;
}

void tw_fill(void)
{
    unsigned char *e, *s, *t, *end;
    unsigned char c;

    if (OW->magic != OW_MAGIC) {
        return;                 /* (no world: nowhere to measure from) */
    }
    for (end = talk; *end != T_END; end = past(text_at(end))) {
    }
    for (e = talk; *e != T_END; e = s + 1) {
        for (s = text_at(e); (c = *s) != 0; ++s) {
            if (c > TW_COUNT) {
                continue;
            }
            way_to(c - 1);
            if (end + wlen > talk_end) {
                wlen = 0;       /* (mktalk.py's check: never) */
            }
            /* The rest of the file, its T_END too, moves to make room:
               up from the top down, or (none) down. (By hand: memmove()
               would be the library's, in MAIN.) */
            if (wlen) {
                for (t = end; t != s; --t) {
                    t[wlen - 1] = *t;
                }
                for (c = 0; c < wlen; ++c) {
                    s[c] = way[c];
                }
            } else {
                for (t = s; t != end; ++t) {
                    *t = t[1];
                }
            }
            end += wlen - 1;
            s += wlen - 1;
        }
    }
}

#pragma bss-name (pop)
#pragma rodata-name (pop)
#pragma code-name (pop)
