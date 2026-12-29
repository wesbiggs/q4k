/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * Quest for the King -- the open world's party, made: a program of its own.
 *
 * F1 on the splash screen is a new game. The bootstrap (src/openworld.c)
 * builds the lands and then loads the intro (src/owintro.c), which tells
 * the story and loads this over itself, with OWB_NEW in the hand-off block
 * (q4k/ow.h): it asks who answered the
 * king's letter, as the game's title screen does (src/lib/ow_party.c),
 * puts the new game in the game block (q4k/owgame.h) at Millford's gate,
 * and loads the engine over itself (ow_back()), which starts there. Nothing
 * of this is in memory after that. OWB_QUICK, the tests' start
 * (screendump.py --splash quick), makes a lone warrior outside Millford
 * without asking.
 *
 * I (the engine's, owiso's or owdeep's) loads it too, with OWB_PARTY: the party screen
 * (src/lib/ow_plook.c), on the same bitmap as the making, with the
 * engine's music carried on (src/lib/ow_play.s) as owtown carries it on,
 * and the game block read before and written back after. So does I in a
 * fight, which owtown sets aside for it (q4k/ow.h's OW_ASIDE): then back
 * to owtown and the fight (OWB_FIGHT), with its music.
 *
 * Its pages are a bitmap in VIC bank 2 (src/ow/partytext.s), in the
 * intro's font: opened here before they are asked and closed before the
 * engine is loaded, which wants the text screen. Linked with
 * cfg/c64-owparty.cfg: all of it below $8000, where the bank starts.
 */

#include <conio.h>
#include <c64.h>

#include <q4k/game.h>
#include <q4k/ow.h>
#include <q4k/owgame.h>
#include <q4k/pgtext.h>
#include <q4k/tiles.h>

/* The music the engine left paused (src/lib/ow_play.s). */
void owt_music_on(void);
void owt_music_off(void);
extern unsigned char owt_nowait;    /* the pause need not wait for VICE */

/* What the game's modules here (actor.c, owgame.c, ow_party.c) read and
   write of game.c's: defined here instead, so that game.c is not linked,
   nor the map, the land generator and the vault it brings with it. The
   game block is where they go. */
unsigned int  game_turn, gold;
unsigned char potions, arrows, quest_stage, items, lore_seed;
unsigned char looted[LOOTED_BYTES];

int main(void)
{
    unsigned char mode = OWB->mode;

    if (mode != OWB_NEW && mode != OWB_QUICK && mode != OWB_PARTY) {
        cputs("Load OPENWORLD: it builds the world.");
        for (;;) {
        }
    }
    VIC.bordercolor = COLOR_BLACK;
    VIC.bgcolor0    = COLOR_BLACK;
    *(unsigned char *)0x0291 = 0x80;    /* C=+Shift keeps this set */
    if (mode == OWB_PARTY) {    /* I: the party screen */
        while (kbhit()) {       /* (what was typed while it loaded) */
            cgetc();
        }
        owg_in();
        owt_music_on();         /* the engine's, carried on */
        pg_open();
        VIC.ctrl1 |= 0x10;      /* the screen on: the loader left it off */
        ow_party_look();
        if (OW_ASIDE) {         /* back to the fight (owtown) */
            OWB->mode = OWB_FIGHT;
        }
        /* (no drive: no wait) back to where they are, or to the fight */
        owt_nowait = ow_cached(OW_ASIDE ? (const char *)"owtown"
                                          : ow_home());
        owt_music_off();        /* paused, for the next to carry on with */
        clrscr();
        pg_close();
        owg_out();
        ow_back(ow_next());     /* (never returns) */
    }
    if (mode == OWB_NEW) {
        pg_open();              /* (the screen stays off until it asks) */
    }

    ow_new_game(mode == OWB_QUICK);     /* (turns the screen on to ask) */
    if (mode == OWB_NEW) {
        clrscr();               /* the text screen empty, then shown */
        pg_close();
    }
    ow_back(0);                 /* the engine, at Millford */
    return 0;
}
