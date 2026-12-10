; SPDX-License-Identifier: GPL-3.0-or-later
; Quest for the King -- the multicolour fight: the party's names in
; Puyallup, as the open world's party lines have them (src/ow/stname.s).
;
; Under the field (fight.c's panel) each member has ten columns, and the
; name is twelve lines high in its last nine: rows 21 and 22, the top four
; lines of row 22's characters and none of the rest. Puyallup is
; proportional, so a name is pixels, drawn into characters of its own: a
; column's row-21 character is an even code and its row-22 one the odd
; code after it, so the column is sixteen bytes in a row in the character
; set. 36 columns, 72 characters, in two runs:
;
;   columns  0-15  $E0-$FF, the letters' last 32 ($4F00-$4FFF): the ROM's
;                  graphics, which the fight never writes (fight.c's t_ch
;                  makes them of no PETSCII it is given)
;   columns 16-35  $58-$7F, the field's last 40 ($4AC0-$4BFF): no field
;                  uses them (tools/mkfields.py's MAXCHARS)
;
; so a party of one or two takes none of the field's. Before them in the
; letters, $DD-$DF ($4EE8-$4EFF), are the coin, the draught and the arrow
; of the open world's party lines (tools/mkowfont.py's, ow_icons.inc), for
; the panel's gold, draughts and arrows: ROM graphics too, which no text
; in the fight has. fight.c's show_party puts the codes on the screen;
; fn_buf is the three pictures and then the 36 columns, as the character
; set wants them, which fight_run copies there in two pieces once the field
; and the letters are in place.
;
; When. The glyphs and the code that draws with them, 1.3K, are wanted for
; a moment at the start and never again, so they are in FNAMES, which is
; the file's last segment and the first place of its BSS (cfg/c64-fight.cfg):
; head.s calls fn_draw before it clears the BSS over them. fn_buf is in
; FNAMEBUF, after the BSS, which nothing clears.

        .export fn_draw, _fn_buf
        .import _party, _party_count
        .importzp ptr1, ptr2, ptr3, tmp1, tmp2, tmp3, tmp4

ACTOR     = 21                  ; an Actor; its name at 4, NAME_LEN 9
A_NAME    = 4
NAME_MAX  = 8
SLOT      = 9                   ; columns a member
COLS      = SLOT * 4            ; 36 columns, of
COL_B     = 16                  ; sixteen bytes each, twelve of them lines
PF_H      = 12
SLOT_PX   = SLOT * 8            ; a name is cut off at its slot's end

ICON_B    = 3 * 8               ; the three pictures, before the columns

        .segment "FNAMEBUF"
_fn_buf:  .res  ICON_B
fn_cols:  .res  COLS * COL_B

        .segment "FNAMES"

        .include "../ow/ow_pfont.inc"
        .include "../ow/ow_icons.inc"

; fn_draw -- each member's name into fn_buf, as stname.s's st_names_init
; draws it: each glyph's byte columns ORed in at the pen's pixel, shifted
; right by its low three bits, across the column it lands in and the next;
; a name stops at the first letter that would not end in its slot.
; Clobbers everything; its variables are beside it (FNAMES is RAM).
mem     = tmp1                  ; the member
pen     = tmp2                  ; the pen, in pixels from the slot's left
idx     = tmp3                  ; the glyph
nxt     = tmp4                  ; the name's next letter
sft:    .res    1
lines:  .res    1
ncol:   .res    1
cx:     .res    1
top:    .res    1
next:   .res    1
yy:     .res    1
hi:     .res    1
lo:     .res    1
slot:   .res    2               ; the member's first column in fn_buf

fn_draw:
        ldx     #ICON_B - 1     ; the pictures
:       lda     ow_icons,x
        sta     _fn_buf,x
        dex
        bpl     :-
        lda     #0              ; (FNAMEBUF is not cleared)
        tax
:       sta     fn_cols,x
        sta     fn_cols + $100,x
        inx
        bne     :-
:       sta     fn_cols + $200,x
        inx
        cpx     #COLS * COL_B - $200
        bne     :-
        sta     mem
        lda     #<fn_cols
        sta     slot
        lda     #>fn_cols
        sta     slot+1
@member:
        lda     mem
        cmp     _party_count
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
        adc     #SLOT * COL_B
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
        lsr     a               ; * 16 + top
        lsr     a
        tax                     ; (the column, 0-8)
        asl     a
        asl     a
        asl     a
        asl     a
        adc     top             ; (no carry: under 140)
        adc     slot
        sta     ptr2
        lda     slot+1
        adc     #0
        sta     ptr2+1
        lda     #0              ; and the next column, 16 on, unless this
        cpx     #SLOT - 1       ; is the slot's last
        bcs     :+
        lda     #COL_B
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
fn_end:

; fn_buf is written while this runs: it must be past it.
        .assert _fn_buf >= fn_end, lderror, "fn_buf is over FNAMES (names.s)"
        .assert PF_H <= COL_B, error, "a name's lines past its two characters"
