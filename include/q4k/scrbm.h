/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * q4k -- a screen of text shown on a bitmap (src/lib/scrbm.s, which says
 * how): the title in the intro's font, Puyallup, and the rest in the
 * talk screens' proportional letters, drawn from the text screen at $0400,
 * which the program writes as it always has and which is no longer shown.
 *
 * owtown's shops, inns and keepers' talks, and owtalk's talks with nobody
 * whose portrait there is, ask for it (scr_want()); every key they wait for
 * is scr_key(), which brings the bitmap up to date first.
 */

#ifndef Q4K_SCRBM_H
#define Q4K_SCRBM_H

/* The next scr_key() shows the text screen on the bitmap (the screen is
   blanked until then), and every scr_key() after brings it up to date;
   scr_off(): the text screen again, as it was. scr_off() with no bitmap
   up does nothing. */
void scr_want(void);
void scr_off(void);

/* A key, as cgetc() gives it: the bitmap brought up to date first, if it
   is wanted. */
unsigned char scr_key(void);

/* --- what the program provides ------------------------------------------ */

/* Where the bitmap and its cells' colours are, in VIC bank 1, and $D018's
   value for them. */
extern unsigned char *const sb_bitmap;
extern unsigned char *const sb_screen;
extern const unsigned char  sb_d018;

/* sb_small(): text (ASCII, 32-127) in the talk screens' letters at pixel
   sb_x of character row sb_row, ORed into the bitmap; sb_cols cells from
   sb_x / 8 are the text's, and it may clear and colour them (sb_ink, 0-15)
   as well. owtown's is src/ow/scrsmall.s, owtalk's src/ow/talkpic.c's. */
extern unsigned int  sb_x;
extern unsigned char sb_row, sb_cols, sb_ink;
void __fastcall__ sb_small(const char *ascii);

/* src/ow/nametext.s: the title in Puyallup, in character rows 0 and 1 of
   the bitmap at nt_bitmap (colours at nt_screen), which it empties first:
   nt_cols cells from nt_x, in nt_ink. In TITLECODE: only until the bitmap
   is first shown. */
extern unsigned int  nt_bitmap, nt_screen, nt_x;
extern unsigned char nt_cols, nt_ink;
void __fastcall__ nt_draw(const char *ascii);

#endif /* Q4K_SCRBM_H */
