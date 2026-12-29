/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * The open world's fights: the multicolour fight module (q4k/fight.h,
 * src/fight/), called from owtown (src/owtown.c) when the engine asks for
 * one (OWB_FIGHT).
 *
 * What turns up is the game's choice (battle.c's battle_wander(): the
 * party's level, a dungeon's depth, and over the sea a quarter of the time
 * the land's own), on the field for the ground it happened on; a keeper
 * is fought in a dungeon room and Maldrath in its lair, with no gap in the
 * sides; the dead, when L wakes them, as battle_undead() has them. A
 * placed fight (q4k/ow.h's OW_PLACED: owdeep's keeper) is fought on the
 * squares where the party met it, which owdeep leaves under the KERNAL:
 * their rock written over f.floor before the module is loaded
 * (placed_field()), everyone's square into the module after
 * (FIGHT_PLACE), and as many foes as stood there. The pay, the levels, the stones and waking in Millford are the
 * game's too (battle.c's award(), q4k.c's keeper_beaten() and died()).
 *
 * The module is loaded at $5400 and its field and sprites below it, over
 * owtown's own code and constants up there (cfg/c64-owtown.cfg's HIGH): so
 * everything that runs after the module is here, in CODE, which is below
 * $3800, and reads nothing of HIGH's. What the fight needs of the bestiary
 * (HIGH too) is copied out before the module is loaded.
 *
 * I or ? in the fight sets it aside (q4k/fight.h's FH_ASIDE): what it needs
 * to carry on, and what is needed here after it (the kind of fight, the
 * monster), is kept under the KERNAL (q4k/ow.h's OW_ASIDE) while owparty
 * shows the party, or owtown again the help, and both come back here
 * (OWB_FIGHT, with OW_ASIDE set), where the module is loaded again and
 * the fight carried on where it was, the party as the screen left it.
 */

#include <cbm.h>
#include <conio.h>
#include <c64.h>
#include <stdlib.h>
#include <string.h>

#include <q4k/actor.h>
#include <q4k/battle.h>
#include <q4k/fight.h>
#include <q4k/game.h>
#include <q4k/isle.h>
#include <q4k/isles.h>
#include <q4k/music_map.h>
#include <q4k/ow.h>
#include <q4k/owgame.h>
#include <q4k/probe.h>
#include <q4k/shop.h>
#include <q4k/sprite.h>
#include <q4k/tiles.h>
#include <q4k/town_data.h>

/* The monster, out of the bestiary before the module is loaded over it. */
static Monster foe;
static char foe_name[FIGHT_NAME];
static unsigned char foes;
#define placed OW_PLACED  /* FH_PLACED: a placed fight (ow.h's OW_PLACED) */

/* battle.c's: the experience each level wants, and what a level gives. */
static const unsigned int level_at[] = {
    0, 20, 50, 100, 200, 400, 700, 1200, 1800, 2500,
};
#define MAX_LEVEL (sizeof(level_at) / sizeof(level_at[0]))
static const unsigned char hp_base[NUM_CLASSES] = { 22, 18, 16 };
static const unsigned char hp_step[NUM_CLASSES] = {  7,  5,  5 };

static const unsigned char boss_stage[NUM_DUNGEONS] = {
    Q_EMBER, Q_TEAR, Q_HEART,
};
static const unsigned char prize[NUM_DUNGEONS] = {
    IT_EMBER, IT_TEAR, IT_HEART,
};
static const char *const prize_names[NUM_DUNGEONS] = {
    "the Emberstone", "the Silver Tear", "the Dragon's Heart",
};

/* The choosing runs before the module is loaded, so it can be up in
   HIGH with the bestiary: MAIN is full. */
#pragma code-name (push, "HICODE")

static void pick(const Monster *m, unsigned char n)
{
    const char *name = m->name;

    foe = *m;
    if (strlen(name) >= FIGHT_NAME) {
        name += 4;              /* "The Drowned King": too long with "The " */
    }
    strcpy(foe_name, name);
    foes = n;
}

/* battle_wander(), as far as choosing goes: or, for a dungeon's monster
   (`kind` not NONE), the kind it was placed as (owgame.h's OWG_FOE_KIND),
   with its numbers rolled now. */
#define NONE 0xFF

static void pick_wanderer(unsigned char in_dungeon, unsigned char kind)
{
    unsigned char top, i, most, lvl, s;

    /* A sea cave's are for the level the party found it at, as its tier is
       (q4k/isles.h); anywhere else for theirs, and the land's. */
    lvl = isl_level();
    s = lvl ? ISL_TIER(lvl) : land == ISLE_HOME ? 0 : 1 + slot_of(land);
    if (!lvl) {
        lvl = party_level;
    }
    if (kind == NONE ? land != ISLE_HOME && !(rand() & 3)
                     : kind >= OWG_NATIVE) {
        pick(&natives[kind == NONE ? OW->ibiome[land] * 2 + (rand() & 1)
                                   : kind - OWG_NATIVE],
             1 + (rand() & 1));
        for (; s > 1; --s) {
            foe.hp   += 10;
            foe.atk  += 3;
            foe.def  += 1;
            foe.xp   += 10;
            foe.gold += 8;
            if (foe.reach) {
                foe.shot += 3;
            }
        }
        return;
    }
    if (in_dungeon) {
        lvl += G->depth - 1;
    }
    if (kind == NONE) {
        for (top = 0; top < num_wanderers && wanderers[top].from <= lvl;
             ++top) {
        }
        i = (unsigned char)(rand() % top);
    } else {
        i = kind;
    }
    most = (lvl + party_count - 1) / wanderers[i].from;
    if (!most) {
        most = 1;               /* (placed before a level was lost: never) */
    } else if (most > MAX_FOES) {
        most = MAX_FOES;
    }
    pick(&wanderers[i].m, (unsigned char)(1 + rand() % most));
}

/* What comes up out of the deep sea at the king's ship (OWF_SEA): met
   nowhere else, chosen as the wanderers are, by the party's level, and
   fought on its deck by the seafight module, where they keep to the water.
   Their sprites by number, from FIGHT_SPR_SEA, since none has a glyph of
   the game's: a sea snake is the serpent in another colour. */
#pragma rodata-name (push, "HIDATA")
static const Wanderer sea_wanderers[] = {
    { 1, { "A sea snake",   8, 3, 1,  6,  6, T_MONSTER, COLOR_CYAN,   14, 1,
           3, 4, SHOT_WATER } },
    { 2, { "A killer eagle", 12, 5, 2, 10, 8, T_MONSTER, COLOR_YELLOW, 20, 1,
           0, 0, MF_FLY } },
    { 3, { "A giant crab", 16, 5, 4, 12, 12, T_MONSTER, COLOR_RED,     8, 1,
           4, 3, SHOT_WATER } },
    { 5, { "A sea serpent", 22, 7, 3, 20, 20, T_MONSTER, COLOR_GREEN, 12, 1,
           6, 4, SHOT_WATER } },
    { 7, { "A kraken",     40, 10, 5, 40, 40, T_MONSTER, COLOR_PURPLE, 8, 1,
           8, 3, SHOT_WATER } },
};
static const unsigned char sea_sprites[] = {
    FIGHT_SPR_SEA, FIGHT_SPR_SEA + 1, FIGHT_SPR_SEA + 2, FIGHT_SPR_SEA,
    FIGHT_SPR_SEA + 3,
};
#pragma rodata-name (pop)
#define SEA_KINDS (sizeof(sea_wanderers) / sizeof(sea_wanderers[0]))

static unsigned char sea_sprite;

static void __fastcall__ pick_sea(unsigned char which)
{
    unsigned char top, i, most;

    if (which < SEA_KINDS) {
        i = which;              /* (one that roamed up to the ship) */
    } else {
        for (top = 0;
             top < SEA_KINDS && sea_wanderers[top].from <= party_level;
             ++top) {
        }
        i = (unsigned char)(rand() % top);
    }
    most = (party_level + party_count - 1) / sea_wanderers[i].from;
    if (!most) {
        most = 1;
    } else if (most > 4) {
        most = 4;               /* (the water round a deck is not wide) */
    }
    pick(&sea_wanderers[i].m, (unsigned char)(1 + rand() % most));
    sea_sprite = sea_sprites[i];
}

/* A placed fight's field (q4k/ow.h's OW_PLACED, fight.h's FH_PLACED): the
   dungeon's floor (f.floor), loaded packed where the module unpacks it
   from, before the module is loaded (which leaves it be): unpacked, its
   squares made rock or floor as owdeep left them under the KERNAL
   (OW_WALLS_AT), and packed again, as it is, for the module to unpack
   the same. Up here with the choosing, which the module goes over. */
#define F_PACKED ((unsigned char *)0xC000)
#define F_SIZE   0x0C00

#pragma rodata-name (push, "HIDATA")
static const char placed_name[] = "f.floor";
#pragma rodata-name (pop)

#pragma bss-name (push, "HIDATA")       /* (its locals too: BSS is full) */
static void placed_field(void)
{
    unsigned char *src = F_PACKED, *dst = F_SCREEN;
    unsigned char n, x, y, i, b, c, fl;
    unsigned char w[OW_WALLS];

    while (!ow_cload(placed_name, 0)) {
        cputsxy(1, 12, "Put the disk back and press a key.");
        cgetc();
    }
    while (dst < F_SCREEN + F_SIZE) {   /* (fight.c's unpack()) */
        n = *src++;
        if (n < 128) {
            memcpy(dst, src, ++n);
            src += n;
        } else {
            n -= 125;
            memset(dst, *src++, n);
        }
        dst += n;
    }
    aside_get(w, (const void *)OW_WALLS_AT, OW_WALLS);
    dst = F_INFO + FI_GRID + F_GW + 2;  /* (square 0, 0) */
    i = 0;
    for (y = 0; y < FH; ++y) {
        for (x = 0; x < FW; ++x) {
            b = i >> 3;
            c = F_INFO[FI_FLOOR];
            fl = FF_OPEN;
            if (w[b] & (1 << (i & 7))) {
                c = F_INFO[FI_WALL];
                fl = FF_BLOCK;
            }
            dst[x] = c;
            F_INFO[FI_FLAGS + i] = fl;
            ++i;
        }
        dst += F_GW;
    }
    src = F_SCREEN;                     /* packed: runs of 128 as they are */
    dst = F_PACKED;
    for (n = 0; n < F_SIZE / 128; ++n) {
        *dst++ = 127;
        memcpy(dst, src, 128);
        dst += 128;
        src += 128;
    }
}
#pragma bss-name (pop)

#pragma code-name (pop)

/* The field for the ground, as the arena names them (tools/mkfields.py). */
static const char *field_of(unsigned char tile)
{
    switch (tile) {
    case T_FOREST: return "f.forest";
    case T_SWAMP:  return "f.swamp";
    case T_SHORE:  return "f.shore";
    case T_FLOOR:  return "f.floor";
    case T_LAIR:   return "f.lair";
    case T_DEEP:   return "f.deck";     /* the king's ship, at sea */
    }
    return "f.grass";
}

/* Whose sprites, by the glyph the game draws the monster as: the number
   of their file (FIGHT_SPR_*, as owarena.c's sprite_of()). */
static unsigned char sprite_of(unsigned char glyph)
{
    if (glyph >= T_RAT && glyph <= T_DRAGONTL) {
        return glyph - T_RAT + FIGHT_SPR_BASE;
    }
    return glyph == T_WASP ? FIGHT_SPR_WASP : FIGHT_SPR_KEEPER;
}

static void line(unsigned char y, unsigned char colour, const char *s)
{
    textcolor(colour);
    cputsxy(1, y, s);
}

static char num[8];

static void say_num(unsigned int n, const char *after)
{
    utoa(n, num, 10);
    cputs(num);
    cputs(after);
}

/* The pay for `foes` of them, and a level for every threshold crossed:
   everyone grows with it, mended, and a wizard's magic comes back. */
static unsigned char award(unsigned char y)
{
    unsigned int xp = foe.xp * foes, pay = foe.gold * foes;
    unsigned char i;
    Actor *a;

    party_xp += xp;
    GOLD_ADD(pay);
    gotoxy(1, y);
    textcolor(COLOR_WHITE);
    cputs("You gain ");
    say_num(xp, " experience and ");
    say_num(pay, " marks.");
    while (party_level < MAX_LEVEL && party_xp >= level_at[party_level]) {
        ++party_level;
        for (i = 0; i < party_count; ++i) {
            a = &party[i];
            a->hp_max = hp_base[a->cls] + hp_step[a->cls] * (party_level - 1);
            a->mp_max = a->cls == CL_WIZARD ? 6 + 3 * (party_level - 1) : 0;
            a->hp = a->hp_max;
            a->mp = a->mp_max;
        }
        gotoxy(1, ++y);
        textcolor(COLOR_LIGHTGREEN);
        cputs("The party reaches level ");
        say_num(party_level, ".");
    }
    return y + 2;
}

/* One fight won on the overworld in this many leaves a treasure map, as
   the game's treasure_drop() has it (the gear's odds are shop.c's
   gear_odds). Not constant, so that a test can pin it. */
unsigned char treasure_odds = 10;

/* What the foe left, if anything (OWS_*), for owtown's spoils
   (src/lib/ow_tmap.c), which it loads itself again for: the shop's code
   that hands gear out was up in HIGH, under the module. As the game's
   won() and gear_drop() have it: arms from what goes armed (goblins,
   bandits, skeletons and ogres, and whatever of the continents' own is
   drawn as one), and a map from anything beaten out on the land, while
   there is a hand free for it. */
static unsigned char spoils(unsigned char kind, unsigned char always)
{
    unsigned char s = 0, i;

    if (kind != OWF_KEEPER && kind != OWF_DRAGON
        && (foe.glyph == T_GOBLIN
            || (unsigned char)(foe.glyph - T_BANDIT) <= T_OGRE - T_BANDIT)
        && (always || !(rand() % gear_odds))) {
        s = OWS_GEAR;
    }
    if (G->area == AREA_HOME
        && (kind == OWF_WANDER || kind == OWF_UNDEAD || kind == OWF_ROAM)
        && (always || !(rand() % treasure_odds))) {
        for (i = 0; i < OWG_MAPS; ++i) {
            if (!G->tmap[i]) {
                s |= OWS_MAP;
                break;
            }
        }
    }
    return s;
}

/* The music the engine left paused (src/lib/ow_play.s, owtown's). */
void owt_music_on(void);

/* The fight's scene's song, for the fight module to play (fight.h): the
   engine's paused one carried on if it is the same, the file loaded under
   the KERNAL if it is another. Before the module is loaded, which goes
   over the table. */
static unsigned char song, carry;

static void fight_music(unsigned char boss)
{
    unsigned char s = boss ? MUSIC_BOSS : MUSIC_FIGHT;
    unsigned char file = tune_file[s];

    song = carry = 0;
    if (file != OW->tune) {
        OW->tune = OW_NO_TUNE;
        OWB->song = 0;              /* (nothing to carry on with) */
        if (ow_cload(tune_name[file], 0)) {
            OW->tune = file;
        }
    }
    if (OW->tune == file) {
        song = tune_song[s] + 1;
        carry = OWB->song == song;
    }
}

/* OWF_ROAM's ground, by its npc's top three bits (roam.s's). */
static const unsigned char roam_ground[] = {
    T_GRASS, T_FOREST, T_SWAMP, T_SHORE, T_FLOOR,
};

/* A fight set aside, under the KERNAL (OW_ASIDE_AT): the kind of fight
   (and OWF_LOOT) and its arg, the monster, and the module's FIGHT_KEEP. */
#define AS_KIND  ((unsigned char *)OW_ASIDE_AT)
#define AS_FOE   ((Monster *)(OW_ASIDE_AT + 2))
#define AS_FIGHT ((Fight *)(OW_ASIDE_AT + 2 + sizeof(Monster)))
typedef char st_aside[2 * (2 + sizeof(Monster) + FIGHT_KEEP
                           <= OW_ASIDE_SIZE - OW_WALLS) - 1];
/* (a placed fight's rock past it, OW_WALLS_AT: kept while it is aside) */

void __fastcall__ ow_fight(unsigned char kind, unsigned char arg)
{
    Fight *f = FIGHT;
    unsigned char i, r, y, ground, always, back = OW_ASIDE;
    unsigned char ka[2];

    if (back) {                 /* one set aside, carried on */
        aside_get(ka, AS_KIND, 2);
        aside_get(&foe, AS_FOE, sizeof(Monster));
        kind = ka[0];
        arg = ka[1];
    }
    always = kind & OWF_LOOT;
    kind &= ~OWF_LOOT;
    if (back) {
        goto load;
    }
    switch (kind) {
    case OWF_KEEPER:
        pick(&keepers[arg], 1);
        ground = T_FLOOR;
        break;
    case OWF_DRAGON:
        pick(&maldrath, 1);
        ground = T_LAIR;
        break;
    case OWF_UNDEAD:
        /* battle_undead(): the skeletons, or past level 5 a wraith (by
           their places in wanderers[], battle.h's W_*), woken by a grave
           robber. */
        if (party_level >= 6) {
            pick(&wanderers[W_WRAITH].m, 1);
        } else {
            pick(&wanderers[W_SKELETON].m, (unsigned char)(1 + rand() % 2));
        }
        ground = G->area == AREA_DUNGEON ? T_FLOOR : arg;
        break;
    case OWF_SEA:
        pick_sea(arg);          /* (0-4 the one that roamed up, else any) */
        ground = T_DEEP;
        break;
    case OWF_ROAM:
        pick_wanderer(0, arg & 31);
        ground = roam_ground[arg >> 5];
        break;
    case OWF_FOE:
        pick_wanderer(1, OWG_FOE_KIND(G->foe_a[arg], G->foe_b[arg]));
        if ((G->fled & OWG_FLED_WHO) == arg + 1) {
            foes = G->fled >> 5;    /* what was left when the party fled */
        }
        ground = T_FLOOR;
        break;
    default:
        pick_wanderer(G->area == AREA_DUNGEON, NONE);
        ground = G->area == AREA_DUNGEON ? T_FLOOR : arg;
        break;
    }

    fight_music(kind == OWF_KEEPER || kind == OWF_DRAGON);

load:
    clrscr();
    if (placed) {
        placed_field();         /* (the field first: up in HIGH) */
    }
    /* From here the module and its field are over everything above
       $4000. */
    while (!ow_cload(kind == OWF_SEA ? SEA_FIGHT_FILE : FIGHT_FILE, 0)) {
        cputsxy(1, 12, "Put the disk back and press a key.");
        cgetc();
    }
    if (back) {
        /* Where it was, the fight's music carried on if it was playing
           (the screen between has played it on), and the party as that
           screen left it. */
        aside_get(f, AS_FIGHT, FIGHT_KEEP);
        OW_ASIDE = 0;
        strcpy(foe_name, f->name);
        f->sprite[0] = 's';     /* (loaded again, below) */
        f->carry = OWB->song == f->song;
        f->hold = FH_ASIDE | FH_BACK | placed;
        goto party_in;
    }
    strcpy(f->name, foe_name);
    f->hp     = foe.hp;
    f->atk    = foe.atk;
    f->def    = foe.def;
    f->colour = foe.color;
    f->speed  = foe.speed;
    f->size   = foe.size;
    f->shot   = foe.shot;
    f->reach  = foe.reach;
    f->kind   = foe.kind;
    f->count  = foes;
    f->flee   = kind == OWF_WANDER || kind == OWF_UNDEAD || kind == OWF_FOE
                || kind == OWF_ROAM;
    f->seed   = rand();
    strcpy(f->field, field_of(ground));
    f->sprite[0] = 's';
    f->sprite[1] = '.';
    utoa(kind == OWF_SEA ? sea_sprite : sprite_of(foe.glyph), f->sprite + 2,
         10);
    f->song   = song;
    f->carry  = carry;
    f->xp_each  = foe.xp;
    f->to_level = party_level < MAX_LEVEL
                ? level_at[party_level] - party_xp : 0;
    f->hold   = FH_ASIDE | placed;  /* (I and ?) */
    if (placed) {
        /* where everyone stands, and how many foes */
        aside_get(FIGHT_PLACE, (const void *)OW_PLACE_AT, OW_PLACE - 1);
        aside_get(&f->count, (const void *)(OW_PLACE_AT + OW_PLACE - 1), 1);
    }
party_in:
    memcpy(f->party, party, sizeof(party));
    f->party_count = party_count;
    f->party_level = party_level;
    f->potions     = potions;
    f->arrows      = arrows;
    f->gold        = gold;
    for (i = 0; i < party_count; ++i) {
        f->tunic[i] = G->tunic[i];  /* (the party screen's to change) */
    }
    f->quiet  = G->quiet;
    /* The field and the sprites through the REU cache (ow_cache.s), which
       the module does not link: an empty sprite name tells it they are in. */
    for (;;) {                  /* (a placed one's field is in) */
        if (!placed) {
            if (!ow_cload(f->field, 0)) {
                goto again;
            }
        }
        if (ow_cload(f->sprite, 0)) {
            break;
        }
again:
        cputsxy(1, 12, "Put the disk back and press a key.");
        cgetc();
    }
    f->sprite[0] = 0;

    PROBE_STAGE = 2;            /* (until the fight waits: 3) */
    r = fight_call();

    /* The music paused where the fight left it, for the engine to carry
       on with (and this screen meanwhile), and M and X as they were left. */
    OWB->song = f->carry ? f->song : 0;
    G->quiet = (G->quiet & ~3) | (f->quiet & 3);

    memcpy(party, f->party, sizeof(party));
    potions = f->potions;
    arrows  = f->arrows;
    foes    = f->foes;

    if (r >= FIGHT_PARTY) {
        /* I or ?: set aside, for the screen asked for (ow_back() goes
           there: ow_next()), which comes back here. */
        ka[0] = kind | always;
        ka[1] = arg;
        memcpy(AS_KIND, ka, 2);
        memcpy(AS_FOE, &foe, sizeof(Monster));
        memcpy(AS_FIGHT, f, FIGHT_KEEP);
        OW_ASIDE = 1;
        OWB->mode = r == FIGHT_PARTY ? OWB_PARTY : OWB_HELP;
        return;
    }
    if (placed) {               /* where they stand, for owdeep (the */
        for (i = party_count; i--; ) {  /* corner, in 0's, last) */
            OW_STOOD[i] = OW_STOOD[0] + FIGHT_STOOD[i];
            OW_STOOD[4 + i] = OW_STOOD[4] + FIGHT_STOOD[4 + i];
        }
    }
    OW_PLACED = 0;              /* (a placed one's squares used up) */

    /* What came of it, in words: the engine has none. */
    clrscr();
    bgcolor(COLOR_BLACK);
    bordercolor(COLOR_BLACK);
    textcolor(COLOR_YELLOW);
    /* "5 goblins", as many as came (the module is done with its block). */
    foes_name(f->name, foe_name, f->count);
    cputsxy(1, 2, f->name);
    y = 5;
    switch (r) {
    case BATTLE_WON:
        line(4, COLOR_GRAY3, "Won.");
        y = award(y);
        if (kind == OWF_KEEPER) {
            items |= prize[arg];
            if (quest_stage < boss_stage[arg]) {
                quest_stage = boss_stage[arg];
            }
            gotoxy(1, y);
            textcolor(COLOR_YELLOW);
            cputs("You take ");
            cputs(prize_names[arg]);
            cputs(".");
        } else if (kind == OWF_FOE) {
            G->foe_a[arg] |= 0xC0;  /* it stays dead on this level, its */
            G->foe_b[arg] |= 0xE0;  /* blood where it fell (OWG_FOE_DEAD) */
            if ((G->fled & OWG_FLED_WHO) == arg + 1) {
                G->fled = 0;
            }
        } else if (kind == OWF_DRAGON) {
            quest_stage = Q_VICTORY;
            line(y, COLOR_YELLOW, "Maldrath is banished.");
            line(y + 1, COLOR_YELLOW, "Keldmarch is free.");
        }
        i = spoils(kind, always);
        if (i) {
            /* owtown again, for what it left (owtown.c, ow_back()) */
            OWB->mode = OWB_SPOILS;
            OWB->arg  = i;
            OWB->npc  = rand();
            line(y, COLOR_LIGHTGREEN, "It left something behind.");
        }
        break;
    case BATTLE_FLED:
        line(4, COLOR_GRAY3, "You get away.");
        if (kind == OWF_FOE) {
            /* It stays on the map, and so do those of it still standing
               (the module says how many: fq_foes). */
            G->fled = (arg + 1) | (foes << 5);
        }
        break;
    case BATTLE_DEAD:
        /* q4k.c's died(): half the purse, mended, in Millford. */
        gold /= 2;
        for (i = 0; i < party_count; ++i) {
            party[i].hp = party[i].hp_max;
            party[i].mp = party[i].mp_max;
        }
        line(4, COLOR_LIGHTRED, "The party falls.");
        line(6, COLOR_GRAY3, "You wake in Millford, lighter of purse.");
        memset(OW_STOOD, 0, 4); /* (nobody where they fell) */
        G->area  = AREA_TOWN;
        G->place = TOWN_MILLFORD;
        G->land  = ISLE_HOME;
        G->x     = OWG_GATE;
        G->wx    = 128 + OW->home_fx[0];
        G->wy    = 64 + OW->home_fy[0];
        G->boat  = 0;
        G->ships = 0;           /* the ship back at the castle's port */
        break;
    default:
        line(4, COLOR_LIGHTRED, "The fight is not on the disk.");
        break;
    }
    if (r == BATTLE_WON || r == BATTLE_FLED) {
        /* Whoever fell gets up again (battle.c's get_up()). */
        for (i = 0; i < party_count; ++i) {
            if (!party[i].hp) {
                party[i].hp = 1;
            }
        }
    }
    owt_music_on();
    line(22, COLOR_GRAY2, "Press a key.");
    while (kbhit()) {
        cgetc();
    }
    /* For the tests (screendump.py --then 4:): the key is awaited now,
       and one typed from here is not emptied away. (The fight left the
       stage at 2 or 3.) */
    PROBE_STAGE = 4;
    cgetc();
}
