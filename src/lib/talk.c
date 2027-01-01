/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * q4k -- talking to people, offline.
 *
 * The offline build's dialog_talk() and dialog_hint() (see dialog.h): what
 * everyone can say is on the disk, one file per person and one per inn, made
 * by tools/mktalk.py, and loaded into talk[] when it is wanted. The
 * player picks a topic from a menu instead of typing. Only the offline build
 * archives this module, and only the networked one dialog.c, line.c and
 * modem.c.
 *
 * A talk branches: a topic may have topics of its own under it, which are
 * the menu once its answer is said, and a back or a home among them goes up
 * a level or to the top. A topic may be shown only once another has been
 * asked, or only until then (a bit a topic, for this talk alone: nothing of
 * it is kept after). Which entries fit is src/lib/talkwalk.s's, and
 * tools/mktalk.py has the file's layout. A gossip topic's answer is one of
 * the topics under it, which are never a menu: the rumours that fit the
 * stage, one picked by OWB->arg (talkwalk.s's tk_rumour()), a villager's
 * seed (owtalk.c), so that the same person tells the same one until the
 * quest moves on.
 */

#include <cbm.h>
#include <conio.h>
#include <c64.h>
#include <stdlib.h>
#include <string.h>

#include <q4k/dialog.h>
#include <q4k/engine.h>
#include <q4k/gift.h>
#include <q4k/inn.h>
#include <q4k/game.h>
#include <q4k/music.h>
#include <q4k/ow.h>
#include <q4k/panel.h>
#include <q4k/savegame.h>
#include <q4k/talkscr.h>
#include <q4k/text.h>
#include <q4k/town_data.h>
#include <q4k/view.h>

/* Read-only data goes in the charset's spare glyphs (CHDATA2 in the cfgs). */
#pragma rodata-name ("CHDATA2")

/* An entry in a file: flags, the stages as lo << 4 | hi, and a topic's
   parent, condition and label, then the text. tools/mktalk.py says more. */
#define T_TOPIC  0x01
#define T_KIDS   0x02   /* topics under it: the menu after its answer */
#define T_BACK   0x04   /* up a level: a label, no text */
#define T_HOME   0x08   /* to the top */
#define T_GOSSIP 0x10   /* its answer a rumour from under it */
#define T_ENDS   0x40   /* the talk is over once it is said */
#define T_GIVE   0x80
#define T_END    0xFF


/* The inns' files come after the people's; every generated inn shares the
   last. */
#define FIRST_INN (NPC_ASH + 1)

#define KEY_STOP  0x03
#define KEY_1     0x31

#define NONE      0xFF

/* Top of BASIC memory: see savegame.c, which raises it for the same reason. */
#define MEMSIZ (*(unsigned int *)0x0283)

extern unsigned char talk[];        /* talkbuf.s: the end of this engine */

/* talkwalk.s: the greetings and topics that fit, and the way down the
   branches. */
unsigned char *__fastcall__ tk_greet(unsigned char n);
unsigned char *__fastcall__ tk_topic(unsigned char n);
void tk_reset(void);
void tk_mark(void);
void tk_into(void);
unsigned char *__fastcall__ tk_rumour(unsigned char seed);
extern unsigned char tk_found;      /* how many tk_greet()/tk_topic() passed */
extern unsigned char tk_deep;       /* how far down the branches */

static unsigned char held = NONE;   /* the file talk[] holds */
static unsigned char told = NONE;   /* the last pick, not to be told twice running */
static char seg[SCR_W + 1];
static const char *(*gift)(unsigned char granted);

static unsigned char load(unsigned char file)
{
    static char name[3];

    if (held == file) {
        return 1;
    }
    /* Digits are the same in ASCII and PETSCII, but spelled numerically
       anyway: see "Screen codes" in CLAUDE.md. */
    if (file < 10) {
        name[0] = 0x30 + file;
        name[1] = 0;
    } else {
        name[0] = 0x31;
        name[1] = 0x30 + file - 10;
        name[2] = 0;
    }
    MEMSIZ = 0xCF00;
    held = talk_load(name, talk) ? file : NONE;
    if (held == NONE) {
        talk[0] = T_END;
        return 0;
    }
    return 1;
}

/* The entry's text, past its label if it has one. */
static char *text_of(unsigned char *e)
{
    char *s = (char *)e + 2;

    if (*e & T_TOPIC) {
        s += 2;
        s += strlen(s) + 1;
    }
    return s;
}

/* A greeting, or a rumour, that fits the stage, at random. */
static unsigned char *pick(void)
{
    unsigned char n;

    tk_greet(NONE);
    if (!tk_found) {
        return 0;
    }
    n = (unsigned char)(rand() % tk_found);
    if (n == told && tk_found > 1 && ++n == tk_found) {
        n = 0;
    }
    told = n;
    return tk_greet(n);
}

/* Say an entry, and hand over what it gives. */
static void say(unsigned char *e)
{
    const char *note;

    if (!e) {
        return;
    }
    ts_say(text_of(e), COLOR_LIGHTGREEN, 1);
    if (*e & T_GIVE) {
        note = gift(GRANT_OPEN);
        if (note) {
            str_lit(seg, note);
            ts_say(seg, COLOR_YELLOW, 0);
        }
    }
}

/* The topics for the stage as it is now, which a gift may have moved on.
   Returns how many. */
static unsigned char menu(void)
{
    unsigned char i;
    unsigned char *e;

    ts_topic(TS_ALL, 0);
    for (i = 0; (e = tk_topic(i)) != 0; ++i) {
        seg[0] = KEY_1 + i;
        seg[1] = 0x20;
        strcpy(seg + 2, (char *)e + 4);
        ts_topic(i, seg);
    }
    return i;
}

unsigned char dialog_talk(unsigned char npc, const char *name,
                          const char *(*given)(unsigned char granted))
{
    unsigned char n, key, f;
    unsigned char *e;

    gift = given;
    ts_open(name);

    /* Always from the disk: another engine may have had the slot since. */
    held = NONE;
    if (!load(npc)) {
        return DIALOG_ENOLINE;
    }
    ts_ready(npc);              /* nothing more from the disk */

    tk_reset();
    say(pick());
    for (;;) {
        n = menu();
        if (!n && tk_deep) {
            tk_deep = 0;        /* nothing under here fits: the top */
            continue;
        }
        key = ts_key();
        if (key == KEY_STOP) {
            ts_close();
            return DIALOG_OK;
        }
        key -= KEY_1;
        if (key < n) {
            e = tk_topic(key);
            f = *e;
            if (f & T_HOME) {
                tk_deep = 0;
                continue;
            }
            if (f & T_BACK) {
                --tk_deep;      /* (never at the top: mktalk.py) */
                continue;
            }
            tk_mark();
            str_asc(str_lit(seg, "> "), (char *)e + 4);
            ts_ask(seg);
            if (f & T_GOSSIP) {
                e = tk_rumour(OWB->arg);
            }
            say(e);
            if (f & T_KIDS) {
                tk_into();
            }
            if (f & T_ENDS) {
                /* Theirs to end, not the player's: a key to read it by. */
                ts_topic(TS_ALL, 0);
                str_lit(seg, "Press a key");
                ts_topic(0, seg);
                ts_key();
                ts_close();
                return DIALOG_OK;
            }
        }
    }
}

unsigned char dialog_hint(unsigned char inn)
{
    unsigned char *e;

    if (!load(FIRST_INN + (inn < NUM_INNS ? inn : NUM_INNS))) {
        return DIALOG_ENOLINE;
    }
    e = pick();
    if (!e) {
        return DIALOG_ENOLINE;
    }
    panel_wrap(text_of(e), COLOR_LIGHTGREEN);
    return DIALOG_OK;
}

void dialog_forget(void)
{
    held = NONE;
}
