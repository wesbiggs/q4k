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

    if (mode != OWB_NEW && mode != OWB_QUICK) {
        cputs("Load OPENWORLD: it builds the world.");
        for (;;) {
        }
    }
    VIC.bordercolor = COLOR_BLACK;
    VIC.bgcolor0    = COLOR_BLACK;
    *(unsigned char *)0x0291 = 0x80;    /* C=+Shift keeps this set */
    if (mode == OWB_NEW) {
        pg_open();              /* (the screen stays off until it asks) */
    }

    ow_new_game(mode == OWB_QUICK);     /* (turns the screen on to ask) */
    if (mode == OWB_NEW) {
        clrscr();               /* the text screen empty, then shown */
        pg_close();
    }
    ow_back();                  /* the engine, at Millford */
    return 0;
}
