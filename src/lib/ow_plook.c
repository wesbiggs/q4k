/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * Quest for the King -- the party screen (the engine's I), in owparty.
 *
 * One member at a time, with their figure as the map and the fights show
 * it (q4k/owfig.h): their class, idling between its two frames, doubled,
 * in their colours from the game block. The cursor keys go left and right
 * through the party; 1-3 puts the member shown in that place (the first
 * leads, and is the hero on the map); T steps their clothes' colour on
 * (all but black, the outline; SHIFT+T back), P their pronouns (both are
 * kept in the game block, so the engine and a save have them); S prepares
 * a wizard's spells; M lists the treasure maps carried; RUN/STOP goes
 * back to the game. The skin and the name, like the class, are the
 * party's making's alone (src/lib/ow_party.c, the same program). In a
 * fight (I, which sets it aside: q4k/ow.h's OW_ASIDE) nobody changes
 * places and no spell is prepared: the fight goes on with the party as it
 * stands, and RUN/STOP goes back to it.
 *
 * The pages are owparty's bitmap (q4k/pgtext.h, src/ow/partytext.s), in
 * the intro's font, as the making's are: each line in character rows of
 * its own where its colour changes (PG_ROW), lines of one colour PG_PITCH
 * apart, words of different colours on one line from a cell of their own,
 * and the hints at the foot in the talk screens' smaller letters. The
 * figure is on the right, in cells 33-38 of rows 5-10, where no line
 * reaches.
 *
 * A treasure map is listed by the place of its land nearest the square,
 * as the game's treasure_maps() did ("12 leagues west, 3 north of
 * Millford"); where it was found and how it is dug up is src/lib/ow_tmap.c
 * (owtown's spoils) and the engine's L. tmap_text is the last map's line,
 * which a test reads (tools/test.sh's u_ow_spoils).
 */

#include <c64.h>
#include <conio.h>
#include <stdlib.h>
#include <string.h>

#include <q4k/actor.h>
#include <q4k/battle.h>
#include <q4k/game.h>
#include <q4k/isle.h>
#include <q4k/names_data.h>
#include <q4k/ow.h>
#include <q4k/owfig.h>
#include <q4k/owgame.h>
#include <q4k/pgtext.h>
#include <q4k/probe.h>
#include <q4k/town_data.h>

#define AT(col)   ((col) * 8)  /* a cell's left, in pixels */
#define INFO_COL  10            /* the class and the numbers, after the name */
#define ARMS_R     8            /* the arms, three lines at most */
#define SPELLS_R  13            /* a wizard's spells */
#define TOTALS_R  16            /* the party's level, purse and stores */
#define HINT_R    20            /* the hints, rows 20-24 */
#define FIG_COL   33            /* the figure */
#define FIG_ROW    5
#define MAPS_R     4            /* the maps' list: four or five rows each, */
#define MAP_Y(r)  (8 * (r) + 12)        /* the way under the land's name */
#define WIDE     304            /* as wide as a line may be, from AT(1) */

#define KEY_RETURN 0x0D

static char line[48];           /* a line put together */
char tmap_text[48];             /* a map's (and what u_ow_spoils reads) */

/* s at pixel x and line y, in `ink`, in the big font: the x after it. */
static unsigned int say(unsigned int x, unsigned char y, unsigned char ink,
                        const char *s)
{
    pg_x   = x;
    pg_y   = y;
    pg_ink = ink;
    pg_w   = 0;
    return pg_say(s);
}

/* s in the small letters at cell `col` of row `r`, in `ink`. */
static void small(unsigned char col, unsigned char r, unsigned char ink,
                  const char *s)
{
    pg_x   = AT(col);
    pg_y   = r * 8;
    pg_ink = ink;
    pg_small(s);
}

/* s, then v, on the end of p: where the end is now. */
static char *add(char *p, const char *s)
{
    strcpy(p, s);
    return p + strlen(p);
}

static char *addn(char *p, unsigned int v)
{
    utoa(v, p, 10);
    return p + strlen(p);
}

/* `title` on a page of its own, a rule under it. */
static void heading(const char *title)
{
    pg_cls();
    say(AT(1), PG_ROW(1), COLOR_YELLOW, title);
    pg_y   = 3 * 8 + 4;
    pg_ink = COLOR_GRAY1;
    pg_rule();
}

/* --- a member's page ------------------------------------------------------ */

/* P steps a member's pronouns on in the order the making asks them: he/him,
   she/her, they/them, it, and round again. */
static const unsigned char pron_next[4] = {
    PRON_IT, PRON_SHE, PRON_THEY, PRON_HE       /* after they, he, she, it */
};

/* How many spells member `who` knows: preparing is offered only for more
   than one. */
static unsigned char known(unsigned char who)
{
    unsigned char n = 0, k;

    for (k = party[who].known & SPELL_BITS; k; k >>= 1) {
        n += k & 1;
    }
    return n;
}

/* Member `who`'s pronouns, over what was there. */
static void pronouns(unsigned char who)
{
    pg_x   = AT(1);
    pg_y   = PG_ROW(6);
    pg_ink = COLOR_GRAY3;
    pg_w   = INFO_COL - 2;
    pg_say(pron_names[ACT_PRON(party[who])]);
}

/* A wizard's spells, over what was there: the prepared ones in white, each
   from a cell of its own. */
static void spells(unsigned char who)
{
    const Actor *a = &party[who];
    unsigned int x = AT(1);
    unsigned char i;

    pg_y = PG_ROW(SPELLS_R) - 2;
    pg_clear(2);
    for (i = 0; i < NUM_SPELLS; ++i) {
        if (a->known & (1 << i)) {
            x = say(x, PG_ROW(SPELLS_R),
                    a->ready & (1 << i) ? COLOR_WHITE : COLOR_GRAY1,
                    spell_names[i]);
            x = (x + 4 + 7) & ~7;
        }
    }
}

static const char s_party[] = "The party";

/* Member `who`'s page: who they are, what they carry, the party's own, and
   the keys. */
static void page(unsigned char who)
{
    const Actor *a = &party[who];
    unsigned char y;
    char *p;

    heading(s_party);
    if (party_count > 1) {
        line[0] = '1' + who;
        strcpy(line + 1, " of ");
        line[5] = '0' + party_count;
        line[6] = '\0';
        say(AT(34), PG_ROW(1), COLOR_GRAY2, line);
    }
    say(AT(1), PG_ROW(4), COLOR_WHITE, a->name);
    say(AT(INFO_COL), PG_ROW(4), COLOR_LIGHTBLUE, class_names[a->cls]);
    pronouns(who);
    p = add(line, "HP ");
    p = addn(p, a->hp);
    p = add(p, "/");
    p = addn(p, a->hp_max);
    if (a->mp_max) {
        p = add(p, "   MP ");
        p = addn(p, a->mp);
        p = add(p, "/");
        addn(p, a->mp_max);
    }
    say(AT(INFO_COL), PG_ROW(6), COLOR_GRAY3, line);

    y = PG_ROW(ARMS_R);
    say(AT(1), y, COLOR_CYAN, weapon_names[a->weapon]);
    if (a->bow) {
        y += PG_PITCH;
        say(AT(1), y, COLOR_CYAN, bow_names[a->bow]);
    }
    say(AT(1), y + PG_PITCH, COLOR_CYAN, armour_names[a->armour]);
    if (a->cls == CL_WIZARD) {
        spells(who);
    }

    p = add(line, "Level ");
    p = addn(p, party_level);
    p = add(p, "   Exp ");
    p = addn(p, party_xp);
    p = add(p, "   Gold ");
    addn(p, gold);
    say(AT(1), PG_ROW(TOTALS_R), COLOR_WHITE, line);
    p = add(line, "Draughts ");
    p = addn(p, potions);
    p = add(p, "   Arrows ");
    p = addn(p, arrows);
    p = add(p, "   Food ");
    addn(p, G->food);
    say(AT(1), PG_ROW(TOTALS_R) + PG_PITCH, COLOR_WHITE, line);

    if (party_count > 1) {
        small(1, HINT_R, COLOR_GRAY2, "Cursor left, right  the others");
        if (!OW_ASIDE) {
            small(1, HINT_R + 1, COLOR_GRAY2, party_count > 2
                  ? "1-3  Change places" : "1 2  Change places");
        }
    }
    small(1, HINT_R + 2, COLOR_GRAY2, "T  Tunic colour     P  Pronouns");
    small(1, HINT_R + 3, COLOR_GRAY2, "M  Treasure maps");
    if (known(who) > 1 && !OW_ASIDE) {
        small(18, HINT_R + 3, COLOR_GRAY2, "S  Prepare spells");
    }
    small(1, HINT_R + 4, COLOR_GRAY2,
          OW_ASIDE ? "RUN/STOP  Back to the fight"
                   : "RUN/STOP  Back to the game");
}

/* Which of wizard `who`'s spells are prepared, changed a key at a time over
   the foot of their page: a number turns one on, while there is a slot for
   it, or off, all but the last one ready; RETURN or RUN/STOP is done. */
static void prepare(unsigned char who)
{
    Actor *a = &party[who];
    unsigned char i, n, key = 0, bit;
    char *p;

    for (;;) {
        pg_y = PG_ROW(TOTALS_R) - 2;
        pg_clear(25 - TOTALS_R);
        /* "Zed: 1 of 2 ready": room for as many as the slots, or as are
           known if fewer. */
        n = spell_slots();
        i = known(who);
        if (i < n) {
            n = i;
        }
        p = add(line, a->name);
        p = add(p, ": ");
        p = addn(p, spells_ready(who));
        p = add(p, " of ");
        p = addn(p, n);
        add(p, " ready");
        say(AT(1), PG_ROW(TOTALS_R), COLOR_YELLOW, line);
        n = 0;
        for (i = 0; i < NUM_SPELLS; ++i) {
            if (a->known & (1 << i)) {
                p = addn(line, i + 1);
                p = add(p, " ");
                add(p, spell_names[i]);
                say(AT(1 + (n % 3) * 10), PG_ROW(TOTALS_R + 2 + (n / 3) * 2),
                    a->ready & (1 << i) ? COLOR_WHITE : COLOR_GRAY1, line);
                ++n;
            }
        }
        if (key == 0xFF) {      /* the last one ready, refused */
            small(1, HINT_R + 3, COLOR_LIGHTRED, "One must stay ready.");
        } else {
            small(1, HINT_R + 3, COLOR_GRAY2,
                  "Number to change, RETURN when done");
        }

        key = fig_key(who);
        if (key == KEY_RETURN || key == K_STOP) {
            return;
        }
        i = key - '1';
        if (i >= NUM_SPELLS) {
            continue;
        }
        bit = 1 << i;
        if (!(a->known & bit)) {
            continue;
        }
        if (a->ready & bit) {
            if (a->ready == bit) {
                key = 0xFF;
                continue;
            }
            a->ready &= ~bit;
        } else if (spells_ready(who) < spell_slots()) {
            a->ready |= bit;
        }
        spells(who);
    }
}

/* --- the maps carried ----------------------------------------------------- */

static const char *const compass[4] = { "north", "east", "south", "west" };

/* A made town's name: town_gen.c's town_gen_name() for land l, which would
   bring the town generator with it. */
static const char *const towns[TOWN_COUNT] = TOWN_NAMES;

/* Land l's place nearest (x, y), by the longer way across or down, and
   its square; and its name. Home's are Millford, the castle, the Hollow
   Crown, Maldrath's lair and a town (isle.h's order); a continent's its
   story place and a town. */
static unsigned char near_x, near_y;

static const char *nearest(unsigned char l, unsigned char x, unsigned char y)
{
    unsigned char i, n, d, dx, dy, px, py, best = 255, at = 0;

    n = l == ISLE_HOME ? OW_PLACES : 2;
    for (i = 0; i < n; ++i) {
        px = l == ISLE_HOME ? OW->home_fx[i] : OW->ipx[l][i];
        py = l == ISLE_HOME ? OW->home_fy[i] : OW->ipy[l][i];
        dx = px > x ? px - x : x - px;
        dy = py > y ? py - y : y - py;
        d = dx > dy ? dx : dy;
        if (d < best) {
            best = d;
            at = i;
            near_x = px;
            near_y = py;
        }
    }
    if (l == ISLE_HOME) {
        switch (at) {
        case 0: return town_names[TOWN_MILLFORD];
        case 1: return town_names[TOWN_CASTLE];
        case 2: return "the Hollow Crown";
        case 3: return "Maldrath's lair";
        }
    } else if (!at) {
        d = OW->slot[l];        /* which story place (slot.c) */
        if (d & 1) {
            return d >> 1 ? "Blackpit" : "the Drowned Stair";
        }
        return town_names[TOWN_WARDLOW + (d >> 1)];
    }
    return towns[(lore_seed + TOWN_STRIDE * l) & (TOWN_COUNT - 1)];
}

/* " 18 leagues west" and the like, onto the end of tmap_text; `more`
   leaves out "leagues" after the first. */
static void leg(unsigned char from, unsigned char to, unsigned char neg,
                unsigned char pos, unsigned char more)
{
    unsigned char n = to < from ? from - to : to - from;
    char *p = tmap_text + strlen(tmap_text);

    if (!n) {
        return;
    }
    if (p != tmap_text) {
        p = add(p, ", ");
    }
    p = addn(p, n);
    if (!more) {
        p = add(p, n == 1 ? " league" : " leagues");
    }
    p = add(p, " ");
    add(p, compass[to < from ? neg : pos]);
}

/* Each map: its land in the small letters, then the way there from the
   nearest place, on two lines if it is too wide for one (the Drowned
   Stair's can be): four rows, or five, and four maps fit. */
static void maps(void)
{
    unsigned char i, r = MAPS_R, l, x, y;
    unsigned int t;
    const char *name;
    char *of;

    fig_off();
    heading("Treasure maps");
    for (i = 0; i < OWG_MAPS; ++i) {
        t = G->tmap[i];
        if (!t) {
            continue;
        }
        l = OWG_TMAP_LAND(t);
        x = OWG_TMAP_X(t);
        y = OWG_TMAP_Y(t);
        if (l == ISLE_HOME) {
            strcpy(line, "Keldmarch");
        } else {
            add(add(line, "Over the "), compass[l]);
            strcat(line, " sea");
        }
        small(1, r, COLOR_LIGHTBLUE, line);
        tmap_text[0] = '\0';
        name = nearest(l, x, y);
        leg(near_x, x, 3, 1, 0);
        leg(near_y, y, 0, 2, tmap_text[0] != '\0');
        strcat(tmap_text, " of ");
        strcat(tmap_text, name);
        if (pg_measure(tmap_text) <= WIDE) {
            say(AT(1), MAP_Y(r), COLOR_WHITE, tmap_text);
            r += 4;
        } else {
            of = strstr(tmap_text, " of ");
            *of = '\0';
            say(AT(1), MAP_Y(r), COLOR_WHITE, tmap_text);
            say(AT(1), MAP_Y(r) + PG_PITCH, COLOR_WHITE, of + 1);
            *of = ' ';
            r += 5;
        }
    }
    if (r == MAPS_R) {
        say(AT(1), PG_ROW(MAPS_R), COLOR_WHITE, "You carry no treasure maps.");
    }
    small(1, 24, COLOR_GRAY2, "Stand on the spot and press L");
    cgetc();
}

/* --- the screen ----------------------------------------------------------- */

void ow_party_look(void)
{
    unsigned char who = 0, key, k;

    for (;;) {
        page(who);
        fig_show(who, FIG_COL, FIG_ROW);
        for (;;) {
            PROBE_STAGE = 5;    /* (the tests': it waits for a key, */
            key = fig_key(who);
            PROBE_STAGE = 2;    /* and has it) */
            k = key & 0x7F;
            if (k == 'p') {
                ACT_SET_PRON(party[who], pron_next[ACT_PRON(party[who])]);
                pronouns(who);
            } else if (k == 't') {
                fig_step(who, 0, key & 0x80);
            } else if (key == K_STOP || key == K_CRSR_RIGHT
                       || key == K_CRSR_LEFT || k == 'm') {
                break;
            } else if (OW_ASIDE) {
                /* (in a fight: no S, nor 1-3) */
            } else if (k == 's') {
                if (known(who) > 1) {
                    break;
                }
            } else if ((unsigned char)(key - '1') < party_count) {
                break;
            }
        }
        if (key == K_STOP) {
            break;
        }
        if (k == 'm') {
            maps();
        } else if (key == K_CRSR_RIGHT) {
            who = who + 1 == party_count ? 0 : who + 1;
        } else if (key == K_CRSR_LEFT) {
            who = who ? who - 1 : party_count - 1;
        } else if (k == 's') {
            prepare(who);
        } else {
            key -= '1';                 /* the place they are put in */
            fig_swap(who, key);
            who = key;
        }
    }
    fig_off();
}
