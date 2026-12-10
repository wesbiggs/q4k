; SPDX-License-Identifier: GPL-3.0-or-later
; Quest for the King -- a screen's title in the intro's font: vic2orious's
; v2t.inc (assets/vic2/lib) with Puyallup, 12 point (build/v2t/font.inc,
; tools/mkgeosfont.py), for the screens of text that are shown on a bitmap
; (src/lib/scrbm.s, q4k/scrbm.h): owtown's shops, inns and keepers' talks,
; and owtalk's talks, the portraits' too (src/ow/talkpic.c).
;
; The code and the font are in TITLECODE and TITLEDATA. In owtalk they
; are in the portrait's bank (HIGH), below where the title goes, and the
; bitmap's rows 2-24, or the portrait, are put over them once the title is
; drawn: there it is drawn once, before the bitmap is shown. owtown's file
; has them in the bitmap's own bank (cfg/c64-owtown.cfg's TITLE area), and
; main() copies them first thing to TRUN, $C040, above its BSS, where they
; are linked to run and where they stay: its help screen's headings are
; drawn with them too. The font's file says RODATA; the Makefile's copy
; (build/ow/nt/font.inc) says TITLEDATA.
;
; Zero page: v2t.inc's 13 bytes at $3C, BASIC's, which nothing else in
; owtown or owtalk uses (owtalk's portrait has $22-$3B).
;
; Assembled -t none, as picshow.s is.

V2T_ZP = $3C

        .export _nt_draw
        .export _nt_bitmap, _nt_screen
        .import _sb_x, _sb_row, _sb_cols, _sb_ink

        .segment "TITLECODE"    ; (its variables too: owtalk's BSS is full)

_nt_bitmap: .res 2              ; the bitmap drawn into
_nt_screen: .res 2              ; and its cells' colours
text:       .res 2

; void __fastcall__ nt_draw(const char *ascii) -- character rows sb_row
; and sb_row + 1 (scrbm.s's variables), emptied and black from sb_x's cell
; to the right edge; then the text (ASCII) at sb_x, two pixel lines down,
; clipped to sb_cols cells, the cells it is on coloured sb_ink.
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
        sta     v2t_over
        sta     v2t_lead
        lda     _sb_x+1         ; the cell: nt_x / 8
        lsr
        lda     _sb_x
        ror
        lsr
        lsr
        sta     v2t_col
        eor     #$FF            ; 40 - it
        sec
        adc     #40
        sta     v2t_cols
        lda     _sb_row
        sta     v2t_row
        asl
        asl
        asl
        ora     #2
        sta     v2t_y
        lda     #2
        sta     v2t_rows
        lda     #0
        jsr     v2t_clear
        lda     _sb_x
        sta     v2t_x
        lda     _sb_x+1
        sta     v2t_x+1
        lda     _sb_cols
        sta     v2t_cols
        lda     _sb_ink
        asl
        asl
        asl
        asl
        sta     v2t_color
        lda     text
        ldy     text+1
        jmp     v2t_line

        .include "v2t.inc"
