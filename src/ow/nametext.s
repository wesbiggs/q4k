; SPDX-License-Identifier: GPL-3.0-or-later
; Quest for the King -- a screen's title in the intro's font: vic2orious's
; v2t.inc (assets/vic2/lib) with Puyallup, 12 point (build/v2t/font.inc,
; tools/mkgeosfont.py), for the screens of text that are shown on a bitmap
; (src/lib/scrbm.s, q4k/scrbm.h): owtown's shops, inns and keepers' talks,
; and owtalk's talks, the portraits' too (src/ow/talkpic.c).
;
; Drawn once, before the bitmap is shown: the code and the font are in
; TITLECODE and TITLEDATA, which run only at the start. In owtown they are
; in the bitmap's own bank (cfg/c64-owtown.cfg's TITLE area), below where
; the title goes, and in owtalk in the portrait's bank (HIGH): either way
; the bitmap's rows 2-24, or the portrait, are put over them afterwards.
; The font's file says RODATA; the Makefile's copy (build/ow/nt/font.inc)
; says TITLEDATA.
;
; Zero page: v2t.inc's 13 bytes at $3C, BASIC's, which nothing else in
; owtown or owtalk uses (owtalk's portrait has $22-$3B).
;
; Assembled -t none, as picshow.s is.

V2T_ZP = $3C

        .export _nt_draw
        .export _nt_bitmap, _nt_screen, _nt_x, _nt_cols, _nt_ink

        .segment "TITLECODE"    ; (its variables too: owtalk's BSS is full)

_nt_bitmap: .res 2              ; the bitmap drawn into (its row 0)
_nt_screen: .res 2              ; and its cells' colours
_nt_x:      .res 2              ; the title's left, in pixels
_nt_cols:   .res 1              ; the cells from nt_x / 8 it may take
_nt_ink:    .res 1              ; its colour, 0-15
text:       .res 2

; void __fastcall__ nt_draw(const char *ascii) -- character rows 0 and 1,
; all 40 cells, emptied and black; then the text (ASCII) at nt_x, two
; pixel lines down, clipped to nt_cols cells, the cells it is on coloured
; nt_ink.
_nt_draw:
        sta     text
        stx     text+1
        lda     _nt_bitmap
        sta     v2t_bitmap
        lda     _nt_bitmap+1
        sta     v2t_bitmap+1
        lda     _nt_screen
        sta     v2t_screen
        lda     _nt_screen+1
        sta     v2t_screen+1
        lda     #0
        sta     v2t_col
        sta     v2t_row
        sta     v2t_over
        sta     v2t_lead
        lda     #40
        sta     v2t_cols
        lda     #2
        sta     v2t_rows
        lda     #0
        jsr     v2t_clear
        lda     _nt_x
        sta     v2t_x
        lda     _nt_x+1
        sta     v2t_x+1
        lda     #2
        sta     v2t_y
        lda     _nt_cols
        sta     v2t_cols
        lda     _nt_ink
        asl
        asl
        asl
        asl
        sta     v2t_color
        lda     text
        ldy     text+1
        jmp     v2t_line

        .include "v2t.inc"
