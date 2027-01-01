/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * Quest for the King -- the open world's conversations.
 *
 * When the hero walks into a townsperson owiso (src/owiso.c)
 * leaves for this program with OWB_TALK and the person in OWB->npc
 * (q4k/ow.h), or TALK_VILLAGER for a villager without a name of their own,
 * which of the town's people they are in OWB->arg: speaker() names them
 * from the party's names (q4k/heronames.h), the same each time, and seeds
 * their gossip (OWB->arg, for talk.c), so that each tells one rumour until
 * the quest moves on (assets/talk.txt's [npc villager]). The offline talk (src/lib/talk.c, which reads each person's
 * lines from the disk) and what it hands over (src/lib/gift.c), which moves
 * the quest on. The shops, the inns, the party, the help screen and the
 * fights are owtown's (src/owtown.c); the talk is a program of its own so
 * that it has the room to grow (a portrait of the speaker, in VIC bank 1,
 * which cfg/c64-owtalk.cfg keeps free).
 *
 * The music the engine was playing carries on here where it paused
 * (src/lib/ow_play.s). The game comes from the game block (q4k/owgame.h)
 * and goes back to it, and then owiso is loaded back (ow_back()) and
 * carries on, in the same town, where the party stood. The game's own
 * variables and what talk.c and gift.c use of game.c's are
 * src/ow/owstand.c's, as owtown's are.
 */

#include <conio.h>
#include <c64.h>
#include <stdlib.h>
#include <string.h>

#include <q4k/charset.h>
#include <q4k/dialog.h>
#include <q4k/game.h>
#include <q4k/gift.h>
#include <q4k/heronames.h>
#include <q4k/ow.h>
#include <q4k/owgame.h>
#include <q4k/tiles.h>
#include <q4k/town_data.h>

/* The portrait's code (src/ow/picshow.s), which the file brings into VIC
   bank 1 and the portrait then takes: cfg/c64-owtalk.cfg. */
extern char _PICCODE_LOAD__[], _PICCODE_RUN__[], _PICCODE_SIZE__[];

/* The music the engine left paused, carried on (src/lib/ow_play.s). */
void owt_music_on(void);
void owt_music_off(void);
extern unsigned char owt_nowait;    /* the pause need not wait for VICE */

/* In the charset's spare glyphs (CLAUDE.md), as MAIN is full. */
#pragma rodata-name (push, "CHDATA1")
static const char s_key[] = "Press a key.";
static const char s_boot[] = "Load OPENWORLD: it builds the world.";
#pragma rodata-name (pop)

/* A line said on a screen of its own: what a person handed over when
   there was nothing to read of theirs. Any key goes on. */
static void note_screen(const char *s)
{
    clrscr();
    textcolor(COLOR_YELLOW);
    cputsxy(1, 10, s);
    textcolor(COLOR_GRAY2);
    cputsxy(1, 12, s_key);
    cgetc();
}

/* Who is talking: the person's name, or a villager's (OWB->arg their place
   among the town's people), from where the town is and the lands' seed, so
   that two in a town are never called the same, and their gossip's seed,
   with the stage, in OWB->arg (talk.c). Run once, at the start, from HIGH (the portrait's, later),
   as the names are, and as MAIN is full. */
#pragma code-name (push, "TITLECODE")
#pragma rodata-name (push, "MAPDATA")
#define HERO_NAME(n, p) n "\0"
static const char vnames[] = HERO_NAMES;
#undef HERO_NAME
static const char *speaker(void)
{
    const char *s = vnames;
    unsigned int who;

    if (OWB->npc != TALK_VILLAGER) {
        return npc_names[OWB->npc];
    }
    who = OWB->arg + G->place + (G->land << 3) + lore_seed;
    OWB->arg = (unsigned char)((who << 2) + who + quest_stage);
    srand(game_turn + who);     /* (two side by side: two greetings) */
    while (who >= NUM_HERO_NAMES) {     /* (no division: its code would be */
        who -= NUM_HERO_NAMES;          /* the C library's, in MAIN) */
    }
    for (; who; --who) {
        s += strlen(s) + 1;
    }
    return s;
}

/* The screen, the keyboard and the game, once, as the program starts: from
   HIGH too, as MAIN is full. */
static void set_up(void)
{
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
    /* rand() starts from the same seed in every program, so every visit
       would hear the same greeting: the game's turn and seed make it
       another one each time, and the same in a test. */
    srand(game_turn ^ ((unsigned int)lore_seed << 8));
    land = G->land;
}
#pragma rodata-name (pop)
#pragma code-name (pop)

/* A conversation, and whatever it hands over (the game's quest_after_talk(),
   gift.c): the Sigil, the keys, Garrett's arms and Dragonbane, the king's
   reward. With nothing on the disk for the person, what they would have
   given is given all the same, as the game does. */
static void talk(unsigned char npc)
{
    const char *note;

    talking_to = npc;
    if (dialog_talk(npc, speaker(), quest_after_talk) != DIALOG_OK) {
        note = quest_after_talk(GRANT_OPEN);
        if (note) {
            note_screen(note);
        }
    }
}

int main(void)
{
    memcpy(_PICCODE_RUN__, _PICCODE_LOAD__, (unsigned int)_PICCODE_SIZE__);
    if (OWB->mode != OWB_TALK) {
        cputs(s_boot);
        for (;;) {
        }
    }

    set_up();
    owt_music_on();
    talk(OWB->npc);
    owt_nowait = ow_cached(ow_home());  /* (no drive: no wait) */
    owt_music_off();            /* paused, for owiso to carry on with */
    if (quest_stage != G->quest_stage) {
        OW_NEWTASK = 1;         /* the quest moved on: the engine says so */
    }
    owg_out();
    ow_back(0);                 /* owiso, which carries on from the game
                                   block (owgame.h) */
    return 0;
}
