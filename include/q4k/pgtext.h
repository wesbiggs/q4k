/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * q4k -- the party's making on a bitmap (src/ow/partytext.s, which says how
 * and where): words in the intro's font, Puyallup, and hints in the talk
 * screens' smaller one, for src/lib/ow_party.c in owparty.
 *
 * Colour is per 8x8 cell: a line in the big font (12 pixels high) colours
 * every cell it touches, so lines of different colours keep to character
 * rows of their own; PG_ROW(r) is the top of a line that has rows r and
 * r + 1 to itself. Lines of one colour may be closer (PG_PITCH).
 */

#ifndef Q4K_PGTEXT_H
#define Q4K_PGTEXT_H

#define PG_ROW(r)  (8 * (r) + 2)
#define PG_PITCH   13           /* one colour's lines, one under another */

extern unsigned int  pg_x;      /* the text's left, in pixels */
extern unsigned char pg_y;      /* its top line */
extern unsigned char pg_ink;    /* its colour, 0-15 */
extern unsigned char pg_w;      /* cells pg_say() clears and colours, and
                                   clips to; 0: as many as the text takes */

/* The bitmap shown and cleared (BASIC out, VIC bank 2); and the text
   screen again, as ow_back() wants it. */
void pg_open(void);
void pg_close(void);

/* The whole screen empty; or `rows` character rows from pg_y's. */
void pg_cls(void);
void __fastcall__ pg_clear(unsigned char rows);

/* s (cc65's PETSCII) in the big font at pg_x, pg_y: the x after it. DEL
   (0x7F) is a text cursor. */
unsigned int __fastcall__ pg_say(const char *s);
unsigned int __fastcall__ pg_measure(const char *s);

/* s in the talk screens' letters (the character ROM's, proportional, 8
   high) at pg_x on character row pg_y / 8: the x after it. */
unsigned int __fastcall__ pg_small(const char *s);

/* A line across the screen at pixel line pg_y. */
void pg_rule(void);

#endif /* Q4K_PGTEXT_H */
