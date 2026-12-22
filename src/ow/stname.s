; SPDX-License-Identifier: GPL-3.0-or-later
; q4k -- the open world: the party's names under the map, in Puyallup.
;
; The text window is twenty lines, $E7-$FA (smooth.s, "The text window"):
; rows 22 and 23 and the top four lines of row 24. The party's lines
; (stlow.s's st_draw) put each member's health and magic on row 22 in the
; talk font, and the name under them in the intro's font, Puyallup, twelve
; lines high: row 23 and the four lines of row 24 that show. Puyallup is
; proportional, so a name is not characters of a font but pixels, drawn
; into characters of their own.
;
; The characters. A member has nine columns (stlow.s's slot: 1-9, 10-18,
; 19-27, 28-36), and each column of each slot two characters, one for row 23
; and one for row 24: 72 in all, out of the 96 the text window's font has
; ($A0-$FF, smooth.s's FONT). The other 24 keep their letters, which are all
; row 22's numbers and the draughts, arrows and gold need: the space ($C0),
; / and the digits ($CF-$D9), and the coin, draught and arrow ($FD-$FF). So
; the names take $A0-$BF, $C2-$CD and $DA-$F5, in pairs: a column's row-23
; character is the even code and its row-24 one the odd code after it, so
; that the column's twelve lines are twelve bytes in a row in the character
; set (only the first four of the odd one show). A column's codes never
; change; what is drawn is the characters' pictures.
;
; When. A name changes only in another program (owparty), so the names are
; drawn once, as the engine starts (st_names_init, OWSTART: the glyphs,
; tools/mkowpfont.py's, are included here and go with it), into a buffer
; of the 36 columns' twelve lines (NAMEBUF, in MAIN). st_names_put copies
; them into the character set when the party's lines are drawn. Anything
; said (stlow.s's sm_say) is written in the talk font, which wants all 96
; letters: sm_say puts the 72 back from the font (ow_font, OW-DATA's)
; first (there, in OWLO: MAIN has no room). names_in says which the 72
; hold, so each copy is made only once however often the lines or the
; messages are drawn: none while the game just walks.

        .export _st_names_init, st_names_put, st_names_cells, names_in
        .export _st_namebuf     ; (owiso.c copies from it)
        .import _party
        .importzp ptr1, ptr2, ptr3, tmp1, tmp2, tmp3, tmp4

CHARS     = $4800               ; smooth.s's
FONTCH    = CHARS + $A0 * 8     ; the text's letters ($4D00)
TEXTA     = $4000 + 22 * 40     ; the window's first row, in screen A ...
TEXTB     = $4400 + 22 * 40     ; ... and B
TEXTC     = $D800 + 22 * 40     ; and its colour
G_COUNT   = $CE35 + 86          ; the game block's party_count (stlow.s's)
ACTOR     = 21                  ; an Actor; its name at 4, NAME_LEN 9
A_NAME    = 4
NAME_MAX  = 8
SLOT      = 9                   ; columns a member
COLS      = SLOT * 4            ; 36 columns, of
PF_H      = 12                  ; twelve lines each
SLOT_PX   = SLOT * 8            ; a name is cut off at its slot's end
WHITE     = 1

; The 36 columns' pictures, column by column, and which the 72 characters
; hold: 0 the font's letters, 1 the names (sm_say clears it with an lsr).
; In MAIN past its code, in no file (cfg/c64-openworld.cfg's NAMEBSS;
; MAIN's end is checked against $4000 by smooth.s).
        .segment "NAMEBSS"
_st_namebuf:
NAMEBUF:  .res  COLS * PF_H
names_in: .res  1

; --- Resident ----------------------------------------------------------------

        .segment "CODE"

; st_names_put: the names into their characters, unless they are there.
; Clobbers A, X, Y, ptr1 and ptr2.
st_names_put:
        lda     names_in
        bne     @done
        inc     names_in
        lda     #<NAMEBUF
        sta     ptr1
        lda     #>NAMEBUF
        sta     ptr1+1
        lda     #<FONTCH
        sta     ptr2
        lda     #>FONTCH
        sta     ptr2+1
        ldx     #0              ; the column
@col:   ldy     #PF_H - 1
:       lda     (ptr1),y
        sta     (ptr2),y
        dey
        bpl     :-
        lda     ptr1            ; the next column's lines ...
        clc
        adc     #PF_H
        sta     ptr1
        bcc     :+
        inc     ptr1+1
:       inx                     ; ... and its pair of characters: past the
        lda     #16             ; space ($C0, and $C1 with it) and past
        cpx     #16             ; / and the digits ($CE-$D9: $CE is left
        bne     :+              ; out, for the pairs)
        lda     #16 + 2 * 8
:       cpx     #22
        bne     :+
        lda     #16 + 12 * 8
:       clc
        adc     ptr2
        sta     ptr2
        bcc     :+
        inc     ptr2+1
:       cpx     #COLS
        bne     @col
@done:  rts
        .assert $A0 + 2 * 16 = $C0 && $C2 + 2 * 6 = $CE && $DA + 2 * 14 <= $FD, error, "st_names_put's pairs"

; st_names_cells: each member's columns on rows 23 and 24, in white, in both
; screens. Clobbers A, X, Y and tmp1.
st_names_cells:
        lda     G_COUNT
        beq     @done
        asl     a               ; (party_count <= 4: no carry)
        asl     a
        asl     a
        adc     G_COUNT
        adc     #1
        sta     tmp1            ; the last column + 1: 9 a member, from 1
        ldx     #1
        ldy     #$A0
@col:   tya
        sta     TEXTA + 40,x
        sta     TEXTB + 40,x
        ora     #1
        sta     TEXTA + 80,x
        sta     TEXTB + 80,x
        lda     #WHITE
        sta     TEXTC + 40,x
        sta     TEXTC + 80,x
        iny
        iny
        cpy     #$C0
        bne     :+
        ldy     #$C2
:       cpy     #$CE
        bne     :+
        ldy     #$DA
:       inx
        cpx     tmp1
        bne     @col
@done:  rts

; --- Start-up ----------------------------------------------------------------

        .segment "OWSTART"

        .include "ow_pfont.inc"

; void st_names_init(void) -- each member's name drawn into NAMEBUF, as the
; engine starts (engine.c's start()); the characters still the font's.
; Each glyph's byte columns are ORed in at the pen's pixel, shifted right
; by its low three bits, across the column it lands in and the next; a
; name stops at the first letter that would not end in its slot.
mem     = tmp1                  ; the member
pen     = tmp2                  ; the pen, in pixels from the slot's left
idx     = tmp3                  ; the glyph
nxt     = tmp4                  ; the name's next letter
sft:    .res    1               ; (OWSTART is RAM: these go with it)
lines:  .res    1
ncol:   .res    1
cx:     .res    1
top:    .res    1
next:   .res    1
yy:     .res    1
hi:     .res    1
lo:     .res    1
slot:   .res    2               ; the member's first column in NAMEBUF

_st_names_init:
        lda     #0              ; (NAMEBSS is not cleared)
        sta     names_in
        tax
:       sta     NAMEBUF,x
        sta     NAMEBUF + COLS * PF_H / 2,x
        inx
        cpx     #COLS * PF_H / 2
        bne     :-
        sta     mem
        lda     #<NAMEBUF
        sta     slot
        lda     #>NAMEBUF
        sta     slot+1
@member:
        lda     mem
        cmp     G_COUNT
        bcc     :+
        rts
:       ldx     #0              ; ptr3: the name, at party[mem].name
        stx     ptr3+1
        asl     a
        asl     a
        sta     ptr3            ; mem * 4 ...
        asl     a
        asl     a
        adc     ptr3            ; ... + mem * 16 ...
        adc     mem             ; ... + mem: * 21 (no carry: under 84)
        adc     #<(_party + A_NAME)
        sta     ptr3
        lda     #>(_party + A_NAME)
        adc     #0
        sta     ptr3+1
        lda     #1
        sta     pen
        lda     #0
        sta     nxt
@letter:
        ldy     nxt
        cpy     #NAME_MAX
        bcs     @next
        lda     (ptr3),y
        beq     @next
        inc     nxt
        jsr     glyph           ; idx, or carry set if none
        bcs     @letter
        lda     pen             ; the pen past it: a letter that would not
        ldx     idx             ; end in the slot (less its spacing) is
        clc                     ; left out, and the rest of the name
        adc     pf_w,x
        cmp     #SLOT_PX + 2
        bcs     @next
        pha
        jsr     draw
        pla
        sta     pen
        jmp     @letter
@next:  lda     slot            ; the next member's slot
        clc
        adc     #SLOT * PF_H
        sta     slot
        bcc     :+
        inc     slot+1
:       inc     mem
        jmp     @member

; PETSCII in A to its glyph in idx: $20-$3F, $41-$5A, $C1-$DA, as
; mkowpfont.py has them; carry set for anything else.
glyph:  cmp     #$20
        bcc     @none
        cmp     #$40
        bcc     @low            ; $20-$3F: 0-31
        cmp     #$41
        bcc     @none
        cmp     #$5B
        bcc     @mid            ; $41-$5A: 32-57
        cmp     #$C1
        bcc     @none
        cmp     #$DB
        bcs     @none
        sbc     #$C1 - 58 - 1   ; $C1-$DA: 58-83 (carry clear: one less)
        bcs     @ok             ; (always)
@mid:   sbc     #$41 - 32 - 1   ; (carry clear here too)
        bcs     @ok
@low:   sbc     #$20 - 1
@ok:    sta     idx
        clc
        rts
@none:  sec
        rts

; Glyph idx at the pen, into the member's slot.
draw:   lda     #<pf_data       ; ptr1: its data, past the glyphs' before it
        sta     ptr1
        lda     #>pf_data
        sta     ptr1+1
        ldx     #0
@walk:  cpx     idx
        beq     @found
        lda     pf_th,x
        and     #$0F
        ldy     pf_nb,x
        beq     @skip
@add:   pha                     ; a column's lines, for each column
        clc
        adc     ptr1
        sta     ptr1
        bcc     :+
        inc     ptr1+1
:       pla
        dey
        bne     @add
@skip:  inx
        bne     @walk           ; (always)
@found: lda     pf_nb,x
        bne     :+
        rts                     ; no ink: a space
:
        sta     ncol
        lda     pf_th,x
        and     #$0F
        sta     lines
        lda     pf_th,x
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        sta     top
        lda     pen
        sta     cx
@col:   lda     cx              ; a byte column at pixel cx
        cmp     #SLOT_PX
        bcc     :+
        rts                     ; (past the slot)
:
        and     #7
        sta     sft
        lda     cx              ; ptr2: the slot's column it lands in, at
        lsr     a               ; the glyph's first line: slot + column
        lsr     a               ; * 12 + top
        lsr     a
        tax                     ; (the column, 0-8)
        asl     a
        asl     a
        sta     ptr2            ; column * 4 ...
        asl     a
        adc     ptr2            ; ... + column * 8
        adc     top
        adc     slot            ; (no carry until here: under 110)
        sta     ptr2
        lda     slot+1
        adc     #0
        sta     ptr2+1
        lda     #0              ; and the next column, 12 on, unless this
        cpx     #SLOT - 1       ; is the slot's last
        bcs     :+
        lda     #PF_H
:       sta     next
        ldy     #0
@line:  sty     yy
        lda     (ptr1),y        ; the glyph's line, shifted right across
        sta     hi              ; the two columns
        lda     #0
        ldx     sft
        beq     @put
:       lsr     hi
        ror     a
        dex
        bne     :-
@put:   sta     lo
        lda     hi
        ora     (ptr2),y
        sta     (ptr2),y
        lda     next
        beq     @nl
        clc
        adc     yy
        tay
        lda     lo
        ora     (ptr2),y
        sta     (ptr2),y
@nl:    ldy     yy
        iny
        cpy     lines
        bne     @line
        lda     ptr1            ; the glyph's next column
        clc
        adc     lines
        sta     ptr1
        bcc     :+
        inc     ptr1+1
:       lda     cx
        clc
        adc     #8
        sta     cx
        dec     ncol
        beq     :+
        jmp     @col
:       rts
