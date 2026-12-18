/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * Quest for the King -- what a fight is fought with: the arms, the
 * bestiary, the draughts and the dice. The fight itself is the open world's
 * module (src/fight/, include/q4k/fight.h), which src/lib/ow_fight.c calls.
 */

#ifndef Q4K_BATTLE_H
#define Q4K_BATTLE_H

#include <q4k/game.h>   /* NUM_DUNGEONS */

/* What the shops sell runs from tier 1 to tier 6, each land a few tiers of
   it (gear_range() in shop.c). Dragonbane is a weapon past the last tier,
   which nothing sells, and the staff a wizard is given comes after it, so
   that the tiers stay where they were. Which is better is by attack (or
   defence), not by place in the list. */
#define NUM_WEAPONS 9
#define WPN_DAGGER  1
#define WPN_SHORT   2   /* the best anyone but a warrior can wield */
#define DRAGONBANE  7
#define WPN_STAFF   8
#define NUM_ARMOUR  8
#define ARM_ROBES   1   /* the best a wizard can wear */

extern const char *const   weapon_names[NUM_WEAPONS];
extern const unsigned char weapon_atk[NUM_WEAPONS];

extern const char *const   armour_names[NUM_ARMOUR];
extern const unsigned char armour_def[NUM_ARMOUR];
extern const unsigned char armour_slow[NUM_ARMOUR];  /* tenths of speed */

/* Bows are a second slot: you carry one as well as your weapon, and F in
   a fight shoots it. Index 0 is having none. Range is in squares, and a
   shot flies straight up, down, left or right. The hunting bow is what the
   smith gives an archer; nobody sells it. */
#define NUM_BOWS    6
#define BOW_HUNTING 1
#define BOW_SHORT   2   /* the best anyone but an archer can draw */

/* bow_names has one more entry than the bows: the bowyer's ten arrows,
   which the shop lists after them. The prices are the shop's (shop.c). */
extern const char *const   bow_names[NUM_BOWS + 1];
extern const unsigned char bow_atk[NUM_BOWS];
extern const unsigned char bow_range[NUM_BOWS];

/* The three kinds of gear a member carries. */
#define GEAR_WEAPON 0
#define GEAR_ARMOUR 1
#define GEAR_BOW    2

/* Whether member `who` may carry tier `idx` of `kind`, by their class; how
   good it is (attack or defence); and whether it would be better than what
   they have. */
unsigned char gear_allowed(unsigned char who, unsigned char kind,
                           unsigned char idx);
unsigned char gear_value(unsigned char kind, unsigned char idx);
unsigned char gear_better(unsigned char who, unsigned char kind,
                          unsigned char idx);
unsigned char *gear_slot(unsigned char who, unsigned char kind);
/* Whether anyone in the party has a bow, for the arrows. */
unsigned char party_has_bow(void);

/* The spells a wizard can learn, from books bought at the magic shop. Each
   costs magic (MP) to cast, and only the ones prepared can be: a wizard has
   spell_slots() of those, more as the party rises. */
#define SP_SPARK   0    /* a bolt of fire at one foe         */
#define SP_HEAL    1    /* mend one of the party             */
#define SP_WARD    2    /* everyone takes less, for the fight */
#define SP_SLEEP   3    /* the foes lose their next turns    */
#define SP_BOLT    4    /* lightning at one foe, far and hard */
#define SP_BLAZE   5    /* fire on every foe                 */
#define NUM_SPELLS 6
extern const char *const   spell_names[NUM_SPELLS];
extern const unsigned char spell_cost[NUM_SPELLS];
unsigned char spell_slots(void);
/* How many spells member `who` has prepared. */
unsigned char spells_ready(unsigned char who);

#define BATTLE_WON   0
#define BATTLE_FLED  1
#define BATTLE_DEAD  2

/* The bestiary. Out here rather than private to battle.c so that
   src/arena.c can put any of it on any field; nothing in the game itself
   reaches in. */
