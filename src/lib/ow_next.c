/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * Where ow_back() goes from owtown or owparty (q4k/ow.h): owtown again for
 * a fight's spoils (OWB_SPOILS), and while a fight is set aside
 * (OW_ASIDE) owparty for the party screen (OWB_PARTY) or owtown, for the
 * help and the fight, or the engine (0).
 */

#include <q4k/ow.h>

const char *ow_next(void)
{
    if (OW_ASIDE) {
        return OWB->mode == OWB_PARTY ? "owparty" : "owtown";
    }
    return OWB->mode == OWB_SPOILS ? "owtown" : 0;
}
