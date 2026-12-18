/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Quest for the King -- the open sea's small islands, made by the
   bootstrap (q4k/isles.h): each cell with no land of its own gets three
   to six, and one of them a town or a dungeon, from lore_seed and the cell,
   into a table under the KERNAL, which the engine's world draws from
   (isl_draw.s, copied there too). A write under the KERNAL reaches the
   RAM, so nothing here banks. */

#include <string.h>

#include <q4k/game.h>
#include <q4k/isles.h>
#include <q4k/tiles.h>

extern unsigned char lore_seed;

/* The cells with no islands (world.c's grid), a bit a column: home in
   the second row's third, the continents beside it, and the last column
   and row (the first column here: the grid's is the wrap's) the open sea
   round the three by three. */
static const unsigned char no_isles[4] = { 0x05, 0x0F, 0x05, 0x0F };

/* The grounds an island is of, and the second one some of its squares
   are: mountains only among the second. */
static const unsigned char ground[8] = {
    T_GRASS, T_FOREST, T_SHORE, T_SWAMP, T_GRASS, T_FOREST, T_GRASS, T_SHORE
};
static const unsigned char second[8] = {
    T_FOREST, T_MOUNTAIN, T_GRASS, T_SHORE, T_SWAMP, T_FOREST, T_GRASS,
    T_MOUNTAIN
};
static const unsigned char bit[8] = { 1, 2, 4, 8, 16, 32, 64, 128 };

/* A random byte: the land generator's LFSR (isle_rnd.s, taps $B400),
   seeded here for each cell, so that it touches neither rand() nor the
   land, which is built by now. */
extern unsigned int isle_seed;
unsigned char isle_rnd(void);
#define rnd isle_rnd

/* 1 to 6, at even odds. */
static unsigned char one_to_six(void)
{
    static unsigned char v;

    do {
        v = rnd() & 7;
    } while (v > 5);
    return v + 1;
}

static unsigned char e[ISL_ENTRY];

void isles_make(void)
{
    unsigned char c, n, i, j, b, t, x, y, k, d, steps, q, mlo, mhi;
    unsigned char *p;

    for (c = 0; c < ISL_CELLS; ++c) {
        memset(e, 0, sizeof e);
        /* (Its row into a variable of its own: indexed by c >> 2 in place,
           cc65 took X, which memcpy() below leaves the table's high byte
           in, for that index's high byte, and read the wrong byte.) */
        b = c >> 2;
        if (!(no_isles[b] & bit[c & 3])) {
            isle_seed = ((unsigned int)lore_seed << 8) + c * 41 + 1;
            rnd();
            rnd();
            n = 3 + (rnd() & 3);
            e[0] = n;
            p = e + 4;
            for (i = 0; i < n; ++i, p += 7) {
                /* A block of its own, within the cell's edge. */
                do {
                    b = one_to_six() * 8 + one_to_six();
                    for (j = 0; j < i && e[4 + j * 7] != b; ++j) {
                    }
                } while (j < i);
                p[0] = b;
                /* Its shape: a walk round the 4 by 4 from its top row, a
                   square at a time, until it has t of them. */
                do {
                    t = rnd() & 15;
                } while (!t);
                x = rnd() & 3;
                y = 0;
                if (i == 0) {
                    e[1] = rnd() & 1 ? T_TOWN : T_DUNGEON;
                    e[2] = x;           /* the place: k = 0 * 4 + x */
                }
                /* The 4 by 4's squares so far, a bit each: the top two
                   rows in mlo, the bottom two in mhi (bytes, not an int,
                   which cc65 makes slow work of). */
                mlo = bit[x];
                mhi = 0;
                k = 1;
                for (steps = 0; k < t && steps < 200; ++steps) {
                    d = rnd() & 3;
                    if (d == 0) {
                        if (x < 3) ++x;
                    } else if (d == 1) {
                        if (x) --x;
                    } else if (d == 2) {
                        if (y < 3) ++y;
                    } else if (y) {
                        --y;
                    }
                    q = bit[((y & 1) << 2) | x];
                    if (y < 2) {
                        if (!(mlo & q)) {
                            mlo |= q;
                            ++k;
                        }
                    } else if (!(mhi & q)) {
                        mhi |= q;
                        ++k;
                    }
                }
                p[1] = mlo;
                p[2] = mhi;
                p[3] = ground[rnd() & 7];
                p[4] = second[rnd() & 7];
                p[5] = rnd() & rnd();   /* a quarter of the squares */
                p[6] = rnd() & rnd();
            }
        }
        memcpy((unsigned char *)ISL_TABLE + c * ISL_ENTRY, e, ISL_ENTRY);
    }
}
