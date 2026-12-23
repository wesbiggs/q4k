/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * Quest for the King -- the intro: the story, scrolled up the screen before
 * the party is made. A program of its own, between the bootstrap and
 * owparty.
 *
 * F1 on the splash screen is a new game: the bootstrap (src/openworld.c)
 * builds the lands and then loads this over itself, with OWB_NEW in the
 * hand-off block (q4k/ow.h), as owseed does after its seed. It scrolls the
 * story (src/ow/intro.s, a page that tools/mkintro.py makes from
 * assets/intro.txt) until a key or the fire button, takes that key, and
 * loads owparty over itself, which makes the party. OWB_QUICK, the tests'
 * quick start, goes straight on to owparty.
 *
 * Linked with cfg/c64-owintro.cfg: the program is below $4000, but for some
 * of its pictures at $4400, and the scroll's two bitmaps and their colours
 * are in $4000-$BFFF, which nothing the game keeps between programs uses (owparty's engine reloads OW-DATA).
 */

#include <conio.h>

#include <q4k/ow.h>
#include <q4k/probe.h>

void __fastcall__ intro_scroll(unsigned char frames);

int main(void)
{
    if (OWB->mode != OWB_QUICK) {
        /* The tests type their keys once a program says it is ready: the
           first one ends this, the rest are owparty's. */
        probe_stage(1);
        /* About 12 pixels a second (a line and a bit) on either. */
        intro_scroll(OW->video == OW_NTSC ? 5 : 4);
        if (kbhit()) {
            cgetc();            /* the key that ended it */
        }
    }
    ow_run("owparty");
    return 0;
}
