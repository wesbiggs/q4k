/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * Open world: what a place's overlay does with the place -- a town's
 * (town.c) and a dungeon's (dungeon.c) -- and the core never does.
 *
 * Not a header of declarations but the code itself, included by both
 * overlays and static in each: one copy in the town's slot image and one
 * in the dungeon's, never both loaded at once, and none in the core, whose
 * MAIN and HIGH are full. The includer chooses where the strings and the
 * static locals go: the overlay's code and its BSS, by rodata-name and
 * bss-name pragmas round the include (cc65 puts string literals in RODATA,
 * in OW-DATA, whatever the pragma says, so the strings are arrays).
 *
 * It needs engine.h, <c64.h>, <stdlib.h>, <string.h>, q4k/game.h
 * (looted[], local[]) and q4k/owgame.h (G) included before it.
 */

#define said ((char *)0x0200)   /* (engine.c's: the line being made up) */

static const char s_draught[] = "You find a draught.";
static const char s_find[] = "You find ";
static const char s_draughts[] = " draughts.";
static const char s_gold[] = " gold.";
static const char s_taken[] = "You've already taken everything.";

/* A place's map, from local[], into WORLD, with the people in it, in the
   tile set `set` (which says what is beyond the map's edge). */
static void build_area(const char *set, unsigned char w, unsigned char h)
{
    unsigned char y;

    sm_npc_n = 0;               /* nobody, until the people are shown */
    sm_torus = 0;               /* a place has edges */
    tileset(set);
    memset(WORLD, sm_offtile, 64 * 64);
    for (y = 0; y < h; ++y) {
        memcpy(WORLD + (unsigned int)y * 64, local + LOCAL_AT(0, y), w);
    }
    area_w = w;
    area_h = h;
}

/* Whether a step that way can be taken in a place: onto open ground, and on
   a diagonal not squeezing between two corners. */
static unsigned char __fastcall__ place_step(unsigned char d)
{
    signed char dx = dirdx[d], dy = dirdy[d];

    if (!passable(hx + dx, hy + dy)) {
        return 0;
    }
    return !dx || !dy || passable(hx + dx, hy) || passable(hx, hy + dy);
}

/* L found something: draughts or gold, said, and a turn spent. */
static void __fastcall__ loot_found(unsigned char draughts,
                                    unsigned int amount)
{
    ++G->game_turn;
    if (draughts) {
        G->potions += (unsigned char)amount;
        if (G->potions > OWG_POTIONS_MAX) {
            G->potions = OWG_POTIONS_MAX;
        }
        if (amount == 1) {
            sm_ink = COLOR_WHITE;
            sm_say(s_draught);
            return;
        }
    } else {
        OWG_GOLD_ADD(amount);
    }
    strcpy(said, s_find);
    utoa(amount, said + 9, 10);
    strcat(said, draughts ? s_draughts : s_gold);
    sm_ink = COLOR_YELLOW;
    sm_say(said);
}

/* Bit `bit` of looted[]: 1 if it was not yet, and it is now; 0, said, if
   it was. */
static unsigned char __fastcall__ take_bit(unsigned char bit)
{
    unsigned char mask = 1 << (bit & 7);

    bit >>= 3;
    if (looted[bit] & mask) {
        sm_ink = COLOR_WHITE;
        sm_say(s_taken);
        return 0;
    }
    looted[bit] |= mask;
    return 1;
}
