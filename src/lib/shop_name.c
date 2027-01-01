/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Quest for the King -- the shops' names, by kind (SHOP_*, town_data.h):
   what heads a shop's screen (shop.c's shop_open()) and what its sign
   outside says when the party walks into it (src/owiso.c's sign()). A
   module of its own, so that only the programs that name a shop carry
   them (owtown and owiso). */

#include <q4k/shop.h>

const char *const shop_names[5] = {
    "The Smithy",               /* SHOP_WEAPON */
    "The Armourer",             /* SHOP_ARMOUR */
    "The Apothecary",           /* SHOP_ITEM */
    "The Bowyer",               /* SHOP_BOW */
    "The Magic Shop",           /* SHOP_MAGIC */
};
