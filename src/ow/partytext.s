; SPDX-License-Identifier: GPL-3.0-or-later
; Quest for the King -- the party's making on a bitmap: vic2orious's v2t.inc
; (assets/vic2/lib) for src/lib/ow_party.c (q4k/pgtext.h).
;
; owparty's screens are a hires bitmap, not text, so that their words can
; be in the intro's font: Puyallup, 12 point (build/v2t/font.inc, made by
; tools/mkgeosfont.py from assets/fonts/puyallup.cvt). The hints at the
; foot of a page are in the talk screens' letters instead (pg_small): the
; character ROM's lowercase set, proportional and eight high, from
; src/ow/vic2/font.inc (tools/mkv2tfont.py), whose tables are in scope rom::
; so as not to meet the big font's. Smaller and plainer, it fits where the
; big font does not.
;
; VIC bank 2: the screen (the cells' colours) at $8000, the figures'
; sprite blocks copied to $8400 (blocks 16-27 of the bank: q4k/owfig.h's
; fig_ptrs and fig_blk say so to ow_figure.c), the bitmap at $A000 under
; BASIC, which is out ($01 = $36) from pg_open() to pg_close(): v2t.inc
; ORs glyphs in, so the bitmap must read back as RAM. The program is below
; $8000 (cfg/c64-owparty.cfg). Nothing the game keeps between programs is
; in $4000-$BFFF.
;
; Colour is per 8x8 cell, foreground << 4 on black: a line in the big font
; colours the cells it touches, so lines of different colours must not
; share a character row (ow_party.c lays them out in rows of their own).
;
; Zero page: v2t.inc's 13 bytes at $1D (BASIC's, past cc65's), and cc65's
; ptr1-4 and tmp1-4. Assembled -t none, as intro.s is.

        .export _pg_x, _pg_y, _pg_ink, _pg_w
        .export _pg_open, _pg_close, _pg_cls, _pg_clear
        .export _pg_say, _pg_measure, _pg_small, _pg_rule
        .import _ow_figs, _fig_ptrs, _fig_blk
        .importzp ptr1, ptr2, ptr3, ptr4, tmp1, tmp2, tmp3, tmp4

BITMAP  = $A000
SCREEN  = $8000
FIGSPR  = $8400                         ; the figures' 12 blocks, 16-27 in the bank
FIGBLK  = (FIGSPR - SCREEN) / 64
V2T_BITMAP = BITMAP
V2T_SCREEN = SCREEN

        .bss
_pg_x:  .res    2                       ; the text's left, in pixels
_pg_y:  .res    1                       ; its top line
_pg_ink: .res   1                       ; its colour, 0-15
_pg_w:  .res    1                       ; cells pg_say clears and colours (0: the text's)
buf:    .res    41                      ; the text as v2t's codes (ASCII)
sx:     .res    2                       ; pg_small's x
si:     .res    1                       ; and where it is in buf

        .scope  rom                     ; the talk screens' font, for pg_small
        .include "vic2/font.inc"
        .endscope

        .code

; void pg_open(void) -- the bitmap shown, cleared, the figures' blocks in
; its bank; the screen stays on or off as it was.
_pg_open:
        lda     #$36                    ; BASIC out: the bitmap is under it
        sta     $01
        lda     #<_ow_figs              ; the figures' blocks into the bank
        sta     ptr1
        lda     #>_ow_figs
        sta     ptr1+1
        lda     #<FIGSPR
        sta     ptr2
        lda     #>FIGSPR
        sta     ptr2+1
        ldx     #3                      ; 12 blocks: 768 bytes
        ldy     #0
:       lda     (ptr1),y
        sta     (ptr2),y
        iny
        bne     :-
        inc     ptr1+1
        inc     ptr2+1
        dex
        bne     :-
        lda     #<(SCREEN + $3F8)       ; ow_figure.c's sprite pointers, and
        sta     _fig_ptrs               ; what to add to ow_figs' block number
        lda     #>(SCREEN + $3F8)
        sta     _fig_ptrs+1
        lda     #>_ow_figs              ; tmp1 = ow_figs / 64 (its low byte)
        sta     tmp1
        lda     #<_ow_figs
        asl
        rol     tmp1
        asl
        rol     tmp1
        lda     #FIGBLK
        sec
        sbc     tmp1
        sta     _fig_blk
        jsr     _pg_cls
        lda     $DD02                   ; VIC bank 2
        ora     #$03
        sta     $DD02
        lda     $DD00
        and     #$FC
        ora     #$01
        sta     $DD00
        lda     #$08                    ; screen at +$0000, bitmap at +$2000
        sta     $D018
        lda     #$08                    ; hires, 40 columns
        sta     $D016
        lda     $D011                   ; bitmap, 25 rows, the screen on or off
        and     #$10
        ora     #$2B
        sta     $D011
        rts

; void pg_close(void) -- the text screen again ($0400, the lowercase set),
; BASIC back in, and the VIC's bank 0, as ow_back() wants them.
_pg_close:
:       bit     $D011                   ; below the screen: no half frame of it
        bpl     :-
        lda     $D011
        and     #$1F                    ; (bit 7 is the raster's: 0)
        sta     $D011
        lda     $DD00
        ora     #$03
        sta     $DD00
        lda     #$17
        sta     $D018
        lda     #$C8
        sta     $D016
        lda     #$37
        sta     $01
        rts

; void pg_cls(void) -- the whole screen black and empty.
_pg_cls:
        lda     #0
        sta     _pg_y
        lda     #25

; void __fastcall__ pg_clear(unsigned char rows) -- `rows` character rows
; from pg_y's emptied, all 40 cells, their colour black.
_pg_clear:
        sta     v2t_rows
        lda     _pg_y
        lsr
        lsr
        lsr
        sta     v2t_row
        lda     #0
        sta     v2t_col
        lda     #40
        sta     v2t_cols
        lda     #0
        jmp     v2t_clear

; unsigned int __fastcall__ pg_measure(const char *s) -- its width in pixels.
_pg_measure:
        jsr     conv
        lda     #<buf
        ldy     #>buf
        jmp     v2t_measure

; unsigned int __fastcall__ pg_say(const char *s) -- s in the big font at
; pg_x, pg_y in pg_ink: the cells it covers (pg_w of them from pg_x's, if
; that is not 0: clipped to them) cleared on the font's lines and coloured
; first. Returns the x after it.
_pg_say:
        jsr     conv
        lda     _pg_x
        sta     v2t_x
        lda     _pg_x+1
        sta     v2t_x+1
        lda     _pg_y
        sta     v2t_y
        lda     _pg_ink
        asl
        asl
        asl
        asl
        sta     v2t_color
        lda     _pg_w
        bne     @cols
        lda     #<buf                   ; cells = (x & 7 + width + 7) / 8
        ldy     #>buf
        jsr     v2t_measure
        stx     tmp1
        sta     ptr1
        lda     _pg_x
        and     #7
        clc
        adc     #7
        adc     ptr1
        bcc     :+
        inc     tmp1
:       ldx     #3
:       lsr     tmp1
        ror
        dex
        bne     :-
@cols:  sta     v2t_cols
        lda     #0
        sta     v2t_over
        lda     #<buf
        ldy     #>buf
        jsr     v2t_line
        lda     v2t_xlo
        ldx     v2t_xhi
        rts

; unsigned int __fastcall__ pg_small(const char *s) -- s in the talk
; screens' letters (the character ROM's lowercase set, proportional, 8
; high: src/ow/vic2/font.inc, the rom:: tables here) at pg_x on character
; row pg_y / 8, in pg_ink: ORed in, and the cells each glyph touches
; coloured. Returns the x after it.
_pg_small:
        jsr     conv
        lda     _pg_y                   ; ptr2 = the row's bitmap, ptr1 its colours
        lsr
        lsr
        lsr
        tax
        lda     v2t_r320lo,x
        sta     ptr2
        lda     v2t_r320hi,x
        clc
        adc     #>BITMAP
        sta     ptr2+1
        lda     v2t_r40lo,x
        sta     ptr1
        lda     v2t_r40hi,x
        clc
        adc     #>SCREEN
        sta     ptr1+1
        lda     _pg_ink
        asl
        asl
        asl
        asl
        sta     tmp1
        lda     _pg_x
        sta     sx
        lda     _pg_x+1
        sta     sx+1
        lda     #0
        sta     si
smch:   ldx     si
        lda     buf,x
        bne     :+
        jmp     smdone
:       sec                             ; X = glyph
        sbc     #32
        bcs     :+
        lda     #0
:       and     #$7F
        tax
        lda     sx+1                    ; past the screen: done
        beq     :+
        lda     sx
        cmp     #<(320 - 8)
        bcc     :+
        jmp     smdone
:       lda     rom::v2t_font_nb,x
        beq     smadv
        lda     rom::v2t_font_lo,x
        sta     ptr3
        lda     rom::v2t_font_hi,x
        sta     ptr3+1
        lda     sx                      ; ptr4 = the cell's bitmap bytes, tmp4 = x & 7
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
@row:   lda     (ptr3),y                ; the glyph's line, shifted right by x & 7
        sta     tmp2                    ; into tmp2 (this cell) and tmp3 (the next)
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
        bpl     @row
        lda     sx+1                    ; colour its cell and the next: x / 8
        lsr
        lda     sx
        ror
        lsr
        lsr
        tay
        lda     tmp1
        sta     (ptr1),y
        cpy     #39
        bcs     smadv
        iny
        sta     (ptr1),y
smadv:  ldx     si                      ; x += its width
        lda     buf,x
        sec
        sbc     #32
        bcs     :+
        lda     #0
:       and     #$7F
        tax
        lda     rom::v2t_font_w,x
        clc
        adc     sx
        sta     sx
        bcc     :+
        inc     sx+1
:       inc     si
        jmp     smch
smdone: lda     sx
        ldx     sx+1
        rts

; void pg_rule(void) -- a line across the screen: pixel line pg_y & 7 of
; character row pg_y / 8, in pg_ink.
_pg_rule:
        lda     _pg_y
        lsr
        lsr
        lsr
        tax
        lda     _pg_y
        and     #7
        clc
        adc     v2t_r320lo,x
        sta     ptr2
        lda     v2t_r320hi,x
        adc     #>BITMAP
        sta     ptr2+1
        lda     v2t_r40lo,x
        sta     ptr1
        lda     v2t_r40hi,x
        clc
        adc     #>SCREEN
        sta     ptr1+1
        lda     _pg_ink
        asl
        asl
        asl
        asl
        ldy     #39
:       sta     (ptr1),y
        dey
        bpl     :-
        ldx     #40
@cell:  ldy     #0
        lda     #$FF
        sta     (ptr2),y
        lda     ptr2
        clc
        adc     #8
        sta     ptr2
        bcc     :+
        inc     ptr2+1
:       dex
        bne     @cell
        rts

; The text at A/X (PETSCII, as cc65's strings and the keyboard have it)
; into buf as v2t's codes, ASCII: $41-$5A (unshifted, lower case) and
; $C1-$DA (shifted, capitals) moved, the rest as they are (DEL, 127, is the
; font's cursor). At most 40.
conv:
        sta     ptr1
        stx     ptr1+1
        ldy     #0
@l:     lda     (ptr1),y
        beq     @end
        cmp     #$41
        bcc     @ok
        cmp     #$5B
        bcc     @lo
        cmp     #$C1
        bcc     @ok
        cmp     #$DB
        bcs     @ok
        and     #$7F
        bne     @ok
@lo:    ora     #$20
@ok:    sta     buf,y
        iny
        cpy     #40
        bne     @l
@end:   lda     #0
        sta     buf,y
        rts

        .include "v2t.inc"
