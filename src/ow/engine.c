/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * Open world: a prototype of smooth scrolling for q4k -- its engine.
 *
 * Keldmarch and the continents across the sea, built by the game's own
 * generator from a seed, walked and sailed with the camera gliding a pixel or
 * two a frame instead of jumping a square at a time: a multicolour tile set
 * (assets/overworld.txt, 16 by 16 pixels a square) on a double-buffered
 * screen, with colour RAM rewritten ahead of the beam. smooth.s explains how.
 *
 * The overworld is all it shows. Step onto a town, the castle or a dungeon
 * to go in: each is a program of its own, in the oblique view, loaded over
 * this one -- owiso (src/owiso.c) and owdeep (the same, ISO_DEEP), which
 * into_town() and into_dungeon() hand over to -- and it loads this back on
 * the way out.
 *
 * This is the core: the main loop, the music, the keys. The overworld
 * itself (world.c) is an overlay, loaded over the start-up code (engine.h).
 *
 * Built twice, as OW-REU (OW_REU: the REU shifts the screens) and OW-CPU (the CPU does it all), and
 * loaded by the bootstrap, src/openworld.c, which builds the lands first and
 * leaves the rest of what it found in the hand-off block (q4k/ow.h). The
 * game itself is untouched: this is where the ideas are tried before they go
 * near its memory map.
 *
 *   cursor keys, WASD or a joystick in port 2   walk
 *   Q, E, Z, X (or the stick's diagonals)       walk diagonally
 *   1 / 2                                        one or two pixels a frame
 *                                                (two: one on new land while
 *                                                the look is behind)
 *   M                                            the music off and on
 *   SHIFT+M                                      the sound effects off and on
 *   I                                            the party, what they carry
 *                                                and a wizard's spells
 *   P                                            the worst hurt drinks a
 *                                                draught (a gulp, or a
 *                                                refusal if nobody can)
 *   F1                                           save (OW-SAVE): the border is
 *                                                light blue while the drive
 *                                                works, red if it would not
 *   F3                                           the saved game (back through
 *                                                the bootstrap, for its world)
 *   + (or the stick's button)                    into the place underfoot
 *   L                                            look about the map: the
 *                                                keys move the view, SPACE
 *                                                back to the party, RUN/STOP
 *                                                done (the overlay's OVU_*)
 *   + on nothing else                            dig: what a treasure map
 *                                                shows, or the dead
 *   ?                                            the keys, and the quest
 *   RUN/STOP                                     quit, to the title (Y or N)
 *   N                                            the next seed's world (back
 *                                                through the bootstrap)
 *
 * What is said is said in the two lines of text under the map (smooth.s's
 * text window, sm_say()).
 *
 * For tests, through tools/screendump.py: steps can be typed (w, a, s, d),
 * stage 2 is published whenever the hero stands still with nothing typed
 * left (a key typed puts it back to 1 before it is read, so a test that
 * types and then waits for 2 waits for its keys; and as the engine is
 * loaded again out of a town, owiso, it is published there too), and
 * --poke freeze_at=N stops the world N pixels into a step (the first, or the one after freeze_after steps), at stage 3, so a
 * half-scrolled screen can be looked at.
 */

#include <c64.h>
#include <cbm.h>
#include <errno.h>
#include <conio.h>
#include <peekpoke.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

#include <q4k/actor.h>
#include <q4k/battle.h>
#include <q4k/dungeon.h>
#include <q4k/game.h>
#include <q4k/isle.h>
#include <q4k/music.h>
#include <q4k/music_map.h>
#include <q4k/isles.h>
#include <q4k/ow.h>
#include <q4k/owsave.h>
#include <q4k/town_data.h>
#include <q4k/probe.h>
#include <q4k/sprite.h>
#include <q4k/tiles.h>

#include "engine.h"

/* Where you are, for the game block: the overworld, or the place its
   program is about to be loaded for. */
unsigned char area;             /* (and game.c's depth: a dungeon's level) */

unsigned int  out_wx;           /* where you went into a place */
unsigned char out_wy;           /* (or started: world.c's w_enter()) */
unsigned int  ship_x[SHIPS];
unsigned char ship_y[SHIPS];
unsigned char boat;             /* 1 + the ship you are in, or 0 */

/* The place being gone into, a town or a dungeon (game block's `place`);
   and, back into one (from a talk or a fight, or a saved game's), where
   they stood in it, or (resuming 2) that it is the castle's stair. */
static unsigned char place_index;
static unsigned char resuming, resume_x, resume_y;

/* The overlay (engine.h) and the rest of the engine's files, by its name,
   since each engine has its own set. In DATA, not RODATA, which is OW-DATA
   and must be the same bytes in both engines. */
#ifdef OW_REU
static char world_file[]   = "ow-reu.world";
char hi_file[]             = "ow-reu.hi";
#else
static char world_file[]   = "ow-cpu.world";
char hi_file[]             = "ow-cpu.hi";
#endif

/* The tile set's file, the same in both engines (so in OW-DATA). It loads
   into SHORE ($A000), its own address, which show_area()'s sm_shores()
   builds after sm_tileset() has read it. */
static const char ts_overworld[] = "t.overworld";

/* What the game's own modules here (the vault, the land generator's
   caller) read and write of game.c's and actor.c's: defined here instead,
   so that neither is linked, nor the view, the sprite and the arms they
   bring with them, about 6K there is no room for. (The land generator is
   linked: its own variables are its own.) */
unsigned char depth, land, local_w, local_h, quest_stage, lore_seed;
unsigned char items, looted[LOOTED_BYTES];
unsigned char home_fx[HOME_SPOTS], home_fy[HOME_SPOTS];
unsigned char home_biome;
/* (party[] is the game block's: cfg/c64-openworld.cfg names it.) */
typedef char owgame_is_what_mkowsave_writes[2 * (sizeof(OwGame) == OWG_SIZE) - 1];
typedef char owgame_fits_below_the_probe[2 * (OWG_ADDR + OWG_SIZE <= 0xCF00) - 1];
/* stlow.s has these by number. */
typedef char st_g[2 * (OWG_ADDR == 0xCE35) - 1];
typedef char st_count[2 * (offsetof(OwGame, party_count) == 86) - 1];
typedef char st_level[2 * (offsetof(OwGame, party_level) == 87) - 1]; /* islmark.s */
typedef char st_gold[2 * (offsetof(OwGame, gold) == 90) - 1];
typedef char st_turn[2 * (offsetof(OwGame, game_turn) == 92) - 1];
typedef char st_potions[2 * (offsetof(OwGame, potions) == 94) - 1];
typedef char st_arrows[2 * (offsetof(OwGame, arrows) == 95) - 1];
typedef char st_quiet[2 * (offsetof(OwGame, quiet) == 138) - 1];
typedef char st_gfood[2 * (offsetof(OwGame, food) == 201) - 1];
typedef char st_actor[2 * (sizeof(Actor) == 21) - 1];
typedef char st_hp[2 * (offsetof(Actor, hp) == 2) - 1];
typedef char st_name[2 * (offsetof(Actor, name) == 4) - 1];
typedef char st_mp[2 * (offsetof(Actor, mp) == 17) - 1];
typedef char st_mpmax[2 * (offsetof(Actor, mp_max) == 18) - 1];
typedef char st_hide[2 * (OWG_HIDE == 8) - 1];
typedef char st_owbload[2 * (OWB_LOAD == 8) - 1];

/* A line made up to be said: in the BASIC input buffer, which nothing uses
   while the engine runs (and below the hand-off blocks at $02A7). */
#define said ((char *)0x0200)

/* Everything said, in the engine's spare memory past the screens (HICODE):
   OW-DATA, where constants go, has little room left, and cc65 puts string
   literals there whatever the rodata pragma says, so they are arrays. */
#pragma rodata-name (push, "HICODE")
#pragma data-name (push, "HICODE")
static const char s_dead[] = "You dig, and the dead rise!";
static const char s_nothing[] = "You dig, and find nothing.";
static const char s_quit[] = "Quit to the title? Y or N";
static const char s_onwith[] = "On with the quest, then.";
static const char s_mon[] = "Music on.";
static const char s_moff[] = "Music off.";
static const char s_xon[] = "Sound effects on.";
static const char s_xoff[] = "Sound effects off.";
static const char s_saved[] = "The game is saved.";
static const char s_unsaved[] = "The save failed.";
static const char s_nobody[] = "Nobody needs a draught.";
static const char s_nodraughts[] = "No draughts left.";
static const char s_drinks[] = " drinks a draught.";
static const char s_boot[] = "openworld";
#pragma data-name (pop)
#pragma rodata-name (pop)
/* (in OW-DATA, which has a little more room than HICODE now) */
static const char s_newtask[] = "You have a new task! (? for help)";

/* Poke-able. */
unsigned char seed;             /* lore_seed for the land (the bootstrap's) */
unsigned char walk      = 2;    /* pixels a frame, as chosen: 1 or 2 */
unsigned char speed     = 2;    /* this step's: walk, or 1 (lag) */
unsigned char lag;              /* the world's look, at a step's end (LAG_) */
unsigned char freeze_at = 0;    /* stop this many pixels into a step ... */
unsigned char freeze_after = 0; /* ... once this many steps are done */
/* still, the tests' (1: the water does not flow, nobody bobs), is OW_STILL
   in page 2, as enc_always is (below). */
/* enc_always, the tests' (engine.h), is OW_ENC in page 2 (roamcall.s
   names it): it lasts while a town's owiso is loaded over the engine and
   the engine loaded again, and a reset clears it. 1, every roll is a
   fight (and + finds the dead), and a dungeon (owdeep) has its monsters,
   calm or not; 2, only that; 3, every roll in the deep sea; 4, monsters
   roam the overworld, calm or not, and every roll there is one (roam.s), and a
   dungeon has its own. */
unsigned char loot_always = 0;  /* for tests: OWF_LOOT (128), a fight won
                                   leaves whatever it can (ow_fight.c) */

/* What the screen is doing, for --peek. */
unsigned char hx, hy;           /* the hero's square, as the engine has it:
                                   the world's round 128 (going into a
                                   place, its own, biased by BIAS) */
unsigned char late;             /* frames the main loop missed */
unsigned char shore_time;       /* jiffies sm_shores() took */
unsigned int  steps;
unsigned long idle;             /* turns of the waiting loop while walking */
unsigned int  walked;           /* ... over this many frames */

unsigned char moving;
static unsigned char moved;
unsigned char dir, stride;
unsigned char back_up;           /* the back screen is this step's next one,
                                   to be flipped to: w_idle() may draw in it */
unsigned char pre_dir = 0xFF;   /* the back screen is shifted that way */
unsigned char frame;            /* the last frame the main loop handled */
/* The step that ended last frame, + 1, until what it brings is seen to (the
   world's ov_after). Not in the frame the step ended, which starts the next
   one too, and has no room for it on a diagonal. */
unsigned char after;

/* Eight ways, a square at a time: sprite.h's four, then the diagonals,
   as smooth.s numbers them. A diagonal faces the way it goes across. */
const signed char dirdx[8] = { 0, 0, -1, 1, -1, 1, -1, 1 };
const signed char dirdy[8] = { 1, -1, 0, 0, 1, 1, -1, -1 };
const unsigned char facing[8] = {
    DIR_DOWN, DIR_UP, DIR_LEFT, DIR_RIGHT,
    DIR_LEFT, DIR_RIGHT, DIR_LEFT, DIR_RIGHT
};

static unsigned int camx0, camy0;   /* the camera when the step began */
static unsigned char bumped;        /* 1 + the way last bumped, while held */
unsigned char looking;              /* L: the view moves, not the party */

/* --- L: looking about the map ----------------------------------------------

   The view moves as the hero would, a square a step, but the party stays
   where it stood, drawn among the people, and no time passes: nothing
   wanders out, nothing comes, nothing more is seen (the overlays' fog and
   monsters wait while `looking`), and what has not been seen is still dark
   or cloud. SPACE puts the view back on the party, RUN/STOP (or L) ends
   it there. The overlay moves the overworld's view (OVU_STEP: wx, wy and
   the streaming) and puts its window back (OVU_HOME, OVU_END); the rest is
   look.s's, in TAIL (a file of its own, ow-cpu.tl, past BSS). */
const char look_how[] = "Looking. SPACE: the party; STOP: done.";
void look_start(void);          /* (look.s) */
void look_step(void);
void look_after(void);
void __fastcall__ look_key(unsigned char k);
static unsigned char wanted;        /* + or - typed, or 1 for the fire button */
static unsigned char fired;         /* the fire button, last frame */

/* The back screen's build, in three parts a frame apart (see sm_build):
   which is still to do. */
#define BUILT  0               /* (engine.h's PHASE_BUILT) */
#define SHIFT  1
#define ROW    2
#define COL    3
unsigned char phase;

static void build_some(void)
{
    switch (phase) {
    case SHIFT: sm_shift(dir);    phase = ROW;   back_up = 1;  break;
    case ROW:   sm_edge_row(dir); phase = COL;   break;
    case COL:   sm_edge_col(dir); phase = BUILT; break;
    }
}

/* The hero's frame: the leader's class (assets/monsters.txt, the fight's
   figures: two frames each, which `st` picks, the bob), or a ship facing
   the way it last went across. */
static unsigned char ship_face = 1;

#pragma code-name (push, "OWTOP")  /* (MAIN is full) */

unsigned char hero_frame(unsigned char d, unsigned char st)
{
    if (!boat) {
        return (party[0].cls << 1) + st;
    }
    if (facing[d] == DIR_LEFT) {
        ship_face = 0;
    } else if (facing[d] == DIR_RIGHT) {
        ship_face = 1;
    }
    return 8 + ship_face;
}
#pragma code-name (pop)

void place_camera(void)
{
    /* The square's top left at (148, 84) on the screen: 2 * square - 18.5
       characters, so four pixels into one. */
    sm_ox = hx * 2 - HERO_PX / 8 - 1;
    sm_fx = 8 - (HERO_PX & 7);
    sm_oy = hy * 2 - HERO_PY / 8 - 1;
    sm_fy = 8 - (HERO_PY & 7);
}

/* What is at a square of the window, the land's level taken off. */
unsigned char tile_at(unsigned char x, unsigned char y)
{
    x = WORLD[((unsigned int)(y & 63) << 6) | (x & 63)];
    if (x >= 0xA0) {           /* a level's (src/lib/elev.s): the tile */
        x = (x & 0x1F) | 0x60;
    }
    return x;
}

/* A direction held down: the stick, or a key still down in the matrix.
   Q, E, Z and X are the diagonals (the keyboard's codes 62, 14, 12, 23). */
static unsigned char held(void)
{
    unsigned char k = PEEK(0xCB), shift = PEEK(0x28D) & 1;
    unsigned char j = ~PEEK(0xDC00) & 0x0F;

    if (j == 5  || k == 62) return DIR_UL;
    if (j == 9  || k == 14) return DIR_UR;
    if (j == 6  || k == 12) return DIR_DL;
    if (j == 10 || k == 23) return DIR_DR;
    if ((j & 1) || k == 9)  return DIR_UP;
    if ((j & 2) || k == 13) return DIR_DOWN;
    if ((j & 4) || k == 10) return DIR_LEFT;
    if ((j & 8) || k == 18) return DIR_RIGHT;
    if (k == 7) return shift ? DIR_UP : DIR_DOWN;
    if (k == 2) return shift ? DIR_LEFT : DIR_RIGHT;
    return NONE;
}

void next_frame(void)
{
    unsigned char f = sm_frame;

    while (sm_frame == f) {
    }
}

/* --- The music and the disk -----------------------------------------------

   The game's scenes and its SID files (assets/music.txt, music_map.h): a
   scene plays a song of a file. The bootstrap loaded the file a game starts
   with; one that is another is loaded here, with the screen off and the
   interrupt left with nothing to do but the keyboard. */

static unsigned char song_now = NONE;   /* the song playing, or that would be */
unsigned char music = 1;                /* the M key */
/* 1 + the song paused where it was, to carry on with if the next scene
   plays it (the next program's, if this one is leaving: OWB->song), or 0.
   So the theme plays on through a town's gate, a save and a talk. */
static unsigned char carry_on;

/* The music paused where it is, to carry on with. */
static void hush(void)
{
    if (ow_tune_on) {
        carry_on = song_now + 1;    /* (play_for() clears it) */
    }
    ow_tune_pause();
    song_now = NONE;
}

/* Before the disk, for file `name` (or 0: the drive, whatever it is): the
   music paused (silence has to reach VICE's sound buffer before the drive
   works, or it plays its last one for as long as that takes: CLAUDE.md),
   and the sprites, which take cycles the serial bus needs. Returns the
   sprites to put back. A file the REU has comes with no drive, so the
   music plays on through it: pausing round every load stuttered. */
static unsigned char __fastcall__ disk_on(const char *name)
{
    unsigned char i;

    if (name && ow_cached(name)) {
        return sm_sproff;       /* (as it was: no drive, so no change) */
    }
    hush();
    for (i = 0; i < 12; ++i) {
        next_frame();
    }
    i = sm_sproff;
    sm_sproff = 1;              /* (the interrupt writes $D015 every frame) */
    VIC.spr_ena = 0;
    /* And the corners' NMI, which the last frame's interrupt started (one
       shot: it would come about 10 ms from now, as the load begins), and
       which no interrupt starts again while sm_sproff is set: an NMI
       breaks into the KERNAL's serial transfers. */
    CIA2.cra = 0;
    return i;
}

static void disk_off(unsigned char sprites)
{
    sm_sproff = sprites;
    frame = sm_frame;           /* those frames were not missed */
}

static unsigned char scene_now;         /* the scene play_for() was told */

/* A file from unit 8 to its own address, tried three times: a drive that
   says no and then yes is not worth stopping for. Nonzero if it loaded.
   _oserror is cleared first, so that after a failure it says how: the
   KERNAL's error code if LOAD came back with carry set, or 0 if it came
   back with carry clear but an end address of $0000 (cc65's cbm_load()
   returns the end address, and 0 is failure). */
static unsigned char __fastcall__ load3(const char *name)
{
    unsigned char i;

    _oserror = 0;
    for (i = 0; i < 3; ++i) {
        if (ow_cload(name, 0)) {
            return 1;
        }
    }
    return 0;
}

void play_for(unsigned char s)
{
    unsigned char f = tune_file[s], i;

    scene_now = s;
    if (f != OW->tune) {
        OW->tune = OW_NO_TUNE;
        sm_blank(1);
        i = disk_on(tune_name[f]);
        ow_tune_stop();         /* (another tune: nothing to carry on with) */
        carry_on = 0;
        if (load3(tune_name[f])) {
            OW->tune = f;
        }
        disk_off(i);
    }
    if (OW->tune == f && tune_song[s] != song_now) {
        song_now = tune_song[s];
        if (music) {
            if (carry_on == song_now + 1) {
                ow_tune_resume(song_now);
            } else {
                ow_tune_play(song_now);
            }
        }
    }
    carry_on = 0;
}

/* F1: the game block (owgame.h) into OW-SAVE, and after it what the party
   has seen of the land (OWG_WFOG: src/lib/wf_save.s's wf_save(), since KERNAL
   SAVE reads the ROM over it): into OW-TEMP first, which takes OW-SAVE's
   place only once it is written (src/lib/ow_save.s), so that a save that
   fails leaves the last one. The border is light blue while the drive
   works, and red for a second if it would not. */
unsigned char __fastcall__ wf_save(unsigned char lfn);  /* (src/lib/wf_save.s) */

void save_game(void)
{
    unsigned char s, i, ok;

    owg_where();
    s = disk_on(0);
    VIC.bordercolor = COLOR_LIGHTBLUE;
    ok = 0;
    ow_save_begin();
    if (cbm_open(2, 8, 2, ow_temp_name) == 0) {
        ok = wf_save(2) == 0;
    }
    cbm_close(2);
    ok = ow_save_end(ok);
    VIC.bordercolor = ok ? COLOR_BLACK : COLOR_RED;
    for (i = 0; i < 50 && !ok; ++i) {
        next_frame();
    }
    VIC.bordercolor = COLOR_BLACK;
    disk_off(s);
    play_for(scene_now);
    sm_ink = ok ? COLOR_WHITE : COLOR_RED;
    sm_say(ok ? s_saved : s_unsaved);
}

/* The text screens' programs: src/owtown.c (the shops, the inns, help, a
   fight) and src/owtalk.c (a conversation); and the party screen's, on
   the making's bitmap (src/owparty.c). */
const char owtown[] = "owtown";
const char owtalk[] = "owtalk";
static const char owparty[] = "owparty";

/* The loader's icon for the load that comes next (q4k/ow.h): the die,
   rolling, for a world being built, or for a fight with whatever the dice
   bring, which there is no sprite of yet. */
#pragma code-name (push, "OWTOP")   /* (MAIN is full) */
static void icon_die(void)
{
    OW_ICON_MODE = OW_ICON_ROLL;
    OW_ICON_SRC = OW_ICON_D20;
    OW_ICON_COL = COLOR_WHITE;
}
#pragma code-name (pop)

#pragma code-name (push, "HICODE")    /* (MAIN is full) */
/* A fight: owtown (src/lib/ow_fight.c) calls the fight module, and the
   engine comes back to where it was, or to Millford. Never returns. While
   it loads, the icon is the monster, if the caller has set it to someone
   (a monster seen roaming), or else the die. */
void __fastcall__ ow_fight_with(unsigned char kind, unsigned char arg)
{
    if (OW_ICON_MODE == OW_ICON_DISK) {
        icon_die();
    }
    OWB->mode = OWB_FIGHT;
    OWB->arg  = kind | loot_always;
    OWB->npc  = arg;
    ow_leave(owtown);
}


#pragma code-name (pop)

static void __fastcall__ say_what(const char *s);

#pragma code-name (push, "OWLO")  /* (MAIN, HIGH and the rest are full) */
/* A talk or a fight just moved the quest on (OW_NEWTASK, which owtalk and
   owtown set to 1): said, in white, once the window is up, even if it was
   hidden, since it is what to do next. LSR both tests the flag and clears
   it, which is what lets this fit. (Its words are in OW-DATA.) */
void say_new_task(void)
{
    __asm__("lsr %w", 0x02F2);          /* OW_NEWTASK */
    __asm__("bcc %g", none);
    say_what(s_newtask);
none:
    ;
}
#pragma code-name (pop)

/* --- What is said, and L ------------------------------------------------
   In the engine's spare memory past the screens (HICODE), strings and all:
   OW-DATA, where constants go, has little room left. */
#pragma code-name (push, "HICODE")
#pragma rodata-name (push, "HICODE")
#pragma data-name (push, "HICODE")



/* A line in the text window, in white. */
static void __fastcall__ say_what(const char *s)
{
    sm_ink = COLOR_WHITE;
    sm_say(s);
}

/* The party eats: world.c's w_after() calls this after each step on the
   overworld, at sea and on the isles as on land (not in a place, nor L's
   view). A ration every OWG_MEAL turns there (owgame.h's meal counts
   them, so a turn in a town is not one), said when it leaves the party
   low and when it was the last; out of food, each of the party loses a
   hit point a meal instead, down to one, and is told why again. */
static const char s_lowfood[] = "The party is low on rations.";
static const char s_nofood[]  = "The party is out of food.";

void hunger(void)
{
    Actor *a;
    unsigned char n;

    if (++G->meal < OWG_MEAL) {
        return;
    }
    G->meal = 0;
    if (G->food) {
        if (--G->food == OWG_FOOD_LOW) {
            sm_ink = COLOR_YELLOW;
            sm_say(s_lowfood);
            return;
        }
        if (G->food) {
            st_food();          /* (stlow.s: the number, if it shows) */
            return;
        }
    } else {
        a = party;              /* (counted down: cc65's compare of */
        for (n = G->party_count; n; --n) {  /* two pointers is long) */
            if (a->hp > 1) {
                --a->hp;
            }
            ++a;
        }
    }
    sm_ink = COLOR_RED;
    sm_say(s_nofood);
}

/* + where nothing is: one time in grave_odds the dead rise from the
   ground (not with OWG_CALM), as the game's look() has it. Poke-able: 0 is
   never (and enc_always, the tests', is always). */
unsigned char grave_odds = 5;

void __fastcall__ look_nothing(unsigned char ground)
{
    unsigned char i;

    if (enc_always || (grave_odds &&
        !(G->quiet & OWG_CALM) && !(rand() % grave_odds))) {
        sm_ink = COLOR_RED;
        sm_say(s_dead);
        for (i = 0; i < 60; ++i) {
            next_frame();       /* time to read it */
        }
        ow_fight_with(OWF_UNDEAD, ground);
    }
    say_what(s_nothing);
}

void __fastcall__ refuse(const char *why)
{
    sfx_play(SFX_NO);
    sm_ink = COLOR_CYAN;
    sm_say(why);
}

/* A question, Y or N (RUN/STOP is no), waited for with the music playing. */
unsigned char __fastcall__ yes(const char *q)
{
    unsigned char k;

    sm_ink = COLOR_YELLOW;
    sm_say(q);
    do {
        k = cbm_k_getin();
    } while (k != 'y' && k != 'n' && k != 0x03);
    return k == 'y';
}

/* RUN/STOP: back to the title, through the bootstrap, which shows it again
   when it finds the world block empty; or, at N, on with the game. */
static void quit(void)
{
    if (!yes(s_quit)) {
        say_what(s_onwith);
        return;
    }
    ow_tune_stop();
    OW->magic = 0;
    OWB->mode = OWB_NONE;
    ow_leave(s_boot);
}

/* The text screens' program for the keys (?). */
static void __fastcall__ screen(unsigned char mode)
{
    OWB->mode = mode;
    ow_leave(owtown);
}

/* M and X, said. */
static void toggles(unsigned char k)
{
    if (k == 'm') {             /* the music off, or on from the top */
        music ^= 1;
        if (!music) {
            ow_tune_stop();
        } else if (song_now != NONE) {
            ow_tune_play(song_now);
        }
        say_what(music ? s_mon : s_moff);
    } else {                    /* the effects off and on */
        sfx_toggle();
        say_what(sfx_on() ? s_xon : s_xoff);
    }
}

#pragma data-name (pop)
#pragma rodata-name (pop)
#pragma code-name (pop)

/* P: a draught for whoever of the party is worst hurt, as the game has it
   (arms.c's drink_potion()): a gulp if someone drank, a
   refusal if there is none to drink or nobody hurt. */
static void quaff(void)
{
    unsigned char i, who = NONE, lack = 0, amount;
    Actor *a;

    for (i = 0; i < G->party_count; ++i) {
        a = &party[i];
        if (a->hp && a->hp_max - a->hp > lack) {
            lack = a->hp_max - a->hp;
            who = i;
        }
    }
    if (who == NONE || !G->potions) {
        sfx_play(SFX_NO);
        say_what(who == NONE ? s_nobody : s_nodraughts);
        return;
    }
    --G->potions;
    a = &party[who];
    amount = (unsigned char)(((unsigned int)a->hp_max * POTION_SHARE) / 100);
    if (amount < POTION_FLOOR) {
        amount = POTION_FLOOR;
    }
    a->hp = amount < lack ? a->hp + amount : a->hp_max;
    sfx_play(SFX_DRINK);
    strcpy(said, a->name);
    strcat(said, s_drinks);
    say_what(said);
}

/* Back through the bootstrap, which builds a world: the saved game's
   (OWB_LOAD, F3), or the next seed's (N), with the party in it. The game
   block first, which is what goes on if there is no save. */
#pragma code-name (push, "OWTOP")  /* (MAIN is full) */
void __fastcall__ rebuild(unsigned char mode)
{
    ow_tune_stop();             /* (so nothing to carry on: OWB->song 0) */
    OWB->mode = mode;
    OW->seed = seed + 1;
    icon_die();                 /* (the bootstrap's load is the build's) */
    ow_leave(s_boot);           /* (which clears the screen it would show:
                                   stlow.s's code is in it) */
}
#pragma code-name (pop)

/* A file that would not load: its name and what the drive says, on the
   KERNAL's text screen (its top row: below it is stlow.s's code, which
   the engine's file loads there), until a key; then it is tried again.
   `up` is whether the engine's screen is going, to be put back after.
   (On VICE every load works; this is for a drive that says no.) */
static void __fastcall__ load_failed(const char *name, unsigned char up)
{
    unsigned char *row = (unsigned char *)0x0400;

    sm_quit();
    memset(row, ' ', 40);
    strcpy((char *)row, name);  /* (PETSCII as screen codes: readable) */
    row += strlen(name);
    row[0] = ' ';
    row[1] = 0x45;              /* E, and the KERNAL's code (load3()) */
    row[2] = '0' + _oserror;
    row += 4;
    if (cbm_open(15, 8, 15, "") == 0) {
        cbm_read(15, row, 24);
        cbm_close(15);
    }
    memset((void *)0xD800, COLOR_WHITE, 40);
    VIC.bordercolor = COLOR_RED;
    while (!cbm_k_getin()) {
    }
    VIC.bordercolor = COLOR_BLACK;
    if (up) {
        sm_show();
    }
}

/* One of the engine's files to its own address (the screen is off): the
   overlay, the tile set, the roaming monsters (roamcall.s). The game's disk
   is needed: load_failed() says what the drive said, and it is tried again
   after a key. The music, if it was going, goes on after the disk, as after
   a save: left paused, the next effect's volume brings back the note it was
   on, held. */
void __fastcall__ fetch(const char *name)
{
    static unsigned char s, n;

    n = song_now;
    s = disk_on(name);

    while (!load3(name)) {
        load_failed(name, 1);
    }
    VIC.bordercolor = COLOR_BLACK;
    disk_off(s);
    if (n != NONE) {
        play_for(scene_now);
    }
}

#if DUN_CASTLE != NUM_DUNGEONS + ISL_CELLS
#error DUN_CASTLE (q4k/game.h) must come after the sea caves
#endif

/* Into a place (the overlay's w_use(), which has put the monsters away; or
   main(), before there is an overlay, when that is where the party was):
   the screen off, and its program over the engine, with its tune going.
   Neither returns.

   A town, or the castle: owiso (src/owiso.c), at the gate, or up the
   castle's stair (resuming 2) on it, or where they stood, as the game
   block says. */
static const char owiso[] = "owiso";

static void screen_off(void)
{
    sm_blank(1);
    next_frame();               /* the blank has reached the screen */
}

void __fastcall__ into_town(unsigned char index)
{
    screen_off();
    place_index = index;
    area = AREA_TOWN;
    if (index == TOWN_CASTLE) {
        area = AREA_CASTLE;
    }
    play_for(area == AREA_CASTLE ? MUSIC_CASTLE : MUSIC_TOWN);
    OWB->mode = OWB_ISO;
    OWB->arg = resuming == 2;
    hx = hy = BIAS + OWG_GATE;
    if (resuming == 1) {
        OWB->mode = OWB_BACK;
        hx = resume_x + BIAS;
        hy = resume_y + BIAS;
    }
    ow_leave(owiso);
}

/* Dungeon `index`, or back into it (resuming):
   owdeep (src/owiso.c, ISO_DEEP). It starts at the top of the first level,
   all of it unseen and its monsters to be placed anew, or where they stood (back from a fight, or a
   saved game's), as the game block says; a sea cave's level is marked, if
   it was not yet. It loads the engine back on the way out, which lets a
   sea cave fall in, or puts the party on the castle's stair (take_block():
   OWG_FELL, OWG_STAIR). */
static const char owdeep[] = "owdeep";

void __fastcall__ into_dungeon(unsigned char index)
{
    unsigned char c = index - NUM_DUNGEONS;

    screen_off();
    place_index = index;
    area = AREA_DUNGEON;
    if (c < ISL_CELLS) {
        isl_mark(c);
    }
    play_for(MUSIC_DUNGEON);
    OWB->mode = OWB_DEEP;
    hx = hy = BIAS + OWG_GATE;
    if (resuming) {
        OWB->mode = OWB_BACK;
        hx = resume_x + BIAS;
        hy = resume_y + BIAS;
    } else {
        G->foe_made = G->fled = 0;
        memset((void *)OWG_FOG, 0, OWG_FOG_SIZE);
        depth = 1;
    }
    ow_leave(owdeep);
}

/* --- The overworld shown ------------------------------------------------ */

/* Its tile set in (the screen is off): the file into SHORE, and unpacked
   from there. */
void tileset(void)
{
    fetch(ts_overworld);
    sm_tileset(SHORE);
}

/* The camera on the hero at engine square (x, y), the window's edges worked
   out, drawn, and on. */
void __fastcall__ show_area(unsigned char x, unsigned char y)
{
    shore_time = PEEK(0xA2);
    sm_shores();
    shore_time = PEEK(0xA2) - shore_time;
    hx = x;
    hy = y;
    pre_dir = NONE;
    place_camera();
    sm_draw_all();
    sm_npcs();
    sm_blank(0);
    frame = sm_frame;           /* that took frames, which were not missed */
}

/* Something typed: a step, or a setting. PETSCII. */
#pragma code-name (push, "OWTOP")  /* past the sprite blocks */
static const unsigned char dkey[] = {
    'w', 0x91, 's', 0x11, 'a', 0x9D, 'd', 0x1D, 'q', 'e', 'z', 'x'
};
static const unsigned char dway[] = {
    DIR_UP, DIR_UP, DIR_DOWN, DIR_DOWN, DIR_LEFT, DIR_LEFT,
    DIR_RIGHT, DIR_RIGHT, DIR_UL, DIR_UR, DIR_DL, DIR_DR
};

static unsigned char key_dir(unsigned char k)
{
    static unsigned char i;

    for (i = 0; i < sizeof dkey; ++i) {
        if (dkey[i] == k) {
            return dway[i];
        }
    }
    return NONE;
}

static unsigned char typed(void)
{
    unsigned char k = cbm_k_getin(), d = key_dir(k);

    if (d != NONE) {
        return d;
    }
    if (looking) {              /* L: SPACE and RUN/STOP, nothing else */
        look_key(k);
        return NONE;
    }
    switch (k) {
    case '1': walk = 1; break;
    case '2': walk = 2; break;
    case 'm':                   /* the music */
    case 'M':                   /* SHIFT+M: the effects */
        toggles(k);
        break;
    case 'p':                   /* a draught */
        quaff();
        break;
    case 'l':                   /* look about the map */
        look_start();
        break;
    case '+':                   /* in, or dig */
    case '-':                   /* (nothing: a dungeon's, owdeep's) */
        wanted = k;
        break;
    case ' ':                   /* the party's status, hidden or shown */
        st_toggle();
        break;
    case 'i':                   /* the party's screen (owparty) */
        OWB->mode = OWB_PARTY;  /* (neither returns) */
        ow_leave(owparty);
    case '?':                   /* the keys (owtown) */
        screen(OWB_HELP);
    case 0x03:                  /* RUN/STOP: quit */
        quit();
        break;
    case 0x85:                  /* F1: save, Y or N */
        st_save();
        break;
    case 0x86:                  /* F3: the saved game, Y or N */
        st_load();
        break;
    case 'n':                   /* the next world */
        rebuild(OWB_NONE);
    }
    return NONE;
}

#pragma code-name (pop)

static void publish(void)
{
    PROBE_SCRATCH[0] = hx - BIAS;
    PROBE_SCRATCH[1] = hy - BIAS;
    PROBE_SCRATCH[2] = late;
    PROBE_SCRATCH[3] = sm_colend;
    PROBE_SCRATCH[4] = sm_ox;
    PROBE_SCRATCH[5] = sm_oy;
    PROBE_SCRATCH[6] = area;
    PROBE_SCRATCH[7] = depth;
}

/* Standing still: + or - typed (typed()), or the fire button pressed, in
   to the place underfoot (the overlay's ov_use(), which then does not
   return) or, where there is none, a dig. */
#pragma code-name (push, "HICODE")    /* (MAIN is full) */
static void use(void)
{
    unsigned char f = ~PEEK(0xDC00) & 0x10;

    if (f && !fired && !looking) {
        wanted = 1;
    }
    fired = f;
    if (wanted) {
        st_step();              /* the status over what was said */
        if (!ov_use(wanted) && wanted != '-') {
            ov_look();
        }
        wanted = 0;
        publish();
    }
}
#pragma code-name (pop)

/* The frame's camera, `moved` pixels into the step, and the screen
   flipped if that takes it into another character. Returns whether it
   flipped.

   A diagonal one way across and the other way down would wrap its two fine
   scrolls on different frames (the camera rests four pixels into a
   character, which is three from wrapping one way and four the other), and
   two flips two frames apart leave no frame to build in between. So the
   axis going the positive way runs a pixel behind until the last frame:
   then both wrap together and every flip is one, as on a straight step. */
static unsigned char glide(void)
{
    signed char dx = dirdx[dir], dy = dirdy[dir];
    unsigned char px = moved, py = moved, ox, oy, flip;
    unsigned int c;

    if (dx && dy && dx != dy && moved != 16) {
        if (dx > 0) {
            px = moved - 1;
        } else {
            py = moved - 1;
        }
    }
    c = dx > 0 ? camx0 + px : dx < 0 ? camx0 - px : camx0;
    ox = (unsigned char)(c >> 3);
    sm_fx = (unsigned char)c & 7;
    c = dy > 0 ? camy0 + py : dy < 0 ? camy0 - py : camy0;
    oy = (unsigned char)(c >> 3);
    sm_fy = (unsigned char)c & 7;

    flip = ox != sm_ox || oy != sm_oy;
    if (flip) {
        /* Never wanted at one or two pixels a frame, but a flip to a screen
           half built would show it: finish it first, late or not. It builds
           from the old origin, so before that moves. */
        build_some();
        build_some();
        build_some();
    }
    sm_ox = ox;
    sm_oy = oy;
    sm_commit(flip);
    return flip;
}

/* --- Starting ---------------------------------------------------------- */

/* What runs once as the engine starts (take_block() and start(), and
   smooth.s's sm_init()) is OWSTART: in the .hi file, past HIGH, at the
   start of the slot ($5A00), which nothing reads or writes until main()
   loads the overlay over it (after start() returns).
   So nothing here may be called after that, nor write the slot; and the
   .hi file is loaded only by main(), never while the engine runs.
   tools/owslots.py fails a link in which any module but this one calls
   into OWSTART. */
#pragma code-name (push, "OWSTART")

/* The game block (owgame.h), which the bootstrap, the party's making or
   another program left: the game, and where it is. The overlay takes the
   rest of the bootstrap's hand-off (ow.h). */
static void take_block(void)
{
    seed = lore_seed = OW->seed;
    quest_stage = G->quest_stage;
    items       = G->items;
    memcpy(looted, G->looted, sizeof looted);
    home_biome = OW->home_biome;
    memcpy(home_fx, OW->home_fx, NUM_HOME_PLACES);
    memcpy(home_fy, OW->home_fy, NUM_HOME_PLACES);
    memcpy(home_fx + NUM_HOME_PLACES, OW->port_x, NUM_HOME_PORTS);
    memcpy(home_fy + NUM_HOME_PLACES, OW->port_y, NUM_HOME_PORTS);
    if (G->ships) {
        memcpy(ship_x, G->ship_x, sizeof ship_x);
        memcpy(ship_y, G->ship_y, sizeof ship_y);
        boat = G->boat;
    } else {
        memcpy(ship_x, OW->ship_x, sizeof ship_x);
        memcpy(ship_y, OW->ship_y, sizeof ship_y);
    }
    sm_tunic = OWG_DRESS(G->tunic[0]);
    sm_skin  = OWG_SKIN(G->tunic[0]);
    memcpy((void *)0x7E80, ow_skins + (party[0].cls << 7), 128);
                                /* (smooth.s's SKINS: the leader's skin) */
    land = G->land;
    if (land != ISLE_HOME) {
        isle_biome = OW->ibiome[land];
    }
    out_wx = G->wx;
    out_wy = G->wy;
    depth  = G->depth;
    if (G->x == OWG_FELL) {     /* out of a sea cave by owdeep: it falls */
        isl_mark(G->place - NUM_DUNGEONS);      /* in behind them */
        isl_gone();
        G->x = OWG_GATE;
    }
    if (G->x == OWG_STAIR) {    /* up from the castle's dungeon by owdeep: */
        G->x = OWG_GATE;        /* on the castle's stair (into_town()) */
        resuming = 2;
    }
    if (G->x != OWG_GATE) {
        resuming = 1;
        resume_x = G->x;
        resume_y = G->y;
    }
    area = G->area;
    place_index = G->place;
    if (G->quiet & 1) {
        music = 0;
    }
    carry_on = OWB->song;       /* the music another program paused */
    OWB->song = 0;
    if (G->quiet & 2) {
        sfx_toggle();
    }
    /* The dice for what wanders out, from where the game has got to: the
       same walk meets the same things, as a test wants, and a game moves
       on from it with every turn. */
    srand(G->game_turn ^ ((unsigned int)seed << 8));
    OWB->mode = OWB_NONE;
}
#pragma code-name (pop)

void owg_where(void)
{
    static unsigned int counted;

    G->game_turn += steps - counted;    /* a step is a turn, as in the game */
    counted = steps;
    G->quest_stage = quest_stage;
    G->items       = items;
    memcpy(G->looted, looted, sizeof looted);
    G->area  = area;
    G->land  = land;
    G->depth = depth;
    G->place = place_index;
    G->boat  = boat;
    G->ships = 1;
    memcpy(G->ship_x, ship_x, sizeof ship_x);
    memcpy(G->ship_y, ship_y, sizeof ship_y);
    if (area == AREA_HOME) {
        G->wx = wx;
        G->wy = wy;
        G->x  = OWG_GATE;
    } else {
        G->wx = out_wx;
        G->wy = out_wy;
        G->x  = hx - BIAS;
        G->y  = hy - BIAS;
    }
    G->quiet = (G->quiet & ~3) | !music
             | (sfx_on() ? 0 : 2);
}

void __fastcall__ ow_leave(const char *name)
{
    owg_where();
    if (ow_cached(name)) {      /* the music paused where it is (with no */
        hush();                 /* wait: no drive), and ... */
    } else {
        disk_on(0);
    }
    OWB->song = carry_on;       /* ... the next program may carry on */
    sm_quit();
    memset((void *)0x0400, 0x20, 1000);     /* the load shows a clear screen, */
    memset((void *)0xD800, 0, 1000);        /* black, colour RAM too */
    VIC.bgcolor0 = COLOR_BLACK;             /* and the background, which is
                                               green on the map */
    VIC.bordercolor = COLOR_BLACK;
    ow_run(name);
}

#pragma code-name (push, "OWSTART")  /* (above: run once, then loaded over) */
/* The rest of the start, once the .hi file is in: the file past BSS, the
   game block, and the interrupt going, with the screen off, before the
   overlay (the disk waits for frames; the overlay draws the overworld and
   turns the screen on). Returns to main(), which then loads the overlay
   over this. */
static void start(void)
{
    hi_file[7] = 't';           /* past BSS (TAIL): ow-cpu.tl (and then
                                   roamcall.s's ow-cpu.rl) */
    hi_file[8] = 'l';
    while (!load3(hi_file)) {
        load_failed(hi_file, 0);
    }
    VIC.bordercolor = COLOR_BLACK;
    take_block();
    sm_init();
    st_names_init();            /* (stname.s: the names drawn) */
    sm_sprite(0);
    VIC.bgcolor0 = COLOR_BLACK;
    sm_blank(1);
    sm_show();
}
#pragma code-name (pop)

int main(void)
{
    unsigned char d, f, flipped;

    /* The C stack, which cc65 starts at the top of MAIN, into the tape
       buffer instead ($0334-$03FF, down from $0400), which nothing else
       here uses. (main() keeps nothing on it, and never returns.) */
    sm_stack();                 /* (the screen is off: the loader's doing) */

    if (OW->magic != OW_MAGIC) {
        /* (on the text screen's top row, as load_failed() writes: below
           it is stlow.s's code; PETSCII lower case as screen codes reads
           as capitals) */
        strcpy((char *)0x0400, "load openworld: it builds the world.");
        for (;;) {
        }
    }
    /* The engine's code past the screens, $5280-$59FF (OWTOP, HICODE), and
       its start-up at the start of the slot (OWSTART, above): a file of its
       own, so that this one is not 5K of empty screens longer. Nothing in
       it may run before this. */
    while (!load3(hi_file)) {
        load_failed(hi_file, 0);
    }
    start();
    if (area == AREA_DUNGEON) { /* back into a place: its program */
        into_dungeon(place_index);
    }
    if (area != AREA_HOME) {
        into_town(place_index);
    }
    fetch(world_file);          /* the overlay, over start()'s code */
    ov_enter();
    st_start();
    say_new_task();             /* (after the greeting, or the party) */

    POKE(0xC6, 0);              /* the keyboard's buffer emptied */
    publish();
    probe_stage(1);

    frame = sm_frame;
    for (;;) {
        /* The next frame after the last one handled: a step's build can
           run past an interrupt, and then this does not wait at all. */
        while (sm_frame == frame) {
            if (gen_state & 1) {
                gen_run(frame); /* a continent's build has the rest of it */
            } else if (moving) {
                ++idle;         /* how much of the frame is left over */
            }
        }
        if (moving) {
            ++walked;
        }
        if ((unsigned char)(sm_frame - frame) > 1) {
            ++late;
        }
        frame = sm_frame;
        PROBE_COUNTER = frame;
        if (after) {
            ov_after();
            after = 0;
            look_after();       /* (L's: the party among the people) */
        }

        if (moving) {
            if (freeze_at && moved == freeze_at && steps >= freeze_after) {
                publish();
                probe_stage(3);
                for (;;) {
                }
            }
            moved += speed;
            flipped = glide();
            if (flipped) {
                pre_dir = NONE;     /* the back screen is the old front */
                back_up = 0;
            }
            if (sm_npc_n) {
                sm_npcs();      /* the people move with the map */
            }
            if (moved == 8) {
                sm_sprite(hero_frame(dir, stride ^= 1));
            }
            if (flipped) {
                /* The old front is on show until the interrupt: build from
                   next frame, if the step has another character to go. */
                if (moved < 9) {
                    phase = SHIFT;
                }
            } else if (phase != BUILT) {
                build_some();
            } else if (moved > 12 && pre_dir == NONE) {
                /* Nothing left to build this step, and no flip before it
                   ends: shift the back screen for the next one now, if it
                   can be seen coming, so that the frame that ends this
                   step and starts that one need not (on NTSC it has no
                   room for it). If it goes another way after all, or none,
                   this is wasted, not wrong. */
                d = held();
                if (d == NONE && PEEK(0xC6)) {
                    d = key_dir(PEEK(0x277));
                }
                if (d != NONE) {
                    sm_shift(d);
                    pre_dir = d;
                }
            }
            if (moved == 16) {
                moving = 0;
                if (looking) {
                    look_step();    /* (the view's: no time passes) */
                } else {
                    ++steps;
                    ov_arrived();
                }
                publish();
            }
        } else if ((frame & 15) == 0 && !still) {
            /* Standing still, the hero idles between their two frames, as
               everyone in a fight does (walking, a step changes it twice),
               and the water flows. Not for a test that asks for still: a
               text dump marks a sprite by the middle of its pixels, which
               the bob moves, and when it is taken is the harness's. */
            sm_sprite(hero_frame(dir, stride ^= 1));
            sm_animate();
        }
        if (sm_mxwant && !moving && (frame & 3) == 2) {
            sm_npcs();          /* a crowd on a line: the next left out */
        }

        if (!moving && !flipped) {
            if (PEEK(0xC6) != 0) {
                probe_stage(1); /* not still: something is to be read */
            }
            d = held();
            if (d != NONE) {
                POKE(0xC6, 0);  /* a tap is a step, not two */
            } else {
                d = typed();
            }
            if (d != NONE) {
                sm_sprite(hero_frame(d, stride));
                f = 1;          /* (L's view goes anywhere: it wraps) */
                if (!looking) {
                    f = ov_can_step(d);
                }
                if (f) {
                    if (!looking) {
                        st_step();  /* the status over what was said */
                    }
                    dir = d;
                    moving = 1;
                    moved = 0;
                    /* On new land, a step at a pixel a frame while the
                       world's look is behind: so that the fog clears in
                       time, and the monsters' rolls at the edge of the
                       screen find land, not cloud. It is behind if it is
                       not done, or it is done but started three or more
                       steps back (it reaches 12 squares out, and the next
                       roll is 10 past where the hero stands). */
                    speed = walk;
                    if ((lag & (LAG_NEW | LAG_WAS_NEW))
                        && ((lag & LAG_BUSY) || (lag & LAG_STEPS) >= 3)
                        && !looking) {
                        speed = 1;
                    }
                    camx0 = (unsigned int)sm_ox * 8 + sm_fx;
                    camy0 = (unsigned int)sm_oy * 8 + sm_fy;
                    if (dir == pre_dir) {
                        phase = ROW;    /* shifted already */
                        back_up = 1;
                    } else {
                        phase = SHIFT;
                        build_some();   /* the edges in the next frames */
                    }
                    sm_sprite(hero_frame(dir, stride ^= 1));
                    if (!boat && !looking) {    /* a footstep */
                        sfx_step(tile_at(hx + dirdx[d], hy + dirdy[d]));
                    }
                    bumped = 0;
                } else if (bumped != d + 1 && !looking) {
                    /* A way not open yet: once a press, not every frame
                       it is held. */
                    bumped = d + 1;
                    ov_bump(d);
                }
            } else {
                bumped = 0;
                use();
                if (PEEK(0xC6) == 0) {
                    probe_stage(2);
                }
            }
        }
        /* What is left of the frame: the window's next job. */
        ov_idle();
        flipped = 0;
    }
    return 0;
}