typedef struct {
    const char   *name;
    unsigned char hp, atk, def, xp;
    unsigned int  gold;
    unsigned char glyph, color;   /* how it looks on a field */
    unsigned char speed;          /* moves a turn, in tenths: 15 = 1.5 */
    unsigned char size;           /* squares a side; the glyphs run on
                                     from `glyph` in reading order */
    unsigned char shot, reach;    /* its ranged attack, and range in
                                     squares; left out, and so 0, for the
                                     many things that only close in */
    unsigned char kind;           /* what it shoots, SHOT_*: left out, an
                                     arrow; and in the top two bits its
                                     pronouns, MP_*: left out, "it" */
} Monster;

/* A monster's pronouns, in the top bits of `kind`: (kind >> 6) ^ 3 is
   actor.h's PRON_*, so that left out is PRON_IT, and PRON_THEY says a
   person, whose are rolled for each one in a fight, he, she or they
   (src/fight/fight.c), so a band of cutthroats may be all three. */
#define MP_IT      0x00
#define MP_HE      0x80           /* (PRON_HE ^ 3) << 6 */
#define MP_SHE     0x40
#define MP_PERSON  0xC0
#define SHOT_KIND  0x1F           /* kind & SHOT_KIND: the SHOT_* */
#define MF_FLY     0x20           /* it flies: at sea, over the deck too */

/* Wandering monsters, and the level each starts turning up at. */
typedef struct {
    unsigned char from;
    Monster       m;
} Wanderer;

extern const Wanderer      wanderers[];
/* wanderers[]'s places, for those picked by name (the dead L wakes:
   ow_fight.c). A monster added to the table is added here too, in its
   place: bestiary.c fails to compile if the two counts differ. */
enum {
    W_RAT, W_GOBLIN, W_WOLF, W_WASP, W_CUTTHROAT, W_BANDIT, W_SKELETON,
    W_BONE_ARCHER, W_OGRE, W_WRAITH, W_DRAKE, W_COUNT
};
extern const unsigned char num_wanderers;
extern const Monster       natives[];   /* two a biome, a continent's own */
extern const Monster       keepers[NUM_DUNGEONS];
extern const Monster       maldrath;

/* The most of one kind that come at once. The panel lists their health
   three to a row in two rows, so six is all it has room for. */
#define MAX_FOES 6

/* `name` (the bestiary's, with its article) for `n` of it, into `out`:
   "A goblin" for one, "5 goblins" for five (src/lib/foes_name.s). */
void __fastcall__ foes_name(char *out, const char *name, unsigned char n);

/* What one draught restores to member `who`.
 *
 * A share of their full health, not a fixed number. Twelve points was most of
 * a health bar at level one and nothing at level ten -- Maldrath hits for
 * about that much through plate, so drinking cost you a turn to stand still.
 * Damage scales with the game; the cure has to as well. */
#define POTION_SHARE 40   /* per cent of full health */
#define POTION_FLOOR 12   /* ...but never less than the old flat amount */
unsigned char potion_heal(unsigned char who);

/* Member `who` drinks one, if the party has one and it would do them any
   good. Returns how much it healed, or zero if nothing happened. Shared so
   the in-fight and on-the-map versions cannot drift apart. */
unsigned char drink_potion(unsigned char who);

/* Where the randomness comes from.
 *
 * cc65's rand() starts from a fixed seed, so without help every playthrough
 * meets the same monsters on the same squares. Sampling a timer at startup
 * is not enough either: the machine is doing the same thing at the same
 * cycle on every boot, and measured across runs the same seed comes up again
 * and again.
 *
 * The one thing here that genuinely is not repeatable is how long the player
 * takes to press a key. rng_stir() folds that in -- how long the wait was,
 * and where the CIA's free-running timer had got to -- and reseed() uses the
 * accumulated result. dungeon_build() seeds deliberately so a level is
 * reproducible, so anything calling it reseeds afterwards. */
void          rng_stir(unsigned int spins);
void          reseed(void);
extern unsigned int last_seed;
extern unsigned char last_chance, last_roll;   /* what reseed() last used */

#endif /* Q4K_BATTLE_H */
