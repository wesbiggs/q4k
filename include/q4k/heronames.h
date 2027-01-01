/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * q4k -- the names the party is offered (src/lib/ow_party.c), which the
 * villagers without a name of their own are given too (src/owtalk.c).
 *
 * HERO_NAMES is HERO_NAME(name, pronouns) for each, which the module that
 * uses it defines first, so that each lays down what it wants of them where
 * it wants it (cc65 will not take a macro's name as an argument): ow_party.c a table of the
 * names and one of their pronouns (PRON_*, q4k/actor.h: the old forms of
 * the names, he or she, and they for the ones that are words or are
 * either), owtalk.c the names alone, packed end to end.
 */
#ifndef Q4K_HERONAMES_H
#define Q4K_HERONAMES_H

#define HERO_NAMES \
    HERO_NAME("Aldwin", PRON_HE)   HERO_NAME("Bramwell", PRON_HE) HERO_NAME("Caelan", PRON_HE)   \
    HERO_NAME("Doran", PRON_HE)    HERO_NAME("Elowen", PRON_SHE)  HERO_NAME("Faelan", PRON_HE)   \
    HERO_NAME("Gareth", PRON_HE)   HERO_NAME("Halvard", PRON_HE)  HERO_NAME("Isolde", PRON_SHE)  \
    HERO_NAME("Jorund", PRON_HE)   HERO_NAME("Kestrel", PRON_THEY) HERO_NAME("Lirael", PRON_SHE) \
    HERO_NAME("Maelis", PRON_SHE)  HERO_NAME("Neriah", PRON_SHE)  HERO_NAME("Orrin", PRON_HE)    \
    HERO_NAME("Perrin", PRON_HE)   HERO_NAME("Quenby", PRON_SHE)  HERO_NAME("Rowena", PRON_SHE)  \
    HERO_NAME("Sigrun", PRON_SHE)  HERO_NAME("Talwyn", PRON_THEY) HERO_NAME("Ulric", PRON_HE)    \
    HERO_NAME("Vesper", PRON_THEY) HERO_NAME("Wystan", PRON_HE)   HERO_NAME("Zephyr", PRON_THEY)
#define NUM_HERO_NAMES 24

#endif
