/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * Quest for the King -- a member's figure on a page of owparty's (q4k/owfig.h):
 * the party's making and the party screen.
 */

#include <c64.h>
#include <conio.h>
#include <peekpoke.h>

#include <q4k/actor.h>
#include <q4k/owfig.h>
#include <q4k/owgame.h>

extern const unsigned char ow_figs[];

static unsigned char fig_bob;

/* Where the VIC's sprite pointers are, and what to add to ow_figs' block
   number for the blocks it sees: the text screen's, in bank 0, unless the
   program moved them (owparty's bitmap, src/ow/partytext.s). */
unsigned char *fig_ptrs = (unsigned char *)0x07F8;
unsigned char  fig_blk;

void fig_colours(unsigned char who)
{
    VIC.spr0_color = OWG_DRESS(G->tunic[who]);
    VIC.spr1_color = OWG_SKIN(G->tunic[who]);
}

void fig_show(unsigned char who, unsigned char col, unsigned char row)
{
    unsigned int x = 24 + col * 8;

    VIC.spr0_x      = (unsigned char)x;
    VIC.spr0_y      = 50 + row * 8;
    VIC.spr1_x      = VIC.spr0_x;       /* their skin, hi-res, over it */
    VIC.spr1_y      = VIC.spr0_y;
    VIC.spr_hi_x    = x > 255 ? 3 : 0;
    fig_colours(who);
    VIC.spr_mcolor0 = COLOR_GRAY1;      /* the outline: black on the map and
                                           in a fight, but this is black */
    VIC.spr_mcolor  = 1;
    VIC.spr_exp_x   = 3;
    VIC.spr_exp_y   = 3;
    fig_bob = 0xFF;                     /* (fig_key() sets the frame) */
    VIC.spr_ena     = 3;
}

unsigned char fig_key(unsigned char who)
{
    unsigned char b;

    do {                        /* (once even with a key waiting: the
                                   pointers are set here and nowhere else) */
        b = (PEEK(0xA2) >> 4) & 1;
        if (b != fig_bob) {
            fig_bob = b;
            b += (unsigned char)((unsigned int)ow_figs >> 6) + fig_blk
                 + (party[who].cls << 1);
            fig_ptrs[0] = b;
            fig_ptrs[1] = b + 6;        /* (the skins follow the figures) */
        }
    } while (!kbhit());
    return cgetc();
}

void fig_step(unsigned char who, unsigned char skin, unsigned char back)
{
    unsigned char t = G->tunic[who];
    unsigned char c = skin ? OWG_SKIN(t) : OWG_DRESS(t);

    if (back) {
        c = c <= 1 ? 15 : c - 1;
    } else {
        c = c == 15 ? 1 : c + 1;
    }
    G->tunic[who] = skin ? (c << 4) | OWG_DRESS(t) : (t & 0xF0) | c;
    fig_colours(who);
}

void fig_swap(unsigned char a, unsigned char b)
{
    static Actor t;
    unsigned char c;

    t = party[a];
    party[a] = party[b];
    party[b] = t;
    c = G->tunic[a];
    G->tunic[a] = G->tunic[b];
    G->tunic[b] = c;
}

void fig_off(void)
{
    VIC.spr_ena = 0;            /* (the disk's icon, ow_disk.s, sets the
                                   rest of the VIC's sprites as it wants) */
}
