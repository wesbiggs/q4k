/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * Quest for the King -- the open world's town: its screens of text.
 *
 * The smooth-scrolling prototype's engine (src/ow/engine.c) has no room for
 * anything but the map, so the screens of text are this program, loaded
 * over the engine when they are wanted (ow_run), with the hand-off block
 * (q4k/ow.h's OWB) saying what for (the party's making, after the splash
 * screen's F1, is a program of its own: src/owparty.c):
 *
 *   (OWB_TALK, a conversation, is a program of its own: src/owtalk.c)
 *   (OWB_PARTY, the party screen, is owparty's: src/lib/ow_plook.c)
 *   OWB_SHOP            a shop (src/lib/shop.c), arg its kind (SHOP_*)
 *   OWB_INN             an inn (src/lib/inn.c): ale and a rumour from the
 *                       inn's file on the disk, or beds; arg which inn
 *   OWB_HELP            ?: the open world's keys, and what to do next
 *   OWB_FIGHT           a fight (src/lib/ow_fight.c, with the multicolour
 *                       fight module, which loads over this program's code
 *                       above $4000: what runs after it is below); a
 *                       keeper's or Maldrath's has a talk first, the
 *                       first time (meet()). I or ? in it sets it aside
 *                       (q4k/ow.h's OW_ASIDE) for owparty's party screen,
 *                       or for this program again with OWB_HELP, and
 *                       either comes back to it: the help here and then
 *                       the fight, at once; the party screen with
 *                       OWB_FIGHT
 *   OWB_SPOILS          what a fight won left behind, arms or a treasure
 *                       map (src/lib/ow_tmap.c): this program again, loaded
 *                       by itself after the fight (ow_back()), since the
 *                       shop's code that hands arms out was under the module
 *
 * A shop, an inn and a keeper's talk are drawn on the text screen as ever,
 * and shown on a bitmap drawn from it (src/lib/scrbm.s): the name at the
 * top in the intro's font, Puyallup, and the rest in the talk screens'
 * proportional letters (src/ow/nametext.s, src/ow/scrsmall.s), and so is
 * the help screen, whose headings are Puyallup too. The bitmap is in VIC
 * bank 1, $4000-$63E7, where cfg/c64-owtown.cfg keeps only what runs
 * before it is first shown (the title's code is copied out of its way).
 *
 * The music the engine was playing carries on here where it paused
 * (src/lib/ow_play.s); a fight plays its own scene's (ow_fight.c's
 * fight_music()), carrying on with the engine's if it is the same song.
 *
 * It reads and writes the game through the game block (q4k/owgame.h), and
 * when it is done the engine is loaded back (ow_back()) and carries on from
 * there: in the same town, where the hero stood. Everything the engine
 * keeps is rebuilt from the disk on the way (OW-DATA, which this program
 * writes over, is loaded again), or is still in memory: the vault under the
 * I/O area and the music under the KERNAL are not reached. Linked with
 * cfg/c64-owtown.cfg (one load).
 */

#include <cbm.h>
#include <conio.h>
#include <c64.h>
#include <peekpoke.h>
#include <stdlib.h>
#include <string.h>

#include <q4k/battle.h>
#include <q4k/charset.h>
#include <q4k/dialog.h>
#include <q4k/engine.h>
#include <q4k/game.h>
#include <q4k/gift.h>
#include <q4k/inn.h>
#include <q4k/town_gen.h>
#include <q4k/isles.h>
#include <q4k/ow.h>
#include <q4k/owgame.h>
#include <q4k/owtmap.h>
#include <q4k/probe.h>
#include <q4k/help.h>
#include <q4k/scrbm.h>
#include <q4k/shop.h>
#include <q4k/talkscr.h>
#include <q4k/text.h>
#include <q4k/tiles.h>
#include <q4k/town_data.h>

/* The game's own variables and the few functions of game.c's and the
   rest that the modules here use are src/ow/owstand.c's, shared with
   owtalk. The music the engine left paused (src/lib/ow_play.s): */
void owt_music_on(void);
void owt_music_off(void);
extern unsigned char owt_nowait;    /* the pause need not wait for VICE */

/* The bitmap the shops, the inns and the keepers' talks are shown on
   (q4k/scrbm.h): VIC bank 1, the bitmap at $4000 and its colours at
   $6000. */
unsigned char *const sb_bitmap = (unsigned char *)0x4000;
unsigned char *const sb_screen = (unsigned char *)0x6000;
const unsigned char  sb_d018   = 0x80;
extern char _TITLECODE_LOAD__[], _TITLECODE_RUN__[], _TITLECODE_SIZE__[];
extern char _TITLEDATA_LOAD__[], _TITLEDATA_RUN__[], _TITLEDATA_SIZE__[];

/* ?: the open world's keys (the game's help.c has the game's), and what
   the quest wants next (quest.c's, as the game's help screen has it). On
   the bitmap (q4k/scrbm.h): the headings, the title's row and HEADS', in
   Puyallup, which takes two rows; the rest in the proportional letters,
   the keys white and the words light grey: s_help's lines, on h_rows,
   start with a key, and _ goes from one to the other.
   One space between them and the words go on after the key (scrsmall.s);
   two or more keep their column. */
#define HEADS ((1ul << 2) | (1ul << 8) | (1ul << 16) | (1ul << 21))

static const char *const s_help[] = {
    "W A S D_ or cursor keys, or a stick",
    "Q E Z X_ diagonally; _1 2_ slow, fast",
    "_Walk into people to talk or trade",
    "+_ or fire: go in, down, or dig; _-_ up",
    "P_   The worst hurt drinks a draught",
    "L_   Look about the map (SPACE, STOP)",
    "I_   The party, their gear, maps",
    "F1_  Save; _F3_ Restore; _RUN/STOP_ Quit",
    "M_   Music; _SHIFT+M_ effects",
    "?_   This screen; _SPACE_ party lines",
    "_Each in turn: walk into foe to strike",
    "^_ aims, _SPACE_ shoots; _*_ casts a spell",
    "SPACE_ guards; all flee by a side gap",
};

static const unsigned char h_rows[] = {
    4, 5, 6, 7, 10, 11, 12, 13, 14, 15, 18, 19, 20
};

static void help(void)
{
    unsigned char i, ink;
    const char *t;

    scr_want();
    sb_heads = HEADS;
    textcolor(COLOR_YELLOW);
    cputsxy(1, 0, "Quest for the King");
    /* The world's seed (SHIFT+F1 at the title makes a world from one) */
    str_num(str_lit(eng_text, "Seed "), lore_seed);
    text_put(28, 0, eng_text, COLOR_GRAY2);
    textcolor(COLOR_LIGHTBLUE);
    cputsxy(1, 2, "Moving");
    cputsxy(1, 8, "Commands");
    cputsxy(1, 16, "In a fight");
    cputsxy(1, 21, "Your task");
    for (i = 0; i < sizeof s_help / sizeof s_help[0]; ++i) {
        t = s_help[i];
        gotoxy(3, h_rows[i]);
        ink = COLOR_WHITE;
        for (; *t; ++t) {
            if (*t == '_') {
                ink ^= COLOR_WHITE ^ COLOR_GRAY3;
            } else {
                textcolor(ink);
                cputc(*t);
            }
        }
    }
    textcolor(COLOR_LIGHTGREEN);
    cputsxy(3, 23, quest_line(0));
    cputsxy(3, 24, quest_line(1));
    PROBE_STAGE = 5;            /* (the tests': it waits for its key, */
    scr_key();
    PROBE_STAGE = 2;            /* and has it) */
}

/* --- Before a keeper's fight, or Maldrath's ----------------------------------

   The first time the party meets one of them, a talk first (talk.c, on the
   text screen: assets/talk.txt's [npc gaoler] and the rest, the files from
   TALK_FOES on), and then the fight all the same, which RUN/STOP goes on
   to. Once only, lost or won: the game block's OWG_MET bits, which a save
   keeps. Up in HIGH with the talk's code, which the fight module goes over
   once it is done. */
#pragma code-name (push, "HICODE")
#pragma rodata-name (push, "HIDATA")

static const char s_fights[] = "Number to ask, RUN/STOP fights";

/* Their talks give nothing (tools/mktalk.py), so no gift.c here. */
static const char *no_gift(unsigned char granted)
{
    (void)granted;
    return 0;
}

static void meet(unsigned char kind, unsigned char arg)
{
    const Monster *m;

    kind &= ~OWF_LOOT;
    if (kind == OWF_DRAGON) {
        arg = NUM_DUNGEONS;
        m = &maldrath;
    } else if (kind == OWF_KEEPER) {
        m = &keepers[arg];
    } else {
        return;
    }
    kind = OWG_MET(arg);
    if (G->quiet & kind) {
        return;
    }
    G->quiet |= kind;
    owt_music_on();             /* the engine's, carried on */
    tsc_hint = s_fights;
    dialog_talk(TALK_FOES + arg, m->name, no_gift);
    scr_off();                  /* the text screen, for the fight */
    owt_music_off();            /* paused again, for the fight to carry on */
}

#pragma rodata-name (pop)
#pragma code-name (pop)

int main(void)
{
    unsigned char mode = OWB->mode, stage;
    const char *t;

    /* The title's Puyallup (src/ow/nametext.s), out of the bitmap's way
       for good (cfg/c64-owtown.cfg's TRUN) */
    memcpy(_TITLECODE_RUN__, _TITLECODE_LOAD__, (unsigned)_TITLECODE_SIZE__);
    memcpy(_TITLEDATA_RUN__, _TITLEDATA_LOAD__, (unsigned)_TITLEDATA_SIZE__);
    if (mode < OWB_SHOP || mode > OWB_HOARD || mode == OWB_LOAD
        || mode == OWB_PARTY) { /* (owtalk's and owparty's) */
        cputs("Load OPENWORLD: it builds the world.");
        for (;;) {
        }
    }

    charset_install();          /* the character set, before any text */
    VIC.bordercolor = COLOR_BLACK;
    VIC.bgcolor0    = COLOR_BLACK;
    VIC.addr        = CHARSET_D018;
    *(unsigned char *)0x0291 = 0x80;    /* C=+Shift keeps this set */
    clrscr();
    while (kbhit()) {
        cgetc();
    }
    VIC.ctrl1 |= 0x10;          /* set up: the screen on */

    owg_in();
    stage = quest_stage;        /* (a fight may move the quest on) */
    /* rand() starts from the same seed in every program, so every visit
       would hear the same greeting and the same rumour: the game's turn
       and seed make it another one each time, and the same in a test. */
    srand(game_turn ^ ((unsigned int)lore_seed << 8)
          ^ (mode == OWB_SPOILS ? OWB->npc : 0));
    land = G->land;             /* the shops' tiers, a made town's inn */
    if (mode != OWB_FIGHT) {    /* (the fight module plays its own) */
        owt_music_on();
    }
    switch (mode) {
    case OWB_SHOP:              /* the game's shops (shop.c) */
        eng_a = OWB->arg;
        shop_entry();
        break;
    case OWB_INN:               /* ale and a rumour, or beds (inn.c) */
        if (G->place > TOWN_PROC) {     /* an island's (q4k/isles.h) */
            land = G->place - (TOWN_PROC + 1) + ISL_LAND;
        }
        strcpy(eng_text, OWB->arg < NUM_INNS ? inn_names[OWB->arg]
                                             : town_gen_inn());
        land = G->land;
        inn_open(OWB->arg);
        break;
    case OWB_HELP:
        help();
        if (!OW_ASIDE) {
            break;
        }
        scr_off();              /* the text screen, for the fight */
        owt_music_off();        /* paused again, for the fight to carry on */
        /* (and back to the fight set aside) */
    case OWB_FIGHT:             /* the fight module, over HIGH */
        if (!OW_ASIDE) {        /* (met already, if it was set aside) */
            meet(OWB->arg, OWB->npc);
        }
        ow_fight(OWB->arg, OWB->npc);
        break;
    case OWB_HOARD:             /* a sea cave's chest (shop.c) */
        cave_hoard(OWB->arg);
        break;
    case OWB_SPOILS:            /* what the fight just won left */
        ow_spoils();
        OWB->mode = OWB_BACK;   /* (and then the engine) */
        break;
    }
    scr_off();                  /* the text screen, as ow_back() wants it */
    /* (no drive: no wait) back to the engine, or to this program again
       for a fight's spoils (OWB_SPOILS, which ow_fight() sets), or to the
       screen a fight is set aside for (ow_next()) */
    t = ow_next();
    owt_nowait = ow_cached(t ? t : (const char *)"ow-data");
    owt_music_off();            /* paused, for the engine to carry on with */
    if (quest_stage != stage) {
        OW_NEWTASK = 1;         /* for the engine to say */
    }
    owg_out();
    ow_back(t);                 /* the engine, which carries on from the
                                   game block (owgame.h) */
    return 0;
}
