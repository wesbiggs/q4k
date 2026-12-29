/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * Where ow_back() goes from owtown or owparty (q4k/ow.h): owtown again for
 * a fight's spoils (OWB_SPOILS), and while a fight is set aside
 * (OW_ASIDE) owparty for the party screen (OWB_PARTY) or owtown, for the
 * help and the fight, or on with the game (0: ow_home()).
 */

#include <stddef.h>

#include <q4k/music_map.h>
#include <q4k/ow.h>
#include <q4k/owgame.h>

/* What ow_back.s and ow_play.s have by address or number. */
typedef char ow_reu_at[2 * (0x02A7 + offsetof(OwWorld, reu) == 0x02A8) - 1];
typedef char ow_tune_at[2 * (0x02A7 + offsetof(OwWorld, tune) == 0x02EB) - 1];
typedef char g_area_at[2 * (OWG_ADDR + offsetof(OwGame, area) == 0xCE9C) - 1];
typedef char g_x_at[2 * (OWG_ADDR + offsetof(OwGame, x) == 0xCEA0) - 1];
typedef char g_quiet_at[2 * (OWG_ADDR + offsetof(OwGame, quiet) == 0xCEBF) - 1];
typedef char town_music[2 * (MUSIC_TOWN == AREA_TOWN + 1) - 1];
typedef char castle_music[2 * (MUSIC_CASTLE == AREA_CASTLE + 1) - 1];
typedef char dungeon_music[2 * (MUSIC_DUNGEON == AREA_DUNGEON + 1) - 1];

const char *ow_next(void)
{
    if (OW_ASIDE) {
        return OWB->mode == OWB_PARTY ? "owparty" : "owtown";
    }
    return OWB->mode == OWB_SPOILS ? "owtown" : 0;
}
