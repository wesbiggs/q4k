/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * Quest for the King -- the open world's party, made.
 *
 * F1 on the splash screen is a new game: the bootstrap builds the world and
 * then loads OWINTRO (src/owintro.c), which tells the story and loads
 * OWPARTY (src/owparty.c) over itself with OWB_NEW, which calls this. It
 * shows who answered the king's letter:
 * a warrior, an archer and a wizard, each with a name picked from the title
 * screen's list. 1-3 opens one's page, with their figure (q4k/owfig.h), to
 * change their class, name, pronouns, skin or clothes, put them in another
 * place, or send them home; A adds
 * another while there are fewer than three; RETURN begins. The new game
 * goes into the game block (q4k/owgame.h), at Millford's gate, and from
 * there into OW-SAVE on the disk, so that F3 at the title starts it again;
 * the engine is loaded over it after, so nothing of this stays in memory.
 *
 * OWB_QUICK, the tests' start (screendump.py --splash quick), makes a lone
 * warrior called Alaric without asking, with the keys to every dungeon and
 * the three stones (so every ship sails), on the overworld outside Millford:
 * where the prototype always began, with nothing shut.
 *
 * The pages are a bitmap (q4k/pgtext.h, src/ow/partytext.s), so that their
 * words are in the intro's font, 12 pixels high: each line in character
 * rows of its own where its colour changes (PG_ROW), lines of one colour
 * PG_PITCH apart. The title is on the left, as the party screen's (I) is.
 * Every command is in the game's own letters, a row each, as the help
 * screen (owtown's ?) has them: the key white and what it does light grey
 * (cmds()). owparty opens the bitmap before this and closes it after.
 */

#include <c64.h>
#include <cbm.h>
#include <conio.h>
#include <peekpoke.h>
#include <stdlib.h>
#include <string.h>

#include <q4k/actor.h>
#include <q4k/game.h>
#include <q4k/ow.h>
#include <q4k/owfig.h>
#include <q4k/owgame.h>
#include <q4k/pgtext.h>
#include <q4k/probe.h>
#include <q4k/tiles.h>
#include <q4k/town_data.h>

#define AT(col)   ((col) * 8)  /* a cell's left, in pixels */
#define ROSTER_R  6             /* the party's rows: four each */
#define NAME_COL  3             /* on them: the name, */
#define NAME_PX  64             /* as wide as a name may be, */
#define CLASS_COL 12            /* the class, */
#define HP_COL   20             /* the numbers */
#define KEYS_R   22             /* the keys under them, rows 22-24 */
#define MENU_R   13             /* a member's page: what may be changed, */
#define HINT_R   22             /* and the other keys, rows 22-24 */
#define FIG_COL  29             /* a member's figure, on their own page */
#define FIG_ROW   5

#define KEY_RETURN 0x0D
#define KEY_DEL    0x14

/* The party's names, picked for them: the title screen's. */
static const char *const names[] = {
    "Aldwin",  "Bramwell", "Caelan",  "Doran",   "Elowen",
    "Faelan",  "Gareth",   "Halvard", "Isolde",  "Jorund",
    "Kestrel", "Lirael",   "Maelis",  "Neriah",  "Orrin",
    "Perrin",  "Quenby",   "Rowena",  "Sigrun",  "Talwyn",
    "Ulric",   "Vesper",   "Wystan",  "Zephyr",
};
#define NUM_NAMES (sizeof(names) / sizeof(names[0]))

/* ... and the pronouns each name comes with (PRON_*, actor.h), which the
   page's P changes: the old forms of the names, he or she, and they for
   the ones that are words or are either. */
#define T PRON_THEY
#define M PRON_HE
#define F PRON_SHE
static const unsigned char name_pron[NUM_NAMES] = {
    M, M, M, M, F,              /* Aldwin .. Elowen   */
    M, M, M, F, M,              /* Faelan .. Jorund   */
    T, F, F, F, M,              /* Kestrel .. Orrin   */
    M, F, F, F, T,              /* Perrin .. Talwyn   */
    M, T, M, T,                 /* Ulric .. Zephyr    */
};
#undef T
#undef M
#undef F

/* A member's pronouns in a sentence: object and possessive. */
static const char *const p_obj[4]  = { "them", "him", "her", "it" };
static const char *const p_poss[4] = { "Their", "His", "Her", "Its" };
/* P steps them on: he/him, she/her, they/them, it, and round again (as
   the party screen, the engine's I, does: src/lib/ow_plook.c). */
static const unsigned char pron_next[4] = {
    PRON_IT, PRON_SHE, PRON_THEY, PRON_HE       /* after they, he, she, it */
};

static char entry[NAME_LEN + 1];        /* (and the cursor) */
static unsigned char picked;    /* the pronouns of the name pick_name() took */
static char line[41];           /* a line put together */

static unsigned char tunic(const char *name);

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

/* Commands in the game's own letters, as the help screen (owtown's ?)
   has them: the key white and what it does light grey, '_' going from one
   to the other. `n` lines from character row `r`, one a row: their keys
   at the left, and the words after them in a column a little past the
   widest key, so a list of them lines up (a list of one goes on after its
   key), and no further left than the page's lists before (cmd_col, which
   heading() clears: one column to a page). A second key on a line, and its words, follow on from what came
   before, a space apart; a line that starts with '_' is words alone, at
   the left. The rows are empty already. */
static char run[41];            /* a piece of a line, key or words */
static unsigned int cmd_col;    /* the page's column of words so far */

/* The piece of t up to '_' or its end, at pg_x on pg_y's row: the x after
   it. */
static unsigned int piece(const char *t)
{
    unsigned char n = 0;

    while (*t && *t != '_') {
        run[n++] = *t++;
    }
    run[n] = '\0';
    return pg_small(run);
}

static void cmds(unsigned char r, unsigned char n, const char *const *s)
{
    unsigned char i, ink;
    unsigned int x, col = 0;
    const char *t;

    pg_ink = COLOR_WHITE;
    for (i = 0; i < n; ++i) {   /* the keys */
        if (s[i][0] != '_') {
            pg_x = AT(1);
            pg_y = (r + i) * 8;
            x = piece(s[i]);
            if (x > col) {
                col = x;
            }
        }
    }
    col = (col + 10) & ~7;      /* (a cell of its own: the colours) */
    if (col < cmd_col) {
        col = cmd_col;
    }
    cmd_col = col;
    for (i = 0; i < n; ++i) {   /* what they do, and any keys after */
        t = s[i];
        x = *t == '_' ? AT(1) : col;
        ink = COLOR_GRAY3;
        while ((t = strchr(t, '_')) != 0) {
            while (*++t == ' ') {
            }
            pg_x   = x;
            pg_y   = (r + i) * 8;
            pg_ink = ink;
            x = (piece(t) + 10) & ~7;
            ink ^= COLOR_WHITE ^ COLOR_GRAY3;
        }
    }
}

/* v (0-99) on the end of line[]. */
static void num(unsigned char v)
{
    char *e = line + strlen(line);

    if (v > 9) {
        *e++ = '0' + v / 10;
    }
    *e++ = '0' + v % 10;
    *e = '\0';
}

/* A key, and the time the player took, stirred into rand(). */
static unsigned int spins;

static unsigned char timed_key(void)
{
    while (!kbhit()) {
        ++spins;
    }
    srand(spins ^ (CIA1.ta_lo | (CIA1.ta_hi << 8)));
    return cgetc();
}

/* The title, a rule under it, and nothing else. */
static const char title[] = "Quest for the King";

static void heading(void)
{
    pg_cls();
    cmd_col = 0;
    say(AT(1), PG_ROW(1), COLOR_YELLOW, title);
    pg_y   = 3 * 8 + 4;
    pg_ink = COLOR_GRAY1;
    pg_rule();
}

/* Member `who` called by a name nobody else in the party has, into
   entry[]. */
static void pick_name(unsigned char who)
{
    unsigned char i = (unsigned char)(rand() % NUM_NAMES), n;

    for (n = 0; n < party_count; ) {
        if (n == who || strcmp(party[n].name, names[i])) {
            ++n;
        } else {
            i = (i + 1) % NUM_NAMES;
            n = 0;
        }
    }
    strcpy(entry, names[i]);
    picked = name_pron[i];
}

/* Member `who` made a level-1 `cls` called entry[], with the pronouns of
   the name picked and the colours it gives them (the page changes both). */
static void make(unsigned char who, unsigned char cls)
{
    party_make(who, entry, cls);
    ACT_SET_PRON(party[who], picked);
    G->tunic[who] = tunic(entry);
}

/* `pre`, member `who`'s pronoun from `table`, and `post`, in line[]. */
static const char *pron_line(const char *pre, const char *const *table,
                             unsigned char who, const char *post)
{
    strcpy(line, pre);
    strcat(line, table[ACT_PRON(party[who])]);
    strcat(line, post);
    return line;
}

/* A name into entry[], starting from member `who`'s: typed over (DEL
   takes a letter back), or RETURN with none for one picked. */
static void read_name(unsigned char who)
{
    unsigned char n, key;
    const char *k[1];

    strcpy(entry, party[who].name);
    n = (unsigned char)strlen(entry);
    pg_y = MENU_R * 8;                  /* the page's keys make way */
    pg_clear(25 - MENU_R);
    say(AT(1), PG_ROW(MENU_R), COLOR_YELLOW,
        pron_line("", p_poss, who, " name?"));
    k[0] = "RETURN_ alone picks one";
    cmds(HINT_R + 2, 1, k);
    for (;;) {
        entry[n] = 0x7F;                /* the font's cursor */
        entry[n + 1] = '\0';
        pg_x   = AT(1);
        pg_y   = PG_ROW(MENU_R + 2);
        pg_ink = COLOR_WHITE;
        pg_w   = 20;                    /* over what was there */
        pg_say(entry);
        entry[n] = '\0';

        key = timed_key();
        if (key == KEY_RETURN) {
            if (!n) {
                pick_name(who);
            }
            return;
        }
        if (key == KEY_DEL) {
            if (n) {
                --n;
            }
            continue;
        }
        /* PETSCII as typed: $41-$5A unshifted, $C1-$DA shifted. */
        if (key < 0x20 || (key > 0x3F && key < 0x41)
            || (key > 0x5A && key < 0xC1) || key > 0xDA) {
            continue;
        }
        /* (Not if the font has no letter for it, or it would be wider
           than the party's page has room for.) */
        line[0] = (char)key;
        line[1] = '\0';
        if (n < NAME_LEN - 1 && pg_measure(line) > 1) {
            entry[n] = (char)key;
            entry[n + 1] = '\0';
            if (pg_measure(entry) <= NAME_PX) {
                ++n;
            }
        }
    }
}

/* A label and a number of 0-99 at x, y, in `ink`. */
static void stat(unsigned int x, unsigned char y, unsigned char ink,
                 const char *s, unsigned char v)
{
    strcpy(line, s);
    num(v);
    say(x, y, ink, line);
}

/* Member `who`'s health and a wizard's magic, at cell `col`. */
static void numbers(unsigned char who, unsigned char col, unsigned char y)
{
    stat(AT(col), y, COLOR_GRAY3, "HP ", party[who].hp_max);
    if (party[who].mp_max) {
        stat(AT(col + 6), y, COLOR_GRAY3, "MP ", party[who].mp_max);
    }
}

/* Member `who`'s own page: who they are, their figure, and one key for
   each thing about them that may be changed; the cursor keys go through
   the others, 1-3 puts them in that place, and RETURN goes back to the
   party. */
static const char *const s_change[] = {
    "C_ Class", "N_ Name", "P_ Pronouns", "S_ Skin colour", "T_ Tunic colour"
};

static void edit(unsigned char who)
{
    unsigned char key, k, i;
    const char *keys[6];

    for (;;) {
        heading();
        if (party_count > 1) {
            line[0] = '1' + who;
            strcpy(line + 1, " of ");
            line[5] = '0' + party_count;
            line[6] = '\0';
            say(AT(34), PG_ROW(1), COLOR_GRAY2, line);
        }
        say(AT(1), PG_ROW(4), COLOR_WHITE, party[who].name);
        say(AT(1), PG_ROW(6), COLOR_LIGHTBLUE, class_names[party[who].cls]);
        say(AT(1), PG_ROW(8), COLOR_GRAY3, pron_names[ACT_PRON(party[who])]);
        numbers(who, 1, PG_ROW(8) + PG_PITCH);
        i = 0;                  /* (the foot's first: its column is */
        if (party_count > 1) {  /* RETURN's, which the list takes) */
            keys[0] = "Cursor left, right_ the others";
            cmds(HINT_R, 1, keys);
            cmd_col = 0;        /* (that one goes on after its key) */
            keys[0] = party_count > 2 ? "1-3_ Change places"
                                      : "1 2_ Change places";
            i = 1;
        }
        keys[i] = "RETURN_ Back to the party";
        cmds(HINT_R + 3 - (i + 1), i + 1, keys);
        memcpy(keys, s_change, sizeof s_change);
        i = sizeof s_change / sizeof s_change[0];
        if (party_count > 1) {
            keys[i++] = pron_line("DEL_ Send ", p_obj, who, " home");
        }
        cmds(MENU_R, i, keys);
        fig_show(who, FIG_COL, FIG_ROW);

        key = fig_key(who);
        k = key & 0x7F;
        if (key == KEY_RETURN) {
            fig_off();
            return;
        } else if (key == K_CRSR_RIGHT) {
            who = who + 1 == party_count ? 0 : who + 1;
        } else if (key == K_CRSR_LEFT) {
            who = who ? who - 1 : party_count - 1;
        } else if ((unsigned char)(key - '1') < party_count) {
            key -= '1';                         /* another place */
            fig_swap(who, key);
            who = key;
        } else if (key == KEY_DEL) {            /* sent home */
            if (party_count > 1) {
                fig_off();
                for (i = who; i + 1 < party_count; ++i) {
                    party[i] = party[i + 1];
                    G->tunic[i] = G->tunic[i + 1];
                }
                memset(&party[i], 0, sizeof party[i]);
                --party_count;
                return;
            }
        } else if (k == 'c') {                  /* the next class */
            strcpy(entry, party[who].name);
            picked = ACT_PRON(party[who]);
            i = G->tunic[who];
            key = party[who].cls + 1;
            make(who, key == NUM_CLASSES ? 0 : key);
            G->tunic[who] = i;                  /* (as they were dressed) */
        } else if (k == 'n') {                  /* a name, and only that */
            read_name(who);
            strcpy(party[who].name, entry);
        } else if (k == 'p') {                  /* the next pronouns */
            ACT_SET_PRON(party[who], pron_next[ACT_PRON(party[who])]);
        } else if (k == 's' || k == 't') {      /* a colour (SHIFT: back) */
            fig_step(who, k == 's', key & 0x80);
        }
    }
}

/* The party the letter found: a warrior, an archer and a wizard, named for
   them, to change, send home or add to before the road to Millford. The
   story was told before this was loaded (owintro), and the keys typed since
   are this screen's. */
static void make_party(void)
{
    unsigned char i, key, y;
    const char *keys[3];

    /* The names picked for them, from how long the intro was watched: the
       KERNAL's clock, which its interrupt and the loads kept counting. */
    srand((PEEK(0xA2) | (PEEK(0xA1) << 8)) ^ (CIA1.ta_lo | (CIA1.ta_hi << 8)));
    VIC.ctrl1 |= 0x10;          /* the screen on: the loader left it off */
    probe_stage(1);

    party_count = 0;
    for (i = 0; i < MAX_MADE; ++i) {
        pick_name(i);
        make(i, i);             /* CL_WARRIOR, CL_ARCHER, CL_WIZARD */
    }

    for (;;) {
        heading();
        say(AT(1), PG_ROW(ROSTER_R - 2), COLOR_LIGHTGREEN,
            "These answered the king's letter:");
        for (i = 0; i < party_count; ++i) {
            y = PG_ROW(ROSTER_R + 4 * i);
            line[0] = '1' + i;
            line[1] = '\0';
            say(AT(1), y, COLOR_YELLOW, line);
            say(AT(NAME_COL), y, COLOR_WHITE, party[i].name);
            say(AT(CLASS_COL), y, COLOR_LIGHTBLUE, class_names[party[i].cls]);
            numbers(i, HP_COL, y);
            say(AT(NAME_COL), y + 16, COLOR_GRAY2,
                pron_names[ACT_PRON(party[i])]);
        }
        if (party_count > 1) {
            strcpy(line, "1-");
            num(party_count);
            strcat(line, "_ Change one");
            keys[0] = line;
        } else {
            keys[0] = pron_line("1_ Change ", p_obj, 0, "");
        }
        i = 1;
        if (party_count < MAX_MADE) {
            keys[i++] = "A_ Add another";
        }
        keys[i++] = "RETURN_ Begin the adventure";
        cmds(KEYS_R + 3 - i, i, keys);

        key = timed_key();
        if (key == KEY_RETURN) {
            break;
        }
        if ((key & 0x7F) == 'a' && party_count < MAX_MADE) {
            /* Whoever is missing from the three, or a warrior. */
            for (key = 0; key < NUM_CLASSES; ++key) {
                for (i = 0; i < party_count && party[i].cls != key; ++i) {
                }
                if (i == party_count) {
                    break;
                }
            }
            i = party_count;
            pick_name(i);
            make(i, key < NUM_CLASSES ? key : CL_WARRIOR);
            edit(i);
            continue;
        }
        key -= 0x31;
        if (key < party_count) {
            edit(key);
        }
    }
    heading();
    say(AT(1), PG_ROW(5), COLOR_YELLOW, "Then to Millford...");
}

/* A member's colours from their name, as the game's sprite.c's tunic_of()
   picks the clothes: the same name always gets the same ones, clothes never
   black or white, and skin light red or brown, even odds, and never the
   clothes' (tools/mkowsave.py and src/owarena.c have it too). The high four
   bits are the skin, the low the clothes (OWG_SKIN, OWG_DRESS). The party
   screen changes them. */
static unsigned char tunic(const char *name)
{
    unsigned char h = 0, c, k;

    while (*name) {
        h = (unsigned char)((h << 1) | (h >> 7)) ^ *name++;
    }
    c = (unsigned char)(2 + h % 14);
    k = h & 0x10 ? COLOR_BROWN : COLOR_LIGHTRED;
    if (c == k) {
        ++c;                    /* (9 or 10: 10 or 11) */
    }
    return (unsigned char)((k << 4) | c);
}

/* The new game into OW-SAVE, over the one the disk came with, as the
   engine's F1 does (src/ow/engine.c's save_game()): the drive will not
   overwrite, so the old one is scratched first, the command spelled in
   bytes (cc65 would shift a literal's letters). The border is light blue
   while the drive works; if it would not, the screen says so and waits
   for a key, and the game starts all the same. */
static const char scratch_save[] = {
    0x53, 0x30, 0x3A,                           /* S0:      */
    0x4F, 0x57, 0x2D, 0x53, 0x41, 0x56, 0x45,   /* OW-SAVE  */
    0
};

static void save_new(void)
{
    unsigned char ok = 0, st[2];

    POKEW(0x0283, 0xCF00);      /* MEMSIZ past the game block */
    VIC.bordercolor = COLOR_LIGHTBLUE;
    if (cbm_open(15, 8, 15, scratch_save) == 0) {
        cbm_read(15, st, 2);            /* (no save yet is fine) */
        ok = cbm_save(scratch_save + 3, 8, G, OWG_SIZE) == 0;
        st[0] = 0;
        cbm_read(15, st, 2);
        ok &= st[0] == 0x30 && st[1] == 0x30;
        cbm_close(15);
    }
    VIC.bordercolor = COLOR_BLACK;
    if (!ok) {
        say(AT(1), PG_ROW(8), COLOR_LIGHTRED, "The game could not be saved.");
        {
            static const char *const any[] = { "_Press any key" };
            cmds(11, 1, any);
        }
        cgetc();
    }
}

void ow_new_game(unsigned char quick)
{
    unsigned char i;

    /* The game as game.c's game_init() starts it. */
    lore_seed   = G->seed;
    gold        = 9;
    arrows      = 0;
    items       = 0;
    quest_stage = Q_START;
    game_turn   = 0;
    memset(looted, 0, sizeof looted);
    party_init();               /* Alaric, a warrior, alone */
    if (quick) {
        /* Everything open but the last of it: every dungeon's key, the
           king's ship, Dragonbane unmade. */
        quest_stage = Q_HEART;
        items = IT_SIGIL | IT_TIDAL | IT_ASHEN | IT_EMBER | IT_TEAR | IT_HEART
              | IT_SHIP;
        G->quiet = OWG_CALM;    /* and nothing wanders out at a test */
    } else {
        make_party();
        G->area  = AREA_TOWN;   /* at Millford's gate (the bootstrap */
        G->place = TOWN_MILLFORD;   /* left wx, wy on Millford) */
        G->x     = OWG_GATE;
        G->quiet = 0;
    }
    potions = party_count;      /* a draught for each who answered */
    owg_out();
    for (i = party_count; i < MAX_PARTY; ++i) {
        G->tunic[i] = 0;
    }
    if (quick) {
        G->tunic[0] = tunic(party[0].name);
    }
    G->foe_made = 0;
    G->fled     = 0;
    memset(G->tmap, 0, sizeof G->tmap);     /* no treasure maps */
    G->food     = OWG_FOOD_START;
    G->meal     = 0;
    G->magic    = OWG_MAGIC;
    if (!quick) {
        save_new();
    }
}
