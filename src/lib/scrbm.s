; SPDX-License-Identifier: GPL-3.0-or-later
; q4k -- a screen of text shown on a bitmap (q4k/scrbm.h).
;
; The shops, the inns and the talks with nobody whose portrait there is
; write the text screen as they always have, with conio and the panel, and
; the text dumps the tests take read it there; but it is not what is
; shown. A hires bitmap in VIC bank 1 is, drawn from it whenever the
; program waits for a key (scr_key()), a character row at a time where the
; row has changed since (two sums of its characters and colours say so):
;
;   row 0      the title, which is the name of whoever is spoken to or of
;              the shop, in the intro's font, Puyallup (src/ow/nametext.s),
;              over rows 0 and 1; row 1's rule goes under it, in row 2.
;              Drawn once, when the bitmap first comes up: its code is gone
;              once the bitmap is (q4k/scrbm.h's nt_draw()). Rows 1 and 2
;              of the text screen are not drawn.
;   rows 3-24  the rest in the talk screens' letters, the character ROM's
;              made proportional (src/ow/vic2/font.inc), as owtalk's
;              portraits show them: a row's words start where they start on
;              the text screen, and so does each run of them that two
;              spaces or a change of colour begins, so that lists and
;              prices still line up. A row of chline()'s rule is a line.
;
; Colour is per cell, the text's on black: the colour RAM's, which goes on
; standing for the text screen as it always has.
;
; The program says where the bitmap is (sb_bitmap, sb_screen, sb_d018) and
; draws the letters (sb_small()): owtown's bitmap is at $4000 and its
; cells' colours at $6000 (cfg/c64-owtown.cfg), owtalk's in the portrait's
; place, $6000 and $4000 (src/ow/talkpic.c). Assembly, not C, for owtalk's
; room: the C was three times the size.

        .export _scr_want, _scr_key, _scr_off
        .export _sb_x, _sb_row, _sb_cols, _sb_ink
        .import _sb_bitmap, _sb_screen, _sb_d018, _sb_small
        .import _nt_draw, _nt_bitmap, _nt_screen, _nt_x, _nt_cols, _nt_ink
        .import _cgetc
        .importzp ptr1, ptr2, ptr3, ptr4, tmp1, tmp2

TEXT    = $0400
COLRAM  = $D800
SPACE   = $20
RULE    = $40                   ; chline()'s character
FIRST   = 3                     ; rows 0-2 are the title's
RULE_AT = 3                     ; the pixel line a row's rule is on
TRULE   = 1                     ; the title's rule's, in row 2

tp      = ptr1                  ; the row's text, colours, cells, bitmap
cp      = ptr2
sp      = ptr3
bp      = ptr4

        .bss
_sb_x:    .res 2
_sb_row:  .res 1
_sb_cols: .res 1
_sb_ink:  .res 1
want:   .res 1                  ; scr_want() asked for it
up:     .res 1                  ; it is shown
sum1:   .res 25                 ; each row's sums, as last drawn
sum2:   .res 25
vic:    .res 4                  ; $DD00, $D011, $D016, $D018 as they were
buf:    .res 41                 ; a run of text, as the font's ASCII
rr:     .res 1                  ; the row
all:    .res 1                  ; sync: every row
start:  .res 1                  ; a run's first cell
next:   .res 1                  ; the next run's
ink:    .res 1
s1:     .res 1
s2:     .res 1
rfrom:  .res 1                  ; a rule's cells, pixel line and colour
rto:    .res 1
rline:  .res 1

        .code

; void scr_want(void): the screen blanked until the next scr_key() draws.
_scr_want:
        lda     want
        bne     :+
        inc     want
        lda     $D011
        and     #$6F            ; (bit 7, read, is the raster's)
        sta     $D011
:       rts

; unsigned char scr_key(void)
_scr_key:
        lda     want
        beq     @key
        lda     up
        bne     @sync
        jsr     open
        lda     $DD00
        sta     vic
        lda     $D011
        and     #$7F
        ora     #$10
        sta     vic+1
        lda     $D016
        sta     vic+2
        lda     $D018
        sta     vic+3
        lda     $DD02
        ora     #$03
        sta     $DD02
        lda     $DD00
        and     #$FC
        ora     #$02            ; bank 1
        sta     $DD00
        lda     _sb_d018
        sta     $D018
        lda     #$08            ; hires, 40 columns
        sta     $D016
        lda     #$3B            ; a bitmap, shown
        sta     $D011
        inc     up
        bne     @key
@sync:  lda     #0
        jsr     sync
@key:   jmp     _cgetc

; void scr_off(void)
_scr_off:
        lda     want
        beq     @done
        lda     up
        beq     @blank
:       bit     $D011           ; below the picture: no half frame of it
        bpl     :-
        lda     vic+1
        sta     $D011
        lda     vic+2
        sta     $D016
        lda     vic+3
        sta     $D018
        lda     vic
        and     #$03
        sta     tmp1
        lda     $DD00
        and     #$FC
        ora     tmp1
        sta     $DD00
        jmp     @off
@blank: lda     $D011
        and     #$7F
        ora     #$10
        sta     $D011
@off:   lda     #0
        sta     want
        sta     up
@done:  rts

; The title from row 0 (where it starts, its colour), the rest of the
; bitmap emptied, the rule under the title if row 1 has one; every row.
open:
        ldy     #0
:       lda     TEXT,y
        cmp     #SPACE
        bne     :+
        iny
        cpy     #40
        bne     :-
:       tya                     ; nt_x = y * 8
        asl
        asl
        asl
        sta     _nt_x
        lda     #0
        rol
        sta     _nt_x+1
        lda     #40
        sty     tmp1
        sec
        sbc     tmp1
        sta     _nt_cols
        lda     COLRAM,y
        and     #$0F
        sta     _nt_ink
        ldx     #0
@copy:  cpy     #40
        beq     @trim
        lda     TEXT,y
        jsr     ascii
        sta     buf,x
        inx
        iny
        bne     @copy
@trim:  dex
        bmi     @end
        lda     buf,x
        cmp     #SPACE
        beq     @trim
@end:   inx
        lda     #0
        sta     buf,x
        lda     _sb_bitmap
        sta     _nt_bitmap
        lda     _sb_bitmap+1
        sta     _nt_bitmap+1
        lda     _sb_screen
        sta     _nt_screen
        lda     _sb_screen+1
        sta     _nt_screen+1
        lda     #<buf           ; (before the rest goes over its code)
        ldx     #>buf
        jsr     _nt_draw
        lda     _sb_bitmap      ; rows 2-24 empty
        clc
        adc     #<640
        sta     ptr1
        lda     _sb_bitmap+1
        adc     #>640
        sta     ptr1+1
        ldx     #<(8000 - 640)
        lda     #>(8000 - 640)
        jsr     zero
        lda     _sb_screen
        clc
        adc     #80
        sta     ptr1
        lda     _sb_screen+1
        adc     #0
        sta     ptr1+1
        ldx     #<(1000 - 80)
        lda     #>(1000 - 80)
        jsr     zero
        lda     TEXT + 40
        cmp     #RULE
        bne     :+
        lda     #2
        jsr     rowptrs
        lda     #TRULE
        sta     rline
        lda     #0
        sta     rfrom
        lda     #40
        sta     rto
        lda     COLRAM + 40
        jsr     rule
:       lda     #1

; sync: A = 1, every row from FIRST drawn; 0, those whose sums changed.
sync:
        sta     all
        lda     #FIRST
        sta     rr
@row:   lda     rr
        jsr     rowptrs
        lda     #0
        sta     s1
        sta     s2
        tay
@sum:   lda     (cp),y          ; v = text ^ colour << 4
        asl
        asl
        asl
        asl
        eor     (tp),y
        sta     tmp1
        clc
        adc     s1
        sta     s1
        lda     s2              ; s2 = (s2 rotated left) ^ v
        asl
        adc     #0
        eor     tmp1
        sta     s2
        iny
        cpy     #40
        bne     @sum
        ldx     rr
        lda     all
        bne     @draw
        lda     s1
        cmp     sum1,x
        bne     @draw
        lda     s2
        cmp     sum2,x
        beq     @next
@draw:  lda     s1
        sta     sum1,x
        lda     s2
        sta     sum2,x
        jsr     drawrow
@next:  inc     rr
        lda     rr
        cmp     #25
        bne     @row
        rts

; Row rr of the text screen, drawn again (rowptrs is set for it).
drawrow:
        lda     bp              ; the bitmap's 320 bytes and the 40 cells empty
        sta     ptr1
        lda     bp+1
        sta     ptr1+1
        ldx     #<320
        lda     #>320
        jsr     zero
        lda     rr              ; (zero went through ptr1)
        jsr     rowptrs
        lda     #0
        ldy     #39
:       sta     (sp),y
        dey
        bpl     :-
        iny                     ; the first that is not a space
:       lda     (tp),y
        cmp     #SPACE
        bne     :+
        iny
        cpy     #40
        bne     :-
        rts
:       cmp     #RULE
        bne     @run
        sty     rfrom           ; a rule, as long as its run
:       iny
        cpy     #40
        beq     :+
        lda     (tp),y
        cmp     #RULE
        beq     :-
:       sty     rto
        lda     #RULE_AT
        sta     rline
        ldy     rfrom
        lda     (cp),y
        jmp     rule

@run:   sty     start           ; a run: to two spaces, a change of colour
        lda     (cp),y          ; or the end
        and     #$0F
        sta     ink
        ldx     #0
@ch:    lda     (tp),y
        jsr     ascii
        sta     buf,x
        inx
        iny
        cpy     #40
        beq     @end
        lda     (tp),y
        cmp     #SPACE
        bne     @ink
        cpy     #39
        beq     @end
        iny
        lda     (tp),y
        dey
        cmp     #SPACE
        beq     @end
        bne     @ch
@ink:   lda     (cp),y
        and     #$0F
        cmp     ink
        beq     @ch
@end:   lda     #0
        sta     buf,x
:       cpy     #40             ; the next run starts past the spaces
        beq     :+
        lda     (tp),y
        cmp     #SPACE
        bne     :+
        iny
        bne     :-
:       sty     next
        tya                     ; its cells, from this one's to the next's,
        sec                     ; coloured
        sbc     start
        sta     _sb_cols
        lda     ink
        sta     _sb_ink
        asl
        asl
        asl
        asl
        ldy     start
:       sta     (sp),y
        iny
        cpy     next
        bne     :-
        lda     start           ; sb_x = start * 8
        asl
        asl
        asl
        sta     _sb_x
        lda     #0
        rol
        sta     _sb_x+1
        lda     rr
        sta     _sb_row
        lda     #<buf
        ldx     #>buf
        jsr     _sb_small
        lda     rr              ; (sb_small's are cc65's pointers)
        jsr     rowptrs
        ldy     next
        cpy     #40
        bcs     :+
        jmp     @run
:       rts

; A rule on pixel line rline of row (bp, sp), cells rfrom to rto - 1, in
; colour A (its low nybble).
rule:
        asl
        asl
        asl
        asl
        ldy     rfrom
:       sta     (sp),y
        iny
        cpy     rto
        bcc     :-
        lda     #0              ; ptr1 = bp + rfrom * 8 + rline
        sta     tmp1
        lda     rfrom
        asl
        asl
        rol     tmp1
        asl
        rol     tmp1
        clc
        adc     rline
        bcc     :+
        inc     tmp1
:       clc
        adc     bp
        sta     ptr1
        lda     tmp1
        adc     bp+1
        sta     ptr1+1
        lda     rto
        sec
        sbc     rfrom
        tax
        ldy     #0
:       lda     #$FF
        sta     (ptr1),y
        tya
        clc
        adc     #8
        tay
        bcc     :+
        inc     ptr1+1
:       dex
        bne     :--
        rts

; tp, cp, sp, bp for row A: the text, its colours, the bitmap's cells and
; the bitmap. (tmp1-2 = A * 40.)
rowptrs:
        sta     rr
        ldx     #0
        stx     tmp2
        asl                     ; * 8
        asl
        asl
        sta     tmp1            ; (rows < 32: no carry yet)
        asl                     ; * 32
        rol     tmp2
        asl
        rol     tmp2
        clc
        adc     tmp1
        sta     tmp1
        bcc     :+
        inc     tmp2
:       lda     tmp1
        sta     tp
        sta     cp
        clc
        adc     _sb_screen
        sta     sp
        lda     tmp2
        adc     _sb_screen+1
        sta     sp+1
        lda     tmp2
        clc
        adc     #>TEXT
        sta     tp+1
        adc     #>(COLRAM - TEXT)
        sta     cp+1
        lda     tmp1            ; bp = bitmap + A * 40 * 8
        sta     bp
        lda     tmp2
        asl     bp
        rol
        asl     bp
        rol
        asl     bp
        rol
        sta     bp+1
        lda     bp
        clc
        adc     _sb_bitmap
        sta     bp
        lda     bp+1
        adc     _sb_bitmap+1
        sta     bp+1
        rts

; X/A (low, high) bytes of 0 from ptr1 on.
zero:
        stx     tmp1
        tax
        lda     #0
        tay
        cpx     #0
        beq     @rest
@page:  sta     (ptr1),y
        iny
        bne     @page
        inc     ptr1+1
        dex
        bne     @page
@rest:  ldx     tmp1
        beq     @done
@byte:  sta     (ptr1),y
        iny
        dex
        bne     @byte
@done:  rts

; A screen code as the font's ASCII: the lowercase set's letters, digits
; and signs; anything else a space.
ascii:
        and     #$7F            ; (reversed: as the letter)
        beq     @at
        cmp     #$1B
        bcc     @lower
        beq     @bracket
        cmp     #$1D
        beq     @bracket
        cmp     #$20
        bcc     @space
        cmp     #$40
        bcc     @ok
        beq     @space
        cmp     #$5B
        bcc     @ok
@space: lda     #SPACE
@ok:    rts
@at:    lda     #$40
        rts
@lower: ora     #$60            ; a-z
        rts
@bracket:
        ora     #$40            ; [ ]
        rts
