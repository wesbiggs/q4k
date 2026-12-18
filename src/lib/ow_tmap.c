/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * The open world's spoils and treasure maps, for owtown (src/owtown.c).
 *
 * A fight won (src/lib/ow_fight.c) may leave something behind, as the
 * game's won() had it: now and then arms, from what goes armed, and out on
 * the land now and then a treasure map. The fight module was loaded over
 * the shop's code that hands arms out, so owtown loads itself again for
 * them (OWB_SPOILS: ow_back()), and ow_spoils() is that screen.
 *
 * A map is a square of the land the fight was on (the game block's tmap[]:
 * owgame.h), anywhere plain the party could walk, which L there digs up
 * (the engine's: src/ow/world.c's w_look()). The square is chosen from the
 * land itself: home is in the RAM under the I/O area and the continent the
 * party is on in the RAM under the KERNAL, where the engine keeps it
 * (vault.s), and both are still there in owtown. The party screen's M lists
 * the maps carried (src/lib/ow_plook.c, in owparty).
 *
 * In HIGH (the Makefile's --code-name), which a fight overwrites: none of
 * this runs after one in the same load.
 */

#include <conio.h>
#include <c64.h>
#include <stdlib.h>

#include <q4k/actor.h>
#include <q4k/game.h>
#include <q4k/isle.h>
#include <q4k/ow.h>
#include <q4k/owgame.h>
#include <q4k/shop.h>
#include <q4k/tiles.h>
#include <q4k/vault.h>

#define NONE      0xFF
#define ISLE_TOP  16            /* a continent's first row in its cell
                                   (src/ow/world.c) */
#define HOME_AT   0xD000        /* vault.s: home, 64 by 64 */
#define KEPT_AT   0xE000        /* and the continent kept, 64 by 31 */

/* --- a map ---------------------------------------------------------------- */

/* The hero's square on their land, from the world's. */
static unsigned char here_x, here_y;

static void here(void)
{
    here_x = (unsigned char)G->wx & 63;
    here_y = (G->wy & 63) - (G->land == ISLE_HOME ? 0 : ISLE_TOP);
}

/* A map of the land the party is on, into the first free hand: a square
   the party could walk onto and that is nothing else (no place, no road,
   not the hero's own), tried at random as the game's treasure_drop() did.
   Returns 0 if there was no room or no square came up. */
static unsigned char map_drop(void)
{
    unsigned char i, n, x, y, t, l = G->land;
    unsigned char h = l == ISLE_HOME ? 64 : ISLE_H;

    for (i = 0; i < OWG_MAPS && G->tmap[i]; ++i) {
    }
    if (i == OWG_MAPS) {
        return 0;
    }
    here();
    for (n = 0; n < 40; ++n) {
        x = (unsigned char)rand() & 63;
        y = (unsigned char)(rand() % h);
        t = vault_peek((l == ISLE_HOME ? HOME_AT : KEPT_AT)
                       + ((unsigned int)y << 6) + x);
        if (t >= 0xA0) {        /* a level's (src/lib/elev.s): the tile */
            t = (t & 0x1F) | 0x60;
        }
        if ((t == T_GRASS || t == T_FOREST || t == T_SHORE || t == T_SWAMP)
            && (x != here_x || y != here_y)) {
            G->tmap[i] = OWG_TMAP(l, x, y);
            return 1;
        }
    }
    return 0;
}

/* What the foe left (OWB->arg's OWS_*), with OWB->npc the roll for the
   arms: a screen of its own, after the fight's. */
void ow_spoils(void)
{
    unsigned char y = 4;

    textcolor(COLOR_YELLOW);
    cputsxy(1, 2, "Among what it left:");
    if (OWB->arg & OWS_GEAR) {
        y = gear_drop(OWB->npc, y);
    }
    if ((OWB->arg & OWS_MAP) && map_drop()) {
        textcolor(COLOR_LIGHTGREEN);
        cputsxy(1, y, "A treasure map!");
        textcolor(COLOR_GRAY3);
        cputsxy(1, y + 1, "I, then M, to read it; + to dig.");
    }
    textcolor(COLOR_GRAY2);
    cputsxy(1, 22, "Press a key.");
    cgetc();
}
