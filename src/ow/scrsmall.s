; SPDX-License-Identifier: GPL-3.0-or-later
; Quest for the King -- owtown's words on its bitmap (src/lib/scrbm.s's
; sb_small(), q4k/scrbm.h): the talk screens' letters, the character ROM's
; lowercase set made proportional (src/ow/vic2/font.inc, tools/mkv2tfont.py;
; the Makefile's copy, build/ow/sm/font.inc, is in HIDATA), as owtalk's
; portrait shows them and owparty's hints are (partytext.s's pg_small, which
; this is): ORed into a character row at any x. The renderer has emptied the
; row and coloured its cells first. A run that a change of colour alone
; began goes on after the one before it rather than at its own column
; (flow, below): the help screen's keys and words.
;
; The bitmap is cfg/c64-owtown.cfg's, at $4000 (SB_BITMAP). Zero page:
; cc65's ptr1-4 and tmp2-4. Assembled -t none, as picshow.s is.

SB_BITMAP = $4000
SB_SCREEN = $6000
TEXT      = $0400
SPACE     = $20

        .export _sb_small
        .import _sb_x, _sb_row, _sb_ink
        .importzp ptr1, ptr2, ptr3, ptr4, tmp2, tmp3, tmp4

        .bss
sx:     .res    2               ; the next glyph's x (after: the text's end)
srow:   .res    1               ; the row last drawn on

        .segment "HICODE"

; void __fastcall__ sb_small(const char *ascii) -- the text (ASCII, 32-127)
; at sb_x on character row sb_row, up to the screen's right edge.
_sb_small:
        sta     ptr1
        stx     ptr1+1
        lda     _sb_row         ; ptr2 = the row's bitmap: row * 320
        sta     ptr2+1          ; (row * 256 ...
        lda     #0
        sta     ptr2
        lda     _sb_row         ; ... + row * 64)
        lsr
        ror     ptr2
        lsr
        ror     ptr2
        clc
        adc     ptr2+1
        adc     #>SB_BITMAP
        sta     ptr2+1
        jsr     flow
        lda     _sb_x
        sta     sx
        lda     _sb_x+1
        sta     sx+1
ch:     ldy     #0
        lda     (ptr1),y
        bne     :+
done:   lda     _sb_row
        sta     srow
        rts
:       sec                     ; X = glyph
        sbc     #32
        bcs     :+
        lda     #0
:       and     #$7F
        tax
        lda     sx+1            ; past the screen: done
        beq     :+
        lda     sx
        cmp     #<(320 - 8)
        bcc     :+
        bcs     done
:       lda     v2t_font_nb,x
        beq     adv
        lda     v2t_font_lo,x
        sta     ptr3
        lda     v2t_font_hi,x
        sta     ptr3+1
        lda     sx              ; ptr4 = the cell's bitmap bytes, tmp4 = x & 7
        and     #7
        sta     tmp4
        lda     sx
        and     #$F8
        clc
        adc     ptr2
        sta     ptr4
        lda     sx+1
        adc     ptr2+1
        sta     ptr4+1
        ldy     #7
@line:  lda     (ptr3),y        ; the glyph's line, shifted right by x & 7
        sta     tmp2            ; into tmp2 (this cell) and tmp3 (the next)
        lda     #0
        sta     tmp3
        ldx     tmp4
        beq     :++
:       lsr     tmp2
        ror     tmp3
        dex
        bne     :-
:       lda     tmp2
        ora     (ptr4),y
        sta     (ptr4),y
        tya
        ora     #8
        tay
        lda     tmp3
        ora     (ptr4),y
        sta     (ptr4),y
        tya
        and     #7
        tay
        dey
        bpl     @line
adv:    ldy     #0              ; x += its width
        lda     (ptr1),y
        sec
        sbc     #32
        bcs     :+
        lda     #0
:       and     #$7F
        tax
        lda     v2t_font_w,x
        clc
        adc     sx
        sta     sx
        bcc     :+
        inc     sx+1
:       inc     ptr1
        bne     :+
        inc     ptr1+1
:       jmp     ch

; A run that follows the one before it on the row by one space or none
; (a change of colour split them) goes on after it, at the next cell but
; one space on from where that one ended: sb_x moves left, never right,
; and the cells it takes from the one before are coloured sb_ink. Two
; spaces or more before it, and it keeps its column, so that tables line
; up. (The run before is the last drawn, if it was on this row.)
flow:   lda     _sb_row
        cmp     srow
        bne     @keep
        lda     _sb_x+1         ; tmp2 = its cell
        lsr
        lda     _sb_x
        ror
        lsr
        lsr
        sta     tmp2
        cmp     #2
        bcc     @keep
        lda     ptr2+1          ; ptr4 = the row's text: TEXT + (ptr2 -
        sec                     ; the bitmap) / 8
        sbc     #>SB_BITMAP
        sta     ptr4+1
        lda     ptr2
        lsr     ptr4+1
        ror
        lsr     ptr4+1
        ror
        lsr     ptr4+1
        ror
        sta     ptr4
        lda     ptr4+1
        clc
        adc     #>TEXT
        sta     ptr4+1
        ldy     tmp2
        dey
        lda     (ptr4),y
        cmp     #SPACE
        bne     :+
        dey
        lda     (ptr4),y
        cmp     #SPACE
        beq     @keep
:       lda     sx              ; x = (the end + 10) & ~7: tmp3/tmp4
        clc
        adc     #10
        and     #$F8
        sta     tmp3
        lda     sx+1
        adc     #0
        sta     tmp4
        lda     tmp3            ; not past sb_x
        cmp     _sb_x
        lda     tmp4
        sbc     _sb_x+1
        bcs     @keep
        lda     tmp3
        sta     _sb_x
        lda     tmp4
        sta     _sb_x+1
        lsr                     ; its cells, to tmp2, coloured
        lda     tmp3
        ror
        lsr
        lsr
        tay
        lda     ptr4+1
        clc
        adc     #>(SB_SCREEN - TEXT)
        sta     ptr4+1
        lda     _sb_ink
        asl
        asl
        asl
        asl
:       sta     (ptr4),y
        iny
        cpy     tmp2
        bcc     :-
@keep:  rts

        .include "font.inc"
